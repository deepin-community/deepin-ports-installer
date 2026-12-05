//! Linux sidecar launcher using `pkexec`.

use std::io::{BufRead, BufReader, Read};
use std::path::Path;
use std::process::{Child, Command, Stdio};

use crate::sidecar_client::Error;
use crate::sidecar_protocol::Handshake;

pub(crate) const SYSTEM_HELPER_PATHS: &[&str] = &[
    "/usr/libexec/deepin-ports-installer-helper",
    "/usr/lib/deepin-ports-installer/deepin-ports-installer-helper",
];

const PKEXEC_CANDIDATES: &[&str] = &["/usr/bin/pkexec", "/run/wrappers/bin/pkexec"];

/// Child process guard that reaps the helper when dropped.
pub(crate) struct Process(Child);

impl Drop for Process {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

pub(crate) fn spawn(program: &Path, elevate: bool) -> Result<(Process, Handshake), Error> {
    // SAFETY: `geteuid` has no preconditions and cannot fail.
    let elevate = elevate && unsafe { libc::geteuid() } != 0;

    if elevate && let Err(source) = std::fs::metadata(program) {
        return Err(Error::Spawn {
            program: program.display().to_string(),
            source,
        });
    }

    let launcher = if elevate {
        PKEXEC_CANDIDATES
            .iter()
            .map(Path::new)
            .find(|path| path.is_file())
            .ok_or(Error::ElevationUnavailable)?
    } else {
        program
    };

    let mut command = Command::new(launcher);
    if elevate {
        command.arg("--disable-internal-agent").arg(program);
    }

    let child = command
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::inherit())
        .spawn()
        .map_err(|source| Error::Spawn {
            program: launcher.display().to_string(),
            source,
        })?;

    let mut process = Process(child);
    let stdout = process.0.stdout.take().ok_or(Error::NoHandshake)?;
    let handshake = read_handshake(stdout)?;

    Ok((process, handshake))
}

fn read_handshake(reader: impl Read) -> Result<Handshake, Error> {
    for line in BufReader::new(reader).lines() {
        let line = line.map_err(Error::Io)?;
        if let Ok(handshake) = serde_json::from_str::<Handshake>(&line) {
            return Ok(handshake);
        }
    }

    Err(Error::NoHandshake)
}

#[cfg(test)]
mod tests {
    use std::io::Cursor;

    use super::*;

    #[test]
    fn skips_non_json_lines_before_handshake() {
        let output = b"warning: something on stdout\n\n{\"address\":\"127.0.0.1:4242\",\"token\":\"abc\"}\n";
        let handshake = read_handshake(Cursor::new(output)).unwrap();

        assert_eq!(handshake.address, "127.0.0.1:4242");
        assert_eq!(handshake.token, "abc");
    }

    #[test]
    fn returns_no_handshake_on_eof() {
        let output = b"not json\nstill not json\n";
        assert!(matches!(
            read_handshake(Cursor::new(output)),
            Err(Error::NoHandshake)
        ));
    }
}

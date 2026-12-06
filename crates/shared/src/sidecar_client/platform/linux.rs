//! Linux sidecar launcher using `pkexec`.

use std::path::Path;
use std::process::Stdio;
use std::time::{Duration, Instant};

use tokio::io::{AsyncBufReadExt, AsyncRead, BufReader};
use tokio::process::{Child, Command};

use crate::sidecar_client::Error;
use crate::sidecar_protocol::Handshake;

pub(crate) const SYSTEM_HELPER_PATHS: &[&str] = &[
    "/usr/libexec/deepin-ports-installer-helper",
    "/usr/lib/deepin-ports-installer/deepin-ports-installer-helper",
];

const PKEXEC_CANDIDATES: &[&str] = &["/usr/bin/pkexec", "/run/wrappers/bin/pkexec"];
const GRACEFUL_EXIT_TIMEOUT: Duration = Duration::from_secs(5);
const EXIT_POLL_INTERVAL: Duration = Duration::from_millis(20);

pub(crate) struct Process {
    child: Child,
    connected: bool,
}

impl Process {
    pub(crate) fn mark_connected(&mut self) {
        self.connected = true;
    }

    pub(crate) async fn wait_graceful(&mut self) {
        let _ = tokio::time::timeout(GRACEFUL_EXIT_TIMEOUT, self.child.wait()).await;
    }
}

impl Drop for Process {
    fn drop(&mut self) {
        if self.connected && wait_until(&mut self.child, GRACEFUL_EXIT_TIMEOUT) {
            return;
        }
        // Setuid `pkexec` cannot be signalled by an unprivileged parent (`EPERM`),
        // so ignore kill errors and avoid blocking indefinitely.
        let _ = self.child.start_kill();
        let _ = self.child.try_wait();
    }
}

fn wait_until(child: &mut Child, timeout: Duration) -> bool {
    let deadline = Instant::now() + timeout;
    loop {
        match child.try_wait() {
            Ok(Some(_)) => return true,
            Ok(None) => {
                if Instant::now() >= deadline {
                    return false;
                }
                std::thread::sleep(EXIT_POLL_INTERVAL);
            }
            Err(_) => return true,
        }
    }
}

pub(crate) async fn spawn(program: &Path, elevate: bool) -> Result<(Process, Handshake), Error> {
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
    // Put the helper in its own process group so terminal Ctrl-C lets the
    // unprivileged client coordinate graceful teardown via WebSocket first.
    command.process_group(0);

    let child = command
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::inherit())
        .spawn()
        .map_err(|source| Error::Spawn {
            program: launcher.display().to_string(),
            source,
        })?;

    let mut process = Process {
        child,
        connected: false,
    };
    let stdout = process.child.stdout.take().ok_or(Error::NoHandshake)?;
    let handshake = read_handshake(stdout).await?;

    Ok((process, handshake))
}

async fn read_handshake<R: AsyncRead + Unpin>(reader: R) -> Result<Handshake, Error> {
    let mut lines = BufReader::new(reader).lines();
    while let Some(line) = lines.next_line().await.map_err(Error::Io)? {
        if let Ok(handshake) = serde_json::from_str::<Handshake>(line.trim()) {
            return Ok(handshake);
        }
    }
    Err(Error::NoHandshake)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test(flavor = "current_thread")]
    async fn skips_non_json_lines_before_handshake() {
        let output =
            b"warning: something on stdout\n\n{\"address\":\"127.0.0.1:4242\",\"token\":\"abc\"}\n";
        let handshake = read_handshake(&output[..]).await.unwrap();

        assert_eq!(handshake.address, "127.0.0.1:4242");
        assert_eq!(handshake.token, "abc");
    }

    #[tokio::test(flavor = "current_thread")]
    async fn returns_no_handshake_on_eof() {
        let output = b"not json\nstill not json\n";
        assert!(matches!(
            read_handshake(&output[..]).await,
            Err(Error::NoHandshake)
        ));
    }

    #[tokio::test(flavor = "current_thread")]
    async fn cancels_while_waiting_for_handshake() {
        let (_tx, rx) = tokio::io::duplex(64);
        let cancelled = tokio::select! {
            _ = read_handshake(rx) => false,
            _ = tokio::time::sleep(Duration::from_millis(20)) => true,
        };
        assert!(cancelled);
    }
}

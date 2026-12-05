//! Platform elevation for the sidecar.
//!
//! Exactly one backend is compiled for the host platform.

use std::path::Path;
use std::process::Child;

use crate::sidecar_client::Error;

#[cfg(not(any(target_os = "linux", target_os = "macos", target_os = "windows")))]
compile_error!("the sidecar only supports Linux, macOS and Windows");

#[cfg(target_os = "linux")]
pub(crate) fn spawn(program: &Path, elevate: bool) -> Result<Child, Error> {
    use std::process::{Command, Stdio};

    const PKEXEC_CANDIDATES: &[&str] = &["/usr/bin/pkexec", "/run/wrappers/bin/pkexec"];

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

    command
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::inherit())
        .spawn()
        .map_err(|source| Error::Spawn {
            program: launcher.display().to_string(),
            source,
        })
}

#[cfg(target_os = "macos")]
pub(crate) fn spawn(_program: &Path, _elevate: bool) -> Result<Child, Error> {
    todo!("start the sidecar on macOS via osascript / SMJobBless")
}

#[cfg(target_os = "windows")]
pub(crate) fn spawn(_program: &Path, _elevate: bool) -> Result<Child, Error> {
    todo!("start the sidecar on Windows via ShellExecuteEx runas")
}

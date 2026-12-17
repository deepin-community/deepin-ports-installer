//! Linux sidecar launcher using `pkexec`.

use std::path::Path;
use std::process::Stdio;
use std::time::{Duration, Instant};

use tokio::process::{Child, Command};

use super::super::client::Error;
use super::super::ipc::PeerCreds;
use super::super::protocol::SOCKET_ARG;

pub(in super::super) const SOCKET_PREFIX: &str = super::super::client::HELPER_NAME;
pub(in super::super) const SYSTEM_HELPER_PATHS: &[&str] = &[
    "/usr/libexec/deepin-ports-installer-helper",
    "/usr/lib/deepin-ports-installer/deepin-ports-installer-helper",
];

#[derive(Debug, Clone, Copy)]
pub(in super::super) struct ExpectedPeer {
    pub(super) euid: libc::uid_t,
}

impl ExpectedPeer {
    pub(in super::super) fn matches(self, creds: &PeerCreds) -> bool {
        creds.euid() == Some(self.euid)
    }
}

const PKEXEC_CANDIDATES: &[&str] = &["/usr/bin/pkexec", "/run/wrappers/bin/pkexec"];
const GRACEFUL_EXIT_TIMEOUT: Duration = Duration::from_secs(5);
const EXIT_POLL_INTERVAL: Duration = Duration::from_millis(20);

pub(in super::super) struct Process {
    child: Child,
    connected: bool,
}

impl Process {
    pub(in super::super) fn expected_peer(&self) -> ExpectedPeer {
        ExpectedPeer { euid: 0 }
    }

    pub(in super::super) fn mark_connected(&mut self) {
        self.connected = true;
    }

    pub(in super::super) async fn wait_graceful(&mut self) {
        let _ = tokio::time::timeout(GRACEFUL_EXIT_TIMEOUT, self.child.wait()).await;
    }

    pub(in super::super) async fn wait_exit(&mut self) {
        let _ = self.child.wait().await;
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

pub(in super::super) async fn spawn(program: &Path, socket_name: &str) -> Result<Process, Error> {
    // SAFETY: `geteuid` has no preconditions and cannot fail.
    let elevate = unsafe { libc::geteuid() } != 0;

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
    command.arg(SOCKET_ARG).arg(socket_name);
    // Put the helper in its own process group so terminal Ctrl-C lets the
    // unprivileged client coordinate graceful teardown via IPC first.
    command.process_group(0);

    let child = command
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::inherit())
        .spawn()
        .map_err(|source| Error::Spawn {
            program: launcher.display().to_string(),
            source,
        })?;

    Ok(Process {
        child,
        connected: false,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sidecar::client::accept_helper;
    use crate::sidecar::ipc::Listener;

    #[tokio::test(flavor = "current_thread")]
    async fn returns_exited_before_connect_when_direct_process_exits_early() {
        let name = format!("deepin-ports-linux-early-exit-{}", std::process::id());
        let listener = Listener::bind(&name).unwrap();

        let child = Command::new("/bin/sh")
            .args(["-c", "exit 1"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .unwrap();
        let mut process = Process {
            child,
            connected: false,
        };

        let result = accept_helper(&listener, &mut process).await;
        assert!(matches!(result, Err(Error::ExitedBeforeConnect)));
    }
}

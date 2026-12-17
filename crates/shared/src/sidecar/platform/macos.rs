//! macOS sidecar launcher running the helper as the current user.
//!
//! Block-device elevation happens per-open via `authopen` inside the helper,
//! so the sidecar process itself does not spawn elevated.

use std::path::Path;
use std::process::Stdio;
use std::time::{Duration, Instant};

use tokio::process::{Child, Command};

use super::super::client::Error;
use super::super::ipc::PeerCreds;
use super::super::protocol::SOCKET_ARG;

pub(in super::super) const SOCKET_PREFIX: &str = "dpi";
pub(in super::super) const SYSTEM_HELPER_PATHS: &[&str] = &[];

#[derive(Debug, Clone, Copy)]
pub(in super::super) struct ExpectedPeer {
    euid: libc::uid_t,
}

impl ExpectedPeer {
    pub(in super::super) fn matches(self, creds: &PeerCreds) -> bool {
        creds.euid() == Some(self.euid)
    }
}

const GRACEFUL_EXIT_TIMEOUT: Duration = Duration::from_secs(5);
const KILL_REAP_TIMEOUT: Duration = Duration::from_secs(1);
const EXIT_POLL_INTERVAL: Duration = Duration::from_millis(20);

pub(in super::super) struct Process {
    child: Child,
    expected_euid: libc::uid_t,
    connected: bool,
}

impl Process {
    pub(in super::super) fn expected_peer(&self) -> ExpectedPeer {
        ExpectedPeer {
            euid: self.expected_euid,
        }
    }

    pub(in super::super) fn mark_connected(&mut self) {
        self.connected = true;
    }

    pub(in super::super) async fn wait_graceful(&mut self) {
        if tokio::time::timeout(GRACEFUL_EXIT_TIMEOUT, self.child.wait())
            .await
            .is_err()
        {
            self.connected = false;
            let _ = self.child.start_kill();
            let _ = tokio::time::timeout(KILL_REAP_TIMEOUT, self.child.wait()).await;
        }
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
        let _ = self.child.start_kill();
        let _ = wait_until(&mut self.child, KILL_REAP_TIMEOUT);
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
    let mut command = Command::new(program);
    command.arg(SOCKET_ARG).arg(socket_name);
    // Put the helper in its own process group so terminal Ctrl-C lets the
    // client coordinate graceful teardown via IPC first.
    command.process_group(0);

    let child = command
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::inherit())
        .spawn()
        .map_err(|source| Error::Spawn {
            program: program.display().to_string(),
            source,
        })?;

    // SAFETY: `geteuid` has no preconditions and cannot fail.
    let expected_euid = unsafe { libc::geteuid() };

    Ok(Process {
        child,
        expected_euid,
        connected: false,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sidecar::client::accept_helper;
    use crate::sidecar::ipc::{Connection, Listener};

    #[tokio::test(flavor = "current_thread")]
    async fn returns_exited_before_connect_when_direct_process_exits_early() {
        let name = format!("dpi-mac-early-exit-{}.sock", std::process::id());
        let listener = Listener::bind(&name).unwrap();

        let child = Command::new("/bin/sh")
            .args(["-c", "exit 1"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .unwrap();
        // SAFETY: `geteuid` has no preconditions and cannot fail.
        let expected_euid = unsafe { libc::geteuid() };
        let mut process = Process {
            child,
            expected_euid,
            connected: false,
        };

        let result = accept_helper(&listener, &mut process).await;
        assert!(matches!(result, Err(Error::ExitedBeforeConnect)));
    }

    #[tokio::test(flavor = "current_thread")]
    async fn drop_kills_and_reaps_unconnected_child() {
        let mut process = spawn(Path::new("/bin/sleep"), "60").await.unwrap();
        let pid = process.child.id().expect("spawned child has a pid") as libc::pid_t;
        // Wait briefly to confirm it didn't already exit; `sleep 60` stays running.
        assert!(process.child.try_wait().unwrap().is_none());

        let started = Instant::now();
        drop(process);
        assert!(started.elapsed() < Duration::from_secs(2));

        // SAFETY: `kill(pid, 0)` probes process existence without sending a signal.
        let alive = unsafe { libc::kill(pid, 0) } == 0;
        assert!(!alive, "expected child {pid} to be reaped on drop");
    }

    #[tokio::test(flavor = "current_thread")]
    async fn expected_peer_matches_only_current_euid() {
        let name = format!("dpi-mac-peer-{}.sock", std::process::id());
        let listener = Listener::bind(&name).unwrap();
        let connect_name = listener.name().to_owned();

        let client = tokio::spawn(async move { Connection::connect(&connect_name).await.unwrap() });
        let mut accepted = listener.accept().await.unwrap();
        let creds = accepted.peer_creds().unwrap();
        let _client_conn = client.await.unwrap();

        // SAFETY: `geteuid` has no preconditions and cannot fail.
        let self_euid = unsafe { libc::geteuid() };
        assert!(ExpectedPeer { euid: self_euid }.matches(&creds));
        assert!(
            !ExpectedPeer {
                euid: self_euid.wrapping_add(1),
            }
            .matches(&creds)
        );
    }

    #[test]
    fn unique_socket_name_fits_macos_budget() {
        let name = crate::sidecar::client::unique_socket_name().unwrap();
        let sample_tmpdir = "/var/folders/xx/xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx/T/";
        assert!(
            sample_tmpdir.len() + name.len() < 104,
            "socket name `{name}` ({} bytes) exceeds macOS sun_path budget",
            name.len()
        );
    }
}

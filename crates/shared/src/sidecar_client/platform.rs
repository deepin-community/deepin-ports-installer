//! Per-platform sidecar elevation and handshake.
//!
//! Exactly one backend is compiled for the host platform: Linux elevates via
//! `pkexec`, Windows elevates via `ShellExecuteExW` (`runas`) with a Named
//! Pipe handshake, and macOS is scaffolded with `todo!()`.

#[cfg(target_os = "linux")]
mod linux;

#[cfg(target_os = "linux")]
pub(crate) use linux::{Process, SYSTEM_HELPER_PATHS, spawn};

#[cfg(target_os = "windows")]
mod windows;

#[cfg(target_os = "windows")]
pub(crate) use windows::{Process, SYSTEM_HELPER_PATHS, spawn};

#[cfg(not(any(target_os = "linux", target_os = "windows")))]
pub(crate) const SYSTEM_HELPER_PATHS: &[&str] = &[];

#[cfg(not(any(target_os = "linux", target_os = "windows")))]
pub(crate) struct Process;

#[cfg(not(any(target_os = "linux", target_os = "windows")))]
impl Process {
    pub(crate) fn mark_connected(&mut self) {}

    pub(crate) async fn wait_graceful(&mut self) {}
}

#[cfg(target_os = "macos")]
pub(crate) async fn spawn(
    _program: &std::path::Path,
) -> Result<(Process, crate::sidecar_protocol::Handshake), crate::sidecar_client::Error> {
    todo!("start the sidecar on macOS via osascript / SMJobBless")
}

#[cfg(any(target_os = "linux", target_os = "windows"))]
pub(super) async fn read_handshake<R: tokio::io::AsyncRead + Unpin>(
    reader: R,
) -> Result<crate::sidecar_protocol::Handshake, crate::sidecar_client::Error> {
    use tokio::io::{AsyncBufReadExt, BufReader};

    use crate::sidecar_client::Error;
    use crate::sidecar_protocol::Handshake;

    let mut lines = BufReader::new(reader).lines();
    while let Some(line) = lines.next_line().await.map_err(Error::Io)? {
        if let Ok(handshake) = serde_json::from_str::<Handshake>(line.trim()) {
            return Ok(handshake);
        }
    }
    Err(Error::NoHandshake)
}

#[cfg(all(test, any(target_os = "linux", target_os = "windows")))]
mod tests {
    use std::time::Duration;

    use super::*;
    use crate::sidecar_client::Error;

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

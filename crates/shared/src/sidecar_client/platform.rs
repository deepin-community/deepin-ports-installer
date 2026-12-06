//! Per-platform sidecar elevation and handshake.
//!
//! Exactly one backend is compiled for the host platform: Linux elevates via
//! `pkexec`, while macOS and Windows are scaffolded with `todo!()`.

#[cfg(target_os = "linux")]
mod linux;

#[cfg(target_os = "linux")]
pub(crate) use linux::{Process, SYSTEM_HELPER_PATHS, spawn};

#[cfg(not(target_os = "linux"))]
pub(crate) const SYSTEM_HELPER_PATHS: &[&str] = &[];

#[cfg(not(target_os = "linux"))]
pub(crate) struct Process;

#[cfg(not(target_os = "linux"))]
impl Process {
    pub(crate) fn mark_connected(&mut self) {}

    pub(crate) async fn wait_graceful(&mut self) {}
}

#[cfg(target_os = "macos")]
pub(crate) async fn spawn(
    _program: &std::path::Path,
    _elevate: bool,
) -> Result<(Process, crate::sidecar_protocol::Handshake), crate::sidecar_client::Error> {
    todo!("start the sidecar on macOS via osascript / SMJobBless")
}

#[cfg(target_os = "windows")]
pub(crate) async fn spawn(
    _program: &std::path::Path,
    _elevate: bool,
) -> Result<(Process, crate::sidecar_protocol::Handshake), crate::sidecar_client::Error> {
    todo!("start the sidecar on Windows via ShellExecuteEx runas")
}

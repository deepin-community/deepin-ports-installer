//! Fallback sidecar backend for unsupported platforms.

use std::path::Path;

use super::super::client::Error;
use super::super::ipc::PeerCreds;

pub(in super::super) const SUPPORTED: bool = false;
pub(in super::super) const SYSTEM_HELPER_PATHS: &[&str] = &[];

#[derive(Debug, Clone, Copy)]
pub(in super::super) struct ExpectedPeer;

impl ExpectedPeer {
    pub(in super::super) fn matches(self, _creds: &PeerCreds) -> bool {
        true
    }
}

pub(in super::super) struct Process;

impl Process {
    pub(in super::super) fn expected_peer(&self) -> ExpectedPeer {
        ExpectedPeer
    }

    pub(in super::super) fn mark_connected(&mut self) {}

    pub(in super::super) async fn wait_graceful(&mut self) {}

    pub(in super::super) async fn wait_exit(&mut self) {
        std::future::pending::<()>().await;
    }
}

pub(in super::super) async fn spawn(_program: &Path, _socket_name: &str) -> Result<Process, Error> {
    Err(Error::UnsupportedPlatform)
}

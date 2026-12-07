//! Privileged helper (`deepin-ports-installer-helper`), spawned via
//! platform elevation (`pkexec` on Linux, `ShellExecuteExW` `runas` on Windows).
//!
//! Links `shared` with `default-features = false` so HTTP/archive/UI code stays
//! out of the elevated process. Write drivers live in `driver/`.

mod driver;
mod handshake;
mod server;
#[cfg(test)]
mod testutils;

use std::ffi::OsString;
use tokio_tungstenite::tungstenite;

pub fn serve(args: impl IntoIterator<Item = OsString>) -> Result<(), Error> {
    let channel = handshake::Channel::from_args(args)?;
    server::serve(&channel)
}

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("{0}")]
    InvalidArgs(String),

    #[error("sidecar I/O failed")]
    Io(#[source] std::io::Error),

    #[error(transparent)]
    Fs(#[from] shared::fsx::Error),

    #[error("invalid flash plan: {0}")]
    InvalidPlan(String),

    #[error("timed out waiting for the sidecar client")]
    Timeout,

    #[error("sidecar websocket failed")]
    WebSocket(#[source] tungstenite::Error),

    #[error("sidecar protocol error: {0}")]
    Protocol(String),

    #[error("failed to serialize JSON: {0}")]
    SerializeJson(#[from] serde_json::Error),

    #[error("failed to generate random bytes: {0}")]
    Random(#[from] getrandom::Error),

    #[error("failed to write GPT partition table: {0}")]
    Gpt(#[from] gptman::Error),

    #[error("fastboot failed: {0}")]
    Fastboot(String),

    #[error("rockusb failed: {0}")]
    Rockusb(String),
}

//! Wire format shared by the sidecar and its client.
//!
//! The operation set is closed on purpose: unknown commands fail to deserialize
//! instead of being forwarded to a shell or OS.

use std::path::PathBuf;

use crate::catalog::{Artifact, FlashVia};
use crate::fsx::Amount;
use serde::{Deserialize, Serialize};

/// Default GPT logical sector size in bytes.
pub const DEFAULT_SECTOR_SIZE: u64 = 512;

/// 4 KiB-aligned GPT logical sector size in bytes.
pub const SECTOR_SIZE_4K: u64 = 4096;

const fn default_sector_size() -> u64 {
    DEFAULT_SECTOR_SIZE
}

/// Returns whether `sector_size` is a supported GPT logical sector size.
pub const fn is_supported_sector_size(sector_size: u64) -> bool {
    matches!(sector_size, DEFAULT_SECTOR_SIZE | SECTOR_SIZE_4K)
}

/// What the helper should write, and where.
///
/// To be extended with an explicit layout table when partition/offset drivers
/// are implemented.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct FlashPlan {
    /// Write method to use.
    pub via: FlashVia,

    /// Block device node to write to, e.g. `/dev/sdb`.
    pub target: PathBuf,

    /// Logical sector size in bytes used for GPT partitioning (default: 512).
    #[serde(default = "default_sector_size")]
    pub sector_size: u64,

    /// Artifacts to write, in flash order.
    pub artifacts: Vec<Artifact>,
}

/// Keep this enum small: every variant is code that runs as root.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "op", rename_all = "snake_case")]
pub enum Request {
    Flash { plan: FlashPlan },
    Shutdown,
}

/// Progress update emitted while a [`FlashPlan`] is executing.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FlashUpdate {
    /// Bytes written to the target so far.
    Write(Amount),
    /// Flushing buffered writes to the target device.
    Sync,
}

/// A flash job replies with zero or more `Progress` frames, an optional `Sync`
/// frame while flushing to the target device, then one `Ok` or `Error`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "status", rename_all = "snake_case")]
pub enum Reply {
    Ok,
    Progress { amount: Amount },
    Sync,
    Error { message: String },
}

/// First line printed on helper stdout so the client can open the WebSocket.
#[derive(Serialize, Deserialize)]
pub struct Handshake {
    pub address: String,
    pub token: String,
}

impl Handshake {
    pub fn url(&self) -> String {
        format!("ws://{}/?token={}", self.address, self.token)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn requests_are_flat_and_closed() {
        assert_eq!(
            serde_json::to_value(Request::Shutdown).unwrap(),
            serde_json::json!({ "op": "shutdown" })
        );
        assert!(serde_json::from_str::<Request>(r#"{"op":"run_shell"}"#).is_err());
    }

    #[test]
    fn flash_jobs_round_trip_with_their_plan() {
        let request = Request::Flash {
            plan: FlashPlan {
                via: crate::catalog::FlashVia::DdWhole,
                target: "/dev/sdb".into(),
                sector_size: SECTOR_SIZE_4K,
                artifacts: vec![crate::catalog::Artifact {
                    path: "/tmp/image.img".into(),
                    role: crate::catalog::Role::Disk,
                    size: 42,
                }],
            },
        };

        let json = serde_json::to_string(&request).unwrap();
        assert_eq!(serde_json::from_str::<Request>(&json).unwrap(), request);
    }

    #[test]
    fn replies_are_flat() {
        assert_eq!(
            serde_json::to_value(&Reply::Ok).unwrap(),
            serde_json::json!({ "status": "ok" })
        );

        let progress = Reply::Progress {
            amount: Amount::new(512, Some(1024)),
        };
        assert_eq!(
            serde_json::to_value(&progress).unwrap(),
            serde_json::json!({ "status": "progress", "amount": { "done": 512, "total": 1024 } })
        );
        assert_eq!(
            serde_json::to_value(&Reply::Sync).unwrap(),
            serde_json::json!({ "status": "sync" })
        );
    }
}

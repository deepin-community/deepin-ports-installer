//! Wire format shared by the sidecar and its client.
//!
//! The operation set is closed on purpose: unknown commands fail to deserialize
//! instead of being forwarded to a shell or OS.

use std::path::PathBuf;

use serde::{Deserialize, Serialize};

use crate::Amount;
use crate::catalog::{Artifact, FlashVia, SectorSize};

pub const SOCKET_ARG: &str = "--socket";

#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct FlashPlan {
    pub via: FlashVia,
    pub target: PathBuf,
    #[serde(default)]
    pub sector_size: SectorSize,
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

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FlashUpdate {
    Write(Amount),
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
                sector_size: SectorSize::Bytes4096,
                artifacts: vec![crate::catalog::Artifact {
                    path: "/tmp/image.img".into(),
                    role: crate::catalog::Role::Disk,
                    size: 42,
                }],
            },
        };

        let value = serde_json::to_value(&request).unwrap();
        assert_eq!(value["plan"]["sector_size"], 4096);
        let json = serde_json::to_string(&request).unwrap();
        assert_eq!(serde_json::from_str::<Request>(&json).unwrap(), request);

        let defaulted: FlashPlan =
            serde_json::from_str(r#"{"via":"dd-whole","target":"/dev/sdb","artifacts":[]}"#)
                .unwrap();
        assert_eq!(defaulted.sector_size, SectorSize::Bytes512);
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

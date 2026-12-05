//! Wire format shared by the sidecar and its client.
//!
//! The operation set is closed on purpose: unknown commands fail to deserialize
//! instead of being forwarded to a shell or OS.

use std::fmt;
use std::path::PathBuf;
use std::str::FromStr;

use serde::{Deserialize, Serialize};

use crate::Amount;
use crate::catalog::{Artifact, FlashVia};

/// Supported GPT logical sector sizes.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(try_from = "u64", into = "u64")]
pub enum SectorSize {
    #[default]
    Bytes512,
    Bytes4096,
}

impl SectorSize {
    pub const fn bytes(self) -> u64 {
        match self {
            SectorSize::Bytes512 => 512,
            SectorSize::Bytes4096 => 4096,
        }
    }
}

impl From<SectorSize> for u64 {
    fn from(size: SectorSize) -> Self {
        size.bytes()
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
#[error("unsupported sector size `{0}` bytes; expected 512 or 4096")]
pub struct InvalidSectorSize(pub u64);

impl TryFrom<u64> for SectorSize {
    type Error = InvalidSectorSize;

    fn try_from(bytes: u64) -> Result<Self, Self::Error> {
        match bytes {
            512 => Ok(Self::Bytes512),
            4096 => Ok(Self::Bytes4096),
            other => Err(InvalidSectorSize(other)),
        }
    }
}

impl FromStr for SectorSize {
    type Err = String;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        let bytes: u64 = s
            .trim()
            .parse()
            .map_err(|_| format!("invalid sector size `{s}`; expected 512 or 4096"))?;
        Self::try_from(bytes).map_err(|err| err.to_string())
    }
}

impl fmt::Display for SectorSize {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}", self.bytes())
    }
}

/// What the helper should write, and where.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct FlashPlan {
    /// Write method to use.
    pub via: FlashVia,

    /// Block device node to write to, e.g. `/dev/sdb`.
    pub target: PathBuf,

    /// Logical sector size used for GPT partitioning (default: 512).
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
    }

    #[test]
    fn sector_size_validates_on_parse_and_serde() {
        assert_eq!(SectorSize::from_str("512").unwrap(), SectorSize::Bytes512);
        assert_eq!(SectorSize::from_str("4096").unwrap(), SectorSize::Bytes4096);
        assert_eq!(SectorSize::Bytes512.to_string(), "512");
        assert_eq!(SectorSize::Bytes4096.to_string(), "4096");
        assert!(SectorSize::from_str("1024").is_err());

        let defaulted: FlashPlan = serde_json::from_str(
            r#"{"via":"dd-whole","target":"/dev/sdb","artifacts":[]}"#,
        )
        .unwrap();
        assert_eq!(defaulted.sector_size, SectorSize::Bytes512);

        assert!(
            serde_json::from_str::<FlashPlan>(
                r#"{"via":"dd-whole","target":"/dev/sdb","sector_size":1024,"artifacts":[]}"#
            )
            .is_err()
        );
        assert!(
            serde_json::from_str::<FlashPlan>(
                r#"{"via":"dd-whole","target":"/dev/sdb","sector_size":0,"artifacts":[]}"#
            )
            .is_err()
        );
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

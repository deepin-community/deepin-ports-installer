//! Flash target enumeration and USB port matching.
//!
//! Linux block devices come from `lsblk` (JSON with `--pairs` fallback),
//! macOS block devices come from `diskutil -plist`, Windows block devices come
//! from SetupAPI and `DeviceIoControl`, and USB Fastboot / RockUSB devices are
//! discovered via `nusb`.

pub mod usb;

mod block_device;

use std::fmt;
use std::path::PathBuf;

use serde::{Serialize, Serializer};

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("failed to run `{program}`")]
    Command {
        program: String,
        #[source]
        source: std::io::Error,
    },

    #[error("`{program}` failed with {status}: {stderr}")]
    CommandFailed {
        program: String,
        status: std::process::ExitStatus,
        stderr: String,
    },

    #[error("unexpected `lsblk` output: {0}")]
    LsblkOutput(String),

    #[error("failed to parse `lsblk` JSON output")]
    LsblkJson(#[source] serde_json::Error),

    #[error("failed to parse `diskutil` plist output: {0}")]
    DiskutilPlist(String),

    #[error("Windows API `{api}` failed")]
    Win32 {
        api: &'static str,
        #[source]
        source: std::io::Error,
    },

    #[error("listing flash targets is not supported on this platform")]
    UnsupportedPlatform,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum PartitionTable {
    Mbr,
    Gpt,
}

impl fmt::Display for PartitionTable {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            PartitionTable::Mbr => "mbr",
            PartitionTable::Gpt => "gpt",
        })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize)]
pub enum Enumerator {
    #[serde(rename = "lsblk:json")]
    LsblkJson,

    #[serde(rename = "lsblk:pairs")]
    LsblkPairs,

    #[serde(rename = "win32:setupapi")]
    Win32SetupApi,

    #[serde(rename = "diskutil:plist")]
    MacosDiskutil,

    #[serde(rename = "usb:fastboot")]
    UsbFastboot,

    #[serde(rename = "usb:rockusb")]
    UsbRockusb,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum TargetKind {
    Block,
    Fastboot,
    Rockusb,
}

#[derive(Debug, Clone, PartialEq, Eq, Hash)]
pub enum BusType {
    Usb,
    Sata,
    Scsi,
    Ata,
    Ide,
    Pci,
    Unknown(String),
}

impl BusType {
    const KNOWN: &'static [Self] = &[
        Self::Usb,
        Self::Sata,
        Self::Scsi,
        Self::Ata,
        Self::Ide,
        Self::Pci,
    ];

    pub fn unreported() -> Self {
        BusType::Unknown("UNKNOWN".to_owned())
    }

    pub fn as_str(&self) -> &str {
        match self {
            BusType::Usb => "USB",
            BusType::Sata => "SATA",
            BusType::Scsi => "SCSI",
            BusType::Ata => "ATA",
            BusType::Ide => "IDE",
            BusType::Pci => "PCI",
            BusType::Unknown(transport) => transport.as_str(),
        }
    }
}

/// Normalize an `lsblk` `TRAN` value.
///
/// Values outside the known set are kept (uppercased) instead of being folded
/// into `UNKNOWN`, so `nvme`/`sas`/`mmc` stay distinguishable. Empty values are
/// printed by `lsblk` itself (`"tran": ""`) and can appear in hand-written
/// documents; both mean "no transport", like a missing column.
impl From<&str> for BusType {
    fn from(transport: &str) -> Self {
        let trimmed = transport.trim();
        if trimmed.is_empty() {
            return Self::unreported();
        }

        Self::KNOWN
            .iter()
            .find(|kind| trimmed.eq_ignore_ascii_case(kind.as_str()))
            .cloned()
            .unwrap_or_else(|| Self::Unknown(trimmed.to_ascii_uppercase()))
    }
}

impl fmt::Display for BusType {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

impl Serialize for BusType {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.collect_str(self)
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Mountpoint {
    pub path: PathBuf,

    #[serde(skip_serializing_if = "Option::is_none")]
    pub label: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Target {
    pub enumerator: Enumerator,
    pub bus_type: BusType,

    #[serde(skip_serializing_if = "Option::is_none")]
    pub bus_version: Option<String>,

    pub device: PathBuf,

    #[serde(skip_serializing_if = "Option::is_none")]
    pub device_path: Option<PathBuf>,

    pub description: String,

    #[serde(skip_serializing_if = "Option::is_none")]
    pub size: Option<u64>,

    pub block_size: u64,
    pub logical_block_size: u64,

    pub mountpoints: Vec<Mountpoint>,

    pub is_read_only: bool,
    pub is_system: bool,
    pub is_virtual: bool,
    pub is_removable: bool,

    #[serde(skip_serializing_if = "Option::is_none")]
    pub partition_table: Option<PartitionTable>,
}

impl Target {
    pub const fn kind(&self) -> TargetKind {
        match self.enumerator {
            Enumerator::LsblkJson
            | Enumerator::LsblkPairs
            | Enumerator::Win32SetupApi
            | Enumerator::MacosDiskutil => TargetKind::Block,
            Enumerator::UsbFastboot => TargetKind::Fastboot,
            Enumerator::UsbRockusb => TargetKind::Rockusb,
        }
    }

    /// Whether the target is safe and eligible for flashing by default.
    pub fn is_flashable(&self) -> bool {
        !self.is_system && !self.is_read_only && !self.is_virtual && self.is_removable
    }
}

pub fn scan() -> Result<Vec<Target>, Error> {
    #[cfg(any(target_os = "linux", target_os = "macos", target_os = "windows"))]
    {
        let mut targets = block_device::scan()?;
        targets.extend(usb::scan());
        Ok(targets)
    }

    #[cfg(not(any(target_os = "linux", target_os = "macos", target_os = "windows")))]
    {
        Err(Error::UnsupportedPlatform)
    }
}

pub(crate) fn join_words(parts: &[Option<&str>], fallback: &str) -> String {
    let words: Vec<&str> = parts
        .iter()
        .copied()
        .flatten()
        .flat_map(str::split_whitespace)
        .collect();

    if words.is_empty() {
        fallback.to_owned()
    } else {
        words.join(" ")
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample_target() -> Target {
        Target {
            enumerator: Enumerator::LsblkJson,
            bus_type: BusType::Usb,
            bus_version: None,
            device: PathBuf::from("/dev/sdb"),
            device_path: Some(PathBuf::from(
                "/dev/disk/by-path/pci-0000:00:14.0-usb-0:2:1.0",
            )),
            description: "SD Card Reader".into(),
            size: Some(32_000_000_000),
            block_size: 512,
            logical_block_size: 512,
            mountpoints: vec![Mountpoint {
                path: PathBuf::from("/media/card"),
                label: Some("DEEPIN".into()),
            }],
            is_read_only: false,
            is_system: false,
            is_virtual: false,
            is_removable: true,
            partition_table: Some(PartitionTable::Gpt),
        }
    }

    #[test]
    fn flashable_excludes_system_read_only_and_fixed_targets() {
        let mut target = sample_target();
        assert!(target.is_flashable());

        target.is_system = true;
        assert!(!target.is_flashable());

        target.is_system = false;
        target.is_read_only = true;
        assert!(!target.is_flashable());

        target.is_read_only = false;
        target.is_virtual = true;
        assert!(!target.is_flashable());

        target.is_virtual = false;
        target.is_removable = false;
        assert!(!target.is_flashable());
    }

    #[test]
    fn serializes_target_fields_accurately() {
        let target = sample_target();
        assert_eq!(target.kind(), TargetKind::Block);
        let value = serde_json::to_value(&target).unwrap();

        assert_eq!(value["device"], "/dev/sdb");
        assert_eq!(value["enumerator"], "lsblk:json");
        assert_eq!(value["bus_type"], "USB");
        assert_eq!(value["is_removable"], true);
        assert_eq!(value["partition_table"], "gpt");
        assert_eq!(value["mountpoints"][0]["path"], "/media/card");
    }

    #[test]
    fn maps_known_transports_to_bus_types() {
        assert_eq!(BusType::from("USB"), BusType::Usb);
        assert_eq!(BusType::from(" sata "), BusType::Sata);
        assert_eq!(BusType::from(""), BusType::unreported());
    }

    #[test]
    fn keeps_unknown_transports_verbatim() {
        assert_eq!(BusType::from("nvme"), BusType::Unknown("NVME".into()));
        assert_eq!(BusType::from("sas"), BusType::Unknown("SAS".into()));
        assert_eq!(BusType::Unknown("NVME".into()).to_string(), "NVME");
        assert_eq!(BusType::unreported().to_string(), "UNKNOWN");
    }
}

//! Linux target enumeration via `lsblk`.

mod json;
mod pairs;

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::process::Command;

use crate::targets::Error;
use crate::targets::{BusType, Enumerator, Mountpoint, PartitionTable, Target, join_words};

const LSBLK: &str = "lsblk";

const DISK_PATH_DIR: &str = "/dev/disk/by-path";

pub(crate) fn scan() -> Result<Vec<Target>, Error> {
    let mut targets = match json::scan() {
        Ok(targets) => targets,
        Err(_) => pairs::scan()?,
    };

    add_device_paths(&mut targets);
    Ok(targets)
}

fn run_lsblk(args: &[&str]) -> Result<String, Error> {
    let output = Command::new(LSBLK)
        .args(args)
        .output()
        .map_err(|source| Error::Command {
            program: LSBLK.to_owned(),
            source,
        })?;

    if !output.status.success() {
        return Err(Error::CommandFailed {
            program: LSBLK.to_owned(),
            status: output.status,
            stderr: String::from_utf8_lossy(&output.stderr).trim().to_owned(),
        });
    }

    Ok(String::from_utf8_lossy(&output.stdout).into_owned())
}

#[derive(Debug, Default)]
struct Device {
    name: PathBuf,
    kind: Option<String>,
    subsystems: Option<String>,

    label: Option<String>,
    vendor: Option<String>,
    model: Option<String>,
    size: Option<u64>,
    block_size: Option<u64>,
    logical_block_size: Option<u64>,
    mountpoints: Vec<Mountpoint>,
    transport: Option<BusType>,
    read_only: bool,
    removable: bool,
    hotplug: bool,
    partition_table: Option<PartitionTable>,
}

impl Device {
    fn new(name: &str) -> Self {
        Self {
            name: resolve_device(name),
            ..Self::default()
        }
    }

    fn set_flags(&mut self, read_only: bool, removable: bool, hotplug: bool) {
        self.read_only = read_only;
        self.removable = removable;
        self.hotplug = hotplug;
    }

    fn set_transport(&mut self, transport: Option<&str>) {
        self.transport = transport.map(BusType::from);
    }

    fn is_disk(&self) -> bool {
        self.kind
            .as_deref()
            .is_some_and(|kind| kind.eq_ignore_ascii_case("disk"))
    }

    fn is_excluded(&self) -> bool {
        !self.is_disk() || is_ignored_device(&self.name)
    }

    // Subsystem "block" alone indicates a virtual device.
    fn is_virtual_device(&self) -> bool {
        self.subsystems
            .as_deref()
            .is_some_and(|subsystems| subsystems.eq_ignore_ascii_case("block"))
    }

    fn into_target(self, enumerator: Enumerator) -> Option<Target> {
        if self.is_excluded() {
            return None;
        }

        let is_virtual = self.is_virtual_device();
        let is_removable = self.removable || self.hotplug;
        let is_system =
            (!is_removable && !is_virtual) || has_system_mountpoint(&self.mountpoints);

        let fallback = self.name.display().to_string();
        let description = join_words(
            &[
                self.label.as_deref(),
                self.vendor.as_deref(),
                self.model.as_deref(),
            ],
            &fallback,
        );

        Some(Target {
            enumerator,
            bus_type: self.transport.unwrap_or_else(BusType::unreported),
            bus_version: None,
            description,
            device: self.name,
            device_path: None,
            size: self.size,
            block_size: self.block_size.unwrap_or(512),
            logical_block_size: self.logical_block_size.unwrap_or(512),
            mountpoints: self.mountpoints,
            is_read_only: self.read_only,
            is_system,
            is_virtual,
            is_removable,
            partition_table: self.partition_table,
        })
    }
}

const IGNORED_DEVICE_PREFIXES: &[&str] = &[
    "/dev/loop",
    "/dev/sr",
    "/dev/ram",
    "/dev/zram",
    "/dev/nbd",
    "/dev/dm-",
    "/dev/mapper/",
    "/dev/md",
];

// Exact match avoids matching /run/media/... or /home/<user>/...
const EXACT_SYSTEM_MOUNTPOINTS: &[&str] = &["/", "/home", "/opt", "/root", "/run", "/srv", "/tmp"];

const SYSTEM_MOUNTPOINT_PREFIXES: &[&str] = &[
    "/bin",
    "/boot",
    "/cdrom",
    "/etc",
    "/isodevice",
    "/lib",
    "/lib64",
    "/nix",
    "/ostree",
    "/rofs",
    "/run/archiso",
    "/run/initramfs",
    "/run/live",
    "/sbin",
    "/sysroot",
    "/usr",
    "/var",
];

fn is_ignored_device(device: &Path) -> bool {
    let device = device.to_string_lossy();
    IGNORED_DEVICE_PREFIXES
        .iter()
        .any(|prefix| device.starts_with(prefix))
}

fn has_system_mountpoint(mountpoints: &[Mountpoint]) -> bool {
    mountpoints
        .iter()
        .any(|mp| is_system_mountpoint(&mp.path))
}

fn is_system_mountpoint(path: &Path) -> bool {
    EXACT_SYSTEM_MOUNTPOINTS
        .iter()
        .any(|exact| path == Path::new(exact))
        || SYSTEM_MOUNTPOINT_PREFIXES
            .iter()
            .any(|prefix| path.starts_with(prefix))
}

fn text(value: &Option<String>) -> Option<&str> {
    value.as_deref().filter(|value| !value.is_empty())
}

fn text_is_true(value: &str) -> bool {
    !matches!(
        value.trim().to_ascii_lowercase().as_str(),
        "" | "0" | "false" | "no" | "off"
    )
}

fn resolve_device(name: &str) -> PathBuf {
    let path = Path::new(name);
    if path.is_absolute() {
        path.to_path_buf()
    } else {
        Path::new("/dev").join(path)
    }
}

fn partition_table(pttype: Option<&str>) -> Option<PartitionTable> {
    match pttype?.trim().to_ascii_lowercase().as_str() {
        "gpt" => Some(PartitionTable::Gpt),
        "dos" => Some(PartitionTable::Mbr),
        _ => None,
    }
}

fn add_device_paths(targets: &mut [Target]) {
    let Ok(entries) = std::fs::read_dir(DISK_PATH_DIR) else {
        return;
    };

    let links: HashMap<PathBuf, PathBuf> = entries
        .flatten()
        .filter_map(|entry| {
            let link = entry.path();
            Some((std::fs::canonicalize(&link).ok()?, link))
        })
        .collect();

    for target in targets {
        target.device_path = links.get(&target.device).cloned();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_partition_table_types() {
        assert_eq!(partition_table(Some("gpt")), Some(PartitionTable::Gpt));
        assert_eq!(partition_table(Some("GPT")), Some(PartitionTable::Gpt));
        assert_eq!(partition_table(Some("dos")), Some(PartitionTable::Mbr));
        assert_eq!(partition_table(Some("")), None);
        assert_eq!(partition_table(None), None);
    }

    #[test]
    fn describes_devices_from_labels_vendor_and_model() {
        assert_eq!(
            join_words(
                &[Some("DEEPIN"), Some("SanDisk"), Some("Ultra  USB")],
                "/dev/sdb"
            ),
            "DEEPIN SanDisk Ultra USB"
        );
        assert_eq!(
            join_words(&[None, None, Some("  ")], "/dev/sdb"),
            "/dev/sdb"
        );
        assert_eq!(join_words(&[None, Some(""), None], "/dev/sda"), "/dev/sda");
    }

    fn disk_device(name: &str) -> Device {
        let mut device = Device::new(name);
        device.kind = Some("disk".into());
        device
    }

    #[test]
    fn ignores_virtual_non_target_devices() {
        for ignored in [
            "/dev/loop0",
            "/dev/sr0",
            "/dev/ram0",
            "/dev/zram0",
            "/dev/nbd0",
            "/dev/dm-0",
            "/dev/mapper/vg-root",
            "/dev/md0",
            "zram0",
        ] {
            assert!(
                disk_device(ignored)
                    .into_target(Enumerator::LsblkJson)
                    .is_none(),
                "{ignored} should be excluded even when typed as disk"
            );
        }

        for non_disk_kind in [None, Some("part"), Some("lvm"), Some("raid1")] {
            let mut device = Device::new("/dev/sda");
            device.kind = non_disk_kind.map(str::to_owned);
            assert!(
                device.into_target(Enumerator::LsblkJson).is_none(),
                "non-disk type {non_disk_kind:?} should be excluded"
            );
        }

        for kept in ["/dev/sda", "/dev/nvme0n1", "/dev/mmcblk0", "/dev/vda"] {
            assert!(
                disk_device(kept)
                    .into_target(Enumerator::LsblkJson)
                    .is_some(),
                "{kept} should be kept"
            );
        }
    }

    #[test]
    fn identifies_system_mountpoints_without_false_positives() {
        for system_path in [
            "/",
            "/home",
            "/run",
            "/boot",
            "/boot/efi",
            "/usr/local",
            "/run/live/medium",
        ] {
            assert!(
                is_system_mountpoint(Path::new(system_path)),
                "{system_path} should be treated as a system mountpoint"
            );
        }

        for user_path in [
            "/media/deepin",
            "/run/media/leo/DEEPIN",
            "/mnt/usb",
            "/home/leo/mnt/usb",
            "/bootstrap",
            "[SWAP]",
        ] {
            assert!(
                !is_system_mountpoint(Path::new(user_path)),
                "{user_path} should not be treated as a system mountpoint"
            );
        }
    }

    #[test]
    fn classifies_virtual_and_removable_system_disks() {
        let mut virtual_disk = disk_device("/dev/rbd0");
        virtual_disk.subsystems = Some("block".into());
        let virtual_target = virtual_disk.into_target(Enumerator::LsblkJson).unwrap();
        assert!(virtual_target.is_virtual);
        assert!(!virtual_target.is_removable);
        assert!(!virtual_target.is_flashable());

        let mut virtual_rm_disk = disk_device("/dev/rbd1");
        virtual_rm_disk.subsystems = Some("block".into());
        virtual_rm_disk.set_flags(false, true, true);
        let virtual_rm_target = virtual_rm_disk.into_target(Enumerator::LsblkJson).unwrap();
        assert!(virtual_rm_target.is_virtual);
        assert!(!virtual_rm_target.is_flashable());

        let mut usb_system = disk_device("/dev/sdb");
        usb_system.subsystems = Some("block:scsi:usb:pci".into());
        usb_system.set_flags(false, true, true);
        usb_system.mountpoints = vec![Mountpoint {
            path: PathBuf::from("/"),
            label: None,
        }];
        let target = usb_system.into_target(Enumerator::LsblkJson).unwrap();
        assert!(target.is_removable);
        assert!(target.is_system);
        assert!(!target.is_flashable());

        let mut normal_usb = disk_device("/dev/sdc");
        normal_usb.subsystems = Some("block:scsi:usb:pci".into());
        normal_usb.set_flags(false, true, true);
        normal_usb.mountpoints = vec![Mountpoint {
            path: PathBuf::from("/run/media/leo/USB"),
            label: Some("USB".into()),
        }];
        let target = normal_usb.into_target(Enumerator::LsblkJson).unwrap();
        assert!(target.is_flashable());
    }
}

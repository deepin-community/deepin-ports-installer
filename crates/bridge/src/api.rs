use shared::catalog::{Arch, DeviceGroup, DeviceIndex};
use shared::targets::{Enumerator, Target, TargetList};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DeviceArchDto {
    Riscv,
    Arm64,
}

impl From<Arch> for DeviceArchDto {
    fn from(arch: Arch) -> Self {
        match arch {
            Arch::Riscv => Self::Riscv,
            Arch::Arm64 => Self::Arm64,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeviceGroupDto {
    pub arch: DeviceArchDto,
    pub platform: String,
    pub soc: String,
    pub devices: Vec<String>,
    pub links: Vec<String>,
    pub flash_via: Vec<String>,
}

impl From<&DeviceGroup> for DeviceGroupDto {
    fn from(group: &DeviceGroup) -> Self {
        Self {
            arch: DeviceArchDto::from(group.arch),
            platform: group.platform.clone(),
            soc: group.soc.clone(),
            devices: group.devices.clone(),
            links: group.links.clone(),
            flash_via: group
                .flash_via
                .iter()
                .map(|via| via.as_str().to_owned())
                .collect(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TargetKindDto {
    Block,
    Fastboot,
    Rockusb,
}

impl From<Enumerator> for TargetKindDto {
    fn from(enumerator: Enumerator) -> Self {
        match enumerator {
            Enumerator::LsblkJson | Enumerator::LsblkPairs => Self::Block,
            Enumerator::UsbFastboot => Self::Fastboot,
            Enumerator::UsbRockusb => Self::Rockusb,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TargetDeviceDto {
    pub id: String,
    pub name: String,
    pub description: String,
    pub size_bytes: Option<u64>,
    pub bus_type: String,
    pub kind: TargetKindDto,
    pub is_removable: bool,
    pub is_system: bool,
    pub is_read_only: bool,
    pub mountpoints: Vec<String>,
}

impl From<&Target> for TargetDeviceDto {
    fn from(target: &Target) -> Self {
        let id = target.device.display().to_string();
        let name = if target.description.trim().is_empty() {
            id.clone()
        } else {
            target.description.clone()
        };
        let bus_type = target.bus_type.to_string();
        let kind = TargetKindDto::from(target.enumerator);
        let description = match kind {
            TargetKindDto::Fastboot => format!("Fastboot · {id}"),
            TargetKindDto::Rockusb => format!("RockUSB · {id}"),
            TargetKindDto::Block => {
                if name == id && bus_type != "UNKNOWN" {
                    bus_type.clone()
                } else {
                    id.clone()
                }
            }
        };

        Self {
            id,
            name,
            description,
            size_bytes: target.size,
            bus_type,
            kind,
            is_removable: target.is_removable,
            is_system: target.is_system,
            is_read_only: target.is_read_only,
            mountpoints: target
                .mountpoints
                .iter()
                .map(|mountpoint| mountpoint.path.display().to_string())
                .collect(),
        }
    }
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

pub fn list_device_groups() -> Result<Vec<DeviceGroupDto>, String> {
    let index = DeviceIndex::embedded().map_err(|err| err.to_string())?;
    Ok(index.groups().iter().map(DeviceGroupDto::from).collect())
}

pub fn list_targets(include_all: bool) -> Result<Vec<TargetDeviceDto>, String> {
    let list = TargetList::scan().map_err(|err| err.to_string())?;
    Ok(list
        .targets()
        .iter()
        .filter(|target| include_all || target.is_flashable())
        .map(TargetDeviceDto::from)
        .collect())
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;

    use shared::targets::{BusType, Mountpoint, PartitionTable};

    use super::*;

    #[test]
    fn lists_embedded_device_groups() {
        let groups = list_device_groups().expect("embedded devices.toml should parse");
        assert_eq!(groups.len(), 12);

        let jh7110 = groups
            .iter()
            .find(|group| group.soc == "jh7110")
            .expect("jh7110 group should exist");
        assert_eq!(jh7110.arch, DeviceArchDto::Riscv);
        assert!(jh7110.devices.contains(&"visionfive-2".to_owned()));
        assert_eq!(jh7110.flash_via, vec!["dd-whole".to_owned()]);

        let rockchip = groups
            .iter()
            .find(|group| group.soc == "rockchip")
            .expect("rockchip group should exist");
        assert_eq!(rockchip.arch, DeviceArchDto::Arm64);
        assert!(rockchip.devices.contains(&"radxa-rock-5".to_owned()));
    }

    #[test]
    fn maps_block_and_usb_targets_into_dtos() {
        let block = Target {
            enumerator: Enumerator::LsblkJson,
            bus_type: BusType::Usb,
            bus_version: None,
            device: PathBuf::from("/dev/sdb"),
            device_path: None,
            raw: PathBuf::from("/dev/sdb"),
            description: "SanDisk Ultra USB".into(),
            size: Some(32_000_000_000),
            block_size: 512,
            logical_block_size: 512,
            mountpoints: vec![Mountpoint {
                path: PathBuf::from("/media/usb"),
                label: Some("DEEPIN".into()),
            }],
            is_read_only: false,
            is_system: false,
            is_virtual: false,
            is_removable: true,
            is_card: None,
            is_uas: None,
            partition_table: Some(PartitionTable::Gpt),
        };
        let block_dto = TargetDeviceDto::from(&block);
        assert_eq!(block_dto.id, "/dev/sdb");
        assert_eq!(block_dto.name, "SanDisk Ultra USB");
        assert_eq!(block_dto.description, "/dev/sdb");
        assert_eq!(block_dto.size_bytes, Some(32_000_000_000));
        assert_eq!(block_dto.bus_type, "USB");
        assert_eq!(block_dto.kind, TargetKindDto::Block);
        assert_eq!(block_dto.mountpoints, vec!["/media/usb".to_owned()]);

        let block_no_desc = Target {
            description: "   ".into(),
            ..block.clone()
        };
        let block_no_desc_dto = TargetDeviceDto::from(&block_no_desc);
        assert_eq!(block_no_desc_dto.name, "/dev/sdb");
        assert_eq!(block_no_desc_dto.description, "USB");

        let fastboot = Target {
            enumerator: Enumerator::UsbFastboot,
            bus_type: BusType::Usb,
            bus_version: Some("2.0".into()),
            device: PathBuf::from("/dev/bus/usb/001/004"),
            device_path: None,
            raw: PathBuf::from("/dev/bus/usb/001/004"),
            description: "T-Head Fastboot (1234:5678)".into(),
            size: None,
            block_size: 0,
            logical_block_size: 0,
            mountpoints: Vec::new(),
            is_read_only: false,
            is_system: false,
            is_virtual: false,
            is_removable: true,
            is_card: None,
            is_uas: None,
            partition_table: None,
        };
        let fastboot_dto = TargetDeviceDto::from(&fastboot);
        assert_eq!(fastboot_dto.kind, TargetKindDto::Fastboot);
        assert_eq!(fastboot_dto.size_bytes, None);
        assert_eq!(fastboot_dto.description, "Fastboot · /dev/bus/usb/001/004");

        let rockusb = Target {
            enumerator: Enumerator::UsbRockusb,
            device: PathBuf::from("/dev/bus/usb/001/005"),
            raw: PathBuf::from("/dev/bus/usb/001/005"),
            description: "Rockchip MaskROM (2207:350b)".into(),
            ..fastboot
        };
        let rockusb_dto = TargetDeviceDto::from(&rockusb);
        assert_eq!(rockusb_dto.kind, TargetKindDto::Rockusb);
        assert_eq!(rockusb_dto.size_bytes, None);
        assert_eq!(rockusb_dto.description, "RockUSB · /dev/bus/usb/001/005");
    }
}

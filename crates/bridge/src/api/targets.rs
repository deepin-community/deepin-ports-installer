use shared::targets::{self, Target, TargetKind};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TargetKindDto {
    Block,
    Fastboot,
    Rockusb,
}

impl From<TargetKind> for TargetKindDto {
    fn from(kind: TargetKind) -> Self {
        match kind {
            TargetKind::Block => Self::Block,
            TargetKind::Fastboot => Self::Fastboot,
            TargetKind::Rockusb => Self::Rockusb,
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
        let kind = TargetKindDto::from(target.kind());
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

        let mountpoints = target
            .mountpoints
            .iter()
            .map(|mp| mp.path.display().to_string())
            .collect();

        Self {
            id,
            name,
            description,
            size_bytes: target.size,
            bus_type,
            kind,
            mountpoints,
        }
    }
}

pub fn list_targets() -> Result<Vec<TargetDeviceDto>, String> {
    let list = targets::scan().map_err(|err| {
        let msg = shared::format_error_chain(&err);
        log::error!("failed to scan targets: {msg}");
        msg
    })?;
    Ok(list
        .iter()
        .filter(|target| target.is_flashable())
        .map(TargetDeviceDto::from)
        .collect())
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;

    use shared::targets::{BusType, Enumerator, Mountpoint, PartitionTable};

    use super::*;

    #[test]
    fn maps_block_and_usb_targets_into_dtos() {
        let block = Target {
            enumerator: Enumerator::LsblkJson,
            bus_type: BusType::Usb,
            bus_version: None,
            device: PathBuf::from("/dev/sdb"),
            device_path: None,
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
            partition_table: Some(PartitionTable::Gpt),
        };
        let block_dto = TargetDeviceDto::from(&block);
        assert_eq!(block_dto.id, "/dev/sdb");
        assert_eq!(block_dto.name, "SanDisk Ultra USB");
        assert_eq!(block_dto.description, "/dev/sdb");
        assert_eq!(block_dto.size_bytes, Some(32_000_000_000));
        assert_eq!(block_dto.bus_type, "USB");
        assert_eq!(block_dto.kind, TargetKindDto::Block);
        assert_eq!(block_dto.mountpoints, vec!["/media/usb"]);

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
            description: "T-Head Fastboot (1234:5678)".into(),
            size: None,
            block_size: 0,
            logical_block_size: 0,
            mountpoints: Vec::new(),
            is_read_only: false,
            is_system: false,
            is_virtual: false,
            is_removable: true,
            partition_table: None,
        };
        let fastboot_dto = TargetDeviceDto::from(&fastboot);
        assert_eq!(fastboot_dto.kind, TargetKindDto::Fastboot);
        assert_eq!(fastboot_dto.size_bytes, None);
        assert_eq!(fastboot_dto.description, "Fastboot · /dev/bus/usb/001/004");
        assert!(fastboot_dto.mountpoints.is_empty());

        let rockusb = Target {
            enumerator: Enumerator::UsbRockusb,
            device: PathBuf::from("/dev/bus/usb/001/005"),
            description: "Rockchip MaskROM (2207:350b)".into(),
            ..fastboot
        };
        let rockusb_dto = TargetDeviceDto::from(&rockusb);
        assert_eq!(rockusb_dto.kind, TargetKindDto::Rockusb);
        assert_eq!(rockusb_dto.size_bytes, None);
        assert_eq!(rockusb_dto.description, "RockUSB · /dev/bus/usb/001/005");
    }
}

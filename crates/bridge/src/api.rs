use shared::catalog::{Arch, DeviceGroup, DeviceIndex, FlashVia, Role};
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
pub struct ExtraFileSpecDto {
    pub role: String,
    pub label: String,
    pub hint: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FlashMethodDto {
    pub id: String,
    pub label: String,
    pub description: String,
    pub needs_image: bool,
    pub extra_files: Vec<ExtraFileSpecDto>,
}

impl From<FlashVia> for FlashMethodDto {
    fn from(via: FlashVia) -> Self {
        let (label, description) = match via {
            FlashVia::DdWhole => ("Whole-Disk Write", "Write a single whole-disk image"),
            FlashVia::IsoWrite => (
                "ISO Image Write",
                "Write a bootable ISO image to removable media",
            ),
            FlashVia::DdBootRoot => (
                "Disk Write (Boot + Root)",
                "Partition media (boot + root) and write partition images",
            ),
            FlashVia::DdEfiRoot => (
                "Disk Write (EFI + Root)",
                "Partition media (EFI + root) and write partition images",
            ),
            FlashVia::DdRoot => (
                "Disk Write (Root)",
                "Create a single root partition and write the root image",
            ),
            FlashVia::DdTh1520 => (
                "TF Card Write",
                "Partition TF card (boot + swap + root) and write images",
            ),
            FlashVia::DdA733 => (
                "Disk Write (A733)",
                "Partition media and write boot0, U-Boot, and root image",
            ),
            FlashVia::Fastboot => ("Fastboot", "Flash boot and root partitions via Fastboot"),
            FlashVia::FastbootTh1520 => ("Fastboot", "Flash U-Boot, boot, and root via Fastboot"),
            FlashVia::FastbootSpacemit => (
                "Fastboot (SpacemiT)",
                "Flash factory bootloader, boot, and root via Fastboot",
            ),
            FlashVia::RkLoader => ("RockUSB SPL Loader", "Load MaskROM SPL loader over RockUSB"),
            FlashVia::RkRoot => ("RockUSB Root Image", "Write root partition image over RockUSB"),
            FlashVia::RkSpi => ("RockUSB SPI Bootloader", "Write SPI bootloader over RockUSB"),
            FlashVia::RkIdbloaderUboot => (
                "RockUSB IDBLoader & U-Boot",
                "Write IDBLoader and U-Boot over RockUSB",
            ),
        };

        let extra_files = via
            .required_roles()
            .iter()
            .copied()
            .filter(|role| role.is_extra())
            .map(|role| extra_file_spec(via, role))
            .collect();

        Self {
            id: via.as_str().to_owned(),
            label: label.to_owned(),
            description: description.to_owned(),
            needs_image: via.needs_image(),
            extra_files,
        }
    }
}

fn extra_file_spec(via: FlashVia, role: Role) -> ExtraFileSpecDto {
    let (label, hint) = match role {
        Role::Loader => ("SPL Loader", "rk35XX_spl_loader_*.bin"),
        Role::Bootinfo => ("Bootinfo", "bootinfo_spinor.bin"),
        Role::Fsbl => ("FSBL", "FSBL.bin"),
        Role::Env => ("U-Boot Env", "env.bin"),
        Role::Opensbi => ("OpenSBI", "fw_dynamic.itb"),
        Role::Boot0 => ("Boot0", "boot0_sdcard.bin"),
        Role::Idbloader => ("IDBLoader", "idbloader.img"),
        Role::Uboot => (
            "U-Boot",
            match via {
                FlashVia::FastbootTh1520 => "u-boot-with-spl.bin",
                FlashVia::RkSpi => "u-boot-rockchip-spi.bin",
                FlashVia::RkIdbloaderUboot | FlashVia::FastbootSpacemit => "u-boot.itb",
                FlashVia::DdA733 => "u-boot.bin",
                _ => "u-boot.bin",
            },
        ),
        other => (other.as_str(), other.as_str()),
    };

    ExtraFileSpecDto {
        role: role.as_str().to_owned(),
        label: label.to_owned(),
        hint: hint.to_owned(),
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeviceGroupDto {
    pub arch: DeviceArchDto,
    pub platform: String,
    pub soc: String,
    pub devices: Vec<String>,
    pub links: Vec<String>,
    pub flash_methods: Vec<FlashMethodDto>,
}

impl From<&DeviceGroup> for DeviceGroupDto {
    fn from(group: &DeviceGroup) -> Self {
        Self {
            arch: DeviceArchDto::from(group.arch),
            platform: group.platform.clone(),
            soc: group.soc.clone(),
            devices: group.devices.clone(),
            links: group.links.clone(),
            flash_methods: group
                .flash_via
                .iter()
                .copied()
                .map(FlashMethodDto::from)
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
        assert_eq!(jh7110.flash_methods.len(), 1);
        assert_eq!(jh7110.flash_methods[0].id, "dd-whole");
        assert_eq!(jh7110.flash_methods[0].label, "Whole-Disk Write");
        assert!(jh7110.flash_methods[0].needs_image);
        assert!(jh7110.flash_methods[0].extra_files.is_empty());

        let k1 = groups
            .iter()
            .find(|group| group.soc == "k1")
            .expect("k1 group should exist");
        assert_eq!(k1.flash_methods.len(), 1);
        assert_eq!(k1.flash_methods[0].id, "fastboot-spacemit");
        assert_eq!(k1.flash_methods[0].label, "Fastboot (SpacemiT)");
        assert!(k1.flash_methods[0].needs_image);
        assert_eq!(
            k1.flash_methods[0]
                .extra_files
                .iter()
                .map(|file| file.role.as_str())
                .collect::<Vec<_>>(),
            vec!["bootinfo", "fsbl", "env", "opensbi", "uboot"]
        );

        let th1520 = groups
            .iter()
            .find(|group| group.soc == "th1520")
            .expect("th1520 group should exist");
        let fastboot_th1520 = th1520
            .flash_methods
            .iter()
            .find(|method| method.id == "fastboot-th1520")
            .expect("fastboot-th1520 should exist");
        assert_eq!(fastboot_th1520.label, "Fastboot");
        assert!(fastboot_th1520.needs_image);
        assert_eq!(fastboot_th1520.extra_files.len(), 1);
        assert_eq!(fastboot_th1520.extra_files[0].role, "uboot");
        assert_eq!(fastboot_th1520.extra_files[0].hint, "u-boot-with-spl.bin");
        let dd_th1520 = th1520
            .flash_methods
            .iter()
            .find(|method| method.id == "dd-th1520")
            .expect("dd-th1520 should exist");
        assert_eq!(dd_th1520.label, "TF Card Write");
        assert!(dd_th1520.needs_image);
        assert!(dd_th1520.extra_files.is_empty());

        let rockchip = groups
            .iter()
            .find(|group| group.soc == "rockchip")
            .expect("rockchip group should exist");
        assert_eq!(rockchip.arch, DeviceArchDto::Arm64);
        assert!(rockchip.devices.contains(&"radxa-rock-5".to_owned()));

        let rk_root = rockchip
            .flash_methods
            .iter()
            .find(|method| method.id == "rk-root")
            .expect("rk-root should exist");
        assert_eq!(rk_root.label, "RockUSB Root Image");
        assert!(rk_root.needs_image);
        assert!(rk_root.extra_files.is_empty());

        let rk_loader = rockchip
            .flash_methods
            .iter()
            .find(|method| method.id == "rk-loader")
            .expect("rk-loader should exist");
        assert_eq!(rk_loader.label, "RockUSB SPL Loader");
        assert!(!rk_loader.needs_image);
        assert_eq!(
            rk_loader
                .extra_files
                .iter()
                .map(|file| file.role.as_str())
                .collect::<Vec<_>>(),
            vec!["loader"]
        );

        let rk_spi = rockchip
            .flash_methods
            .iter()
            .find(|method| method.id == "rk-spi")
            .expect("rk-spi should exist");
        assert_eq!(rk_spi.label, "RockUSB SPI Bootloader");
        assert!(!rk_spi.needs_image);
        assert_eq!(rk_spi.extra_files.len(), 1);
        assert_eq!(rk_spi.extra_files[0].role, "uboot");
        assert_eq!(rk_spi.extra_files[0].hint, "u-boot-rockchip-spi.bin");

        let rk_idbloader_uboot = rockchip
            .flash_methods
            .iter()
            .find(|method| method.id == "rk-idbloader-uboot")
            .expect("rk-idbloader-uboot should exist");
        assert_eq!(rk_idbloader_uboot.label, "RockUSB IDBLoader & U-Boot");
        assert!(!rk_idbloader_uboot.needs_image);
        assert_eq!(
            rk_idbloader_uboot
                .extra_files
                .iter()
                .map(|file| (file.role.as_str(), file.hint.as_str()))
                .collect::<Vec<_>>(),
            vec![("idbloader", "idbloader.img"), ("uboot", "u-boot.itb")]
        );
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

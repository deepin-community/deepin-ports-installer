use crate::frb_generated::StreamSink;
use shared::catalog::{Arch, DeviceGroup, DeviceIndex, FlashVia, Image, ImageIndex, Role, date};
use shared::targets::{self, Target, TargetKind};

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

impl From<DeviceArchDto> for Arch {
    fn from(arch: DeviceArchDto) -> Self {
        match arch {
            DeviceArchDto::Riscv => Self::Riscv,
            DeviceArchDto::Arm64 => Self::Arm64,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FlashViaDto {
    DdWhole,
    IsoWrite,
    DdBootRoot,
    DdEfiRoot,
    DdRoot,
    DdTh1520,
    DdA733,
    Fastboot,
    FastbootTh1520,
    FastbootSpacemit,
    RkLoader,
    RkRoot,
    RkSpi,
    RkIdbloaderUboot,
}

impl From<FlashVia> for FlashViaDto {
    fn from(via: FlashVia) -> Self {
        match via {
            FlashVia::DdWhole => Self::DdWhole,
            FlashVia::IsoWrite => Self::IsoWrite,
            FlashVia::DdBootRoot => Self::DdBootRoot,
            FlashVia::DdEfiRoot => Self::DdEfiRoot,
            FlashVia::DdRoot => Self::DdRoot,
            FlashVia::DdTh1520 => Self::DdTh1520,
            FlashVia::DdA733 => Self::DdA733,
            FlashVia::Fastboot => Self::Fastboot,
            FlashVia::FastbootTh1520 => Self::FastbootTh1520,
            FlashVia::FastbootSpacemit => Self::FastbootSpacemit,
            FlashVia::RkLoader => Self::RkLoader,
            FlashVia::RkRoot => Self::RkRoot,
            FlashVia::RkSpi => Self::RkSpi,
            FlashVia::RkIdbloaderUboot => Self::RkIdbloaderUboot,
        }
    }
}

impl From<FlashViaDto> for FlashVia {
    fn from(via: FlashViaDto) -> Self {
        match via {
            FlashViaDto::DdWhole => Self::DdWhole,
            FlashViaDto::IsoWrite => Self::IsoWrite,
            FlashViaDto::DdBootRoot => Self::DdBootRoot,
            FlashViaDto::DdEfiRoot => Self::DdEfiRoot,
            FlashViaDto::DdRoot => Self::DdRoot,
            FlashViaDto::DdTh1520 => Self::DdTh1520,
            FlashViaDto::DdA733 => Self::DdA733,
            FlashViaDto::Fastboot => Self::Fastboot,
            FlashViaDto::FastbootTh1520 => Self::FastbootTh1520,
            FlashViaDto::FastbootSpacemit => Self::FastbootSpacemit,
            FlashViaDto::RkLoader => Self::RkLoader,
            FlashViaDto::RkRoot => Self::RkRoot,
            FlashViaDto::RkSpi => Self::RkSpi,
            FlashViaDto::RkIdbloaderUboot => Self::RkIdbloaderUboot,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ExtraRoleDto {
    Loader,
    Bootinfo,
    Fsbl,
    Env,
    Opensbi,
    Boot0,
    Idbloader,
    Uboot,
}

impl From<ExtraRoleDto> for Role {
    fn from(role: ExtraRoleDto) -> Self {
        match role {
            ExtraRoleDto::Loader => Self::Loader,
            ExtraRoleDto::Bootinfo => Self::Bootinfo,
            ExtraRoleDto::Fsbl => Self::Fsbl,
            ExtraRoleDto::Env => Self::Env,
            ExtraRoleDto::Opensbi => Self::Opensbi,
            ExtraRoleDto::Boot0 => Self::Boot0,
            ExtraRoleDto::Idbloader => Self::Idbloader,
            ExtraRoleDto::Uboot => Self::Uboot,
        }
    }
}

impl ExtraRoleDto {
    fn from_role(role: Role) -> Option<Self> {
        match role {
            Role::Loader => Some(Self::Loader),
            Role::Bootinfo => Some(Self::Bootinfo),
            Role::Fsbl => Some(Self::Fsbl),
            Role::Env => Some(Self::Env),
            Role::Opensbi => Some(Self::Opensbi),
            Role::Boot0 => Some(Self::Boot0),
            Role::Idbloader => Some(Self::Idbloader),
            Role::Uboot => Some(Self::Uboot),
            Role::Disk | Role::Iso | Role::Boot | Role::Efi | Role::Root => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ExtraRequirementDto {
    pub role: ExtraRoleDto,
    pub slug: String,
    pub hint: String,
}

impl ExtraRequirementDto {
    fn from_role(via: FlashVia, role: Role) -> Option<Self> {
        Some(Self {
            role: ExtraRoleDto::from_role(role)?,
            slug: role.as_str().to_owned(),
            hint: role.file_hint(via)?.to_owned(),
        })
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FlashMethodDto {
    pub via: FlashViaDto,
    pub id: String,
    pub target_kind: TargetKindDto,
    pub needs_image: bool,
    pub extras: Vec<ExtraRequirementDto>,
    pub supports_sector_size: bool,
}

impl From<FlashVia> for FlashMethodDto {
    fn from(via: FlashVia) -> Self {
        let extras = via
            .extra_roles()
            .filter_map(|role| ExtraRequirementDto::from_role(via, role))
            .collect();

        Self {
            via: FlashViaDto::from(via),
            id: via.as_str().to_owned(),
            target_kind: TargetKindDto::from(via.target_kind()),
            needs_image: via.needs_image(),
            extras,
            supports_sector_size: via.supports_sector_size(),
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

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ImageDto {
    pub arch: DeviceArchDto,
    pub device: String,
    pub variant: String,
    pub size_bytes: u64,
    pub date: String,
    pub formatted_date: String,
    pub link: String,
}

impl From<&Image> for ImageDto {
    fn from(image: &Image) -> Self {
        Self {
            arch: DeviceArchDto::from(image.arch),
            device: image.device.clone(),
            variant: image.variant.clone(),
            size_bytes: image.size,
            date: image.date.clone(),
            formatted_date: date::format(&image.date),
            link: image.link.clone(),
        }
    }
}

flutter_rust_bridge::enable_frb_rust_to_dart_logging!(
    max_level = log::LevelFilter::Warn,
    setup_dart_logging_output = false
);

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_backtrace();
}

pub fn list_device_groups() -> Result<Vec<DeviceGroupDto>, String> {
    Ok(DeviceIndex::embedded()
        .groups()
        .iter()
        .map(DeviceGroupDto::from)
        .collect())
}

pub fn list_images(arch: DeviceArchDto, soc: String) -> Result<Vec<ImageDto>, String> {
    Ok(ImageIndex::embedded()
        .images_for(Arch::from(arch), &soc)
        .map(ImageDto::from)
        .collect())
}

pub fn list_targets(include_all: bool) -> Result<Vec<TargetDeviceDto>, String> {
    let list = targets::scan().map_err(|err| {
        let msg = shared::format_error_chain(&err);
        log::error!("failed to scan targets: {msg}");
        msg
    })?;
    Ok(list
        .iter()
        .filter(|target| include_all || target.is_flashable())
        .map(TargetDeviceDto::from)
        .collect())
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FlashExtraDto {
    pub role: ExtraRoleDto,
    pub path: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FlashRequestDto {
    pub source: String,
    pub target: String,
    pub arch: Option<DeviceArchDto>,
    pub variant: Option<String>,
    pub date: Option<String>,
    pub via: Option<FlashViaDto>,
    pub extras: Vec<FlashExtraDto>,
    pub sector_size: Option<u64>,
    pub skip_verify: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FlashPhaseDto {
    Preparing,
    Downloading,
    Extracting,
    Verifying,
    Writing,
    Syncing,
    Completed,
    Cancelled,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FlashEventDto {
    pub phase: FlashPhaseDto,
    pub done_bytes: u64,
    pub total_bytes: Option<u64>,
    pub step_index: u32,
    pub total_steps: u32,
}

#[flutter_rust_bridge::frb(sync)]
pub fn cancel_flash() -> bool {
    crate::flash::cancel()
}

pub fn flash(request: FlashRequestDto, sink: StreamSink<FlashEventDto>) {
    match crate::flash::run(request, |event| sink.add(event).is_ok()) {
        Ok(()) => {}
        Err(crate::flash::RunError::Cancelled) => {
            log::info!("flash cancelled");
        }
        Err(crate::flash::RunError::Failed(err)) => {
            log::error!("flash failed: {err}");
            let _ = sink.add_error(err);
        }
    }
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;

    use shared::targets::{BusType, Enumerator, Mountpoint, PartitionTable};

    use super::*;

    #[test]
    fn lists_embedded_device_groups() {
        let groups = list_device_groups().expect("embedded devices.toml should parse");
        assert!(!groups.is_empty());

        let jh7110 = groups
            .iter()
            .find(|group| group.soc == "jh7110")
            .expect("jh7110 group should exist");
        assert_eq!(jh7110.arch, DeviceArchDto::Riscv);
        assert!(jh7110.devices.contains(&"visionfive-2".to_owned()));
        assert_eq!(jh7110.flash_methods.len(), 1);
        assert_eq!(jh7110.flash_methods[0].via, FlashViaDto::DdWhole);
        assert_eq!(jh7110.flash_methods[0].id, "dd-whole");
        assert_eq!(jh7110.flash_methods[0].target_kind, TargetKindDto::Block);
        assert!(jh7110.flash_methods[0].needs_image);
        assert!(jh7110.flash_methods[0].extras.is_empty());

        let k1 = groups
            .iter()
            .find(|group| group.soc == "k1")
            .expect("k1 group should exist");
        assert_eq!(k1.flash_methods.len(), 1);
        assert_eq!(k1.flash_methods[0].via, FlashViaDto::FastbootSpacemit);
        assert_eq!(k1.flash_methods[0].id, "fastboot-spacemit");
        assert_eq!(k1.flash_methods[0].target_kind, TargetKindDto::Fastboot);
        assert!(k1.flash_methods[0].needs_image);
        assert_eq!(
            k1.flash_methods[0]
                .extras
                .iter()
                .map(|extra| extra.role)
                .collect::<Vec<_>>(),
            vec![
                ExtraRoleDto::Bootinfo,
                ExtraRoleDto::Fsbl,
                ExtraRoleDto::Env,
                ExtraRoleDto::Opensbi,
                ExtraRoleDto::Uboot,
            ]
        );
        assert_eq!(k1.flash_methods[0].extras[4].slug, "uboot");
        assert_eq!(k1.flash_methods[0].extras[4].hint, "u-boot.itb");

        let th1520 = groups
            .iter()
            .find(|group| group.soc == "th1520")
            .expect("th1520 group should exist");
        let fastboot_th1520 = th1520
            .flash_methods
            .iter()
            .find(|method| method.via == FlashViaDto::FastbootTh1520)
            .expect("fastboot-th1520 should exist");
        assert_eq!(fastboot_th1520.id, "fastboot-th1520");
        assert_eq!(fastboot_th1520.target_kind, TargetKindDto::Fastboot);
        assert!(fastboot_th1520.needs_image);
        assert_eq!(fastboot_th1520.extras.len(), 1);
        assert_eq!(fastboot_th1520.extras[0].role, ExtraRoleDto::Uboot);
        assert_eq!(fastboot_th1520.extras[0].hint, "u-boot-with-spl.bin");
        let dd_th1520 = th1520
            .flash_methods
            .iter()
            .find(|method| method.via == FlashViaDto::DdTh1520)
            .expect("dd-th1520 should exist");
        assert_eq!(dd_th1520.id, "dd-th1520");
        assert_eq!(dd_th1520.target_kind, TargetKindDto::Block);
        assert!(dd_th1520.needs_image);
        assert!(dd_th1520.extras.is_empty());

        let rockchip = groups
            .iter()
            .find(|group| group.soc == "rockchip")
            .expect("rockchip group should exist");
        assert_eq!(rockchip.arch, DeviceArchDto::Arm64);
        assert!(rockchip.devices.contains(&"radxa-rock-5".to_owned()));

        let rk_root = rockchip
            .flash_methods
            .iter()
            .find(|method| method.via == FlashViaDto::RkRoot)
            .expect("rk-root should exist");
        assert_eq!(rk_root.id, "rk-root");
        assert_eq!(rk_root.target_kind, TargetKindDto::Rockusb);
        assert!(rk_root.needs_image);
        assert!(rk_root.extras.is_empty());

        let rk_loader = rockchip
            .flash_methods
            .iter()
            .find(|method| method.via == FlashViaDto::RkLoader)
            .expect("rk-loader should exist");
        assert_eq!(rk_loader.id, "rk-loader");
        assert_eq!(rk_loader.target_kind, TargetKindDto::Rockusb);
        assert!(!rk_loader.needs_image);
        assert_eq!(rk_loader.extras.len(), 1);
        assert_eq!(rk_loader.extras[0].role, ExtraRoleDto::Loader);
        assert_eq!(rk_loader.extras[0].hint, "rk35XX_spl_loader_*.bin");

        let rk_spi = rockchip
            .flash_methods
            .iter()
            .find(|method| method.via == FlashViaDto::RkSpi)
            .expect("rk-spi should exist");
        assert_eq!(rk_spi.id, "rk-spi");
        assert_eq!(rk_spi.target_kind, TargetKindDto::Rockusb);
        assert!(!rk_spi.needs_image);
        assert_eq!(rk_spi.extras.len(), 1);
        assert_eq!(rk_spi.extras[0].role, ExtraRoleDto::Uboot);
        assert_eq!(rk_spi.extras[0].hint, "u-boot-rockchip-spi.bin");

        let rk_idbloader_uboot = rockchip
            .flash_methods
            .iter()
            .find(|method| method.via == FlashViaDto::RkIdbloaderUboot)
            .expect("rk-idbloader-uboot should exist");
        assert_eq!(rk_idbloader_uboot.id, "rk-idbloader-uboot");
        assert_eq!(rk_idbloader_uboot.target_kind, TargetKindDto::Rockusb);
        assert!(!rk_idbloader_uboot.needs_image);
        assert_eq!(
            rk_idbloader_uboot
                .extras
                .iter()
                .map(|extra| extra.role)
                .collect::<Vec<_>>(),
            vec![ExtraRoleDto::Idbloader, ExtraRoleDto::Uboot]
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

    #[test]
    fn lists_embedded_images_newest_first_for_every_device_group() {
        let groups = list_device_groups().expect("embedded devices.toml should parse");
        for group in &groups {
            let images = list_images(group.arch, group.soc.clone())
                .expect("embedded images.toml should parse");
            assert!(
                !images.is_empty(),
                "expected at least one image for {:?}/{}",
                group.arch,
                group.soc
            );
            for window in images.windows(2) {
                assert!(
                    window[0].date >= window[1].date,
                    "images for {:?}/{} should be newest first: {} < {}",
                    group.arch,
                    group.soc,
                    window[0].date,
                    window[1].date
                );
            }
        }

        let k1_images =
            list_images(DeviceArchDto::Riscv, "k1".into()).expect("k1 images should load");
        assert!(!k1_images.is_empty());
        assert!(k1_images.iter().all(|img| img.device == "k1"));

        let jh7110_images =
            list_images(DeviceArchDto::Riscv, "jh7110".into()).expect("jh7110 images should load");
        assert!(jh7110_images.len() > 1);
        assert!(
            jh7110_images
                .iter()
                .any(|img| img.variant == "25-crimson-preview")
        );
        assert!(
            jh7110_images
                .iter()
                .any(|img| img.variant == "23-beige-preview")
        );
        assert_eq!(jh7110_images[0].variant, "25-crimson-preview");
    }
}

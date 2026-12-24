use shared::catalog::{
    Arch, DeviceGroup, DeviceIndex, ExtraSpec, FlashVia, Image, ImageIndex, Role,
};
use shared::labels::{self, ImageLabel, ImageLabels};
use shared::manifest::{self, LoadedManifest};

use crate::api::targets::TargetKindDto;

macro_rules! bidir_enum {
    ($dto:ident <-> $domain:ident { $($variant:ident),+ $(,)? }) => {
        impl From<$domain> for $dto {
            fn from(value: $domain) -> Self {
                match value {
                    $($domain::$variant => Self::$variant,)+
                }
            }
        }

        impl From<$dto> for $domain {
            fn from(value: $dto) -> Self {
                match value {
                    $($dto::$variant => Self::$variant,)+
                }
            }
        }
    };
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DeviceArchDto {
    Riscv,
    Arm64,
}

bidir_enum!(DeviceArchDto <-> Arch { Riscv, Arm64 });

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

bidir_enum!(FlashViaDto <-> FlashVia {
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
});

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ArtifactRoleDto {
    Loader,
    Bootinfo,
    Fsbl,
    Env,
    Opensbi,
    Boot0,
    Idbloader,
    Uboot,
    Disk,
    Iso,
    Boot,
    Efi,
    Root,
}

bidir_enum!(ArtifactRoleDto <-> Role {
    Loader,
    Bootinfo,
    Fsbl,
    Env,
    Opensbi,
    Boot0,
    Idbloader,
    Uboot,
    Disk,
    Iso,
    Boot,
    Efi,
    Root,
});

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FileRequirementDto {
    pub role: ArtifactRoleDto,
    pub hint: String,
    pub allowed_extensions: Vec<String>,
}

impl FileRequirementDto {
    fn from_extra(spec: ExtraSpec) -> Self {
        Self {
            role: ArtifactRoleDto::from(spec.role),
            hint: spec.hint.to_owned(),
            allowed_extensions: spec
                .role
                .extensions()
                .iter()
                .map(|extension| (*extension).to_owned())
                .collect(),
        }
    }

    fn from_image_role(role: Role) -> Self {
        Self {
            role: ArtifactRoleDto::from(role),
            hint: role.image_hint().unwrap_or_default().to_owned(),
            allowed_extensions: role
                .extensions()
                .iter()
                .map(|extension| (*extension).to_owned())
                .collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FlashMethodDto {
    pub via: FlashViaDto,
    pub id: String,
    pub target_kind: TargetKindDto,
    pub needs_image: bool,
    pub supports_custom_files: bool,
    pub package_extensions: Vec<String>,
    pub image_files: Vec<FileRequirementDto>,
    pub extras: Vec<FileRequirementDto>,
    pub supports_sector_size: bool,
}

impl From<FlashVia> for FlashMethodDto {
    fn from(via: FlashVia) -> Self {
        let image_files = via
            .image_roles()
            .iter()
            .copied()
            .map(FileRequirementDto::from_image_role)
            .collect();
        let extras = via
            .extras()
            .iter()
            .copied()
            .map(FileRequirementDto::from_extra)
            .collect();

        Self {
            via: FlashViaDto::from(via),
            id: via.as_str().to_owned(),
            target_kind: TargetKindDto::from(via.target_kind()),
            needs_image: via.needs_image(),
            supports_custom_files: via.supports_custom_files(),
            package_extensions: via
                .package_extensions()
                .iter()
                .map(|extension| (*extension).to_owned())
                .collect(),
            image_files,
            extras,
            supports_sector_size: via.supports_sector_size(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeviceGroupDto {
    pub arch: DeviceArchDto,
    pub soc: String,
    pub devices: Vec<String>,
    pub flash_methods: Vec<FlashMethodDto>,
}

impl From<&DeviceGroup> for DeviceGroupDto {
    fn from(group: &DeviceGroup) -> Self {
        Self {
            arch: DeviceArchDto::from(group.arch),
            soc: group.soc.clone(),
            devices: group.devices.clone(),
            flash_methods: group
                .flash_via
                .iter()
                .copied()
                .map(FlashMethodDto::from)
                .collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ImageLabelDto {
    pub title: String,
    pub color: String,
}

impl From<&ImageLabel> for ImageLabelDto {
    fn from(label: &ImageLabel) -> Self {
        Self {
            title: label.title.clone(),
            color: label.color.clone(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ImageDto {
    pub variant: String,
    pub file_name: String,
    pub size_bytes: u64,
    pub date: String,
    pub formatted_date: String,
    pub type_label: Option<ImageLabelDto>,
    pub is_latest: bool,
}

impl ImageDto {
    fn from_image(image: &Image, labels: &ImageLabels, is_latest: bool) -> Self {
        let file_name = image
            .link
            .rsplit(['/', '\\'])
            .next()
            .unwrap_or(&image.link)
            .to_owned();

        Self {
            variant: image.variant.clone(),
            file_name,
            size_bytes: image.size,
            date: image.date.to_string(),
            formatted_date: image.date.formatted(),
            type_label: labels.type_label(&image.variant).map(ImageLabelDto::from),
            is_latest,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ManifestStatusDto {
    pub from_cache: bool,
    pub image_count: u64,
}

pub(crate) fn current_image_index() -> Result<ImageIndex, String> {
    manifest::load_required().map_err(|err| {
        let msg = shared::format_error_chain(&err);
        log::error!("failed to load cached image manifest: {msg}");
        msg
    })
}

fn manifest_status(
    action: &str,
    result: Result<LoadedManifest, manifest::Error>,
) -> Result<ManifestStatusDto, String> {
    let loaded = result.map_err(|err| {
        let msg = shared::format_error_chain(&err);
        log::error!("failed to {action}: {msg}");
        msg
    })?;

    Ok(ManifestStatusDto {
        from_cache: loaded.from_cache,
        image_count: loaded.index.images().len() as u64,
    })
}

pub async fn ensure_manifest() -> Result<ManifestStatusDto, String> {
    manifest_status("load image manifest", manifest::ensure().await)
}

pub async fn refresh_manifest() -> Result<ManifestStatusDto, String> {
    manifest_status("refresh image manifest", manifest::refresh().await)
}

#[flutter_rust_bridge::frb(sync)]
pub fn list_device_groups() -> Vec<DeviceGroupDto> {
    DeviceIndex::embedded()
        .groups()
        .iter()
        .map(DeviceGroupDto::from)
        .collect()
}

pub fn list_images(arch: DeviceArchDto, soc: String) -> Result<Vec<ImageDto>, String> {
    let index = current_image_index()?;
    let labels = labels::load_cached().ok().flatten().unwrap_or_default();
    Ok(index
        .images_for(Arch::from(arch), &soc)
        .enumerate()
        .map(|(index, image)| ImageDto::from_image(image, &labels, index == 0))
        .collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lists_embedded_device_groups() {
        let groups = list_device_groups();
        assert!(!groups.is_empty());

        let jh7110 = groups
            .iter()
            .find(|group| group.soc == "jh7110")
            .expect("jh7110 group should exist");
        assert_eq!(jh7110.arch, DeviceArchDto::Riscv);
        assert!(jh7110.devices.contains(&"visionfive-2".to_owned()));
        assert_eq!(jh7110.flash_methods.len(), 1);
        assert_eq!(jh7110.flash_methods[0].via, FlashViaDto::DdBootRoot);
        assert_eq!(jh7110.flash_methods[0].id, "dd-boot-root");
        assert_eq!(jh7110.flash_methods[0].target_kind, TargetKindDto::Block);
        assert!(jh7110.flash_methods[0].needs_image);
        assert!(jh7110.flash_methods[0].supports_custom_files);
        assert_eq!(
            jh7110.flash_methods[0].package_extensions,
            ["tar.xz", "tar.gz", "txz", "tgz", "tar"]
        );
        assert_eq!(
            jh7110.flash_methods[0]
                .image_files
                .iter()
                .map(|file| file.role)
                .collect::<Vec<_>>(),
            vec![ArtifactRoleDto::Boot, ArtifactRoleDto::Root]
        );
        assert!(jh7110.flash_methods[0].extras.is_empty());

        let generic = groups
            .iter()
            .find(|group| group.soc == "generic")
            .expect("generic group should exist");
        assert_eq!(generic.flash_methods[0].via, FlashViaDto::IsoWrite);
        assert!(generic.flash_methods[0].needs_image);
        assert!(!generic.flash_methods[0].supports_custom_files);
        assert_eq!(generic.flash_methods[0].package_extensions, ["iso"]);
        assert_eq!(
            generic.flash_methods[0]
                .image_files
                .iter()
                .map(|file| file.role)
                .collect::<Vec<_>>(),
            vec![ArtifactRoleDto::Iso]
        );

        let eic7700 = groups
            .iter()
            .find(|group| group.soc == "eic7700")
            .expect("eic7700 group should exist");
        assert_eq!(
            eic7700.flash_methods[0]
                .image_files
                .iter()
                .map(|file| file.role)
                .collect::<Vec<_>>(),
            vec![ArtifactRoleDto::Boot, ArtifactRoleDto::Root]
        );

        let k1 = groups
            .iter()
            .find(|group| group.soc == "k1")
            .expect("k1 group should exist");
        assert_eq!(k1.flash_methods.len(), 1);
        assert_eq!(k1.flash_methods[0].via, FlashViaDto::FastbootSpacemit);
        assert_eq!(k1.flash_methods[0].id, "fastboot-spacemit");
        assert_eq!(k1.flash_methods[0].target_kind, TargetKindDto::Fastboot);
        assert!(k1.flash_methods[0].needs_image);
        assert!(k1.flash_methods[0].supports_custom_files);
        assert_eq!(
            k1.flash_methods[0]
                .extras
                .iter()
                .map(|extra| extra.role)
                .collect::<Vec<_>>(),
            vec![
                ArtifactRoleDto::Bootinfo,
                ArtifactRoleDto::Fsbl,
                ArtifactRoleDto::Env,
                ArtifactRoleDto::Opensbi,
                ArtifactRoleDto::Uboot,
            ]
        );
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
        assert_eq!(fastboot_th1520.extras[0].role, ArtifactRoleDto::Uboot);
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
        assert!(rk_root.supports_custom_files);
        assert!(rk_root.extras.is_empty());

        let rk_loader = rockchip
            .flash_methods
            .iter()
            .find(|method| method.via == FlashViaDto::RkLoader)
            .expect("rk-loader should exist");
        assert_eq!(rk_loader.id, "rk-loader");
        assert_eq!(rk_loader.target_kind, TargetKindDto::Rockusb);
        assert!(!rk_loader.needs_image);
        assert!(!rk_loader.supports_custom_files);
        assert!(rk_loader.package_extensions.is_empty());
        assert!(rk_loader.image_files.is_empty());
        assert_eq!(rk_loader.extras.len(), 1);
        assert_eq!(rk_loader.extras[0].role, ArtifactRoleDto::Loader);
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
        assert_eq!(rk_spi.extras[0].role, ArtifactRoleDto::Uboot);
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
            vec![ArtifactRoleDto::Idbloader, ArtifactRoleDto::Uboot]
        );
    }
}

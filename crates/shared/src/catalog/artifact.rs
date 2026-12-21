use std::fmt;
use std::path::{Path, PathBuf};
use std::str::FromStr;

use serde::{Deserialize, Serialize};

use crate::catalog::Error;

/// Role of a file involved in flashing, ordered in canonical write order
/// (extra bootloader files first, then disk/partition image artifacts).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Role {
    /// MaskROM loader binary (`rkdeveloptool db <loader>`).
    Loader,
    /// Bootinfo binary (`fastboot flash bootinfo <bootinfo>`).
    Bootinfo,
    /// First-stage bootloader (`fastboot flash fsbl <fsbl>`).
    Fsbl,
    /// U-Boot environment image (`fastboot flash env <env>`).
    Env,
    /// OpenSBI firmware image (`fastboot flash opensbi <opensbi>`).
    Opensbi,
    /// Allwinner stage-1 SPL bootloader (`boot0_sdcard.bin`).
    Boot0,
    /// Rockchip stage-1 TPL/SPL bootloader (`idbloader.img`).
    Idbloader,
    /// U-Boot binary or FIT image (`u-boot-with-spl.bin`, `u-boot.itb`, `u-boot-rockchip-spi.bin`, etc.).
    Uboot,
    /// Whole-disk image (`*.img`).
    Disk,
    /// Bootable ISO image (`*.iso`).
    Iso,
    /// Boot partition image (`*.boot.ext4`).
    Boot,
    /// EFI system partition image (`*.efi.fat32`).
    Efi,
    /// Root partition image (`*.root.ext4`).
    Root,
}

impl Role {
    pub const ALL: &'static [Self] = &[
        Self::Loader,
        Self::Bootinfo,
        Self::Fsbl,
        Self::Env,
        Self::Opensbi,
        Self::Boot0,
        Self::Idbloader,
        Self::Uboot,
        Self::Disk,
        Self::Iso,
        Self::Boot,
        Self::Efi,
        Self::Root,
    ];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Loader => "loader",
            Self::Bootinfo => "bootinfo",
            Self::Fsbl => "fsbl",
            Self::Env => "env",
            Self::Opensbi => "opensbi",
            Self::Boot0 => "boot0",
            Self::Idbloader => "idbloader",
            Self::Uboot => "uboot",
            Self::Disk => "disk",
            Self::Iso => "iso",
            Self::Boot => "boot",
            Self::Efi => "efi",
            Self::Root => "root",
        }
    }

    /// Whether this role represents a user-supplied extra file rather than an
    /// image artifact unpacked from an archive.
    pub const fn is_extra(self) -> bool {
        matches!(
            self,
            Self::Loader
                | Self::Bootinfo
                | Self::Fsbl
                | Self::Env
                | Self::Opensbi
                | Self::Boot0
                | Self::Idbloader
                | Self::Uboot
        )
    }

    /// All user-supplied extra roles, in write order.
    pub fn extras() -> impl Iterator<Item = Self> {
        Self::ALL.iter().copied().filter(|role| role.is_extra())
    }

    pub const fn extensions(self) -> &'static [&'static str] {
        match self {
            Self::Loader | Self::Bootinfo | Self::Fsbl | Self::Env | Self::Boot0 => &["bin"],
            Self::Opensbi => &["itb"],
            Self::Idbloader => &["img"],
            Self::Uboot => &["bin", "itb"],
            Self::Disk => &["img"],
            Self::Iso => &["iso"],
            Self::Boot => &["boot.ext4"],
            Self::Efi => &["efi.fat32"],
            Self::Root => &["ext4"],
        }
    }

    pub fn matches_file_name(self, file_name: &str) -> bool {
        self.extensions()
            .iter()
            .any(|extension| crate::fsx::has_extension(file_name, extension))
    }

    pub fn matches_path(self, path: &Path) -> bool {
        path.file_name()
            .and_then(|name| name.to_str())
            .is_some_and(|name| self.matches_file_name(name))
    }

    pub fn from_file_name(file_name: &str) -> Option<Self> {
        Self::ALL
            .iter()
            .copied()
            .filter(|role| !role.is_extra())
            .find(|role| role.matches_file_name(file_name))
    }
}

impl FromStr for Role {
    type Err = Error;

    fn from_str(slug: &str) -> Result<Self, Self::Err> {
        Self::ALL
            .iter()
            .copied()
            .find(|role| role.as_str().eq_ignore_ascii_case(slug))
            .ok_or_else(|| Error::UnknownRole(slug.to_owned()))
    }
}

impl fmt::Display for Role {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct Artifact {
    pub path: PathBuf,
    pub role: Role,
    pub size: u64,
}

impl Artifact {
    pub fn by_role(artifacts: &[Self], role: Role) -> Option<&Self> {
        artifacts.iter().find(|artifact| artifact.role == role)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_roles_from_file_names() {
        for (name, role) in [
            ("deepin-jh7110-riscv64-25-desktop-installer.img", Role::Disk),
            ("deepin-riscv64-25-crimson-immutable.iso", Role::Iso),
            (
                "deepin-eic7700-riscv64-25-desktop-installer.boot.ext4",
                Role::Boot,
            ),
            ("deepin-q6a-arm64-25-desktop-installer.efi.fat32", Role::Efi),
            (
                "deepin-k1-riscv64-25-desktop-installer.root.ext4",
                Role::Root,
            ),
            (
                "deepin-rockchip-arm64-25-desktop-installer.ext4",
                Role::Root,
            ),
        ] {
            assert_eq!(Role::from_file_name(name), Some(role), "{name}");
        }

        for name in [
            "deepin-k1-riscv64-25-desktop-installer.sha256sum",
            "deepin-k1-riscv64-25-desktop-installer.md5sum",
            "README.md",
            "u-boot.bin",
        ] {
            assert_eq!(Role::from_file_name(name), None, "{name}");
        }
    }

    #[test]
    fn slug_round_trips_and_extras_precede_image_roles() {
        let extras: Vec<Role> = Role::extras().collect();
        assert!(!extras.is_empty());

        for &role in Role::ALL {
            assert_eq!(Role::from_str(role.as_str()).unwrap(), role);
            assert_eq!(
                Role::from_str(&role.as_str().to_ascii_uppercase()).unwrap(),
                role
            );
            assert_eq!(extras.contains(&role), role.is_extra(), "{role}");
        }

        for extra in &extras {
            for image in Role::ALL.iter().filter(|role| !role.is_extra()) {
                assert!(extra < image, "{extra} should sort before {image}");
            }
        }
    }
}

use std::fmt;
use std::path::PathBuf;
use std::str::FromStr;

use serde::{Deserialize, Serialize};

use crate::catalog::{Error, FlashVia};

macro_rules! define_roles {
    ($(
        $(#[$meta:meta])*
        $variant:ident => { slug: $slug:literal, extra: $extra:expr, rank: $rank:expr },
    )*) => {
        #[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Deserialize, Serialize)]
        #[serde(rename_all = "lowercase")]
        pub enum Role {
            $(
                $(#[$meta])*
                $variant,
            )*
        }

        impl Role {
            pub const ALL: &'static [Self] = &[$(Self::$variant),*];

            pub const fn as_str(self) -> &'static str {
                match self {
                    $(Self::$variant => $slug,)*
                }
            }

            /// Whether this role represents a user-supplied extra file rather than an
            /// image artifact unpacked from an archive.
            pub const fn is_extra(self) -> bool {
                match self {
                    $(Self::$variant => $extra,)*
                }
            }

            /// Write-order key: extra files come before whole-disk and partition artifacts.
            pub const fn rank(self) -> u8 {
                match self {
                    $(Self::$variant => $rank,)*
                }
            }
        }

        impl FromStr for Role {
            type Err = Error;

            fn from_str(slug: &str) -> Result<Self, Self::Err> {
                match slug.to_ascii_lowercase().as_str() {
                    $($slug => Ok(Self::$variant),)*
                    _ => Err(Error::UnknownRole(slug.to_owned())),
                }
            }
        }
    };
}

define_roles! {
    /// Whole-disk image (`*.img`).
    Disk => { slug: "disk", extra: false, rank: 7 },
    /// Bootable ISO image (`*.iso`).
    Iso => { slug: "iso", extra: false, rank: 7 },
    /// Boot partition image (`*.boot.ext4`).
    Boot => { slug: "boot", extra: false, rank: 8 },
    /// EFI system partition image (`*.efi.fat32`).
    Efi => { slug: "efi", extra: false, rank: 8 },
    /// Root partition image (`*.root.ext4`).
    Root => { slug: "root", extra: false, rank: 9 },
    /// MaskROM loader binary (`rkdeveloptool db <loader>`).
    Loader => { slug: "loader", extra: true, rank: 0 },
    /// Bootinfo binary (`fastboot flash bootinfo <bootinfo>`).
    Bootinfo => { slug: "bootinfo", extra: true, rank: 1 },
    /// First-stage bootloader (`fastboot flash fsbl <fsbl>`).
    Fsbl => { slug: "fsbl", extra: true, rank: 2 },
    /// U-Boot environment image (`fastboot flash env <env>`).
    Env => { slug: "env", extra: true, rank: 3 },
    /// OpenSBI firmware image (`fastboot flash opensbi <opensbi>`).
    Opensbi => { slug: "opensbi", extra: true, rank: 4 },
    /// Allwinner stage-1 SPL bootloader (`boot0_sdcard.bin`).
    Boot0 => { slug: "boot0", extra: true, rank: 5 },
    /// Rockchip stage-1 TPL/SPL bootloader (`idbloader.img`).
    Idbloader => { slug: "idbloader", extra: true, rank: 5 },
    /// U-Boot binary or FIT image (`u-boot-with-spl.bin`, `u-boot.itb`, `u-boot-rockchip-spi.bin`, etc.).
    Uboot => { slug: "uboot", extra: true, rank: 6 },
}

impl Role {
    /// All user-supplied extra roles, in write order.
    pub fn extras() -> impl Iterator<Item = Self> {
        Self::ALL.iter().copied().filter(|role| role.is_extra())
    }

    /// Typical file name pattern for a user-supplied extra role under `via`.
    pub const fn file_hint(self, via: FlashVia) -> Option<&'static str> {
        match self {
            Role::Loader => Some("rk35XX_spl_loader_*.bin"),
            Role::Bootinfo => Some("bootinfo_spinor.bin"),
            Role::Fsbl => Some("FSBL.bin"),
            Role::Env => Some("env.bin"),
            Role::Opensbi => Some("fw_dynamic.itb"),
            Role::Boot0 => Some("boot0_sdcard.bin"),
            Role::Idbloader => Some("idbloader.img"),
            Role::Uboot => Some(match via {
                FlashVia::FastbootTh1520 => "u-boot-with-spl.bin",
                FlashVia::RkSpi => "u-boot-rockchip-spi.bin",
                FlashVia::RkIdbloaderUboot | FlashVia::FastbootSpacemit => "u-boot.itb",
                _ => "u-boot.bin",
            }),
            Role::Disk | Role::Iso | Role::Boot | Role::Efi | Role::Root => None,
        }
    }

    pub fn from_file_name(file_name: &str) -> Option<Self> {
        let name = file_name.to_ascii_lowercase();
        let (stem, extension) = name.rsplit_once('.')?;

        match extension {
            "ext4" if stem.ends_with(".boot") => Some(Role::Boot),
            "ext4" => Some(Role::Root),
            "fat32" => Some(Role::Efi),
            "img" => Some(Role::Disk),
            "iso" => Some(Role::Iso),
            _ => None,
        }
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
        ] {
            assert_eq!(Role::from_file_name(name), None, "{name}");
        }
    }

    #[test]
    fn slug_round_trips_and_extras_match_partition() {
        let extras: Vec<Role> = Role::extras().collect();
        assert!(!extras.is_empty());

        for &role in Role::ALL {
            assert_eq!(Role::from_str(role.as_str()).unwrap(), role);
            assert_eq!(
                Role::from_str(&role.as_str().to_ascii_uppercase()).unwrap(),
                role
            );
            assert_eq!(extras.contains(&role), role.is_extra(), "{role}");
            assert_eq!(
                role.file_hint(FlashVia::DdA733).is_some(),
                role.is_extra(),
                "{role}"
            );
        }
        assert_eq!(
            Role::Uboot.file_hint(FlashVia::FastbootTh1520),
            Some("u-boot-with-spl.bin")
        );
        assert_eq!(
            Role::Uboot.file_hint(FlashVia::RkSpi),
            Some("u-boot-rockchip-spi.bin")
        );
        assert_eq!(
            Role::Uboot.file_hint(FlashVia::RkIdbloaderUboot),
            Some("u-boot.itb")
        );
        assert_eq!(Role::Uboot.file_hint(FlashVia::DdA733), Some("u-boot.bin"));
    }
}

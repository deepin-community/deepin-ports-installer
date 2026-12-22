use std::fmt;
use std::path::Path;
use std::str::FromStr;

use serde::{Deserialize, Serialize};

use crate::catalog::Role;
use crate::fsx;
use crate::targets::TargetKind;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ExtraSpec {
    pub role: Role,
    pub hint: &'static str,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct FlashSpec {
    pub slug: &'static str,
    pub target_kind: TargetKind,
    pub image_roles: &'static [Role],
    pub extras: &'static [ExtraSpec],
    pub supports_sector_size: bool,
}

/// How an image is written to a medium, as named by `flash_via` in `devices.toml`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Deserialize, Serialize)]
#[cfg_attr(feature = "cli", derive(clap::ValueEnum))]
#[serde(rename_all = "kebab-case")]
pub enum FlashVia {
    /// Write a single whole-disk image.
    DdWhole,
    /// Write a bootable ISO to removable media as a whole disk image.
    IsoWrite,
    /// Partition the medium (`boot` + `root`), then write each partition image in place.
    DdBootRoot,
    /// Partition the medium (`efi` + `root`), then write each partition image in place.
    DdEfiRoot,
    /// Create a single `root` partition on the medium and write the root image in place.
    DdRoot,
    /// Partition the T-Head TH1520 TF card (2M reserved + `boot` + `swap` + `root`) and write `boot` and `root`.
    DdTh1520,
    /// Partition the Allwinner A733 medium (`root` starting at sector 65536) and write boot0 and U-Boot.
    DdA733,
    /// Flash `boot` and `root` partitions directly through `fastboot` over USB.
    Fastboot,
    /// Flash T-Head TH1520 (`uboot` staged to RAM, then `uboot`, `boot`, `root`) through `fastboot`.
    FastbootTh1520,
    /// Flash SpacemiT K1/K3 (factory bootloader binaries, `boot`, `root`) through `fastboot`.
    FastbootSpacemit,
    /// Load the Rockchip MaskROM SPL loader (`rk35XX_spl_loader_*.bin`) over RockUSB.
    RkLoader,
    /// Create a GPT partition table (`root` at `0x40000`) and write the Rockchip root image over RockUSB.
    RkRoot,
    /// Write the Rockchip SPI bootloader (`u-boot-rockchip-spi.bin` at sector `0`) over RockUSB.
    RkSpi,
    /// Write the Rockchip bootloader (`idbloader.img` at `0x40`, `u-boot.itb` at `0x4000`) over RockUSB.
    RkIdbloaderUboot,
}

impl FlashVia {
    pub const ARCHIVE_EXTENSIONS: &'static [&'static str] =
        &["tar.xz", "tar.gz", "txz", "tgz", "tar"];

    #[cfg(test)]
    pub const ALL: &'static [Self] = &[
        Self::DdWhole,
        Self::IsoWrite,
        Self::DdBootRoot,
        Self::DdEfiRoot,
        Self::DdRoot,
        Self::DdTh1520,
        Self::DdA733,
        Self::Fastboot,
        Self::FastbootTh1520,
        Self::FastbootSpacemit,
        Self::RkLoader,
        Self::RkRoot,
        Self::RkSpi,
        Self::RkIdbloaderUboot,
    ];

    pub const fn spec(self) -> &'static FlashSpec {
        match self {
            Self::DdWhole => &FlashSpec {
                slug: "dd-whole",
                target_kind: TargetKind::Block,
                image_roles: &[Role::Disk],
                extras: &[],
                supports_sector_size: false,
            },
            Self::IsoWrite => &FlashSpec {
                slug: "iso-write",
                target_kind: TargetKind::Block,
                image_roles: &[Role::Iso],
                extras: &[],
                supports_sector_size: false,
            },
            Self::DdBootRoot => &FlashSpec {
                slug: "dd-boot-root",
                target_kind: TargetKind::Block,
                image_roles: &[Role::Boot, Role::Root],
                extras: &[],
                supports_sector_size: true,
            },
            Self::DdEfiRoot => &FlashSpec {
                slug: "dd-efi-root",
                target_kind: TargetKind::Block,
                image_roles: &[Role::Efi, Role::Root],
                extras: &[],
                supports_sector_size: true,
            },
            Self::DdRoot => &FlashSpec {
                slug: "dd-root",
                target_kind: TargetKind::Block,
                image_roles: &[Role::Root],
                extras: &[],
                supports_sector_size: true,
            },
            Self::DdTh1520 => &FlashSpec {
                slug: "dd-th1520",
                target_kind: TargetKind::Block,
                image_roles: &[Role::Boot, Role::Root],
                extras: &[],
                supports_sector_size: true,
            },
            Self::DdA733 => &FlashSpec {
                slug: "dd-a733",
                target_kind: TargetKind::Block,
                image_roles: &[Role::Root],
                extras: &[
                    ExtraSpec {
                        role: Role::Boot0,
                        hint: "boot0_sdcard.bin",
                    },
                    ExtraSpec {
                        role: Role::Uboot,
                        hint: "u-boot.bin",
                    },
                ],
                supports_sector_size: true,
            },
            Self::Fastboot => &FlashSpec {
                slug: "fastboot",
                target_kind: TargetKind::Fastboot,
                image_roles: &[Role::Boot, Role::Root],
                extras: &[],
                supports_sector_size: false,
            },
            Self::FastbootTh1520 => &FlashSpec {
                slug: "fastboot-th1520",
                target_kind: TargetKind::Fastboot,
                image_roles: &[Role::Boot, Role::Root],
                extras: &[ExtraSpec {
                    role: Role::Uboot,
                    hint: "u-boot-with-spl.bin",
                }],
                supports_sector_size: false,
            },
            Self::FastbootSpacemit => &FlashSpec {
                slug: "fastboot-spacemit",
                target_kind: TargetKind::Fastboot,
                image_roles: &[Role::Boot, Role::Root],
                extras: &[
                    ExtraSpec {
                        role: Role::Bootinfo,
                        hint: "bootinfo_spinor.bin",
                    },
                    ExtraSpec {
                        role: Role::Fsbl,
                        hint: "FSBL.bin",
                    },
                    ExtraSpec {
                        role: Role::Env,
                        hint: "env.bin",
                    },
                    ExtraSpec {
                        role: Role::Opensbi,
                        hint: "fw_dynamic.itb",
                    },
                    ExtraSpec {
                        role: Role::Uboot,
                        hint: "u-boot.itb",
                    },
                ],
                supports_sector_size: false,
            },
            Self::RkLoader => &FlashSpec {
                slug: "rk-loader",
                target_kind: TargetKind::Rockusb,
                image_roles: &[],
                extras: &[ExtraSpec {
                    role: Role::Loader,
                    hint: "rk35XX_spl_loader_*.bin",
                }],
                supports_sector_size: false,
            },
            Self::RkRoot => &FlashSpec {
                slug: "rk-root",
                target_kind: TargetKind::Rockusb,
                image_roles: &[Role::Root],
                extras: &[],
                supports_sector_size: false,
            },
            Self::RkSpi => &FlashSpec {
                slug: "rk-spi",
                target_kind: TargetKind::Rockusb,
                image_roles: &[],
                extras: &[ExtraSpec {
                    role: Role::Uboot,
                    hint: "u-boot-rockchip-spi.bin",
                }],
                supports_sector_size: false,
            },
            Self::RkIdbloaderUboot => &FlashSpec {
                slug: "rk-idbloader-uboot",
                target_kind: TargetKind::Rockusb,
                image_roles: &[],
                extras: &[
                    ExtraSpec {
                        role: Role::Idbloader,
                        hint: "idbloader.img",
                    },
                    ExtraSpec {
                        role: Role::Uboot,
                        hint: "u-boot.itb",
                    },
                ],
                supports_sector_size: false,
            },
        }
    }

    pub const fn as_str(self) -> &'static str {
        self.spec().slug
    }

    pub const fn target_kind(self) -> TargetKind {
        self.spec().target_kind
    }

    pub const fn image_roles(self) -> &'static [Role] {
        self.spec().image_roles
    }

    pub const fn extras(self) -> &'static [ExtraSpec] {
        self.spec().extras
    }

    /// Whether this write method creates a GPT partition table whose logical
    /// sector size can be configured (512 vs 4096 bytes).
    pub const fn supports_sector_size(self) -> bool {
        self.spec().supports_sector_size
    }

    pub const fn needs_image(self) -> bool {
        !self.spec().image_roles.is_empty()
    }

    pub const fn is_iso(self) -> bool {
        matches!(self.spec().image_roles, [Role::Iso])
    }

    pub const fn supports_custom_files(self) -> bool {
        self.needs_image() && !self.is_iso()
    }

    pub const fn package_extensions(self) -> &'static [&'static str] {
        if !self.needs_image() {
            &[]
        } else if self.is_iso() {
            &["iso"]
        } else {
            Self::ARCHIVE_EXTENSIONS
        }
    }

    pub fn accepts_package(self, path: &Path) -> bool {
        if !self.needs_image() {
            false
        } else if self.is_iso() {
            Role::Iso.matches_path(path)
        } else {
            is_archive_path(path)
        }
    }

    pub fn accepts_any_package(path: &Path) -> bool {
        is_archive_path(path) || Role::Iso.matches_path(path)
    }
}

fn is_archive_path(path: &Path) -> bool {
    let Some(name) = path.file_name().and_then(|name| name.to_str()) else {
        return false;
    };
    let Some(extension) = FlashVia::ARCHIVE_EXTENSIONS
        .iter()
        .copied()
        .find(|extension| fsx::has_extension(name, extension))
    else {
        return false;
    };
    name.len() > extension.len() + 1
}

impl fmt::Display for FlashVia {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(try_from = "u64", into = "u64")]
pub enum SectorSize {
    #[default]
    Bytes512,
    Bytes4096,
}

impl SectorSize {
    pub const ALL: &'static [Self] = &[Self::Bytes512, Self::Bytes4096];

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
        Self::ALL
            .iter()
            .copied()
            .find(|size| size.bytes() == bytes)
            .ok_or(InvalidSectorSize(bytes))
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

#[cfg(test)]
mod tests {
    use std::collections::HashSet;

    use super::*;

    #[test]
    fn specs_have_consistent_non_overlapping_roles() {
        for &via in FlashVia::ALL {
            let spec = via.spec();
            let mut seen = HashSet::new();

            for extra in spec.extras {
                assert!(
                    extra.role.is_extra(),
                    "{via}: non-extra role {} in extras",
                    extra.role
                );
                assert!(
                    !extra.hint.is_empty(),
                    "{via}: empty hint for {}",
                    extra.role
                );
                assert!(
                    seen.insert(extra.role),
                    "{via}: duplicate role {}",
                    extra.role
                );
            }

            for &role in spec.image_roles {
                assert!(!role.is_extra(), "{via}: extra role {role} in image_roles");
                assert!(seen.insert(role), "{via}: duplicate role {role}");
            }

            assert!(
                !seen.is_empty(),
                "{via}: write method must require at least one artifact"
            );
        }
    }

    #[test]
    fn sector_size_validates_on_parse_and_serde() {
        assert_eq!(SectorSize::from_str("512").unwrap(), SectorSize::Bytes512);
        assert_eq!(SectorSize::from_str("4096").unwrap(), SectorSize::Bytes4096);
        assert_eq!(SectorSize::Bytes512.to_string(), "512");
        assert_eq!(SectorSize::Bytes4096.to_string(), "4096");
        assert!(SectorSize::from_str("1024").is_err());

        assert_eq!(
            serde_json::from_str::<SectorSize>("512").unwrap(),
            SectorSize::Bytes512
        );
        assert_eq!(
            serde_json::from_str::<SectorSize>("4096").unwrap(),
            SectorSize::Bytes4096
        );
        assert!(serde_json::from_str::<SectorSize>("1024").is_err());
        assert!(serde_json::from_str::<SectorSize>("0").is_err());
    }

    #[test]
    fn classifies_iso_and_custom_file_support() {
        for &via in FlashVia::ALL {
            assert_eq!(via.is_iso(), via == FlashVia::IsoWrite, "{via}");
        }

        let no_custom = [
            FlashVia::IsoWrite,
            FlashVia::RkLoader,
            FlashVia::RkSpi,
            FlashVia::RkIdbloaderUboot,
        ];
        for &via in FlashVia::ALL {
            assert_eq!(
                via.supports_custom_files(),
                !no_custom.contains(&via),
                "{via}"
            );
        }
    }

    #[test]
    fn checks_package_extensions_and_acceptance() {
        assert_eq!(
            FlashVia::DdWhole.package_extensions(),
            ["tar.xz", "tar.gz", "txz", "tgz", "tar"]
        );
        assert_eq!(FlashVia::IsoWrite.package_extensions(), ["iso"]);
        assert!(FlashVia::RkLoader.package_extensions().is_empty());

        for name in ["image.tar.xz", "image.tar.gz", "image.txz", "image.tgz", "image.tar"] {
            let path = Path::new(name);
            assert!(FlashVia::accepts_any_package(path), "{name}");
            assert!(FlashVia::DdWhole.accepts_package(path), "{name}");
            assert!(!FlashVia::IsoWrite.accepts_package(path), "{name}");
            assert!(!FlashVia::RkLoader.accepts_package(path), "{name}");
        }

        let iso = Path::new("image.iso");
        assert!(FlashVia::accepts_any_package(iso));
        assert!(FlashVia::IsoWrite.accepts_package(iso));
        assert!(!FlashVia::DdWhole.accepts_package(iso));

        for name in ["image.img", "image.root.ext4", "image.txt", "README.md", ".tar.xz"] {
            let path = Path::new(name);
            assert!(!FlashVia::accepts_any_package(path), "{name}");
            assert!(!FlashVia::DdWhole.accepts_package(path), "{name}");
        }
    }
}

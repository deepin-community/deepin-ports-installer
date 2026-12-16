use std::fmt;

use serde::{Deserialize, Serialize};

use crate::catalog::Role;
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
    /// Write the Rockchip root image (`0x40000`) over RockUSB.
    RkRoot,
    /// Write the Rockchip SPI bootloader (`u-boot-rockchip-spi.bin` at sector `0`) over RockUSB.
    RkSpi,
    /// Write the Rockchip bootloader (`idbloader.img` at `0x40`, `u-boot.itb` at `0x4000`) over RockUSB.
    RkIdbloaderUboot,
}

impl FlashVia {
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
}

impl fmt::Display for FlashVia {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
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
}

use std::fmt;

use serde::{Deserialize, Serialize};

use crate::catalog::Role;
use crate::targets::TargetKind;

macro_rules! define_flash_vias {
    ($(
        $(#[$meta:meta])*
        $variant:ident => {
            slug: $slug:literal,
            target_kind: $target_kind:expr,
            roles: $roles:expr,
            sector_size: $sector_size:expr $(,)?
        },
    )*) => {
        /// How an image is written to a medium, as named by `flash_via` in `devices.toml`.
        #[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Deserialize, Serialize)]
        #[cfg_attr(feature = "cli", derive(clap::ValueEnum))]
        #[serde(rename_all = "kebab-case")]
        pub enum FlashVia {
            $(
                $(#[$meta])*
                $variant,
            )*
        }

        impl FlashVia {
            #[cfg(test)]
            pub const ALL: &'static [Self] = &[$(Self::$variant),*];

            pub const fn as_str(self) -> &'static str {
                match self {
                    $(Self::$variant => $slug,)*
                }
            }

            /// Target transport/medium kind this write method operates on.
            pub const fn target_kind(self) -> TargetKind {
                match self {
                    $(Self::$variant => $target_kind,)*
                }
            }

            /// Artifacts required by this write method, in flash order.
            pub const fn required_roles(self) -> &'static [Role] {
                match self {
                    $(Self::$variant => $roles,)*
                }
            }

            /// Whether this write method creates a GPT partition table whose logical
            /// sector size can be configured (512 vs 4096 bytes).
            pub const fn supports_sector_size(self) -> bool {
                match self {
                    $(Self::$variant => $sector_size,)*
                }
            }
        }
    };
}

define_flash_vias! {
    /// Write a single whole-disk image.
    DdWhole => {
        slug: "dd-whole",
        target_kind: TargetKind::Block,
        roles: &[Role::Disk],
        sector_size: false,
    },
    /// Write a bootable ISO to removable media as a whole disk image.
    IsoWrite => {
        slug: "iso-write",
        target_kind: TargetKind::Block,
        roles: &[Role::Iso],
        sector_size: false,
    },
    /// Partition the medium (`boot` + `root`), then write each partition image in place.
    DdBootRoot => {
        slug: "dd-boot-root",
        target_kind: TargetKind::Block,
        roles: &[Role::Boot, Role::Root],
        sector_size: true,
    },
    /// Partition the medium (`efi` + `root`), then write each partition image in place.
    DdEfiRoot => {
        slug: "dd-efi-root",
        target_kind: TargetKind::Block,
        roles: &[Role::Efi, Role::Root],
        sector_size: true,
    },
    /// Create a single `root` partition on the medium and write the root image in place.
    DdRoot => {
        slug: "dd-root",
        target_kind: TargetKind::Block,
        roles: &[Role::Root],
        sector_size: true,
    },
    /// Partition the T-Head TH1520 TF card (2M reserved + `boot` + `swap` + `root`) and write `boot` and `root`.
    DdTh1520 => {
        slug: "dd-th1520",
        target_kind: TargetKind::Block,
        roles: &[Role::Boot, Role::Root],
        sector_size: true,
    },
    /// Partition the Allwinner A733 medium (`root` starting at sector 65536) and write boot0 and U-Boot.
    DdA733 => {
        slug: "dd-a733",
        target_kind: TargetKind::Block,
        roles: &[Role::Boot0, Role::Uboot, Role::Root],
        sector_size: true,
    },
    /// Flash `boot` and `root` partitions directly through `fastboot` over USB.
    Fastboot => {
        slug: "fastboot",
        target_kind: TargetKind::Fastboot,
        roles: &[Role::Boot, Role::Root],
        sector_size: false,
    },
    /// Flash T-Head TH1520 (`uboot` staged to RAM, then `uboot`, `boot`, `root`) through `fastboot`.
    FastbootTh1520 => {
        slug: "fastboot-th1520",
        target_kind: TargetKind::Fastboot,
        roles: &[Role::Uboot, Role::Boot, Role::Root],
        sector_size: false,
    },
    /// Flash SpacemiT K1/K3 (factory bootloader binaries, `boot`, `root`) through `fastboot`.
    FastbootSpacemit => {
        slug: "fastboot-spacemit",
        target_kind: TargetKind::Fastboot,
        roles: &[
            Role::Bootinfo,
            Role::Fsbl,
            Role::Env,
            Role::Opensbi,
            Role::Uboot,
            Role::Boot,
            Role::Root,
        ],
        sector_size: false,
    },
    /// Load the Rockchip MaskROM SPL loader (`rk35XX_spl_loader_*.bin`) over RockUSB.
    RkLoader => {
        slug: "rk-loader",
        target_kind: TargetKind::Rockusb,
        roles: &[Role::Loader],
        sector_size: false,
    },
    /// Write the Rockchip root image (`0x40000`) over RockUSB.
    RkRoot => {
        slug: "rk-root",
        target_kind: TargetKind::Rockusb,
        roles: &[Role::Root],
        sector_size: false,
    },
    /// Write the Rockchip SPI bootloader (`u-boot-rockchip-spi.bin` at sector `0`) over RockUSB.
    RkSpi => {
        slug: "rk-spi",
        target_kind: TargetKind::Rockusb,
        roles: &[Role::Uboot],
        sector_size: false,
    },
    /// Write the Rockchip bootloader (`idbloader.img` at `0x40`, `u-boot.itb` at `0x4000`) over RockUSB.
    RkIdbloaderUboot => {
        slug: "rk-idbloader-uboot",
        target_kind: TargetKind::Rockusb,
        roles: &[Role::Idbloader, Role::Uboot],
        sector_size: false,
    },
}

impl FlashVia {
    /// Extra user-supplied roles required by this write method, in flash order.
    pub fn extra_roles(self) -> impl Iterator<Item = Role> {
        self.required_roles()
            .iter()
            .copied()
            .filter(|role| role.is_extra())
    }

    /// Whether this write method requires an image artifact in addition to any
    /// user-supplied extra files.
    pub fn needs_image(self) -> bool {
        self.required_roles().iter().any(|role| !role.is_extra())
    }
}

impl fmt::Display for FlashVia {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

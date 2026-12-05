//! Shared data model of the Deepin Ports installer.
//!
//! This module is intentionally free of process spawning, HTTP, and privileged
//! code. Frontends (the CLI and the Flutter app) use it as their source of truth
//! for architectures, devices, images, and the artifacts an image unpacks into.

mod arch;
mod artifact;
mod flash;

pub mod date;
mod devices;
mod images;

pub use arch::Arch;
pub use artifact::{Artifact, Role};
pub use flash::FlashVia;

pub use devices::{DeviceGroup, DeviceIndex, DeviceQuery};
pub use images::{Candidate, Image, ImageFilter, ImageIndex, ImageQuery};

/// Errors produced while parsing or querying catalog types and TOML indexes.
#[derive(Debug, thiserror::Error)]
pub enum Error {
    /// Reading a file from disk failed.
    #[error(transparent)]
    Io(#[from] crate::fsx::Error),

    /// No image matched the requested device, variant or date.
    #[error("no image matches device `{device}`")]
    NoImage {
        /// Requested device model or image-group slug.
        device: String,

        variant: Option<String>,

        date: Option<String>,
    },

    /// A device matched more than one image group.
    #[error("device `{device}` matches multiple image groups; specify the architecture: {}", format_candidates(.candidates))]
    Ambiguous {
        /// Requested device model or image-group slug.
        device: String,

        candidates: Vec<Candidate>,
    },

    /// The document is not valid TOML.
    #[error("invalid TOML: {0}")]
    Parse(#[from] toml::de::Error),

    /// Serializing an index to TOML failed.
    #[error("failed to serialize TOML: {0}")]
    SerializeToml(#[from] toml::ser::Error),

    /// An architecture slug is not one of the known values.
    #[error("unknown architecture `{0}`")]
    UnknownArch(String),

    /// An artifact role slug is not one of the known values.
    #[error("unknown artifact role `{0}`")]
    UnknownRole(String),
}

fn format_candidates(candidates: &[Candidate]) -> String {
    candidates
        .iter()
        .map(ToString::to_string)
        .collect::<Vec<_>>()
        .join(", ")
}

pub(crate) fn contains_ignore_case(haystack: &str, needle: &str) -> bool {
    let needle_len = needle.len();
    needle_len == 0
        || haystack
            .as_bytes()
            .windows(needle_len)
            .any(|window| window.eq_ignore_ascii_case(needle.as_bytes()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn serde_representations_match_display_and_as_str() {
        for arch in [Arch::Riscv, Arch::Arm64] {
            let json = serde_json::to_string(&arch).unwrap();
            assert_eq!(json, format!("\"{}\"", arch.as_str()));
            assert_eq!(arch.to_string(), arch.as_str());
        }

        for role in [
            Role::Disk,
            Role::Iso,
            Role::Boot,
            Role::Efi,
            Role::Root,
            Role::Loader,
            Role::Bootinfo,
            Role::Fsbl,
            Role::Env,
            Role::Opensbi,
            Role::Boot0,
            Role::Idbloader,
            Role::Uboot,
        ] {
            let json = serde_json::to_string(&role).unwrap();
            assert_eq!(json, format!("\"{}\"", role.as_str()));
            assert_eq!(role.to_string(), role.as_str());
        }

        for via in [
            FlashVia::DdWhole,
            FlashVia::IsoWrite,
            FlashVia::DdBootRoot,
            FlashVia::DdEfiRoot,
            FlashVia::DdRoot,
            FlashVia::DdTh1520,
            FlashVia::DdA733,
            FlashVia::Fastboot,
            FlashVia::FastbootTh1520,
            FlashVia::FastbootSpacemit,
            FlashVia::RkLoader,
            FlashVia::RkRoot,
            FlashVia::RkSpi,
            FlashVia::RkIdbloaderUboot,
        ] {
            let json = serde_json::to_string(&via).unwrap();
            assert_eq!(json, format!("\"{}\"", via.as_str()));
            assert_eq!(via.to_string(), via.as_str());
        }
    }
}

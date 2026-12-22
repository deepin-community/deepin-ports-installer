//! Shared data model of the deepin Ports installer.
//!
//! This module is intentionally free of process spawning, HTTP, and privileged
//! code. Frontends (the CLI and the Flutter app) use it as their source of truth
//! for architectures, devices, images, and the artifacts an image unpacks into.

mod arch;
mod artifact;
mod date;
mod devices;
mod flash;
mod images;

pub use arch::Arch;
pub use artifact::{Artifact, Role};
pub use date::BuildDate;
pub use devices::{DeviceGroup, DeviceIndex, DeviceQuery};
pub use flash::{ExtraSpec, FlashSpec, FlashVia, InvalidSectorSize, SectorSize};
pub use images::{Candidate, Image, ImageFilter, ImageIndex, ImageQuery};

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("no image matches device `{device}`")]
    NoImage { device: String },

    #[error("device `{device}` matches multiple image groups; specify the architecture: {}", format_candidates(.candidates))]
    Ambiguous {
        device: String,
        candidates: Vec<Candidate>,
    },

    #[error("invalid TOML: {0}")]
    ParseToml(#[from] Box<toml::de::Error>),

    #[error("invalid JSON: {0}")]
    ParseJson(#[from] serde_json::Error),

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
        for &arch in Arch::ALL {
            let json = serde_json::to_string(&arch).unwrap();
            assert_eq!(json, format!("\"{}\"", arch.as_str()));
            assert_eq!(arch.to_string(), arch.as_str());
        }

        for &role in Role::ALL {
            let json = serde_json::to_string(&role).unwrap();
            assert_eq!(json, format!("\"{}\"", role.as_str()));
            assert_eq!(role.to_string(), role.as_str());
        }

        for &via in FlashVia::ALL {
            let json = serde_json::to_string(&via).unwrap();
            assert_eq!(json, format!("\"{}\"", via.as_str()));
            assert_eq!(via.to_string(), via.as_str());
        }
    }
}

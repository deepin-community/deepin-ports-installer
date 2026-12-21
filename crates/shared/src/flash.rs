//! Frontend-agnostic flash orchestration (`Source::resolve` -> `PlanRequest::validate_preconditions` -> `prepare` -> `Preconditions::build` -> `FlashPlan::execute`).
//!
//! Design constraints: never prints, initializes logging, blocks on an async
//! runtime, or touches the network; reports progress via [`Progress`] and
//! returns typed [`Error`]s.

mod plan;
mod prepare;
mod source;

use std::path::{Path, PathBuf};

use crate::Amount;
use crate::catalog::{Artifact, Role};

pub use plan::{PlanRequest, Preconditions};
pub use prepare::{PrepareOptions, Prepared, prepare, prepare_until};
pub use source::{RemoteSource, Source};

pub use crate::catalog::SectorSize;
pub use crate::sidecar::FlashPlan;

pub fn image_file_extensions() -> Vec<String> {
    let mut extensions = Vec::new();
    for role in Role::ALL.iter().filter(|role| !role.is_extra()) {
        for &extension in role.extensions() {
            push_extension(&mut extensions, extension);
        }
    }
    for &extension in &crate::archive::EXTENSIONS {
        push_extension(&mut extensions, extension);
    }
    extensions
}

pub fn validate_image_file(path: &Path) -> Result<(), Error> {
    let supported = crate::archive::Archive::new(path).is_some()
        || path
            .file_name()
            .and_then(|name| name.to_str())
            .and_then(Role::from_file_name)
            .is_some();
    if supported {
        Ok(())
    } else {
        Err(Error::NoArtifacts {
            path: path.to_path_buf(),
        })
    }
}

pub fn validate_extra_file(role: Role, path: &Path) -> Result<Artifact, Error> {
    let metadata = crate::fsx::metadata(path)?;
    if !metadata.is_file() {
        return Err(Error::NotAFile {
            path: path.to_path_buf(),
        });
    }
    let matching_name = path
        .file_name()
        .and_then(|name| name.to_str())
        .is_some_and(|name| role.matches_file_name(name));
    if !matching_name {
        return Err(Error::UnsupportedExtraExtension {
            role,
            path: path.to_path_buf(),
        });
    }

    Ok(Artifact {
        path: path.to_path_buf(),
        role,
        size: metadata.len(),
    })
}

fn push_extension(extensions: &mut Vec<String>, extension: &str) {
    if !extensions.iter().any(|existing| existing == extension) {
        extensions.push(extension.to_owned());
    }
}

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error(transparent)]
    Index(#[from] crate::catalog::Error),

    #[error(transparent)]
    Io(#[from] crate::fsx::Error),

    #[error("`{path}` is not a regular file")]
    NotAFile { path: PathBuf },

    #[error("architecture, variant and date filters only apply when the source is a device model")]
    FiltersWithLocalSource,

    #[error(transparent)]
    Archive(#[from] crate::archive::Error),

    #[error("`{path}` contains no image artifact")]
    NoArtifacts { path: PathBuf },

    #[error("`{name}` is listed in a checksum manifest but missing")]
    Missing { name: String },

    #[error("`{path}` is not covered by any checksum manifest")]
    Unverified { path: PathBuf },

    #[error(transparent)]
    Checksum(#[from] crate::checksum::Error),

    #[error("`{via}` is not a write method of the `{soc}` devices")]
    UnsupportedFlashVia {
        via: crate::catalog::FlashVia,
        soc: String,
    },

    #[error("cannot infer write method from the prepared artifacts")]
    MissingFlashVia,

    #[error("`{via}` requires a `{role}` image artifact")]
    MissingArtifact {
        via: crate::catalog::FlashVia,
        role: Role,
    },

    #[error("`{via}` requires extra `{role}` file")]
    MissingExtra {
        via: crate::catalog::FlashVia,
        role: Role,
    },

    #[error("`{via}` does not use extra `{role}` file")]
    UnexpectedExtra {
        via: crate::catalog::FlashVia,
        role: Role,
    },

    #[error("extra `{role}` file was specified more than once")]
    DuplicateExtra { role: Role },

    #[error("extra `{role}` file `{path}` has an unsupported file extension")]
    UnsupportedExtraExtension { role: Role, path: PathBuf },

    #[error("`{via}` does not use GPT partitioning, so custom sector sizes are not supported")]
    UnsupportedSectorSize { via: crate::catalog::FlashVia },

    #[error(transparent)]
    Sidecar(#[from] crate::sidecar::Error),
}

impl Error {
    pub fn is_corrupted(&self) -> bool {
        matches!(
            self,
            Self::Checksum(crate::checksum::Error::Mismatch { .. })
                | Self::Missing { .. }
                | Self::NoArtifacts { .. }
                | Self::Archive(
                    crate::archive::Error::Corrupt { .. }
                        | crate::archive::Error::UnsafeMember { .. }
                )
        )
    }

    pub fn is_cancelled(&self) -> bool {
        matches!(
            self,
            Self::Archive(crate::archive::Error::Cancelled)
                | Self::Checksum(crate::checksum::Error::Cancelled)
        )
    }
}

/// Stage of [`prepare`] or [`FlashPlan::execute`] a [`Progress`] report belongs to.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Phase {
    Extract,
    Verify,
    Write,
    Sync,
}

impl Phase {
    pub const fn as_str(self) -> &'static str {
        match self {
            Phase::Extract => "extracting",
            Phase::Verify => "verifying",
            Phase::Write => "writing",
            Phase::Sync => "syncing",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Progress {
    pub phase: Phase,
    pub amount: Amount,
}

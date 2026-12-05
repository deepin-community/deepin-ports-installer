//! Frontend-agnostic flash orchestration (`Source::resolve` -> `prepare` -> `PlanRequest::build` -> `FlashPlan::execute`).
//!
//! Design constraints: never prints, initializes logging, blocks on an async
//! runtime, or touches the network; reports progress via [`Progress`] and
//! returns typed [`Error`]s.

mod plan;
mod prepare;
mod source;

use std::path::PathBuf;

use crate::Amount;

pub use plan::PlanRequest;
pub use prepare::{PrepareOptions, Prepared, prepare};
pub use source::{RemoteSource, Source};

pub use crate::catalog::{Artifact, Role};
pub use crate::sidecar_protocol::{FlashPlan, SectorSize};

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

    #[error("`{via}` does not use GPT partitioning, so custom sector sizes are not supported")]
    UnsupportedSectorSize { via: crate::catalog::FlashVia },

    #[error(transparent)]
    Sidecar(#[from] crate::sidecar_client::Error),
}

/// Stage of [`prepare`] or [`FlashPlan::execute`] a [`Progress`] report belongs to.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Phase {
    /// Unpacking the archive.
    Extract,

    /// Hashing the unpacked artifacts.
    Verify,

    /// Writing the artifacts to the target.
    Write,

    /// Flushing buffered writes to the target device.
    Sync,
}

impl Phase {
    /// A short label, suitable for a progress bar.
    pub const fn as_str(self) -> &'static str {
        match self {
            Phase::Extract => "extracting",
            Phase::Verify => "verifying",
            Phase::Write => "writing",
            Phase::Sync => "syncing",
        }
    }
}

/// Work done in the current flash phase.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Progress {
    /// Phase being reported.
    pub phase: Phase,

    /// Bytes processed so far in this phase, and the total expected in it.
    pub amount: Amount,
}

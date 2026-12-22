//! Validation layers for flash input files.

pub mod content;
pub mod selection;

use std::path::PathBuf;

use crate::catalog::Role;

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error(transparent)]
    Io(#[from] crate::fsx::Error),

    #[error("`{path}` is not a regular file")]
    NotAFile { path: PathBuf },

    #[error("`{path}` is empty")]
    Empty { path: PathBuf },

    #[error("`{path}` has an unsupported file format")]
    UnsupportedFormat { path: PathBuf },

    #[error("`{role}` file `{path}` has an unsupported file extension")]
    UnsupportedRoleFormat { role: Role, path: PathBuf },

    #[error("`{path}` is not a valid {format} file")]
    InvalidContent {
        path: PathBuf,
        format: content::Format,
    },
}

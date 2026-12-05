//! Test scaffolding shared by the crate test suites.
//!
//! Every suite needs a scratch directory, and the image tests need the same
//! small `image.tar.xz` and checksum manifest. Building them here keeps the
//! fixtures byte-identical across crates and out of the test bodies.

use std::fs;
use std::ops::Deref;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};

static NEXT_ID: AtomicUsize = AtomicUsize::new(0);

/// A fresh, empty directory that is removed when it is dropped.
///
/// `prefix` names the crate the test belongs to, and an atomic counter prevents
/// collisions even across parallel tests within the same binary.
#[derive(Debug)]
pub struct Workspace {
    path: PathBuf,
}

impl Workspace {
    /// Create a fresh empty workspace for `name` under `prefix`.
    pub fn new(prefix: &str, name: &str) -> Self {
        let id = NEXT_ID.fetch_add(1, Ordering::Relaxed);
        let path =
            std::env::temp_dir().join(format!("{prefix}-{}-{id}-{name}", std::process::id()));

        let _ = fs::remove_dir_all(&path);
        fs::create_dir_all(&path).expect("create the test workspace");

        Self { path }
    }
}

impl Deref for Workspace {
    type Target = Path;

    fn deref(&self) -> &Path {
        &self.path
    }
}

impl AsRef<Path> for Workspace {
    fn as_ref(&self) -> &Path {
        &self.path
    }
}

impl Drop for Workspace {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

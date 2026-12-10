//! Test scaffolding shared across `shared` unit tests.

use std::fs;
use std::ops::Deref;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};

static NEXT_ID: AtomicUsize = AtomicUsize::new(0);

/// A fresh, empty directory that is removed when it is dropped.
///
/// An atomic counter prevents collisions across parallel tests within the same
/// binary.
#[derive(Debug)]
pub struct Workspace {
    path: PathBuf,
}

impl Workspace {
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

impl Drop for Workspace {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

#[cfg(feature = "full")]
pub fn tar_xz(root: &Path, entries: &[(&str, &[u8])]) -> PathBuf {
    let path = root.join("image.tar.xz");
    let encoder =
        lzma_rust2::XzWriter::new(Vec::new(), lzma_rust2::XzOptions::with_preset(0)).unwrap();
    let mut builder = tar::Builder::new(encoder);

    for (name, contents) in entries {
        let mut header = tar::Header::new_gnu();
        header.set_size(contents.len() as u64);
        header.set_mode(0o644);
        header.set_entry_type(tar::EntryType::Regular);
        builder.append_data(&mut header, name, *contents).unwrap();
    }

    let bytes = builder.into_inner().unwrap().finish().unwrap();
    fs::write(&path, bytes).unwrap();

    path
}

#[cfg(feature = "full")]
pub fn sha256(contents: &[u8]) -> String {
    use sha2::Digest as _;

    let mut hasher = sha2::Sha256::new();
    hasher.update(contents);
    crate::encode_hex(hasher.finalize().as_slice())
}

#[cfg(feature = "full")]
pub fn manifest(entries: &[(&str, &[u8])]) -> Vec<u8> {
    entries
        .iter()
        .map(|(name, contents)| format!("{}  {name}\n", sha256(contents)))
        .collect::<String>()
        .into_bytes()
}

//! Archive and checksum test fixtures requiring optional `full` dependencies.

use std::fs;
use std::path::{Path, PathBuf};

/// Build `image.tar.xz` at `root` holding `entries`, and return its path.
pub fn tar_xz(root: &Path, entries: &[(&str, &[u8])]) -> PathBuf {
    let path = root.join("image.tar.xz");
    let mut builder = tar::Builder::new(xz2::write::XzEncoder::new(Vec::new(), 6));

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

/// The lowercase hex SHA-256 of `contents`.
pub fn sha256(contents: &[u8]) -> String {
    use sha2::Digest as _;

    let mut hasher = sha2::Sha256::new();
    hasher.update(contents);
    crate::encode_hex(hasher.finalize().as_slice())
}

/// The body of an `image.sha256sum` covering `entries`.
pub fn manifest(entries: &[(&str, &[u8])]) -> Vec<u8> {
    entries
        .iter()
        .map(|(name, contents)| format!("{}  {name}\n", sha256(contents)))
        .collect::<String>()
        .into_bytes()
}

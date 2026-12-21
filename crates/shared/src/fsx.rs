//! Sync, network-free filesystem primitives shared across the workspace.

mod sibling;

pub use sibling::{Mode, Sibling};

use std::fs::File;
use std::io::Read;
use std::path::{Path, PathBuf};

use crate::Amount;

pub const BUFFER_SIZE: usize = 1024 * 1024;

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("failed to read `{path}`")]
    Read {
        path: PathBuf,
        #[source]
        source: std::io::Error,
    },

    #[error("failed to write `{path}`")]
    Write {
        path: PathBuf,
        #[source]
        source: std::io::Error,
    },
}

impl Error {
    pub fn read(path: &Path, source: std::io::Error) -> Self {
        Self::Read {
            path: path.to_path_buf(),
            source,
        }
    }

    pub fn write(path: &Path, source: std::io::Error) -> Self {
        Self::Write {
            path: path.to_path_buf(),
            source,
        }
    }
}

/// `Read` adapter that reports cumulative bytes consumed via `progress`.
#[derive(Debug)]
pub struct Chunked<R, F> {
    inner: R,
    done: u64,
    total: Option<u64>,
    progress: F,
}

impl<R, F> Chunked<R, F> {
    pub fn new(inner: R, total: Option<u64>, progress: F) -> Self {
        Self {
            inner,
            done: 0,
            total,
            progress,
        }
    }
}

impl<R: Read, F: FnMut(Amount)> Read for Chunked<R, F> {
    fn read(&mut self, buffer: &mut [u8]) -> std::io::Result<usize> {
        let read = self.inner.read(buffer)?;

        if read > 0 {
            self.done += read as u64;
            (self.progress)(Amount::new(self.done, self.total));
        }

        Ok(read)
    }
}

/// The parent of `path`, or `.` when it has none.
///
/// A bare file name (`image.img`) lives in the current directory, and so does a
/// path that is already relative to it.
pub fn parent_or_current(path: &Path) -> &Path {
    match path.parent() {
        Some(parent) if !parent.as_os_str().is_empty() => parent,
        _ => Path::new("."),
    }
}

pub(crate) fn has_extension(file_name: &str, extension: &str) -> bool {
    let Some(dot_index) = file_name.len().checked_sub(extension.len() + 1) else {
        return false;
    };
    file_name.as_bytes().get(dot_index) == Some(&b'.')
        && file_name[dot_index + 1..].eq_ignore_ascii_case(extension)
}

/// Create the parent directories of `destination`, if it has any.
///
/// A bare file name has no parent directories to create, and a path that
/// already exists is left alone.
pub fn create_parents(destination: &Path) -> Result<(), Error> {
    let Some(parent) = destination
        .parent()
        .filter(|parent| !parent.as_os_str().is_empty())
    else {
        return Ok(());
    };

    std::fs::create_dir_all(parent).map_err(|source| Error::write(parent, source))
}

pub fn open(path: &Path) -> Result<File, Error> {
    File::open(path).map_err(|source| Error::read(path, source))
}

pub fn metadata(path: &Path) -> Result<std::fs::Metadata, Error> {
    std::fs::metadata(path).map_err(|source| Error::read(path, source))
}

pub fn read_to_string(path: &Path) -> Result<String, Error> {
    std::fs::read_to_string(path).map_err(|source| Error::read(path, source))
}

pub fn write(path: &Path, contents: impl AsRef<[u8]>) -> Result<(), Error> {
    std::fs::write(path, contents).map_err(|source| Error::write(path, source))
}

pub fn files_in(directory: &Path) -> Result<Vec<PathBuf>, Error> {
    collect(directory, false)
}

/// Every regular file below `root`, sorted by path (without following symlinks).
pub fn files_below(root: &Path) -> Result<Vec<PathBuf>, Error> {
    collect(root, true)
}

fn collect(root: &Path, recurse: bool) -> Result<Vec<PathBuf>, Error> {
    let mut files = Vec::new();
    let mut pending = vec![root.to_path_buf()];

    while let Some(directory) = pending.pop() {
        let entries =
            std::fs::read_dir(&directory).map_err(|source| Error::read(&directory, source))?;

        for entry in entries {
            let entry = entry.map_err(|source| Error::read(&directory, source))?;
            let path = entry.path();

            let file_type = entry
                .file_type()
                .map_err(|source| Error::read(&path, source))?;

            if file_type.is_dir() {
                if recurse {
                    pending.push(path);
                }
            } else if file_type.is_file() {
                files.push(path);
            }
        }
    }

    files.sort();
    Ok(files)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutils::Workspace;

    #[test]
    fn reports_every_non_empty_read() {
        let reader = std::io::Cursor::new(vec![0u8; 3]);
        let mut reports = Vec::new();

        let mut chunked = Chunked::new(reader, Some(3), |amount| reports.push(amount));
        let mut buffer = [0u8; 2];

        assert_eq!(chunked.read(&mut buffer).unwrap(), 2);
        assert_eq!(chunked.read(&mut buffer).unwrap(), 1);
        assert_eq!(chunked.read(&mut buffer).unwrap(), 0);
        drop(chunked);

        assert_eq!(reports, [Amount::new(2, Some(3)), Amount::new(3, Some(3))]);
    }

    #[test]
    fn finds_the_parent_or_the_current_directory() {
        assert_eq!(parent_or_current(Path::new("image.img")), Path::new("."));
        assert_eq!(parent_or_current(Path::new("/a/b")), Path::new("/a"));
    }

    #[test]
    fn creates_missing_parents() {
        let root = Workspace::new("deepin-ports-fsx", "parents");
        let destination = root.join("a/b/image.img");

        create_parents(&destination).unwrap();
        assert!(root.join("a/b").is_dir());

        create_parents(Path::new("image.img")).unwrap();
    }

    #[test]
    fn lists_files_without_descending_by_default() {
        let root = Workspace::new("deepin-ports-fsx", "listing");
        std::fs::create_dir_all(root.join("sub")).unwrap();
        std::fs::write(root.join("b.img"), b"b").unwrap();
        std::fs::write(root.join("a.img"), b"a").unwrap();
        std::fs::write(root.join("sub/c.img"), b"c").unwrap();

        assert_eq!(
            files_in(&root).unwrap(),
            [root.join("a.img"), root.join("b.img")]
        );
        assert_eq!(
            files_below(&root).unwrap(),
            [
                root.join("a.img"),
                root.join("b.img"),
                root.join("sub/c.img")
            ]
        );
    }

    #[test]
    fn reports_unreadable_directories() {
        let root = Workspace::new("deepin-ports-fsx", "missing");
        let missing = root.join("absent");

        assert!(matches!(files_in(&missing), Err(Error::Read { .. })));
        assert!(matches!(files_below(&missing), Err(Error::Read { .. })));
    }
}

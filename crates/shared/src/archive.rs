//! Streamed, atomic archive extraction (`.tar.xz`, `.tar.gz`, `.tar`).

use std::io::{BufReader, Read};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

use crate::Amount;
use crate::catalog::FlashVia;
use crate::fsx::{Mode, Sibling};

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error(transparent)]
    Io(#[from] crate::fsx::Error),

    #[error("archive `{path}` is corrupted")]
    Corrupt {
        path: PathBuf,
        #[source]
        source: std::io::Error,
    },

    #[error("archive member `{path}` escapes the extraction directory")]
    UnsafeMember { path: PathBuf },

    #[error("operation cancelled")]
    Cancelled,
}

impl Error {
    fn from_read(archive: &Path, source: std::io::Error) -> Self {
        if is_corrupt_io(&source) || source.raw_os_error().is_none() {
            Self::Corrupt {
                path: archive.to_path_buf(),
                source,
            }
        } else {
            Self::Io(crate::fsx::Error::read(archive, source))
        }
    }

    fn from_unpack(archive: &Path, member: &Path, source: std::io::Error) -> Self {
        if is_corrupt_io(&source) {
            Self::Corrupt {
                path: archive.to_path_buf(),
                source,
            }
        } else {
            Self::Io(crate::fsx::Error::write(member, source))
        }
    }
}

fn is_corrupt_io(err: &std::io::Error) -> bool {
    matches!(
        err.kind(),
        std::io::ErrorKind::InvalidData
            | std::io::ErrorKind::InvalidInput
            | std::io::ErrorKind::UnexpectedEof
    )
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Compression {
    Tar,
    Gzip,
    Xz,
}

impl Compression {
    fn decoder<'a, R: Read + 'a>(self, reader: R) -> Box<dyn Read + 'a> {
        match self {
            Self::Tar => Box::new(reader),
            Self::Gzip => Box::new(flate2::read::GzDecoder::new(reader)),
            Self::Xz => Box::new(lzma_rust2::XzReader::new(reader, true)),
        }
    }

    fn parse(name: &str) -> Option<(&str, Self)> {
        let lower = name.to_ascii_lowercase();
        let extension = FlashVia::ARCHIVE_EXTENSIONS
            .iter()
            .copied()
            .find(|extension| crate::fsx::has_extension(&lower, extension))?;

        // `extension` is ASCII, so removing its byte length preceded by the dot
        // cannot split a multi-byte character of `name`.
        let stem = &name[..name.len() - extension.len() - 1];
        if stem.is_empty() {
            return None;
        }

        let compression = match extension {
            "tar.xz" | "txz" => Self::Xz,
            "tar.gz" | "tgz" => Self::Gzip,
            _ => Self::Tar,
        };
        Some((stem, compression))
    }
}

pub fn stem(name: &str) -> Option<&str> {
    Compression::parse(name).map(|(stem, _)| stem)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Archive<'a> {
    path: &'a Path,
    stem: &'a str,
    compression: Compression,
}

impl<'a> Archive<'a> {
    pub fn new(path: &'a Path) -> Option<Self> {
        let name = path.file_name()?.to_str()?;
        let (stem, compression) = Compression::parse(name)?;

        Some(Self {
            path,
            stem,
            compression,
        })
    }

    pub(crate) fn compression(&self) -> Compression {
        self.compression
    }

    pub fn extraction_dir(&self) -> PathBuf {
        self.path.with_file_name(self.stem)
    }

    /// Verify that an uncompressed tar archive starts with at least one readable entry header.
    pub(crate) fn probe_tar_header(&self) -> Result<(), Error> {
        let file = crate::fsx::open(self.path)?;
        let mut archive = tar::Archive::new(file);
        let mut entries = archive
            .entries()
            .map_err(|source| Error::from_read(self.path, source))?;

        match entries.next() {
            Some(Ok(_)) => Ok(()),
            Some(Err(source)) => Err(Error::from_read(self.path, source)),
            None => Err(Error::Corrupt {
                path: self.path.to_path_buf(),
                source: std::io::Error::new(
                    std::io::ErrorKind::InvalidData,
                    "tar archive contains no entries",
                ),
            }),
        }
    }

    /// Unpack into `destination` atomically via a temporary sibling, rejecting escaping members.
    pub(crate) fn extract<F>(
        &self,
        destination: &Path,
        cancel: &AtomicBool,
        progress: F,
    ) -> Result<(), Error>
    where
        F: FnMut(Amount),
    {
        if cancel.load(Ordering::Acquire) {
            return Err(Error::Cancelled);
        }

        crate::fsx::create_parents(destination)?;

        let temporary = Sibling::new(destination, Mode::Discard);
        let staging = temporary.path();

        if staging.exists() {
            std::fs::remove_dir_all(staging)
                .map_err(|source| crate::fsx::Error::write(staging, source))?;
        }
        std::fs::create_dir_all(staging)
            .map_err(|source| crate::fsx::Error::write(staging, source))?;

        if let Err(err) = self.unpack(staging, cancel, progress) {
            if cancel.load(Ordering::Acquire) {
                return Err(Error::Cancelled);
            }
            return Err(err);
        }

        if cancel.load(Ordering::Acquire) {
            return Err(Error::Cancelled);
        }

        temporary.commit_dir()?;
        Ok(())
    }

    fn unpack<F>(&self, destination: &Path, cancel: &AtomicBool, progress: F) -> Result<(), Error>
    where
        F: FnMut(Amount),
    {
        if cancel.load(Ordering::Acquire) {
            return Err(Error::Cancelled);
        }

        let file = crate::fsx::open(self.path)?;

        let total = file.metadata().ok().map(|metadata| metadata.len());
        let counted = crate::fsx::Chunked::new(file, total, progress);
        let cancel_compressed = CancelReader::new(counted, cancel);
        let buffered = BufReader::with_capacity(crate::fsx::BUFFER_SIZE, cancel_compressed);

        let source = self.compression.decoder(buffered);

        let mut unpacker = tar::Archive::new(CancelReader::new(source, cancel));
        let entries = unpacker
            .entries()
            .map_err(|source| Error::from_read(self.path, source))?;

        for entry in entries {
            if cancel.load(Ordering::Acquire) {
                return Err(Error::Cancelled);
            }

            let mut entry = entry.map_err(|source| Error::from_read(self.path, source))?;

            let path = entry
                .path()
                .map_err(|source| Error::from_read(self.path, source))?
                .into_owned();

            if !entry
                .unpack_in(destination)
                .map_err(|source| Error::from_unpack(self.path, &path, source))?
            {
                return Err(Error::UnsafeMember { path });
            }
        }

        Ok(())
    }
}

struct CancelReader<'a, R> {
    inner: R,
    cancel: &'a AtomicBool,
}

impl<'a, R> CancelReader<'a, R> {
    fn new(inner: R, cancel: &'a AtomicBool) -> Self {
        Self { inner, cancel }
    }
}

impl<R: Read> Read for CancelReader<'_, R> {
    fn read(&mut self, buf: &mut [u8]) -> std::io::Result<usize> {
        if self.cancel.load(Ordering::Acquire) {
            // Must not be `ErrorKind::Interrupted`, which `std::io::copy` retries.
            return Err(std::io::Error::other("operation cancelled"));
        }
        let read = self.inner.read(buf)?;
        if self.cancel.load(Ordering::Acquire) {
            return Err(std::io::Error::other("operation cancelled"));
        }
        Ok(read)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutils::Workspace;

    #[test]
    fn recognizes_archives() {
        for name in [
            "/cache/image.tar.xz",
            "/cache/image.tar.gz",
            "/cache/image.tar",
            "/cache/image.txz",
            "/cache/image.tgz",
            "/cache/IMAGE.TAR.XZ",
        ] {
            assert!(Archive::new(Path::new(name)).is_some(), "{name}");
        }

        for name in [
            "/cache/image.img",
            "/cache/image.iso",
            "/cache/image.xz",
            "/cache/image.zip",
        ] {
            assert!(Archive::new(Path::new(name)).is_none(), "{name}");
        }
    }

    #[test]
    fn derives_the_extraction_directory() {
        let extraction_dir = |name: &str| Archive::new(Path::new(name)).map(|a| a.extraction_dir());

        assert_eq!(
            extraction_dir("/cache/images/deepin-k1-20250625.tar.xz"),
            Some(PathBuf::from("/cache/images/deepin-k1-20250625"))
        );
        assert_eq!(
            extraction_dir("/cache/images/deepin-k1.tar.gz"),
            Some(PathBuf::from("/cache/images/deepin-k1"))
        );
        assert_eq!(extraction_dir("/cache/images/deepin-k1.iso"), None);
        assert_eq!(extraction_dir("/cache/images/.tar.xz"), None);
    }

    fn extract_unblocked(archive: &Archive<'_>, destination: &Path) -> Result<(), Error> {
        archive.extract(destination, &AtomicBool::new(false), |_| {})
    }

    #[test]
    fn exposes_archive_suffixes() {
        assert_eq!(stem("image.tar.xz"), Some("image"));
        assert_eq!(stem("image.tgz"), Some("image"));
        assert_eq!(stem("image.tar"), Some("image"));
        assert_eq!(stem("image.iso"), None);
        assert_eq!(stem(".tar"), None);
    }

    #[test]
    fn extracts_archives_and_replaces_the_destination() {
        let root = Workspace::new("deepin-ports-archive", "extract");
        let path = crate::testutils::tar_xz(
            &root,
            &[
                ("image.root.ext4", b"root filesystem"),
                ("image.sha256sum", b"checksums"),
            ],
        );
        let destination = root.join("unpacked");
        let archive = Archive::new(&path).unwrap();

        let mut progress = Vec::new();
        archive
            .extract(&destination, &AtomicBool::new(false), |report| {
                progress.push(report)
            })
            .unwrap();

        assert_eq!(
            std::fs::read(destination.join("image.root.ext4")).unwrap(),
            b"root filesystem"
        );
        assert!(destination.join("image.sha256sum").is_file());
        assert!(progress.iter().all(|report| report.total.is_some()));
        assert_eq!(
            progress.last().unwrap().done,
            std::fs::metadata(&path).unwrap().len()
        );

        // A second extraction replaces the destination instead of merging.
        std::fs::write(destination.join("stale"), b"stale").unwrap();
        extract_unblocked(&archive, &destination).unwrap();
        assert!(!destination.join("stale").exists());
        assert!(!root.join(".unpacked.part").exists());
    }

    #[test]
    fn refuses_members_outside_the_destination() {
        let root = Workspace::new("deepin-ports-archive", "escape");
        let path = root.join("image.tar.xz");
        let encoder =
            lzma_rust2::XzWriter::new(Vec::new(), lzma_rust2::XzOptions::with_preset(0)).unwrap();
        let mut builder = tar::Builder::new(encoder);

        let mut header = tar::Header::new_gnu();
        header.set_size(1);
        header.set_mode(0o644);
        header.set_entry_type(tar::EntryType::Regular);
        // `Header::set_path` refuses `..`, so write the malicious name directly.
        header.as_old_mut().name[..13].copy_from_slice(b"../escape.img");
        header.set_cksum();
        builder.append(&header, &b"x"[..]).unwrap();

        std::fs::write(&path, builder.into_inner().unwrap().finish().unwrap()).unwrap();

        let destination = root.join("unpacked");
        assert!(matches!(
            extract_unblocked(&Archive::new(&path).unwrap(), &destination),
            Err(Error::UnsafeMember { .. })
        ));
        assert!(!root.join("escape.img").exists());
        assert!(!destination.exists());
    }

    #[test]
    fn cancels_extraction_cleanly_and_preserves_existing_destination() {
        let root = Workspace::new("deepin-ports-archive", "cancel");
        let payload = vec![0x5Au8; 64 * 1024];
        let path = crate::testutils::tar_xz(&root, &[("image.root.ext4", &payload)]);
        let destination = root.join("unpacked");
        std::fs::create_dir_all(&destination).unwrap();
        std::fs::write(destination.join("existing"), b"keep").unwrap();

        let archive = Archive::new(&path).unwrap();

        // Pre-cancelled before extract starts.
        let pre = AtomicBool::new(true);
        assert!(matches!(
            archive.extract(&destination, &pre, |_| {}),
            Err(Error::Cancelled)
        ));
        assert_eq!(
            std::fs::read(destination.join("existing")).unwrap(),
            b"keep"
        );
        assert!(!root.join(".unpacked.part").exists());

        // Cancelled mid-extraction from progress callback.
        let mid = AtomicBool::new(false);
        assert!(matches!(
            archive.extract(&destination, &mid, |_| mid.store(true, Ordering::Release)),
            Err(Error::Cancelled)
        ));
        assert_eq!(
            std::fs::read(destination.join("existing")).unwrap(),
            b"keep"
        );
        assert!(!root.join(".unpacked.part").exists());
    }

    #[test]
    fn reports_corrupt_for_truncated_archive() {
        let root = Workspace::new("deepin-ports-archive", "truncated");
        let payload: Vec<u8> = (0..64 * 1024usize)
            .map(|i| ((i.wrapping_mul(31) ^ (i >> 3)) & 0xff) as u8)
            .collect();
        let path = crate::testutils::tar_xz(&root, &[("image.root.ext4", &payload)]);
        let bytes = std::fs::read(&path).unwrap();
        std::fs::write(&path, &bytes[..bytes.len() / 2]).unwrap();

        let destination = root.join("unpacked");
        let err = extract_unblocked(&Archive::new(&path).unwrap(), &destination).unwrap_err();
        assert!(matches!(err, Error::Corrupt { .. }));
        assert!(!destination.exists());
        assert!(!root.join(".unpacked.part").exists());
    }
}

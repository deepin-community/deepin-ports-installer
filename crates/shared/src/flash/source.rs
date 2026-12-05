//! Resolving which image to flash: a local file or a device model from the index.

use std::path::PathBuf;

use crate::catalog::{DeviceIndex, FlashVia, Image, ImageFilter, ImageIndex};
use crate::flash::Error;

/// A remote image resolved from the bundled catalog.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RemoteSource {
    /// Selected image record.
    pub image: Image,

    /// Write methods accepted by the matching device group, in preference order.
    pub flash_via: Vec<FlashVia>,
}

impl RemoteSource {
    /// Resolve a device model (or image-group slug) through the embedded index.
    pub fn resolve(device: &str, filter: &ImageFilter<'_>) -> Result<Self, Error> {
        let images = ImageIndex::embedded();
        let devices = DeviceIndex::embedded();

        let image = images.resolve(devices, device, filter)?.clone();
        let flash_via = devices
            .find_by_soc(image.arch, &image.device)
            .map(|group| group.flash_via.clone())
            .unwrap_or_default();

        Ok(Self { image, flash_via })
    }

    /// Default local cache path where this remote image is stored.
    pub fn cache_path(&self) -> Result<PathBuf, crate::fetch::Error> {
        crate::fetch::destination(None, &self.image.link)
    }
}

/// The image a flash operation will write.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Source {
    /// An image resolved from the bundled index; it may need downloading.
    Remote(RemoteSource),

    /// A local image file named by the caller.
    Local {
        /// Path to the image file.
        path: PathBuf,

        /// Size in bytes.
        size: u64,
    },
}

impl Source {
    /// Resolve what `source` names: a local file, or a device model when it is no path.
    pub fn resolve(source: &str, filter: &ImageFilter<'_>) -> Result<Self, Error> {
        let path = PathBuf::from(source);
        let local_path =
            (source.chars().any(std::path::is_separator) || path.is_file()).then_some(path);

        match local_path {
            Some(path) => Self::local(path, filter),
            None => RemoteSource::resolve(source, filter).map(Self::Remote),
        }
    }

    /// Read the metadata of a local image file.
    fn local(path: PathBuf, filter: &ImageFilter<'_>) -> Result<Self, Error> {
        if !filter.is_empty() {
            return Err(Error::FiltersWithLocalSource);
        }

        let metadata = crate::fsx::metadata(&path)?;
        if !metadata.is_file() {
            return Err(Error::NotAFile { path });
        }

        Ok(Self::Local {
            path,
            size: metadata.len(),
        })
    }

    /// Path where the source image is stored locally (cached download path or local file).
    pub fn cache_path(&self) -> Result<PathBuf, crate::fetch::Error> {
        match self {
            Source::Remote(remote) => remote.cache_path(),
            Source::Local { path, .. } => Ok(path.clone()),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::{Arch, Candidate};
    use crate::testutils::Workspace;

    #[test]
    fn resolves_local_files() {
        let root = Workspace::new("deepin-ports-flash", "local");
        let path = root.join("local.img");
        std::fs::write(&path, b"image").unwrap();

        let source = Source::resolve(path.to_str().unwrap(), &ImageFilter::default()).unwrap();

        assert_eq!(source, Source::Local { path, size: 5 });
    }

    #[test]
    fn rejects_filters_for_local_files() {
        let root = Workspace::new("deepin-ports-flash", "filtered");
        let path = root.join("filtered.img");
        std::fs::write(&path, b"image").unwrap();

        let filter = ImageFilter {
            arch: Some(Arch::Riscv),
            ..ImageFilter::default()
        };

        assert!(matches!(
            Source::resolve(path.to_str().unwrap(), &filter),
            Err(Error::FiltersWithLocalSource)
        ));
    }

    #[test]
    fn rejects_directories_and_missing_files() {
        let root = Workspace::new("deepin-ports-flash", "not-a-file");

        assert!(matches!(
            Source::resolve(root.to_str().unwrap(), &ImageFilter::default()),
            Err(Error::NotAFile { .. })
        ));

        let missing = root.join("missing/deepin.img");
        assert!(matches!(
            Source::resolve(missing.to_str().unwrap(), &ImageFilter::default()),
            Err(Error::Io(_))
        ));
    }

    #[test]
    fn resolves_device_models_through_the_embedded_index() {
        let Source::Remote(remote) =
            Source::resolve("visionfive-2", &ImageFilter::default()).unwrap()
        else {
            panic!("expected a remote image");
        };

        assert!(remote.image.link.contains("-jh7110-"), "{}", remote.image.link);
        assert!(remote.image.size > 0);
        assert_eq!(remote.flash_via, [FlashVia::DdWhole]);
    }

    #[test]
    fn reports_unknown_devices() {
        assert!(matches!(
            Source::resolve("no-such-device", &ImageFilter::default()),
            Err(Error::Index(crate::catalog::Error::NoImage { .. }))
        ));
    }

    #[test]
    fn reports_ambiguous_devices_with_structured_candidates() {
        // `generic` is published for several architectures.
        let error = Source::resolve("generic", &ImageFilter::default()).unwrap_err();
        let Error::Index(crate::catalog::Error::Ambiguous { candidates, .. }) = error else {
            panic!("expected an ambiguous match, got {error}");
        };

        assert!(candidates.len() > 1);
        assert!(candidates.contains(&Candidate {
            arch: Arch::Riscv,
            device: "generic".to_owned(),
        }));
    }
}

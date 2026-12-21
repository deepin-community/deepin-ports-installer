//! Resolving which image to flash: a local file or a device model from the index.

use std::path::{Path, PathBuf};

use crate::catalog::{DeviceIndex, FlashVia, Image, ImageFilter, ImageIndex, Role};
use crate::flash::Error;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RemoteSource {
    pub image: Image,

    /// Write methods accepted by the matching device group, in preference order.
    pub flash_via: Vec<FlashVia>,
}

impl RemoteSource {
    pub fn resolve(
        images: &ImageIndex,
        device: &str,
        filter: &ImageFilter<'_>,
    ) -> Result<Self, Error> {
        let devices = DeviceIndex::embedded();

        let image = images.resolve(devices, device, filter)?.clone();
        let flash_via = devices
            .find_by_soc(image.arch, &image.device)
            .map(|group| group.flash_via.clone())
            .unwrap_or_default();

        Ok(Self { image, flash_via })
    }

    pub fn cache_path(&self) -> Result<PathBuf, crate::fetch::Error> {
        crate::fetch::destination(None, &self.image.link)
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Source {
    Remote(RemoteSource),
    Local { path: PathBuf, size: u64 },
}

impl Source {
    pub fn image_file_extensions() -> Vec<String> {
        let mut extensions = Vec::new();
        for role in Role::ALL.iter().filter(|role| !role.is_extra()) {
            for &extension in role.extensions() {
                Self::push_extension(&mut extensions, extension);
            }
        }
        for &extension in &crate::archive::EXTENSIONS {
            Self::push_extension(&mut extensions, extension);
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

    fn push_extension(extensions: &mut Vec<String>, extension: &str) {
        if !extensions.iter().any(|existing| existing == extension) {
            extensions.push(extension.to_owned());
        }
    }

    pub fn is_local_path(source: &str) -> bool {
        source.chars().any(std::path::is_separator) || Path::new(source).is_file()
    }

    /// Resolve what `source` names: a local file, or a device model when it is no path.
    pub fn resolve(
        images: &ImageIndex,
        source: &str,
        filter: &ImageFilter<'_>,
    ) -> Result<Self, Error> {
        if Self::is_local_path(source) {
            Self::resolve_local(PathBuf::from(source), filter)
        } else {
            RemoteSource::resolve(images, source, filter).map(Self::Remote)
        }
    }

    pub fn resolve_local(path: PathBuf, filter: &ImageFilter<'_>) -> Result<Self, Error> {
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

    const SAMPLE_JSON: &str = r#"[
        {
            "type": "25-crimson-preview",
            "size": "3652822392",
            "device": "jh7110",
            "arch": "riscv64",
            "date": "20250603-113217",
            "link": "https://example.com/deepin-25-crimson-preview-riscv64-jh7110-20250603-113217.tar.xz"
        },
        {
            "type": "25-crimson-preview",
            "size": "3621724160",
            "device": "generic",
            "arch": "riscv64",
            "date": "20250107-145422",
            "link": "https://example.com/deepin-25-crimson-preview-riscv64-20250107-145422.iso"
        },
        {
            "type": "25-crimson-immutable",
            "size": "5521922048",
            "device": "generic",
            "arch": "arm64",
            "date": "20260805-185035",
            "link": "https://example.com/deepin-25-crimson-immutable-arm64-20260805-185035.iso"
        }
    ]"#;

    fn sample_index() -> ImageIndex {
        ImageIndex::parse(SAMPLE_JSON).unwrap()
    }

    #[test]
    fn resolves_local_files() {
        let root = Workspace::new("deepin-ports-flash", "local");
        let path = root.join("local.img");
        std::fs::write(&path, b"image").unwrap();

        let source = Source::resolve(
            &sample_index(),
            path.to_str().unwrap(),
            &ImageFilter::default(),
        )
        .unwrap();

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
            Source::resolve(&sample_index(), path.to_str().unwrap(), &filter),
            Err(Error::FiltersWithLocalSource)
        ));
    }

    #[test]
    fn rejects_directories_and_missing_files() {
        let root = Workspace::new("deepin-ports-flash", "not-a-file");
        let index = sample_index();

        assert!(matches!(
            Source::resolve(&index, root.to_str().unwrap(), &ImageFilter::default()),
            Err(Error::NotAFile { .. })
        ));

        let missing = root.join("missing/deepin.img");
        assert!(matches!(
            Source::resolve(&index, missing.to_str().unwrap(), &ImageFilter::default()),
            Err(Error::Io(_))
        ));
    }

    #[test]
    fn resolves_device_models_through_the_index() {
        let Source::Remote(remote) =
            Source::resolve(&sample_index(), "visionfive-2", &ImageFilter::default()).unwrap()
        else {
            panic!("expected a remote image");
        };

        assert!(
            remote.image.link.contains("-jh7110-"),
            "{}",
            remote.image.link
        );
        assert!(remote.image.size > 0);
        assert_eq!(remote.flash_via, [FlashVia::DdWhole]);
    }

    #[test]
    fn reports_unknown_devices() {
        assert!(matches!(
            Source::resolve(&sample_index(), "no-such-device", &ImageFilter::default()),
            Err(Error::Index(crate::catalog::Error::NoImage { .. }))
        ));
    }

    #[test]
    fn reports_ambiguous_devices_with_structured_candidates() {
        // `generic` is published for several architectures.
        let error =
            Source::resolve(&sample_index(), "generic", &ImageFilter::default()).unwrap_err();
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

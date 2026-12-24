//! Resolving which image to flash: a local file or a device model from the index.

use std::path::{Path, PathBuf};

use crate::catalog::{DeviceIndex, FlashVia, Image, ImageFilter, ImageIndex};
use crate::flash::Error;
use crate::flash::validate::selection;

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
    pub fn is_local_path(source: &str) -> bool {
        source.chars().any(std::path::is_separator) || Path::new(source).is_file()
    }

    /// Resolve what `source` names: a local package (`.tar.*` or `.iso`), or a device model when it is no path.
    pub fn resolve(
        images: &ImageIndex,
        source: &str,
        via: Option<FlashVia>,
        filter: &ImageFilter<'_>,
    ) -> Result<Self, Error> {
        if Self::is_local_path(source) {
            Self::resolve_local(PathBuf::from(source), via, filter)
        } else {
            RemoteSource::resolve(images, source, filter).map(Self::Remote)
        }
    }

    pub fn resolve_local(
        path: PathBuf,
        via: Option<FlashVia>,
        filter: &ImageFilter<'_>,
    ) -> Result<Self, Error> {
        if !filter.is_empty() {
            return Err(Error::FiltersWithLocalSource);
        }

        let checked = selection::check_package(&path, via)?;

        Ok(Self::Local {
            path,
            size: checked.size,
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
    use crate::flash::validate;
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

    fn write_tar(root: &Workspace, name: &str) -> PathBuf {
        let path = root.join(name);
        let mut builder = tar::Builder::new(Vec::new());
        let mut header = tar::Header::new_gnu();
        header.set_size(4);
        header.set_mode(0o644);
        header.set_entry_type(tar::EntryType::Regular);
        builder
            .append_data(&mut header, "image.img", &b"disk"[..])
            .unwrap();
        std::fs::write(&path, builder.into_inner().unwrap()).unwrap();
        path
    }

    #[test]
    fn resolves_local_packages_and_rejects_mismatched_formats() {
        let root = Workspace::new("deepin-ports-flash", "local");
        let path = write_tar(&root, "local.tar");
        let expected_size = std::fs::metadata(&path).unwrap().len();

        let source = Source::resolve(
            &sample_index(),
            path.to_str().unwrap(),
            None,
            &ImageFilter::default(),
        )
        .unwrap();

        assert_eq!(
            source,
            Source::Local {
                path: path.clone(),
                size: expected_size
            }
        );

        assert!(matches!(
            Source::resolve(
                &sample_index(),
                path.to_str().unwrap(),
                Some(FlashVia::IsoWrite),
                &ImageFilter::default(),
            ),
            Err(Error::Validation(validate::Error::UnsupportedFormat { .. }))
        ));

        let raw_img = root.join("local.img");
        std::fs::write(&raw_img, b"image").unwrap();
        assert!(matches!(
            Source::resolve(
                &sample_index(),
                raw_img.to_str().unwrap(),
                None,
                &ImageFilter::default(),
            ),
            Err(Error::Validation(validate::Error::UnsupportedFormat { .. }))
        ));
    }

    #[test]
    fn rejects_filters_for_local_files() {
        let root = Workspace::new("deepin-ports-flash", "filtered");
        let path = write_tar(&root, "filtered.tar");

        let filter = ImageFilter {
            arch: Some(Arch::Riscv),
            ..ImageFilter::default()
        };

        assert!(matches!(
            Source::resolve(&sample_index(), path.to_str().unwrap(), None, &filter),
            Err(Error::FiltersWithLocalSource)
        ));
    }

    #[test]
    fn rejects_directories_and_missing_files() {
        let root = Workspace::new("deepin-ports-flash", "not-a-file");
        let index = sample_index();

        assert!(matches!(
            Source::resolve(
                &index,
                root.to_str().unwrap(),
                None,
                &ImageFilter::default()
            ),
            Err(Error::Validation(validate::Error::UnsupportedFormat { .. }))
        ));
        let existing_dir = root.join("existing.tar");
        std::fs::create_dir_all(&existing_dir).unwrap();
        assert!(matches!(
            Source::resolve(
                &index,
                existing_dir.to_str().unwrap(),
                None,
                &ImageFilter::default()
            ),
            Err(Error::Validation(validate::Error::NotAFile { .. }))
        ));

        let missing = root.join("missing/deepin.tar");
        assert!(matches!(
            Source::resolve(
                &index,
                missing.to_str().unwrap(),
                None,
                &ImageFilter::default()
            ),
            Err(Error::Validation(validate::Error::Io(_)))
        ));
    }

    #[test]
    fn resolves_device_models_through_the_index() {
        let Source::Remote(remote) = Source::resolve(
            &sample_index(),
            "visionfive-2",
            None,
            &ImageFilter::default(),
        )
        .unwrap() else {
            panic!("expected a remote image");
        };

        assert!(
            remote.image.link.contains("-jh7110-"),
            "{}",
            remote.image.link
        );
        assert!(remote.image.size > 0);
        assert_eq!(remote.flash_via, [FlashVia::DdBootRoot]);
    }

    #[test]
    fn reports_unknown_devices() {
        assert!(matches!(
            Source::resolve(
                &sample_index(),
                "no-such-device",
                None,
                &ImageFilter::default()
            ),
            Err(Error::Index(crate::catalog::Error::NoImage { .. }))
        ));
    }

    #[test]
    fn reports_ambiguous_devices_with_structured_candidates() {
        // `generic` is published for several architectures.
        let error = Source::resolve(&sample_index(), "generic", None, &ImageFilter::default())
            .unwrap_err();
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

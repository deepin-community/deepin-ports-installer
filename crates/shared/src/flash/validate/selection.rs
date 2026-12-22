//! File-selection preflight validation.

use std::path::Path;

use crate::catalog::{Artifact, FlashVia, Role};

use super::{Error, content::Format};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CheckedImage {
    pub size: u64,
}

fn ensure_package_supported(path: &Path, via: Option<FlashVia>) -> Result<(), Error> {
    let supported = match via {
        Some(via) => via.accepts_package(path),
        None => FlashVia::accepts_any_package(path),
    };
    if supported {
        Ok(())
    } else {
        Err(Error::UnsupportedFormat {
            path: path.to_path_buf(),
        })
    }
}

/// Header-only validation for a local image package (`.tar.*` or `.iso`).
pub fn check_package(path: &Path, via: Option<FlashVia>) -> Result<CheckedImage, Error> {
    ensure_package_supported(path, via)?;

    let metadata = regular_non_empty(path)?;
    if let Some(format) = Format::for_package(path) {
        format.verify(path)?;
    }

    Ok(CheckedImage {
        size: metadata.len(),
    })
}

impl Artifact {
    pub fn from_file(role: Role, path: &Path) -> Result<Self, Error> {
        if !role.matches_path(path) {
            return Err(Error::UnsupportedRoleFormat {
                role,
                path: path.to_path_buf(),
            });
        }

        let metadata = regular_non_empty(path)?;
        if let Some(format) = Format::for_role(role, path) {
            format.verify(path)?;
        }

        Ok(Self {
            path: path.to_path_buf(),
            role,
            size: metadata.len(),
        })
    }
}

fn regular_non_empty(path: &Path) -> Result<std::fs::Metadata, Error> {
    let metadata = crate::fsx::metadata(path)?;
    if !metadata.is_file() {
        return Err(Error::NotAFile {
            path: path.to_path_buf(),
        });
    }
    if metadata.len() == 0 {
        return Err(Error::Empty {
            path: path.to_path_buf(),
        });
    }
    Ok(metadata)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutils::{Workspace, tar_xz};

    fn write(root: &Workspace, name: &str, contents: &[u8]) -> std::path::PathBuf {
        let path = root.join(name);
        std::fs::write(&path, contents).unwrap();
        path
    }

    fn write_tar(root: &Workspace, name: &str, entries: &[(&str, &[u8])]) -> std::path::PathBuf {
        let path = root.join(name);
        let mut builder = tar::Builder::new(Vec::new());
        for (entry_name, contents) in entries {
            let mut header = tar::Header::new_gnu();
            header.set_size(contents.len() as u64);
            header.set_mode(0o644);
            header.set_entry_type(tar::EntryType::Regular);
            builder
                .append_data(&mut header, entry_name, *contents)
                .unwrap();
        }
        std::fs::write(&path, builder.into_inner().unwrap()).unwrap();
        path
    }

    #[test]
    fn accepts_supported_packages_and_rejects_raw_images() {
        let root = Workspace::new("deepin-ports-validate", "packages");

        let raw_img = write(&root, "image.img", b"raw disk");
        assert!(matches!(
            check_package(&raw_img, None),
            Err(Error::UnsupportedFormat { .. })
        ));
        assert!(matches!(
            check_package(&raw_img, Some(FlashVia::DdWhole)),
            Err(Error::UnsupportedFormat { .. })
        ));

        let xz = tar_xz(&root, &[("image.img", b"disk")]);
        assert!(check_package(&xz, Some(FlashVia::DdWhole)).is_ok());
        assert!(check_package(&xz, Some(FlashVia::DdBootRoot)).is_ok());
        assert!(matches!(
            check_package(&xz, Some(FlashVia::IsoWrite)),
            Err(Error::UnsupportedFormat { .. })
        ));

        let valid_tar = write_tar(&root, "valid.tar", &[("image.img", b"disk")]);
        assert!(check_package(&valid_tar, Some(FlashVia::DdWhole)).is_ok());

        let gz_path = root.join("image.tar.gz");
        {
            use std::io::Write as _;
            let mut enc = flate2::write::GzEncoder::new(Vec::new(), flate2::Compression::fast());
            enc.write_all(&std::fs::read(&valid_tar).unwrap()).unwrap();
            std::fs::write(&gz_path, enc.finish().unwrap()).unwrap();
        }
        assert!(check_package(&gz_path, Some(FlashVia::DdWhole)).is_ok());

        let mut iso = vec![0u8; 0x8006];
        iso[0x8000] = 0x01;
        iso[0x8001..0x8006].copy_from_slice(b"CD001");
        let iso_path = write(&root, "image.iso", &iso);
        check_package(&iso_path, Some(FlashVia::IsoWrite)).unwrap();
        assert!(matches!(
            check_package(&iso_path, Some(FlashVia::DdWhole)),
            Err(Error::UnsupportedFormat { .. })
        ));
    }

    #[test]
    fn rejects_invalid_package_headers() {
        let root = Workspace::new("deepin-ports-validate", "bad-packages");

        let cases = [
            ("image.tar.xz", b"not xz".as_slice(), Format::Xz),
            ("image.tar.gz", b"not gzip".as_slice(), Format::Gzip),
            ("image.tar", b"not a tar".as_slice(), Format::Tar),
            ("corrupt.tar", &[0xAAu8; 1024], Format::Tar),
            ("image.iso", b"not iso".as_slice(), Format::Iso9660),
        ];
        for (name, contents, format) in cases {
            let path = write(&root, name, contents);
            assert!(
                matches!(
                    check_package(&path, None),
                    Err(Error::InvalidContent { format: actual, .. }) if actual == format
                ),
                "{name}"
            );
        }

        let unsupported = write(&root, "image.txt", b"text");
        assert!(matches!(
            check_package(&unsupported, None),
            Err(Error::UnsupportedFormat { .. })
        ));
        assert!(matches!(
            check_package(&root.join("missing.tar"), None),
            Err(Error::Io(_))
        ));
        let empty = write(&root, "empty.tar", b"");
        assert!(matches!(
            check_package(&empty, None),
            Err(Error::Empty { .. })
        ));
    }

    #[test]
    fn checks_role_artifacts() {
        let root = Workspace::new("deepin-ports-validate", "roles");

        let loader = write(&root, "spl.bin", b"loader bytes");
        let artifact = Artifact::from_file(Role::Loader, &loader).unwrap();
        assert_eq!(artifact.role, Role::Loader);
        assert_eq!(artifact.size, 12);

        let wrong = write(&root, "spl.img", b"loader bytes");
        assert!(matches!(
            Artifact::from_file(Role::Loader, &wrong),
            Err(Error::UnsupportedRoleFormat { .. })
        ));

        let empty = write(&root, "empty.bin", b"");
        assert!(matches!(
            Artifact::from_file(Role::Loader, &empty),
            Err(Error::Empty { .. })
        ));

        let fit = write(&root, "u-boot.itb", &[0xD0, 0x0D, 0xFE, 0xED, 0]);
        Artifact::from_file(Role::Uboot, &fit).unwrap();
        let bad_fit = write(&root, "bad.itb", b"not fit");
        assert!(matches!(
            Artifact::from_file(Role::Uboot, &bad_fit),
            Err(Error::InvalidContent {
                format: Format::Fit,
                ..
            })
        ));

        let mut ext4 = vec![0u8; 0x43A];
        ext4[0x438..0x43A].copy_from_slice(&[0x53, 0xEF]);
        let boot = write(&root, "my-boot.ext4", &ext4);
        assert_eq!(Artifact::from_file(Role::Boot, &boot).unwrap().role, Role::Boot);
        let bad_boot = write(&root, "my-boot.ext4", b"not ext4");
        assert!(matches!(
            Artifact::from_file(Role::Boot, &bad_boot),
            Err(Error::InvalidContent {
                format: Format::Ext4,
                ..
            })
        ));

        let mut fat32 = vec![0u8; 0x5A];
        fat32[0x52..0x5A].copy_from_slice(b"FAT32   ");
        let efi = write(&root, "esp.fat32", &fat32);
        assert_eq!(Artifact::from_file(Role::Efi, &efi).unwrap().role, Role::Efi);
    }
}

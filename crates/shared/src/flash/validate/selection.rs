//! File-selection preflight validation.

use std::path::Path;

use crate::catalog::{Artifact, Role};

use super::{Error, content, name};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CheckedImage {
    pub size: u64,
}

pub fn check_image(path: &Path) -> Result<CheckedImage, Error> {
    if !name::image_supported(path) {
        return Err(Error::UnsupportedFormat {
            path: path.to_path_buf(),
        });
    }

    let metadata = regular_non_empty(path)?;
    if let Some(format) = content::image_format(path) {
        content::verify(path, format)?;
    }

    Ok(CheckedImage {
        size: metadata.len(),
    })
}

pub fn extra_artifact(role: Role, path: &Path) -> Result<Artifact, Error> {
    if !name::extra_supported(role, path) {
        return Err(Error::UnsupportedExtraFormat {
            role,
            path: path.to_path_buf(),
        });
    }

    let metadata = regular_non_empty(path)?;
    if let Some(format) = content::extra_format(role, path) {
        content::verify(path, format)?;
    }

    Ok(Artifact {
        path: path.to_path_buf(),
        role,
        size: metadata.len(),
    })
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
    use crate::flash::validate::content::Format;
    use crate::testutils::Workspace;

    fn write(root: &Workspace, name: &str, contents: &[u8]) -> std::path::PathBuf {
        let path = root.join(name);
        std::fs::write(&path, contents).unwrap();
        path
    }

    #[test]
    fn accepts_supported_images_and_signatures() {
        let root = Workspace::new("deepin-ports-validate", "images");

        let img = write(&root, "image.img", b"raw disk");
        assert_eq!(check_image(&img).unwrap().size, 8);

        let xz = write(&root, "image.tar.xz", &[0xFD, b'7', b'z', b'X', b'Z', 0, 1]);
        check_image(&xz).unwrap();
        let gz = write(&root, "image.tgz", &[0x1F, 0x8B, 8, 0]);
        check_image(&gz).unwrap();

        let mut ext4 = vec![0u8; 0x43A];
        ext4[0x438..0x43A].copy_from_slice(&[0x53, 0xEF]);
        check_image(&write(&root, "image.root.ext4", &ext4)).unwrap();

        let mut iso = vec![0u8; 0x8006];
        iso[0x8000] = 0x01;
        iso[0x8001..0x8006].copy_from_slice(b"CD001");
        check_image(&write(&root, "image.iso", &iso)).unwrap();

        let mut fat32 = vec![0u8; 0x5A];
        fat32[0x52..0x5A].copy_from_slice(b"FAT32   ");
        check_image(&write(&root, "image.efi.fat32", &fat32)).unwrap();
    }

    #[test]
    fn rejects_invalid_images() {
        let root = Workspace::new("deepin-ports-validate", "bad-images");

        let cases = [
            ("image.tar.xz", b"not xz".as_slice(), Format::Xz),
            ("image.tar.gz", b"not gzip".as_slice(), Format::Gzip),
            ("image.iso", b"not iso".as_slice(), Format::Iso9660),
            ("image.root.ext4", b"not ext4".as_slice(), Format::Ext4),
            ("image.efi.fat32", b"not fat".as_slice(), Format::Fat32),
        ];
        for (name, contents, format) in cases {
            let path = write(&root, name, contents);
            assert!(
                matches!(
                    check_image(&path),
                    Err(Error::InvalidContent { format: actual, .. }) if actual == format
                ),
                "{name}"
            );
        }

        let unsupported = write(&root, "image.txt", b"text");
        assert!(matches!(
            check_image(&unsupported),
            Err(Error::UnsupportedFormat { .. })
        ));
        assert!(matches!(
            check_image(&root.join("missing.img")),
            Err(Error::Io(_))
        ));
        let empty = write(&root, "empty.img", b"");
        assert!(matches!(check_image(&empty), Err(Error::Empty { .. })));
    }

    #[test]
    fn checks_extra_files() {
        let root = Workspace::new("deepin-ports-validate", "extras");

        let loader = write(&root, "spl.bin", b"loader bytes");
        let artifact = extra_artifact(Role::Loader, &loader).unwrap();
        assert_eq!(artifact.role, Role::Loader);
        assert_eq!(artifact.size, 12);

        let wrong = write(&root, "spl.img", b"loader bytes");
        assert!(matches!(
            extra_artifact(Role::Loader, &wrong),
            Err(Error::UnsupportedExtraFormat { .. })
        ));

        let empty = write(&root, "empty.bin", b"");
        assert!(matches!(
            extra_artifact(Role::Loader, &empty),
            Err(Error::Empty { .. })
        ));

        let fit = write(&root, "u-boot.itb", &[0xD0, 0x0D, 0xFE, 0xED, 0]);
        extra_artifact(Role::Uboot, &fit).unwrap();
        let bad_fit = write(&root, "bad.itb", b"not fit");
        assert!(matches!(
            extra_artifact(Role::Uboot, &bad_fit),
            Err(Error::InvalidContent {
                format: Format::Fit,
                ..
            })
        ));
    }
}

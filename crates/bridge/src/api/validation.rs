use std::path::Path;

use shared::catalog::{Artifact, FlashVia, Role};
use shared::flash::validate;

use crate::api::catalog::{ArtifactRoleDto, FlashViaDto};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FileCheckDto {
    Valid,
    UnsupportedFormat,
    Unreadable,
    Empty,
    InvalidContent,
}

impl From<validate::Error> for FileCheckDto {
    fn from(error: validate::Error) -> Self {
        match error {
            validate::Error::UnsupportedFormat { .. }
            | validate::Error::UnsupportedRoleFormat { .. } => Self::UnsupportedFormat,
            validate::Error::Io(_) | validate::Error::NotAFile { .. } => Self::Unreadable,
            validate::Error::Empty { .. } => Self::Empty,
            validate::Error::InvalidContent { .. } => Self::InvalidContent,
        }
    }
}

pub fn check_package_file(path: String, via: FlashViaDto) -> FileCheckDto {
    match validate::selection::check_package(Path::new(&path), Some(FlashVia::from(via))) {
        Ok(_) => FileCheckDto::Valid,
        Err(error) => FileCheckDto::from(error),
    }
}

pub fn check_role_file(path: String, role: ArtifactRoleDto) -> FileCheckDto {
    match Artifact::from_file(Role::from(role), Path::new(&path)) {
        Ok(_) => FileCheckDto::Valid,
        Err(error) => FileCheckDto::from(error),
    }
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicUsize, Ordering};

    use super::*;

    static NEXT_DIR_ID: AtomicUsize = AtomicUsize::new(0);

    struct TempDir(PathBuf);

    impl TempDir {
        fn new(label: &str) -> Self {
            let id = NEXT_DIR_ID.fetch_add(1, Ordering::Relaxed);
            let path = std::env::temp_dir()
                .join(format!("bridge-validate-{label}-{}-{id}", std::process::id()));
            let _ = std::fs::remove_dir_all(&path);
            std::fs::create_dir_all(&path).unwrap();
            Self(path)
        }
    }

    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn maps_core_validation_errors_to_picker_results() {
        let path = || Path::new("image.tar.xz").to_path_buf();
        assert_eq!(
            FileCheckDto::from(validate::Error::UnsupportedFormat { path: path() }),
            FileCheckDto::UnsupportedFormat
        );
        assert_eq!(
            FileCheckDto::from(validate::Error::UnsupportedRoleFormat {
                role: Role::Uboot,
                path: path(),
            }),
            FileCheckDto::UnsupportedFormat
        );
        assert_eq!(
            FileCheckDto::from(validate::Error::NotAFile { path: path() }),
            FileCheckDto::Unreadable
        );
        assert_eq!(
            FileCheckDto::from(validate::Error::Empty { path: path() }),
            FileCheckDto::Empty
        );
        assert_eq!(
            FileCheckDto::from(validate::Error::InvalidContent {
                path: path(),
                format: validate::content::Format::Iso9660,
            }),
            FileCheckDto::InvalidContent
        );
    }

    #[test]
    fn checks_package_formats_and_rejects_mismatched_or_invalid_files() {
        let dir = TempDir::new("pkg");

        let disk_tar = crate::testutils::write_tar(&dir.0, "disk.tar", &[("image.img", b"disk")]);
        assert_eq!(
            check_package_file(disk_tar.to_string_lossy().into_owned(), FlashViaDto::DdWhole),
            FileCheckDto::Valid
        );
        assert_eq!(
            check_package_file(
                disk_tar.to_string_lossy().into_owned(),
                FlashViaDto::DdBootRoot
            ),
            FileCheckDto::Valid
        );
        assert_eq!(
            check_package_file(
                disk_tar.to_string_lossy().into_owned(),
                FlashViaDto::IsoWrite
            ),
            FileCheckDto::UnsupportedFormat
        );

        let corrupt_tar = dir.0.join("corrupt.tar");
        std::fs::write(&corrupt_tar, vec![0xAAu8; 1024]).unwrap();
        assert_eq!(
            check_package_file(
                corrupt_tar.to_string_lossy().into_owned(),
                FlashViaDto::DdWhole
            ),
            FileCheckDto::InvalidContent
        );

        let raw_img = dir.0.join("disk.img");
        std::fs::write(&raw_img, b"raw").unwrap();
        assert_eq!(
            check_package_file(raw_img.to_string_lossy().into_owned(), FlashViaDto::DdWhole),
            FileCheckDto::UnsupportedFormat
        );

        let invalid_iso = dir.0.join("bad.iso");
        std::fs::write(&invalid_iso, b"not iso").unwrap();
        assert_eq!(
            check_package_file(
                invalid_iso.to_string_lossy().into_owned(),
                FlashViaDto::IsoWrite
            ),
            FileCheckDto::InvalidContent
        );

        let mut iso = vec![0u8; 0x8006];
        iso[0x8000] = 0x01;
        iso[0x8001..0x8006].copy_from_slice(b"CD001");
        let valid_iso = dir.0.join("valid.iso");
        std::fs::write(&valid_iso, &iso).unwrap();
        assert_eq!(
            check_package_file(
                valid_iso.to_string_lossy().into_owned(),
                FlashViaDto::IsoWrite
            ),
            FileCheckDto::Valid
        );
    }
}

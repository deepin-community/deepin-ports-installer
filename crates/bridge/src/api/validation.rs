use std::path::Path;

use shared::catalog::Role;
use shared::flash::validate::{self, selection};

use crate::api::catalog::ExtraRoleDto;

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
            | validate::Error::UnsupportedExtraFormat { .. } => Self::UnsupportedFormat,
            validate::Error::Io(_) | validate::Error::NotAFile { .. } => Self::Unreadable,
            validate::Error::Empty { .. } => Self::Empty,
            validate::Error::InvalidContent { .. } => Self::InvalidContent,
        }
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn image_file_extensions() -> Vec<String> {
    validate::name::image_extensions()
}

pub fn check_file(path: String, role: Option<ExtraRoleDto>) -> FileCheckDto {
    let path = Path::new(&path);
    let result = match role {
        None => selection::check_image(path).map(|_| ()),
        Some(role) => selection::extra_artifact(Role::from(role), path).map(|_| ()),
    };

    match result {
        Ok(()) => FileCheckDto::Valid,
        Err(error) => FileCheckDto::from(error),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_core_validation_errors_to_picker_results() {
        let path = || Path::new("image.img").to_path_buf();
        assert_eq!(
            FileCheckDto::from(validate::Error::UnsupportedFormat { path: path() }),
            FileCheckDto::UnsupportedFormat
        );
        assert_eq!(
            FileCheckDto::from(validate::Error::UnsupportedExtraFormat {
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
}

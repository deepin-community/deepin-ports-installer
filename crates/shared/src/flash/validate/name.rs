//! Filename and extension compatibility checks.

use std::path::Path;

use crate::archive::Archive;
use crate::catalog::Role;

pub fn image_extensions() -> Vec<String> {
    let mut extensions = Vec::new();
    for role in Role::ALL.iter().filter(|role| !role.is_extra()) {
        for &extension in role.extensions() {
            push_extension(&mut extensions, extension);
        }
    }
    for &extension in &crate::archive::EXTENSIONS {
        push_extension(&mut extensions, extension);
    }
    extensions
}

pub fn image_supported(path: &Path) -> bool {
    Archive::new(path).is_some()
        || path
            .file_name()
            .and_then(|name| name.to_str())
            .and_then(Role::from_file_name)
            .is_some()
}

pub fn extra_supported(role: Role, path: &Path) -> bool {
    role.matches_path(path)
}

fn push_extension(extensions: &mut Vec<String>, extension: &str) {
    if !extensions.iter().any(|existing| existing == extension) {
        extensions.push(extension.to_owned());
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lists_unique_image_extensions() {
        let extensions = image_extensions();
        for expected in ["img", "iso", "tar.xz", "tar"] {
            assert!(extensions.iter().any(|extension| extension == expected));
        }

        let mut deduped = extensions.clone();
        deduped.sort();
        deduped.dedup();
        assert_eq!(extensions.len(), deduped.len());
    }

    #[test]
    fn matches_image_and_extra_names() {
        for name in [
            "image.img",
            "image.iso",
            "image.root.ext4",
            "image.efi.fat32",
            "image.tar.xz",
            "image.tgz",
        ] {
            assert!(image_supported(Path::new(name)), "{name}");
        }
        for name in ["image.txt", "README.md", "image.sha256sum"] {
            assert!(!image_supported(Path::new(name)), "{name}");
        }

        assert!(extra_supported(Role::Uboot, Path::new("u-boot.itb")));
        assert!(extra_supported(Role::Uboot, Path::new("u-boot.bin")));
        assert!(!extra_supported(Role::Uboot, Path::new("u-boot.img")));
        assert!(extra_supported(Role::Opensbi, Path::new("fw_dynamic.itb")));
        assert!(extra_supported(Role::Loader, Path::new("spl.bin")));
        assert!(!extra_supported(Role::Loader, Path::new("spl.img")));
    }
}

//! Fixed-size header probes for known flash file formats.

use std::fmt;
use std::io::{Read, Seek, SeekFrom};
use std::path::Path;

use crate::archive::{Archive, Compression};
use crate::catalog::Role;

use super::Error;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Format {
    Xz,
    Gzip,
    Iso9660,
    Ext4,
    Fat32,
    Fit,
}

impl fmt::Display for Format {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::Xz => "XZ archive",
            Self::Gzip => "GZIP archive",
            Self::Iso9660 => "ISO 9660 image",
            Self::Ext4 => "ext4 filesystem image",
            Self::Fat32 => "FAT32 filesystem image",
            Self::Fit => "FIT image",
        })
    }
}

pub fn image_format(path: &Path) -> Option<Format> {
    if let Some(archive) = Archive::new(path) {
        return match archive.compression() {
            Compression::Xz => Some(Format::Xz),
            Compression::Gzip => Some(Format::Gzip),
            Compression::Tar => None,
        };
    }

    let role = path
        .file_name()
        .and_then(|name| name.to_str())
        .and_then(Role::from_file_name)?;
    match role {
        Role::Iso => Some(Format::Iso9660),
        Role::Boot | Role::Root => Some(Format::Ext4),
        Role::Efi => Some(Format::Fat32),
        _ => None,
    }
}

pub fn extra_format(role: Role, path: &Path) -> Option<Format> {
    let is_itb = path
        .file_name()
        .and_then(|name| name.to_str())
        .is_some_and(|name| crate::fsx::has_extension(name, "itb"));
    if is_itb && matches!(role, Role::Uboot | Role::Opensbi) {
        Some(Format::Fit)
    } else {
        None
    }
}

pub fn verify(path: &Path, format: Format) -> Result<(), Error> {
    let (offset, magic): (u64, &[u8]) = match format {
        Format::Xz => (0, &[0xFD, b'7', b'z', b'X', b'Z', 0x00]),
        Format::Gzip => (0, &[0x1F, 0x8B]),
        Format::Iso9660 => (0x8000, &[0x01, b'C', b'D', b'0', b'0', b'1']),
        Format::Ext4 => (0x438, &[0x53, 0xEF]),
        Format::Fat32 => (0x52, b"FAT32   "),
        Format::Fit => (0, &[0xD0, 0x0D, 0xFE, 0xED]),
    };

    let mut buffer = vec![0u8; magic.len()];
    let read = read_at(path, offset, &mut buffer)?;
    if read == magic.len() && buffer == magic {
        Ok(())
    } else {
        Err(Error::InvalidContent {
            path: path.to_path_buf(),
            format,
        })
    }
}

fn read_at(path: &Path, offset: u64, buffer: &mut [u8]) -> Result<usize, Error> {
    let mut file = crate::fsx::open(path)?;
    file.seek(SeekFrom::Start(offset))
        .map_err(|source| crate::fsx::Error::read(path, source))?;

    let mut filled = 0;
    while filled < buffer.len() {
        match file.read(&mut buffer[filled..]) {
            Ok(0) => break,
            Ok(read) => filled += read,
            Err(err) if err.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(source) => return Err(crate::fsx::Error::read(path, source).into()),
        }
    }
    Ok(filled)
}

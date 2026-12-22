//! Fixed-size header probes for known flash file formats.

use std::fmt;
use std::io::{Read, Seek, SeekFrom};
use std::path::Path;

use crate::archive::{self, Archive, Compression};
use crate::catalog::Role;

use super::Error;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Format {
    Tar,
    Xz,
    Gzip,
    Iso9660,
    Ext4,
    Fat32,
    Fit,
}

impl Format {
    pub fn for_package(path: &Path) -> Option<Self> {
        if let Some(archive) = Archive::new(path) {
            return Some(match archive.compression() {
                Compression::Xz => Self::Xz,
                Compression::Gzip => Self::Gzip,
                Compression::Tar => Self::Tar,
            });
        }

        Role::Iso.matches_path(path).then_some(Self::Iso9660)
    }

    pub fn for_role(role: Role, path: &Path) -> Option<Self> {
        match role {
            Role::Iso => Some(Self::Iso9660),
            Role::Boot | Role::Root => Some(Self::Ext4),
            Role::Efi => Some(Self::Fat32),
            Role::Uboot | Role::Opensbi => {
                let is_itb = path
                    .file_name()
                    .and_then(|name| name.to_str())
                    .is_some_and(|name| crate::fsx::has_extension(name, "itb"));
                is_itb.then_some(Self::Fit)
            }
            Role::Loader
            | Role::Bootinfo
            | Role::Fsbl
            | Role::Env
            | Role::Boot0
            | Role::Idbloader
            | Role::Disk => None,
        }
    }

    pub fn verify(self, path: &Path) -> Result<(), Error> {
        if self == Self::Tar {
            let Some(archive) = Archive::new(path) else {
                return Err(Error::InvalidContent {
                    path: path.to_path_buf(),
                    format: Self::Tar,
                });
            };
            return archive.probe_tar_header().map_err(|err| match err {
                archive::Error::Io(io) => Error::Io(io),
                _ => Error::InvalidContent {
                    path: path.to_path_buf(),
                    format: Self::Tar,
                },
            });
        }

        let (offset, magic): (u64, &[u8]) = match self {
            Self::Tar => unreachable!(),
            Self::Xz => (0, &[0xFD, b'7', b'z', b'X', b'Z', 0x00]),
            Self::Gzip => (0, &[0x1F, 0x8B]),
            Self::Iso9660 => (0x8000, &[0x01, b'C', b'D', b'0', b'0', b'1']),
            Self::Ext4 => (0x438, &[0x53, 0xEF]),
            Self::Fat32 => (0x52, b"FAT32   "),
            Self::Fit => (0, &[0xD0, 0x0D, 0xFE, 0xED]),
        };

        let mut buffer = vec![0u8; magic.len()];
        let read = read_at(path, offset, &mut buffer)?;
        if read == magic.len() && buffer == magic {
            Ok(())
        } else {
            Err(Error::InvalidContent {
                path: path.to_path_buf(),
                format: self,
            })
        }
    }
}

impl fmt::Display for Format {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(match self {
            Self::Tar => "TAR archive",
            Self::Xz => "XZ archive",
            Self::Gzip => "GZIP archive",
            Self::Iso9660 => "ISO 9660 image",
            Self::Ext4 => "ext4 filesystem image",
            Self::Fat32 => "FAT32 filesystem image",
            Self::Fit => "FIT image",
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

//! macOS block-device validation, unmount, `authopen` fd acquisition, and sync helpers.

mod authopen;
mod diskutil;

use std::fs::{File, OpenOptions};
use std::io::{self, SeekFrom};
use std::os::fd::AsRawFd;
use std::os::unix::fs::{FileTypeExt, MetadataExt};
use std::path::{Path, PathBuf};

use shared::fsx;

use super::RawIo;
use super::aligned::SectorAlignedDisk;
use crate::Error;

const DKIOCGETBLOCKSIZE: libc::c_ulong = 0x4004_6418;
const DKIOCGETBLOCKCOUNT: libc::c_ulong = 0x4008_6419;
const DKIOCSYNCHRONIZECACHE: libc::c_ulong = 0x2000_6416;
const DEFAULT_SECTOR_SIZE: u64 = 512;

#[derive(Default)]
pub(super) struct Guard {
    is_raw_disk: bool,
}

#[derive(Clone, Copy)]
struct RawDisk {
    bytes: u64,
    sector_align: u64,
}

pub(in crate::driver) struct Target {
    file: File,
    raw_disk: Option<RawDisk>,
}

impl Target {
    pub(in crate::driver) fn open(path: &Path, read: bool) -> Result<Self, Error> {
        let meta =
            std::fs::symlink_metadata(path).map_err(|source| fsx::Error::write(path, source))?;

        if meta.file_type().is_symlink() {
            return Err(Error::InvalidPlan(format!(
                "refusing to write to symlink `{}`",
                path.display()
            )));
        }

        if meta.file_type().is_block_device() || meta.file_type().is_char_device() {
            return open_raw_disk(path);
        }

        if !meta.file_type().is_file() {
            return Err(Error::InvalidPlan(format!(
                "unsupported target file type for `{}`",
                path.display()
            )));
        }

        let file = OpenOptions::new()
            .read(read)
            .write(true)
            .open(path)
            .map_err(|source| fsx::Error::write(path, source))?;
        Ok(Self {
            file,
            raw_disk: None,
        })
    }

    pub(in crate::driver) fn size_bytes(&mut self, path: &Path) -> Result<u64, Error> {
        use std::io::Seek;

        match self.raw_disk {
            Some(disk) => Ok(disk.bytes),
            None => self
                .file
                .seek(SeekFrom::End(0))
                .map_err(|source| fsx::Error::write(path, source).into()),
        }
    }

    pub(in crate::driver) fn with_io<T>(
        &mut self,
        path: &Path,
        f: impl FnOnce(&mut dyn RawIo) -> Result<T, Error>,
    ) -> Result<T, Error> {
        if let Some(disk) = self.raw_disk {
            let mut aligned = SectorAlignedDisk::new(&mut self.file, disk.bytes, disk.sector_align);
            let outcome = f(&mut aligned)?;
            aligned
                .flush_sector()
                .map_err(|source| fsx::Error::write(path, source))?;
            Ok(outcome)
        } else {
            f(&mut self.file)
        }
    }

    pub(super) fn into_parts(self) -> (File, Option<u64>, Guard) {
        (
            self.file,
            self.raw_disk.map(|d| d.sector_align),
            Guard {
                is_raw_disk: self.raw_disk.is_some(),
            },
        )
    }
}

pub(super) fn finish(file: File, guard: Guard, path: &Path) -> Result<(), Error> {
    if !guard.is_raw_disk {
        file.sync_all()
            .map_err(|source| fsx::Error::write(path, source))?;
        drop(file);
        return Ok(());
    }

    flush_raw_disk(&file).map_err(|source| fsx::Error::write(path, source))?;
    drop(file);
    Ok(())
}

fn open_raw_disk(path: &Path) -> Result<Target, Error> {
    let canonical =
        std::fs::canonicalize(path).map_err(|source| fsx::Error::write(path, source))?;
    let Some(disk_id) = parse_whole_disk_id(&canonical) else {
        return Err(Error::InvalidPlan(format!(
            "target `{}` must be a whole disk device such as /dev/diskN",
            path.display()
        )));
    };

    let block_path = PathBuf::from(format!("/dev/{disk_id}"));
    let raw_path = PathBuf::from(format!(
        "/dev/rdisk{disk_id_num}",
        disk_id_num = &disk_id[4..]
    ));

    let block_meta = std::fs::symlink_metadata(&block_path)
        .map_err(|source| fsx::Error::write(&block_path, source))?;
    if !block_meta.file_type().is_block_device() {
        return Err(Error::InvalidPlan(format!(
            "`{}` is not a block device",
            block_path.display()
        )));
    }

    let raw_meta = std::fs::symlink_metadata(&raw_path)
        .map_err(|source| fsx::Error::write(&raw_path, source))?;
    if !raw_meta.file_type().is_char_device() {
        return Err(Error::InvalidPlan(format!(
            "`{}` is not a raw character device",
            raw_path.display()
        )));
    }
    let expected_rdev = raw_meta.rdev();

    let fallback_geom = diskutil::validate_writable_disk(&disk_id)?;
    diskutil::unmount_disk(&disk_id)?;

    // SAFETY: `geteuid` has no preconditions and cannot fail.
    let file = if unsafe { libc::geteuid() } == 0 {
        OpenOptions::new()
            .read(true)
            .write(true)
            .open(&raw_path)
            .map_err(|source| fsx::Error::write(path, source))?
    } else {
        authopen::open_rdwr(&raw_path).map_err(|source| fsx::Error::write(path, source))?
    };

    // Post-open `fstat` verification guards against device-node swapping/TOCTOU.
    let fd_meta = file
        .metadata()
        .map_err(|source| fsx::Error::write(path, source))?;
    if !fd_meta.file_type().is_char_device() || fd_meta.rdev() != expected_rdev {
        return Err(Error::InvalidPlan(format!(
            "opened descriptor for `{}` does not match expected raw device",
            raw_path.display()
        )));
    }

    lock_exclusive(&file).map_err(|source| fsx::Error::write(path, source))?;

    let sector_align = query_block_size(&file)
        .ok()
        .or(fallback_geom.block_size)
        .filter(|&n| n > 0)
        .unwrap_or(DEFAULT_SECTOR_SIZE);

    let bytes = query_block_count(&file)
        .ok()
        .and_then(|blocks| blocks.checked_mul(sector_align))
        .or(fallback_geom.size_bytes)
        .filter(|&n| n > 0)
        .ok_or_else(|| {
            fsx::Error::write(
                path,
                io::Error::other("could not determine target disk size in bytes"),
            )
        })?;

    Ok(Target {
        file,
        raw_disk: Some(RawDisk {
            bytes,
            sector_align,
        }),
    })
}

fn parse_whole_disk_id(path: &Path) -> Option<String> {
    let raw = path.to_str()?;
    let suffix = raw
        .strip_prefix("/dev/rdisk")
        .or_else(|| raw.strip_prefix("/dev/disk"))?;
    if suffix.is_empty() || !suffix.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    Some(format!("disk{suffix}"))
}

fn lock_exclusive(file: &File) -> io::Result<()> {
    // SAFETY: `file` owns a valid open descriptor.
    let rc = unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) };
    if rc == 0 {
        return Ok(());
    }
    let err = io::Error::last_os_error();
    match err.raw_os_error() {
        Some(libc::EWOULDBLOCK) => Err(io::Error::from_raw_os_error(libc::EBUSY)),
        Some(libc::ENOTSUP | libc::EOPNOTSUPP) => Ok(()),
        _ => Err(err),
    }
}

fn query_block_size(file: &File) -> io::Result<u64> {
    let mut block_size: u32 = 0;
    // SAFETY: `DKIOCGETBLOCKSIZE` writes a `uint32_t` into `block_size`.
    let rc = unsafe { libc::ioctl(file.as_raw_fd(), DKIOCGETBLOCKSIZE, &raw mut block_size) };
    if rc < 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(u64::from(block_size))
    }
}

fn query_block_count(file: &File) -> io::Result<u64> {
    let mut block_count: u64 = 0;
    // SAFETY: `DKIOCGETBLOCKCOUNT` writes a `uint64_t` into `block_count`.
    let rc = unsafe { libc::ioctl(file.as_raw_fd(), DKIOCGETBLOCKCOUNT, &raw mut block_count) };
    if rc < 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(block_count)
    }
}

fn flush_raw_disk(file: &File) -> io::Result<()> {
    let fd = file.as_raw_fd();

    // SAFETY: `F_FULLFSYNC` asks macOS and the drive to flush volatile write caches.
    if unsafe { libc::fcntl(fd, libc::F_FULLFSYNC) } == 0 {
        return Ok(());
    }
    let err = io::Error::last_os_error();
    if !is_unsupported_sync(&err) {
        return Err(err);
    }

    // SAFETY: `DKIOCSYNCHRONIZECACHE` takes no argument pointer.
    if unsafe { libc::ioctl(fd, DKIOCSYNCHRONIZECACHE) } == 0 {
        return Ok(());
    }
    let err = io::Error::last_os_error();
    if !is_unsupported_sync(&err) {
        return Err(err);
    }

    // SAFETY: valid open fd.
    if unsafe { libc::fsync(fd) } == 0 {
        return Ok(());
    }
    let err = io::Error::last_os_error();
    if is_unsupported_sync(&err) {
        Ok(())
    } else {
        Err(err)
    }
}

fn is_unsupported_sync(err: &io::Error) -> bool {
    matches!(
        err.raw_os_error(),
        Some(libc::ENOTTY | libc::ENOTSUP | libc::EINVAL)
    )
}

#[cfg(test)]
mod tests {
    use std::os::unix::fs::symlink;

    use super::*;
    use crate::testutils::TestDir;

    #[test]
    fn accepts_only_whole_disk_paths() {
        assert_eq!(
            parse_whole_disk_id(Path::new("/dev/disk4")),
            Some("disk4".to_owned())
        );
        assert_eq!(
            parse_whole_disk_id(Path::new("/dev/rdisk12")),
            Some("disk12".to_owned())
        );
        for invalid in [
            "/dev/disk4s1",
            "/dev/rdisk4s1",
            "/dev/disk",
            "/dev/rdisk",
            "/dev/disk4a",
            "/dev/null",
            "disk4",
            "/tmp/disk4",
        ] {
            assert_eq!(
                parse_whole_disk_id(Path::new(invalid)),
                None,
                "{invalid} should be rejected"
            );
        }
    }

    #[test]
    fn rejects_symlink_targets_and_writes_regular_files() {
        let dir = TestDir::new("block-macos", "regular-and-symlink");
        let file_path = dir.join("disk.img");
        let link_path = dir.join("disk.link");
        std::fs::write(&file_path, b"hello-world").unwrap();
        symlink(&file_path, &link_path).unwrap();

        assert!(matches!(
            Target::open(&link_path, false),
            Err(Error::InvalidPlan(_))
        ));

        let mut target = Target::open(&file_path, true).unwrap();
        assert_eq!(target.size_bytes(&file_path).unwrap(), 11);
        target
            .with_io(&file_path, |rw| {
                rw.seek(SeekFrom::Start(0))
                    .and_then(|_| rw.write_all(b"HELLO"))
                    .map_err(|source| fsx::Error::write(&file_path, source).into())
            })
            .unwrap();
        let (std_file, align, guard) = target.into_parts();
        assert_eq!(align, None);
        finish(std_file, guard, &file_path).unwrap();
        assert_eq!(std::fs::read(&file_path).unwrap(), b"HELLO-world");
    }
}

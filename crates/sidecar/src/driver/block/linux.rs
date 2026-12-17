//! Linux block-device preparation, exclusive open, and teardown helpers.

use std::collections::HashSet;
use std::ffi::{CString, OsString};
use std::fs::{self, File, Metadata, OpenOptions};
use std::io::{self, SeekFrom};
use std::os::fd::AsRawFd;
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::os::unix::fs::{FileTypeExt, MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::time::Duration;

use shared::fsx;

use super::RawIo;
use crate::Error;

const BLKRRPART: libc::Ioctl = 0x125f;
const RETRY_ATTEMPTS: usize = 5;
const RETRY_DELAY: Duration = Duration::from_millis(100);

#[derive(Default)]
pub(super) struct Guard(bool);

pub(in crate::driver) struct Target {
    file: File,
    is_block: bool,
}

impl Target {
    pub(in crate::driver) fn open(path: &Path, read: bool) -> Result<Self, Error> {
        let meta = fs::metadata(path).map_err(|source| fsx::Error::write(path, source))?;

        if meta.file_type().is_block_device() {
            let file = open_block_device(path, read, &meta)?;
            return Ok(Self {
                file,
                is_block: true,
            });
        }

        let file = OpenOptions::new()
            .read(read)
            .write(true)
            .open(path)
            .map_err(|source| fsx::Error::write(path, source))?;
        Ok(Self {
            file,
            is_block: false,
        })
    }

    pub(in crate::driver) fn size_bytes(&mut self, path: &Path) -> Result<u64, Error> {
        use std::io::Seek;

        self.file
            .seek(SeekFrom::End(0))
            .map_err(|source| fsx::Error::write(path, source).into())
    }

    pub(in crate::driver) fn with_io<T>(
        &mut self,
        _path: &Path,
        f: impl FnOnce(&mut dyn RawIo) -> Result<T, Error>,
    ) -> Result<T, Error> {
        f(&mut self.file)
    }

    pub(super) fn into_parts(self) -> (File, Option<u64>, Guard) {
        (self.file, None, Guard(self.is_block))
    }
}

pub(super) fn finish(file: File, guard: Guard, path: &Path) -> Result<(), Error> {
    file.sync_all()
        .map_err(|source| fsx::Error::write(path, source))?;
    if guard.0 {
        unsafe {
            libc::ioctl(file.as_raw_fd(), BLKRRPART);
        }
    }
    drop(file);
    Ok(())
}

fn open_block_device(path: &Path, read: bool, meta: &Metadata) -> Result<File, Error> {
    let rdev = meta.rdev();
    let target_devs = collect_disk_devs(libc::major(rdev), libc::minor(rdev));

    let mountpoints = collect_target_mountpoints(&target_devs).map_err(Error::Io)?;
    disable_target_swaps(&target_devs, &mountpoints).map_err(Error::Io)?;
    unmount_target_mountpoints(mountpoints).map_err(Error::Io)?;

    open_exclusive_with_retry(path, read).map_err(|source| fsx::Error::write(path, source).into())
}

fn collect_disk_devs(major: u32, minor: u32) -> HashSet<(u32, u32)> {
    let mut devs = HashSet::from([(major, minor)]);
    let sys_dir = PathBuf::from(format!("/sys/dev/block/{major}:{minor}"));
    let Ok(entries) = fs::read_dir(sys_dir) else {
        return devs;
    };

    for entry in entries.flatten() {
        let sub_dir = entry.path();
        if !sub_dir.join("partition").exists() {
            continue;
        }
        if let Ok(raw_dev) = fs::read_to_string(sub_dir.join("dev"))
            && let Some(pair) = parse_major_minor(raw_dev.trim())
        {
            devs.insert(pair);
        }
    }
    devs
}

fn parse_major_minor(raw: &str) -> Option<(u32, u32)> {
    let (maj, min) = raw.split_once(':')?;
    Some((maj.parse().ok()?, min.parse().ok()?))
}

fn block_rdev(path: &Path) -> Option<(u32, u32)> {
    let meta = fs::metadata(path).ok()?;
    if !meta.file_type().is_block_device() {
        return None;
    }
    let rdev = meta.rdev();
    Some((libc::major(rdev), libc::minor(rdev)))
}

fn collect_target_mountpoints(target_devs: &HashSet<(u32, u32)>) -> io::Result<Vec<PathBuf>> {
    let content = fs::read_to_string("/proc/self/mountinfo")?;
    let mut mountpoints = Vec::new();

    for line in content.lines() {
        let Some(entry) = parse_mountinfo_line(line) else {
            continue;
        };
        let matches_dev = target_devs.contains(&entry.dev)
            || block_rdev(&entry.source).is_some_and(|dev| target_devs.contains(&dev));
        if matches_dev {
            mountpoints.push(entry.mount_point);
        }
    }

    sort_mountpoints_for_unmount(&mut mountpoints);
    Ok(mountpoints)
}

fn disable_target_swaps(
    target_devs: &HashSet<(u32, u32)>,
    mountpoints: &[PathBuf],
) -> io::Result<()> {
    let content = match fs::read_to_string("/proc/swaps") {
        Ok(content) => content,
        Err(err) if err.kind() == io::ErrorKind::NotFound => return Ok(()),
        Err(err) => return Err(err),
    };

    for swap_path in parse_swaps(&content) {
        let matches_block = block_rdev(&swap_path).is_some_and(|dev| target_devs.contains(&dev));
        let matches_file = fs::metadata(&swap_path)
            .ok()
            .map(|meta| {
                let st_dev = meta.dev();
                target_devs.contains(&(libc::major(st_dev), libc::minor(st_dev)))
            })
            .unwrap_or(false)
            || mountpoints.iter().any(|mp| swap_path.starts_with(mp));

        if matches_block || matches_file {
            let c_path = path_to_cstring(&swap_path)?;
            retry_ebusy(|| {
                let rc = unsafe { libc::swapoff(c_path.as_ptr()) };
                if rc == 0 {
                    Ok(())
                } else {
                    Err(io::Error::last_os_error())
                }
            })
            .or_else(ignore_not_mounted)
            .map_err(|err| {
                io::Error::new(
                    err.kind(),
                    format!("failed to disable swap `{}`: {err}", swap_path.display()),
                )
            })?;
        }
    }

    Ok(())
}

fn unmount_target_mountpoints(mountpoints: Vec<PathBuf>) -> io::Result<()> {
    for mountpoint in mountpoints {
        let c_path = path_to_cstring(&mountpoint)?;
        retry_ebusy(|| {
            let rc = unsafe { libc::umount2(c_path.as_ptr(), 0) };
            if rc == 0 {
                Ok(())
            } else {
                Err(io::Error::last_os_error())
            }
        })
        .or_else(ignore_not_mounted)
        .map_err(|err| {
            io::Error::new(
                err.kind(),
                format!("failed to unmount `{}`: {err}", mountpoint.display()),
            )
        })?;
    }
    Ok(())
}

fn open_exclusive_with_retry(path: &Path, read: bool) -> io::Result<File> {
    retry_ebusy(|| {
        OpenOptions::new()
            .read(read)
            .write(true)
            .custom_flags(libc::O_EXCL)
            .open(path)
    })
}

fn retry_ebusy<T>(mut op: impl FnMut() -> io::Result<T>) -> io::Result<T> {
    for attempt in 0..RETRY_ATTEMPTS {
        match op() {
            Ok(value) => return Ok(value),
            Err(err) if err.raw_os_error() == Some(libc::EBUSY) && attempt + 1 < RETRY_ATTEMPTS => {
                std::thread::sleep(RETRY_DELAY);
            }
            Err(err) => return Err(err),
        }
    }
    unreachable!("RETRY_ATTEMPTS > 0")
}

fn ignore_not_mounted(err: io::Error) -> io::Result<()> {
    if matches!(err.raw_os_error(), Some(libc::EINVAL | libc::ENOENT)) {
        Ok(())
    } else {
        Err(err)
    }
}

fn path_to_cstring(path: &Path) -> io::Result<CString> {
    CString::new(path.as_os_str().as_bytes())
        .map_err(|err| io::Error::new(io::ErrorKind::InvalidInput, err))
}

#[derive(Debug, PartialEq, Eq)]
struct MountInfoEntry {
    dev: (u32, u32),
    mount_point: PathBuf,
    source: PathBuf,
}

fn parse_mountinfo_line(line: &str) -> Option<MountInfoEntry> {
    let (lhs, rhs) = line.split_once(" - ")?;
    let mut lhs_fields = lhs.split(' ');
    let _mount_id = lhs_fields.next()?;
    let _parent_id = lhs_fields.next()?;
    let dev = parse_major_minor(lhs_fields.next()?)?;
    let _root = lhs_fields.next()?;
    let mount_point = unescape_proc_path(lhs_fields.next()?);

    let mut rhs_fields = rhs.split(' ');
    let _fs_type = rhs_fields.next()?;
    let source = unescape_proc_path(rhs_fields.next()?);

    Some(MountInfoEntry {
        dev,
        mount_point,
        source,
    })
}

fn parse_swaps(content: &str) -> Vec<PathBuf> {
    content
        .lines()
        .skip(1)
        .filter_map(|line| line.split_whitespace().next())
        .map(unescape_proc_path)
        .collect()
}

fn sort_mountpoints_for_unmount(mountpoints: &mut [PathBuf]) {
    // Reverse first so ties preserve reverse mountinfo order (stacked mounts unmount cleanly).
    mountpoints.reverse();
    mountpoints.sort_by_key(|p| std::cmp::Reverse(p.components().count()));
}

fn unescape_proc_path(raw: &str) -> PathBuf {
    let bytes = raw.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;

    while i < bytes.len() {
        if bytes[i] == b'\\'
            && i + 3 < bytes.len()
            && bytes[i + 1..i + 4]
                .iter()
                .all(|b| (b'0'..=b'7').contains(b))
        {
            let val =
                ((bytes[i + 1] - b'0') << 6) | ((bytes[i + 2] - b'0') << 3) | (bytes[i + 3] - b'0');
            out.push(val);
            i += 4;
        } else {
            out.push(bytes[i]);
            i += 1;
        }
    }

    PathBuf::from(OsString::from_vec(out))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_proc_mountinfo_and_swaps() {
        let ext4 = "120 43 8:17 / /media/leo/My\\040USB rw,nosuid - ext4 /dev/sdb1 rw";
        assert_eq!(
            parse_mountinfo_line(ext4),
            Some(MountInfoEntry {
                dev: (8, 17),
                mount_point: PathBuf::from("/media/leo/My USB"),
                source: PathBuf::from("/dev/sdb1"),
            })
        );

        let btrfs = "43 1 0:36 /@root / rw,noatime shared:1 - btrfs /dev/mapper/mirage rw,ssd";
        assert_eq!(
            parse_mountinfo_line(btrfs),
            Some(MountInfoEntry {
                dev: (0, 36),
                mount_point: PathBuf::from("/"),
                source: PathBuf::from("/dev/mapper/mirage"),
            })
        );

        let swaps = "Filename\t\tType\t\tSize\tUsed\tPriority\n/dev/sdb2                               partition\t1024\t0\t-2\n/media/usb\\040disk/swapfile            file\t\t512\t0\t-1\n";
        assert_eq!(
            parse_swaps(swaps),
            vec![
                PathBuf::from("/dev/sdb2"),
                PathBuf::from("/media/usb disk/swapfile"),
            ]
        );
    }

    #[test]
    fn sorts_mountpoints_deepest_and_latest_first() {
        let mut mountpoints = vec![
            PathBuf::from("/media/usb"),
            PathBuf::from("/media/usb/boot/efi"),
            PathBuf::from("/media/usb/boot"),
            PathBuf::from("/media/usb"),
        ];
        sort_mountpoints_for_unmount(&mut mountpoints);
        assert_eq!(
            mountpoints,
            vec![
                PathBuf::from("/media/usb/boot/efi"),
                PathBuf::from("/media/usb/boot"),
                PathBuf::from("/media/usb"),
                PathBuf::from("/media/usb"),
            ]
        );
    }
}

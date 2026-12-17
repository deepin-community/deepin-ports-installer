//! Windows physical drive locking, dismounting, sector alignment, and partition refresh helpers.

use std::ffi::{OsString, c_void};
use std::fs::{File, OpenOptions};
use std::io::{self, Seek, SeekFrom};
use std::mem::{size_of, zeroed};
use std::os::windows::ffi::OsStringExt;
use std::os::windows::fs::OpenOptionsExt;
use std::os::windows::io::AsRawHandle;
use std::path::Path;
use std::ptr::{null, null_mut};
use std::time::Duration;

use shared::fsx;
use windows_sys::Win32::Foundation::{
    ERROR_MORE_DATA, ERROR_NO_MORE_FILES, GetLastError, HANDLE, INVALID_HANDLE_VALUE, MAX_PATH,
};
use windows_sys::Win32::Storage::FileSystem::{
    FILE_SHARE_READ, FILE_SHARE_WRITE, FindFirstVolumeW, FindNextVolumeW, FindVolumeClose,
    IOCTL_VOLUME_GET_VOLUME_DISK_EXTENTS,
};
use windows_sys::Win32::System::IO::DeviceIoControl;
use windows_sys::Win32::System::Ioctl::{
    DISK_EXTENT, DISK_GEOMETRY_EX, FSCTL_DISMOUNT_VOLUME, FSCTL_LOCK_VOLUME,
    GET_LENGTH_INFORMATION, IOCTL_DISK_GET_DRIVE_GEOMETRY_EX, IOCTL_DISK_GET_LENGTH_INFO,
    IOCTL_DISK_UPDATE_PROPERTIES, IOCTL_STORAGE_GET_DEVICE_NUMBER, STORAGE_DEVICE_NUMBER,
    VOLUME_DISK_EXTENTS,
};

use super::RawIo;
use super::aligned::SectorAlignedDisk;
use crate::Error;

const LOCK_RETRIES: usize = 5;
const LOCK_RETRY_DELAY: Duration = Duration::from_millis(100);
const DEFAULT_SECTOR_SIZE: u64 = 512;

pub(super) type Guard = Vec<File>;

#[derive(Clone, Copy)]
struct PhysicalDisk {
    bytes: u64,
    sector_align: u64,
}

pub(in crate::driver) struct Target {
    file: File,
    physical: Option<PhysicalDisk>,
    guard: Guard,
}

impl Target {
    pub(in crate::driver) fn open(path: &Path, read: bool) -> Result<Self, Error> {
        let Some(disk_number) = parse_physical_drive_number(path) else {
            let file = OpenOptions::new()
                .read(read)
                .write(true)
                .open(path)
                .map_err(|source| fsx::Error::write(path, source))?;
            return Ok(Self {
                file,
                physical: None,
                guard: Vec::new(),
            });
        };

        let guard = lock_and_dismount_disk_volumes(disk_number)
            .map_err(|source| fsx::Error::write(path, source))?;

        let file = OpenOptions::new()
            .read(true)
            .write(true)
            .share_mode(FILE_SHARE_READ | FILE_SHARE_WRITE)
            .open(path)
            .map_err(|source| fsx::Error::write(path, source))?;

        let bytes = ioctl_out::<GET_LENGTH_INFORMATION>(&file, IOCTL_DISK_GET_LENGTH_INFO)
            .and_then(|info| {
                u64::try_from(info.Length)
                    .map_err(|_| io::Error::new(io::ErrorKind::InvalidData, "negative disk length"))
            })
            .map_err(|source| fsx::Error::write(path, source))?;

        let sector_align = ioctl_out::<DISK_GEOMETRY_EX>(&file, IOCTL_DISK_GET_DRIVE_GEOMETRY_EX)
            .ok()
            .map(|g| u64::from(g.Geometry.BytesPerSector))
            .filter(|&n| n > 0)
            .unwrap_or(DEFAULT_SECTOR_SIZE);

        Ok(Self {
            file,
            physical: Some(PhysicalDisk {
                bytes,
                sector_align,
            }),
            guard,
        })
    }

    pub(in crate::driver) fn size_bytes(&mut self, path: &Path) -> Result<u64, Error> {
        match self.physical {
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
        if let Some(disk) = self.physical {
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
        (self.file, self.physical.map(|d| d.sector_align), self.guard)
    }
}

pub(super) fn finish(file: File, guard: Guard, path: &Path) -> Result<(), Error> {
    file.sync_all()
        .map_err(|source| fsx::Error::write(path, source))?;
    let _ = ioctl_empty(&file, IOCTL_DISK_UPDATE_PROPERTIES);
    drop(file);
    drop(guard);
    Ok(())
}

struct VolumeFindHandle(HANDLE);

impl Drop for VolumeFindHandle {
    fn drop(&mut self) {
        unsafe { FindVolumeClose(self.0) };
    }
}

fn parse_physical_drive_number(path: &Path) -> Option<u32> {
    let raw = path.to_str()?;
    let (prefix, rest) = raw.split_at_checked(17)?;
    if (!prefix.eq_ignore_ascii_case(r"\\.\PhysicalDrive")
        && !prefix.eq_ignore_ascii_case(r"\\?\PhysicalDrive"))
        || rest.is_empty()
        || !rest.bytes().all(|b| b.is_ascii_digit())
    {
        return None;
    }
    rest.parse().ok()
}

unsafe fn ioctl_raw(file: &File, code: u32, out_ptr: *mut c_void, out_len: u32) -> io::Result<()> {
    let mut returned = 0u32;
    let ok = unsafe {
        DeviceIoControl(
            file.as_raw_handle() as HANDLE,
            code,
            null(),
            0,
            out_ptr,
            out_len,
            &mut returned,
            null_mut(),
        )
    };
    if ok == 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(())
    }
}

fn ioctl_empty(file: &File, code: u32) -> io::Result<()> {
    unsafe { ioctl_raw(file, code, null_mut(), 0) }
}

fn ioctl_out<Out>(file: &File, code: u32) -> io::Result<Out> {
    let mut out: Out = unsafe { zeroed() };
    unsafe { ioctl_raw(file, code, (&raw mut out).cast(), size_of::<Out>() as u32)? };
    Ok(out)
}

fn open_volume(volume_path: &str, read_write: bool) -> io::Result<File> {
    let trimmed = volume_path.trim_end_matches('\\');
    let mut opts = OpenOptions::new();
    opts.share_mode(FILE_SHARE_READ | FILE_SHARE_WRITE);
    if read_write {
        opts.read(true).write(true);
    } else {
        opts.access_mode(0);
    }
    opts.open(trimmed)
}

fn volume_matches_disk(file: &File, disk_number: u32) -> bool {
    let mut extent_count = 4usize;
    while extent_count <= 256 {
        let byte_len = size_of::<VOLUME_DISK_EXTENTS>() + extent_count * size_of::<DISK_EXTENT>();
        let mut buf = vec![0u64; byte_len.div_ceil(size_of::<u64>())];
        match unsafe {
            ioctl_raw(
                file,
                IOCTL_VOLUME_GET_VOLUME_DISK_EXTENTS,
                buf.as_mut_ptr().cast(),
                (buf.len() * size_of::<u64>()) as u32,
            )
        } {
            Ok(()) => {
                let header = unsafe { &*buf.as_ptr().cast::<VOLUME_DISK_EXTENTS>() };
                let extents = unsafe {
                    std::slice::from_raw_parts(
                        (&raw const header.Extents).cast::<DISK_EXTENT>(),
                        header.NumberOfDiskExtents as usize,
                    )
                };
                return extents
                    .iter()
                    .any(|extent| extent.DiskNumber == disk_number);
            }
            Err(err) if err.raw_os_error() == Some(ERROR_MORE_DATA as i32) => extent_count *= 2,
            Err(_) => break,
        }
    }

    ioctl_out::<STORAGE_DEVICE_NUMBER>(file, IOCTL_STORAGE_GET_DEVICE_NUMBER)
        .is_ok_and(|dev| dev.DeviceNumber == disk_number)
}

fn lock_and_dismount_volume(file: &File) -> io::Result<()> {
    let mut last_lock_err = None;
    for attempt in 0..LOCK_RETRIES {
        match ioctl_empty(file, FSCTL_LOCK_VOLUME) {
            Ok(()) => {
                last_lock_err = None;
                break;
            }
            Err(err) => {
                last_lock_err = Some(err);
                if attempt + 1 < LOCK_RETRIES {
                    std::thread::sleep(LOCK_RETRY_DELAY);
                }
            }
        }
    }

    if let Err(dismount_err) = ioctl_empty(file, FSCTL_DISMOUNT_VOLUME) {
        return Err(last_lock_err.unwrap_or(dismount_err));
    }
    Ok(())
}

fn lock_and_dismount_disk_volumes(disk_number: u32) -> io::Result<Vec<File>> {
    let mut name_buf = [0u16; MAX_PATH as usize + 64];
    let find = unsafe { FindFirstVolumeW(name_buf.as_mut_ptr(), name_buf.len() as u32) };
    if find == INVALID_HANDLE_VALUE {
        let err = unsafe { GetLastError() };
        if err == ERROR_NO_MORE_FILES {
            return Ok(Vec::new());
        }
        return Err(io::Error::from_raw_os_error(err as i32));
    }
    let _find_guard = VolumeFindHandle(find);

    let mut locked = Vec::new();
    loop {
        let end = name_buf
            .iter()
            .position(|&c| c == 0)
            .unwrap_or(name_buf.len());
        let volume_name = OsString::from_wide(&name_buf[..end])
            .to_string_lossy()
            .into_owned();

        if let Ok(meta) = open_volume(&volume_name, false)
            && volume_matches_disk(&meta, disk_number)
        {
            drop(meta);
            let rw = open_volume(&volume_name, true)?;
            lock_and_dismount_volume(&rw)?;
            locked.push(rw);
        }

        name_buf.fill(0);
        if unsafe { FindNextVolumeW(find, name_buf.as_mut_ptr(), name_buf.len() as u32) } == 0 {
            let err = unsafe { GetLastError() };
            if err == ERROR_NO_MORE_FILES {
                break;
            }
            return Err(io::Error::from_raw_os_error(err as i32));
        }
    }

    Ok(locked)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_windows_physical_drive_paths() {
        assert_eq!(
            parse_physical_drive_number(Path::new(r"\\.\PhysicalDrive0")),
            Some(0)
        );
        assert_eq!(
            parse_physical_drive_number(Path::new(r"\\.\physicaldrive12")),
            Some(12)
        );
        assert_eq!(
            parse_physical_drive_number(Path::new(r"\\?\PhysicalDrive3")),
            Some(3)
        );
        assert_eq!(
            parse_physical_drive_number(Path::new(r"\\.\PhysicalDrive")),
            None
        );
        assert_eq!(
            parse_physical_drive_number(Path::new(r"\\.\PhysicalDrive1a")),
            None
        );
        assert_eq!(
            parse_physical_drive_number(Path::new(r"C:\tmp\target.bin")),
            None
        );
    }
}

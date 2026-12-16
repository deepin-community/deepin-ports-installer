//! Windows physical drive locking, dismounting, sector alignment, and partition refresh helpers.

use std::ffi::{OsString, c_void};
use std::fs::{File, OpenOptions};
use std::io::{self, Read, Seek, SeekFrom, Write};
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

pub(super) fn finish(file: File, guard: Guard) {
    let _ = ioctl_empty(&file, IOCTL_DISK_UPDATE_PROPERTIES);
    drop(file);
    drop(guard);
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

    if ioctl_empty(file, FSCTL_DISMOUNT_VOLUME).is_err()
        && let Some(lock_err) = last_lock_err
    {
        return Err(lock_err);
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

/// Adapts unaligned `Read`/`Write`/`Seek` operations (such as `gptman` MBR/GPT writes)
/// into strictly sector-aligned I/O without calling `SeekFrom::End` on raw physical drives.
struct SectorAlignedDisk<F> {
    inner: F,
    disk_bytes: u64,
    sector_bytes: u64,
    pos: u64,
    cached_sector: Option<u64>,
    sector_buf: Vec<u8>,
    dirty: bool,
}

impl<F: Read + Write + Seek> SectorAlignedDisk<F> {
    fn new(inner: F, disk_bytes: u64, sector_bytes: u64) -> Self {
        assert!(sector_bytes > 0, "sector_bytes must be non-zero");
        let buf_len = usize::try_from(sector_bytes).expect("sector_bytes fits in usize");
        Self {
            inner,
            disk_bytes,
            sector_bytes,
            pos: 0,
            cached_sector: None,
            sector_buf: vec![0u8; buf_len],
            dirty: false,
        }
    }

    fn flush_sector(&mut self) -> io::Result<()> {
        if self.dirty
            && let Some(sector) = self.cached_sector
        {
            self.inner
                .seek(SeekFrom::Start(sector * self.sector_bytes))?;
            self.inner.write_all(&self.sector_buf)?;
            self.dirty = false;
        }
        Ok(())
    }

    fn load_sector(&mut self, sector: u64) -> io::Result<()> {
        if self.cached_sector == Some(sector) {
            return Ok(());
        }
        self.flush_sector()?;
        let offset = sector
            .checked_mul(self.sector_bytes)
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "sector offset overflow"))?;
        self.inner.seek(SeekFrom::Start(offset))?;
        self.sector_buf.fill(0);

        let mut filled = 0usize;
        while filled < self.sector_buf.len() {
            let n = self.inner.read(&mut self.sector_buf[filled..])?;
            if n == 0 {
                break;
            }
            filled += n;
        }
        if filled == 0 {
            return Err(io::Error::new(
                io::ErrorKind::UnexpectedEof,
                "unexpected EOF reading sector",
            ));
        }
        self.cached_sector = Some(sector);
        Ok(())
    }

    fn rw_step<const WRITE: bool>(
        &mut self,
        len: usize,
        mut f: impl FnMut(&mut [u8]),
    ) -> io::Result<usize> {
        if len == 0 || self.pos >= self.disk_bytes {
            return Ok(0);
        }
        let mut total = 0usize;
        while total < len && self.pos < self.disk_bytes {
            let sector = self.pos / self.sector_bytes;
            let offset = (self.pos % self.sector_bytes) as usize;
            let count = (len - total)
                .min(self.sector_buf.len() - offset)
                .min((self.disk_bytes - self.pos) as usize);
            self.load_sector(sector)?;
            f(&mut self.sector_buf[offset..offset + count]);
            if WRITE {
                self.dirty = true;
            }
            self.pos += count as u64;
            total += count;
        }
        Ok(total)
    }
}

impl<F: Read + Write + Seek> Seek for SectorAlignedDisk<F> {
    fn seek(&mut self, pos: SeekFrom) -> io::Result<u64> {
        let target: i128 = match pos {
            SeekFrom::Start(offset) => i128::from(offset),
            SeekFrom::Current(delta) => i128::from(self.pos) + i128::from(delta),
            SeekFrom::End(delta) => i128::from(self.disk_bytes) + i128::from(delta),
        };
        if target < 0 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "invalid seek to a negative position",
            ));
        }
        self.pos = u64::try_from(target)
            .map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "seek position overflow"))?;
        Ok(self.pos)
    }
}

impl<F: Read + Write + Seek> Read for SectorAlignedDisk<F> {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let mut out_off = 0;
        self.rw_step::<false>(buf.len(), |slice| {
            buf[out_off..out_off + slice.len()].copy_from_slice(slice);
            out_off += slice.len();
        })
    }
}

impl<F: Read + Write + Seek> Write for SectorAlignedDisk<F> {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        let mut in_off = 0;
        self.rw_step::<true>(buf.len(), |slice| {
            slice.copy_from_slice(&buf[in_off..in_off + slice.len()]);
            in_off += slice.len();
        })
    }

    fn flush(&mut self) -> io::Result<()> {
        self.flush_sector()?;
        self.inner.flush()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use gptman::{GPT, GPTPartitionEntry};

    struct AlignedBackend {
        data: Vec<u8>,
        pos: u64,
        sector_bytes: u64,
    }

    impl AlignedBackend {
        fn new(size: usize, sector_bytes: u64) -> Self {
            Self {
                data: vec![0u8; size],
                pos: 0,
                sector_bytes,
            }
        }
    }

    impl Seek for AlignedBackend {
        fn seek(&mut self, pos: SeekFrom) -> io::Result<u64> {
            match pos {
                SeekFrom::Start(offset) => {
                    assert_eq!(
                        offset % self.sector_bytes,
                        0,
                        "unaligned seek start {offset}"
                    );
                    self.pos = offset;
                    Ok(self.pos)
                }
                SeekFrom::Current(0) => Ok(self.pos),
                other => panic!("unexpected seek {other:?}"),
            }
        }
    }

    impl Read for AlignedBackend {
        fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
            assert_eq!(self.pos % self.sector_bytes, 0, "unaligned read pos");
            assert_eq!(
                buf.len() as u64 % self.sector_bytes,
                0,
                "unaligned read len"
            );
            let count = buf
                .len()
                .min(self.data.len().saturating_sub(self.pos as usize));
            buf[..count].copy_from_slice(&self.data[self.pos as usize..self.pos as usize + count]);
            self.pos += count as u64;
            Ok(count)
        }
    }

    impl Write for AlignedBackend {
        fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
            assert_eq!(self.pos % self.sector_bytes, 0, "unaligned write pos");
            assert_eq!(
                buf.len() as u64 % self.sector_bytes,
                0,
                "unaligned write len"
            );
            let count = buf
                .len()
                .min(self.data.len().saturating_sub(self.pos as usize));
            self.data[self.pos as usize..self.pos as usize + count].copy_from_slice(&buf[..count]);
            self.pos += count as u64;
            Ok(count)
        }

        fn flush(&mut self) -> io::Result<()> {
            Ok(())
        }
    }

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

    #[test]
    fn sector_aligned_disk_matches_direct_gpt_writes_without_seek_end() {
        let disk_bytes = 1024 * 1024u64;
        let guid = [0x11; 16];

        let mut direct = io::Cursor::new(vec![0u8; disk_bytes as usize]);
        GPT::write_protective_mbr_into(&mut direct, 512).unwrap();
        let mut gpt = GPT::new_from(&mut direct, 512, guid).unwrap();
        gpt[1] = GPTPartitionEntry {
            partition_type_guid: [0x22; 16],
            unique_partition_guid: [0x33; 16],
            starting_lba: gpt.header.first_usable_lba,
            ending_lba: gpt.header.last_usable_lba,
            attribute_bits: 0,
            partition_name: "root".into(),
        };
        gpt.write_into(&mut direct).unwrap();

        let mut aligned = SectorAlignedDisk::new(
            AlignedBackend::new(disk_bytes as usize, 512),
            disk_bytes,
            512,
        );
        GPT::write_protective_mbr_into(&mut aligned, 512).unwrap();
        let mut gpt_aligned = GPT::new_from(&mut aligned, 512, guid).unwrap();
        gpt_aligned[1] = gpt[1].clone();
        gpt_aligned.write_into(&mut aligned).unwrap();
        aligned.flush_sector().unwrap();

        assert_eq!(aligned.inner.data, direct.into_inner());
    }
}

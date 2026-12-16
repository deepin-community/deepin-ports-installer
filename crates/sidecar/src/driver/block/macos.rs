//! macOS block-device stub.

use std::fs::{File, OpenOptions};
use std::io::SeekFrom;
use std::os::unix::fs::FileTypeExt;
use std::path::Path;

use shared::fsx;

use super::RawIo;
use crate::Error;

#[derive(Default)]
pub(super) struct Guard;

pub(in crate::driver) struct Target {
    file: File,
}

impl Target {
    pub(in crate::driver) fn open(path: &Path, read: bool) -> Result<Self, Error> {
        let meta = std::fs::metadata(path).map_err(|source| fsx::Error::write(path, source))?;
        if meta.file_type().is_block_device() {
            todo!("unmount and open block devices on macOS via DiskArbitration");
        }

        let file = OpenOptions::new()
            .read(read)
            .write(true)
            .open(path)
            .map_err(|source| fsx::Error::write(path, source))?;
        Ok(Self { file })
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
        (self.file, None, Guard)
    }
}

pub(super) fn finish(file: File, _guard: Guard) {
    drop(file);
}

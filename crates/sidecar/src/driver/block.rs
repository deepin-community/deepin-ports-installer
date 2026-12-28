//! Shared block-device target, copy, and sync abstractions for whole-disk and partitioned drivers.

#[cfg(any(target_os = "macos", target_os = "windows", test))]
mod aligned;

#[cfg(target_os = "linux")]
mod linux;
#[cfg(target_os = "linux")]
use linux as platform;

#[cfg(target_os = "macos")]
mod macos;
#[cfg(target_os = "macos")]
use macos as platform;

#[cfg(target_os = "windows")]
mod windows;
#[cfg(target_os = "windows")]
use windows as platform;

use std::io::{Read, Seek, SeekFrom, Write};
use std::path::Path;

use shared::fsx;
use shared::sidecar::FlashUpdate;
use tokio::fs::File;
use tokio::io::{AsyncReadExt, AsyncSeekExt, AsyncWriteExt};

use super::Progress;
use crate::Error;

pub(super) trait RawIo: Read + Write + Seek {}
impl<T: Read + Write + Seek> RawIo for T {}

pub(super) use platform::Target;

pub(super) struct AsyncTarget {
    file: File,
    sector_align: Option<u64>,
    guard: platform::Guard,
}

impl From<Target> for AsyncTarget {
    fn from(target: Target) -> Self {
        let (file, sector_align, guard) = target.into_parts();
        Self {
            file: File::from_std(file),
            sector_align,
            guard,
        }
    }
}

impl AsyncTarget {
    pub(super) async fn seek(&mut self, pos: SeekFrom, path: &Path) -> Result<(), Error> {
        self.file
            .seek(pos)
            .await
            .map_err(|source| fsx::Error::write(path, source))?;
        Ok(())
    }

    pub(super) async fn copy_from(
        &mut self,
        src: &mut File,
        src_path: &Path,
        dst_path: &Path,
        buf: &mut [u8],
        max_bytes: Option<u64>,
        mut on_chunk: impl FnMut(u64),
    ) -> Result<(), Error> {
        let align = self
            .sector_align
            .map(|n| {
                usize::try_from(n)
                    .ok()
                    .filter(|&n| n > 0)
                    .ok_or_else(|| Error::InvalidPlan("invalid sector alignment".into()))
            })
            .transpose()?;

        let mut copied = 0u64;
        loop {
            let filled = read_chunk(src, src_path, buf, align.is_some()).await?;
            if filled == 0 {
                self.file
                    .flush()
                    .await
                    .map_err(|source| fsx::Error::write(dst_path, source))?;
                return Ok(());
            }

            let next = copied
                .checked_add(filled as u64)
                .ok_or_else(|| Error::InvalidPlan("write size overflows".into()))?;
            if let Some(limit) = max_bytes
                && next > limit
            {
                return Err(Error::InvalidPlan(format!(
                    "`{}` exceeds allocated region limit ({limit} bytes)",
                    src_path.display()
                )));
            }

            let write_len = match align {
                Some(align) if !filled.is_multiple_of(align) => {
                    let padded = filled
                        .checked_add(align - filled % align)
                        .filter(|&p| p <= buf.len())
                        .ok_or_else(|| {
                            Error::InvalidPlan(
                                "copy buffer is smaller than sector alignment".into(),
                            )
                        })?;
                    buf[filled..padded].fill(0);
                    padded
                }
                _ => filled,
            };

            self.file
                .write_all(&buf[..write_len])
                .await
                .map_err(|source| fsx::Error::write(dst_path, source))?;

            copied = next;
            on_chunk(filled as u64);
        }
    }

    pub(super) async fn finish<F: FnMut(FlashUpdate) + ?Sized>(
        self,
        path: &Path,
        progress: &mut Progress<'_, F>,
    ) -> Result<(), Error> {
        progress.sync();
        let std_file = self.file.into_std().await;
        let path = path.to_path_buf();
        let guard = self.guard;
        tokio::task::spawn_blocking(move || platform::finish(std_file, guard, &path))
            .await
            .map_err(|err| Error::Io(std::io::Error::other(err)))??;
        Ok(())
    }
}

async fn read_chunk(
    src: &mut File,
    src_path: &Path,
    buf: &mut [u8],
    fill_buffer: bool,
) -> Result<usize, Error> {
    if !fill_buffer {
        return src
            .read(buf)
            .await
            .map_err(|source| fsx::Error::read(src_path, source).into());
    }

    let mut filled = 0usize;
    while filled < buf.len() {
        let read = src
            .read(&mut buf[filled..])
            .await
            .map_err(|source| fsx::Error::read(src_path, source))?;
        if read == 0 {
            break;
        }
        filled += read;
    }
    Ok(filled)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutils::TestDir;

    #[tokio::test]
    async fn copy_pads_trailing_partial_sector_when_aligned() {
        let dir = TestDir::new("block", "aligned-copy");
        let src_path = dir.join("src.bin");
        let dst_path = dir.join("dst.bin");
        let payload = vec![0xABu8; 600];
        std::fs::write(&src_path, &payload).unwrap();
        std::fs::write(&dst_path, vec![0xFFu8; 1024]).unwrap();

        let mut src = File::open(&src_path).await.unwrap();
        let dst = tokio::fs::OpenOptions::new()
            .write(true)
            .open(&dst_path)
            .await
            .unwrap();
        let mut target = AsyncTarget {
            file: dst,
            sector_align: Some(512),
            guard: Default::default(),
        };
        let mut buf = vec![0u8; 1024];
        let mut reported = 0u64;

        target
            .copy_from(
                &mut src,
                &src_path,
                &dst_path,
                &mut buf,
                Some(1024),
                |delta| {
                    reported += delta;
                },
            )
            .await
            .unwrap();

        assert_eq!(reported, 600);
        let written = std::fs::read(&dst_path).unwrap();
        assert_eq!(&written[..600], &payload[..]);
        assert!(written[600..1024].iter().all(|&b| b == 0));
    }
}

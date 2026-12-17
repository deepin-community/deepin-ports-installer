//! Fastboot drivers (`fastboot`, `fastboot-th1520`, `fastboot-spacemit`):
//! flash named partitions through the bootloader over USB using `fastboot-protocol`.

mod spacemit;

use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};

use android_sparse_image::split::{Split, SplitChunk, split_image, split_raw};
use android_sparse_image::{
    CHUNK_HEADER_BYTES_LEN, ChunkHeader, FILE_HEADER_BYTES_LEN, FileHeader, FileHeaderBytes,
    ParseError,
};
use fastboot_protocol::nusb::{DataDownload, DeviceInfo, NusbFastBoot, NusbFastBootError};
use fastboot_protocol::protocol::parse_u32;
use shared::catalog::{Artifact, Role};
use shared::fsx;
use shared::sidecar::{FlashPlan, FlashUpdate};
use tokio::fs::File;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncSeekExt};

use super::{Progress, require_artifact, usb};
use crate::Error;

const DEFAULT_MAX_DOWNLOAD: u32 = 256 * 1024 * 1024;

#[derive(Clone, Copy)]
pub(super) struct Recipe(fn(&[Artifact]) -> Result<Vec<Step>, Error>);

pub(super) const STANDARD: Recipe = Recipe(standard_steps);
pub(super) const TH1520: Recipe = Recipe(th1520_steps);
pub(super) const SPACEMIT: Recipe = Recipe(spacemit::steps);

fn standard_steps(artifacts: &[Artifact]) -> Result<Vec<Step>, Error> {
    Ok(vec![
        Step::flash(artifacts, "boot", Role::Boot)?,
        Step::flash(artifacts, "root", Role::Root)?,
    ])
}

fn th1520_steps(artifacts: &[Artifact]) -> Result<Vec<Step>, Error> {
    Ok(vec![
        Step::flash(artifacts, "ram", Role::Uboot)?,
        Step::RebootAndReconnect,
        Step::flash(artifacts, "uboot", Role::Uboot)?,
        Step::flash(artifacts, "boot", Role::Boot)?,
        Step::flash(artifacts, "root", Role::Root)?,
        Step::Reboot,
    ])
}

#[derive(Debug, PartialEq, Eq)]
enum Step {
    StageAndContinue {
        path: PathBuf,
        size: u64,
    },
    Flash {
        partition: &'static str,
        path: PathBuf,
        size: u64,
    },
    FlashBytes {
        partition: &'static str,
        data: &'static [u8],
    },
    RebootAndReconnect,
    Reboot,
}

impl Step {
    fn stage(artifacts: &[Artifact], role: Role) -> Result<Self, Error> {
        let artifact = require_artifact(artifacts, role)?;
        Ok(Self::StageAndContinue {
            path: artifact.path.clone(),
            size: artifact.size,
        })
    }

    fn flash(artifacts: &[Artifact], partition: &'static str, role: Role) -> Result<Self, Error> {
        let artifact = require_artifact(artifacts, role)?;
        Ok(Self::Flash {
            partition,
            path: artifact.path.clone(),
            size: artifact.size,
        })
    }

    const fn size(&self) -> u64 {
        match self {
            Step::StageAndContinue { size, .. } | Step::Flash { size, .. } => *size,
            Step::FlashBytes { data, .. } => data.len() as u64,
            Step::RebootAndReconnect | Step::Reboot => 0,
        }
    }
}

pub(super) async fn write(
    recipe: Recipe,
    plan: &FlashPlan,
    mut progress: impl FnMut(FlashUpdate),
) -> Result<(), Error> {
    let steps = (recipe.0)(&plan.artifacts)?;
    FastbootSession::run_all(&plan.target, &steps, &mut progress).await
}

struct FastbootSession<'a, F: ?Sized> {
    fb: NusbFastBoot,
    previous: DeviceInfo,
    max_download: Option<u32>,
    progress: Progress<'a, F>,
}

impl<'a, F: FnMut(FlashUpdate) + ?Sized> FastbootSession<'a, F> {
    async fn run_all(target: &Path, steps: &[Step], report: &'a mut F) -> Result<(), Error> {
        let total = steps.iter().map(Step::size).sum();
        let mut session = Self::open(target, total, report).await?;
        for step in steps {
            session = session.run_step(step).await?;
        }
        Ok(())
    }

    async fn open(target: &Path, total: u64, report: &'a mut F) -> Result<Self, Error> {
        let (fb, previous) = usb::open(
            target,
            "fastboot",
            Error::Fastboot,
            fastboot_protocol::nusb::devices,
            |info| async move { NusbFastBoot::from_info(&info).await },
        )
        .await?;

        Ok(Self {
            fb,
            previous,
            max_download: None,
            progress: Progress::new(Some(total), report),
        })
    }

    async fn run_step(mut self, step: &Step) -> Result<Self, Error> {
        match step {
            Step::StageAndContinue { path, size } => {
                self.stage_file(path, *size).await?;
                self.progress.advance(*size);

                self.fb
                    .continue_boot()
                    .await
                    .map_err(|err| Error::Fastboot(format!("continue boot failed: {err}")))?;
                self.reconnect().await
            }
            Step::Flash {
                partition,
                path,
                size,
            } => {
                self.flash_file(partition, path, *size).await?;
                self.progress.advance(*size);
                Ok(self)
            }
            Step::FlashBytes { partition, data } => {
                self.flash_bytes(partition, data).await?;
                self.progress.advance(data.len() as u64);
                Ok(self)
            }
            Step::RebootAndReconnect => {
                self.fb
                    .reboot()
                    .await
                    .map_err(|err| Error::Fastboot(format!("reboot failed: {err}")))?;
                self.reconnect().await
            }
            Step::Reboot => {
                self.fb
                    .reboot()
                    .await
                    .map_err(|err| Error::Fastboot(format!("reboot failed: {err}")))?;
                Ok(self)
            }
        }
    }

    async fn reconnect(self) -> Result<Self, Error> {
        let Self {
            fb,
            previous,
            progress,
            ..
        } = self;
        // Release the existing USB interface handle before polling so IOKit
        // does not hold stale locks across reboot/re-enumeration.
        drop(fb);
        let (fb, previous) = usb::reconnect(
            &previous,
            "fastboot",
            Error::Fastboot,
            fastboot_protocol::nusb::devices,
            |info| async move { NusbFastBoot::from_info(&info).await },
        )
        .await?;
        Ok(Self {
            fb,
            previous,
            max_download: None,
            progress,
        })
    }

    async fn max_download(&mut self) -> Result<u32, Error> {
        if let Some(size) = self.max_download {
            return Ok(size);
        }

        let size = match self.fb.get_var("max-download-size").await {
            Ok(value) => parse_u32(value.trim())
                .ok()
                .filter(|&size| size > 0)
                .unwrap_or(DEFAULT_MAX_DOWNLOAD),
            Err(NusbFastBootError::FastbootFailed(_)) => DEFAULT_MAX_DOWNLOAD,
            Err(err) => {
                return Err(Error::Fastboot(format!(
                    "failed to query `max-download-size`: {err}"
                )));
            }
        };

        self.max_download = Some(size);
        Ok(size)
    }

    async fn stage_file(&mut self, path: &Path, file_size: u64) -> Result<(), Error> {
        let size = checked_download_size(path, file_size)?;
        let mut file = File::open(path)
            .await
            .map_err(|source| fsx::Error::read(path, source))?;

        self.download_raw(path, &mut file, size).await
    }

    async fn flash_file(
        &mut self,
        partition: &str,
        path: &Path,
        file_size: u64,
    ) -> Result<(), Error> {
        let max_download = self.max_download().await?;
        let splits = prepare_splits(path, file_size, max_download).await?;
        let mut file = File::open(path)
            .await
            .map_err(|source| fsx::Error::read(path, source))?;

        if let Some(splits) = splits {
            return self
                .flash_splits(partition, path, &mut file, file_size, &splits)
                .await;
        }

        let size = checked_download_size(path, file_size)?;
        self.download_raw(path, &mut file, size).await?;
        self.flash_partition(partition).await
    }

    async fn flash_bytes(&mut self, partition: &str, data: &[u8]) -> Result<(), Error> {
        let size = u32::try_from(data.len()).map_err(|_| {
            Error::InvalidPlan(format!(
                "inline payload for `{partition}` ({} bytes) exceeds 4 GiB fastboot download limit",
                data.len()
            ))
        })?;

        self.download_raw(Path::new("<inline>"), &mut &*data, size)
            .await?;
        self.flash_partition(partition).await
    }

    async fn flash_partition(&mut self, partition: &str) -> Result<(), Error> {
        self.fb
            .flash(partition)
            .await
            .map_err(|err| Error::Fastboot(format!("failed to flash `{partition}`: {err}")))
    }

    async fn start_download(fb: &mut NusbFastBoot, size: u32) -> Result<DataDownload<'_>, Error> {
        fb.download(size)
            .await
            .map_err(|err| Error::Fastboot(format!("fastboot download failed: {err}")))
    }

    async fn finish_download(sender: DataDownload<'_>) -> Result<(), Error> {
        sender
            .finish()
            .await
            .map_err(|err| Error::Fastboot(format!("fastboot download finish failed: {err}")))
    }

    async fn download_raw<R: AsyncRead + Unpin>(
        &mut self,
        path: &Path,
        input: &mut R,
        size: u32,
    ) -> Result<(), Error> {
        let mut sender = Self::start_download(&mut self.fb, size).await?;

        let mut sent = 0u64;
        while sender.left() > 0 {
            let left = sender.left() as usize;
            let buf = sender
                .get_mut_data(left)
                .await
                .map_err(|err| Error::Fastboot(format!("fastboot transfer failed: {err}")))?;
            input
                .read_exact(buf)
                .await
                .map_err(|source| fsx::Error::read(path, source))?;
            sent += buf.len() as u64;
            self.progress.report_offset(sent);
        }

        Self::finish_download(sender).await
    }

    async fn flash_splits(
        &mut self,
        partition: &str,
        path: &Path,
        file: &mut File,
        file_size: u64,
        splits: &[Split],
    ) -> Result<(), Error> {
        let mut step_read = 0u64;

        for split in splits {
            self.send_sparse_split(path, file, file_size, split, &mut step_read)
                .await?;
            self.flash_partition(partition).await?;
        }

        Ok(())
    }

    async fn send_sparse_split(
        &mut self,
        path: &Path,
        file: &mut File,
        file_size: u64,
        split: &Split,
        step_read: &mut u64,
    ) -> Result<(), Error> {
        let sparse_size = u32::try_from(split.sparse_size()).map_err(|_| {
            Error::Fastboot(format!(
                "sparse split size ({}) exceeds 4 GiB",
                split.sparse_size()
            ))
        })?;

        let mut sender = Self::start_download(&mut self.fb, sparse_size).await?;

        sender
            .extend_from_slice(&split.header.to_bytes())
            .await
            .map_err(|err| Error::Fastboot(format!("fastboot header write failed: {err}")))?;

        for chunk in &split.chunks {
            sender
                .extend_from_slice(&chunk.header.to_bytes())
                .await
                .map_err(|err| Error::Fastboot(format!("fastboot chunk write failed: {err}")))?;

            if chunk.size == 0 {
                continue;
            }

            stream_chunk_payload(
                &mut sender,
                path,
                file,
                file_size,
                chunk,
                step_read,
                &mut self.progress,
            )
            .await?;
        }

        Self::finish_download(sender).await
    }
}

fn checked_download_size(path: &Path, file_size: u64) -> Result<u32, Error> {
    u32::try_from(file_size).map_err(|_| {
        Error::InvalidPlan(format!(
            "`{}` ({file_size} bytes) exceeds 4 GiB fastboot download limit",
            path.display()
        ))
    })
}

async fn prepare_splits(
    path: &Path,
    file_size: u64,
    max_download: u32,
) -> Result<Option<Vec<Split>>, Error> {
    if let Some(splits) = try_parse_sparse_splits(path, file_size, max_download).await? {
        return Ok(Some(splits));
    }
    if file_size <= u64::from(max_download) {
        return Ok(None);
    }

    let splits = split_raw(file_size, u64::from(max_download)).map_err(|err| {
        Error::Fastboot(format!(
            "failed to split raw image `{}`: {err}",
            path.display()
        ))
    })?;
    Ok(Some(splits))
}

async fn try_parse_sparse_splits(
    path: &Path,
    file_size: u64,
    max_download: u32,
) -> Result<Option<Vec<Split>>, Error> {
    if file_size < FILE_HEADER_BYTES_LEN as u64 {
        return Ok(None);
    }

    let path = path.to_path_buf();
    tokio::task::spawn_blocking(move || parse_sparse_splits_sync(&path, max_download))
        .await
        .map_err(|err| Error::Io(std::io::Error::other(err)))?
}

fn parse_sparse_splits_sync(path: &Path, max_download: u32) -> Result<Option<Vec<Split>>, Error> {
    let mut file = std::fs::File::open(path).map_err(|source| fsx::Error::read(path, source))?;

    let mut header_bytes = FileHeaderBytes::default();
    file.read_exact(&mut header_bytes)
        .map_err(|source| fsx::Error::read(path, source))?;

    let header = match FileHeader::from_bytes(&header_bytes) {
        Ok(header) => header,
        Err(ParseError::UnknownMagic) => return Ok(None),
        Err(err) => {
            return Err(Error::InvalidPlan(format!(
                "invalid sparse header in `{}`: {err}",
                path.display()
            )));
        }
    };

    let mut chunks = Vec::with_capacity(header.chunks as usize);
    for _ in 0..header.chunks {
        let mut chunk_bytes = [0u8; CHUNK_HEADER_BYTES_LEN];
        file.read_exact(&mut chunk_bytes)
            .map_err(|source| fsx::Error::read(path, source))?;
        let chunk = ChunkHeader::from_bytes(&chunk_bytes).map_err(|err| {
            Error::InvalidPlan(format!(
                "invalid sparse chunk in `{}`: {err}",
                path.display()
            ))
        })?;
        let data_size = i64::try_from(chunk.data_size()).map_err(|_| {
            Error::InvalidPlan(format!(
                "sparse chunk size overflow in `{}`",
                path.display()
            ))
        })?;
        file.seek(SeekFrom::Current(data_size))
            .map_err(|source| fsx::Error::read(path, source))?;
        chunks.push(chunk);
    }

    let splits = split_image(&header, &chunks, u64::from(max_download)).map_err(|err| {
        Error::Fastboot(format!(
            "failed to split sparse image `{}`: {err}",
            path.display()
        ))
    })?;
    Ok(Some(splits))
}

async fn stream_chunk_payload<F: FnMut(FlashUpdate) + ?Sized>(
    sender: &mut DataDownload<'_>,
    path: &Path,
    file: &mut File,
    file_size: u64,
    chunk: &SplitChunk,
    step_read: &mut u64,
    progress: &mut Progress<'_, F>,
) -> Result<(), Error> {
    file.seek(SeekFrom::Start(chunk.offset))
        .await
        .map_err(|source| fsx::Error::read(path, source))?;

    let mut left = chunk.size;
    while left > 0 {
        let want = usize::try_from(left).unwrap_or(usize::MAX);
        let buf = sender
            .get_mut_data(want)
            .await
            .map_err(|err| Error::Fastboot(format!("fastboot transfer failed: {err}")))?;
        let filled = buf.len() as u64;
        read_exact_padded(file, buf)
            .await
            .map_err(|source| fsx::Error::read(path, source))?;
        left -= filled;
        *step_read = (*step_read + filled).min(file_size);
        progress.report_offset(*step_read);
    }

    Ok(())
}

async fn read_exact_padded<R: AsyncRead + Unpin>(
    input: &mut R,
    buf: &mut [u8],
) -> std::io::Result<()> {
    let total = buf.len();
    let mut offset = 0;
    while offset < total {
        match input.read(&mut buf[offset..]).await {
            Ok(0) => {
                buf[offset..].fill(0);
                break;
            }
            Ok(read) => offset += read,
            Err(err) if err.kind() == std::io::ErrorKind::Interrupted => continue,
            Err(err) => return Err(err),
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use std::fs;

    use super::*;
    use crate::testutils::TestDir;

    #[tokio::test]
    async fn prepare_splits_respects_exact_max_download_boundary() {
        let dir = TestDir::new("fastboot", "split-boundary");
        let raw_path = dir.join("raw.bin");
        fs::write(&raw_path, vec![0x11u8; 16384]).unwrap();

        assert!(
            prepare_splits(&raw_path, 16384, 16384)
                .await
                .unwrap()
                .is_none()
        );

        let splits = prepare_splits(&raw_path, 16384, 8192)
            .await
            .unwrap()
            .unwrap();
        assert!(splits.len() >= 2);
    }
}

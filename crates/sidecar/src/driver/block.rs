//! Shared block-device copy and sync helpers for whole-disk and partitioned drivers.

use std::path::Path;

use shared::fsx;
use shared::sidecar_protocol::FlashUpdate;
use tokio::fs::File;
use tokio::io::{AsyncReadExt, AsyncWriteExt};

use super::Progress;
use crate::Error;

pub(super) async fn sync<F: FnMut(FlashUpdate) + ?Sized>(
    target: &File,
    target_path: &Path,
    progress: &mut Progress<'_, F>,
) -> Result<(), Error> {
    progress.sync();
    target
        .sync_all()
        .await
        .map_err(|source| fsx::Error::write(target_path, source).into())
}

pub(super) async fn copy(
    src: &mut File,
    src_path: &Path,
    dst: &mut File,
    dst_path: &Path,
    buf: &mut [u8],
    max_bytes: Option<u64>,
    mut on_chunk: impl FnMut(u64),
) -> Result<(), Error> {
    let mut copied = 0u64;
    loop {
        let read = src
            .read(buf)
            .await
            .map_err(|source| fsx::Error::read(src_path, source))?;
        if read == 0 {
            return Ok(());
        }

        let next = copied
            .checked_add(read as u64)
            .ok_or_else(|| Error::InvalidPlan("write size overflows".into()))?;
        if let Some(limit) = max_bytes
            && next > limit
        {
            return Err(Error::InvalidPlan(format!(
                "`{}` exceeds allocated region limit ({limit} bytes)",
                src_path.display()
            )));
        }

        dst.write_all(&buf[..read])
            .await
            .map_err(|source| fsx::Error::write(dst_path, source))?;

        copied = next;
        on_chunk(read as u64);
    }
}

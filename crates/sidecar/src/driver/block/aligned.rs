//! Sector-aligned `Read`/`Write`/`Seek` adapter for raw block devices that
//! require sector-multiple I/O and reject unaligned access or `SeekFrom::End`.

use std::io::{self, Read, Seek, SeekFrom, Write};

/// Adapts unaligned `Read`/`Write`/`Seek` operations (such as `gptman` MBR/GPT writes)
/// into strictly sector-aligned I/O without calling `SeekFrom::End` on raw drives.
pub(super) struct SectorAlignedDisk<F> {
    inner: F,
    disk_bytes: u64,
    sector_bytes: u64,
    pos: u64,
    cached_sector: Option<u64>,
    sector_buf: Vec<u8>,
    dirty: bool,
}

impl<F: Read + Write + Seek> SectorAlignedDisk<F> {
    pub(super) fn new(inner: F, disk_bytes: u64, sector_bytes: u64) -> Self {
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

    pub(super) fn flush_sector(&mut self) -> io::Result<()> {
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
    use gptman::{GPT, GPTPartitionEntry};

    use super::*;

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

//! `rk`: RockUSB driver for loading the MaskROM SPL loader (`rk-loader`),
//! creating a GPT partition table (`root` at `0x40000`) and writing the root
//! filesystem (`rk-root`), or writing SPI U-Boot (`0`) / `idbloader` (`0x40`) +
//! U-Boot (`0x4000`).

use std::path::Path;
use std::time::Duration;

use rockfile::boot::{
    RkBootEntry, RkBootEntryBytes, RkBootHeader, RkBootHeaderBytes, RkBootHeaderEntry,
};
use shared::catalog::{Artifact, Role};
use shared::fsx;
use shared::sidecar::{FlashPlan, FlashUpdate};
use tokio::fs::File;
use tokio::io::AsyncReadExt;
use tokio::time::sleep;

use super::{Progress, partitions, require_artifact};
use crate::Error;

#[cfg(target_os = "windows")]
mod windows;
#[cfg(target_os = "windows")]
use windows as platform;

#[cfg(not(target_os = "windows"))]
mod unix;
#[cfg(not(target_os = "windows"))]
use unix as platform;

const CODE_471: u16 = 0x471;
const CODE_472: u16 = 0x472;
const SPI_UBOOT_SECTOR: u32 = 0;
const IDBLOADER_SECTOR: u32 = 0x40;
const UBOOT_SECTOR: u32 = 0x4000;
const SECTOR_SIZE: usize = rockusb::protocol::SECTOR_SIZE as usize;
const MAX_WRITE_SECTORS: usize = 128;
const WRITE_CHUNK_SIZE: usize = MAX_WRITE_SECTORS * SECTOR_SIZE;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) struct LbaSpec {
    sector: u32,
    role: Role,
    max_bytes: Option<u64>,
}

pub(super) const SPI: &[LbaSpec] = &[LbaSpec {
    sector: SPI_UBOOT_SECTOR,
    role: Role::Uboot,
    max_bytes: None,
}];

pub(super) const IDBLOADER_UBOOT: &[LbaSpec] = &[
    LbaSpec {
        sector: IDBLOADER_SECTOR,
        role: Role::Idbloader,
        max_bytes: Some((UBOOT_SECTOR - IDBLOADER_SECTOR) as u64 * SECTOR_SIZE as u64),
    },
    LbaSpec {
        sector: UBOOT_SECTOR,
        role: Role::Uboot,
        max_bytes: None,
    },
];

struct LbaWrite<'a> {
    sector: u32,
    artifact: &'a Artifact,
    max_bytes: Option<u64>,
}

fn resolve_writes<'a>(
    specs: &[LbaSpec],
    artifacts: &'a [Artifact],
) -> Result<Vec<LbaWrite<'a>>, Error> {
    specs
        .iter()
        .map(|spec| {
            Ok(LbaWrite {
                sector: spec.sector,
                artifact: require_artifact(artifacts, spec.role)?,
                max_bytes: spec.max_bytes,
            })
        })
        .collect()
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct BootBlob {
    area: u16,
    data: Vec<u8>,
    delay: Duration,
}

impl BootBlob {
    fn parse_loader(path: &Path, bytes: &[u8]) -> Result<Vec<Self>, Error> {
        let invalid = |msg: &str| {
            Error::InvalidPlan(format!(
                "invalid Rockchip loader `{}`: {msg}",
                path.display()
            ))
        };

        let header_len = size_of::<RkBootHeaderBytes>();
        let header_slice = bytes
            .get(..header_len)
            .ok_or_else(|| invalid("truncated header"))?;
        let header_bytes: &RkBootHeaderBytes = header_slice
            .try_into()
            .map_err(|_| invalid("truncated header"))?;

        let header =
            RkBootHeader::from_bytes(header_bytes).ok_or_else(|| invalid("invalid header"))?;

        let mut blobs =
            Self::parse_entry(header.entry_471, CODE_471, bytes).map_err(|err| invalid(&err))?;
        blobs.extend(
            Self::parse_entry(header.entry_472, CODE_472, bytes).map_err(|err| invalid(&err))?,
        );

        if blobs.is_empty() {
            return Err(invalid("contains no MaskROM boot entries"));
        }

        Ok(blobs)
    }

    fn parse_entry(
        header: RkBootHeaderEntry,
        area: u16,
        bytes: &[u8],
    ) -> Result<Vec<Self>, String> {
        let entry_len = size_of::<RkBootEntryBytes>();
        if header.count > 0 && usize::from(header.size) < entry_len {
            return Err(format!("invalid boot entry size ({})", header.size));
        }

        let mut blobs = Vec::with_capacity(usize::from(header.count));
        for i in 0..header.count {
            let base = usize::try_from(header.offset)
                .map_err(|_| "boot entry offset overflow".to_owned())?;
            let offset = base
                .checked_add(usize::from(header.size) * usize::from(i))
                .ok_or_else(|| "boot entry offset overflow".to_owned())?;
            let entry_slice = bytes
                .get(offset..offset + entry_len)
                .ok_or_else(|| "truncated boot entry".to_owned())?;
            let entry_bytes: &RkBootEntryBytes = entry_slice
                .try_into()
                .map_err(|_| "truncated boot entry".to_owned())?;
            let entry = RkBootEntry::from_bytes(entry_bytes);

            let data_start = usize::try_from(entry.data_offset)
                .map_err(|_| "boot payload offset overflow".to_owned())?;
            let data_len = usize::try_from(entry.data_size)
                .map_err(|_| "boot payload size overflow".to_owned())?;
            let data_end = data_start
                .checked_add(data_len)
                .ok_or_else(|| "boot payload range overflow".to_owned())?;
            let data = bytes
                .get(data_start..data_end)
                .ok_or_else(|| "truncated boot payload".to_owned())?
                .to_vec();

            blobs.push(Self {
                area,
                data,
                delay: Duration::from_millis(u64::from(entry.data_delay)),
            });
        }

        Ok(blobs)
    }
}

async fn open_device(target: &Path) -> Result<platform::Device, Error> {
    platform::open(target).await
}

pub(super) async fn load_loader(
    plan: &FlashPlan,
    mut progress: impl FnMut(FlashUpdate),
) -> Result<(), Error> {
    let loader = require_artifact(&plan.artifacts, Role::Loader)?;
    let bytes = tokio::fs::read(&loader.path)
        .await
        .map_err(|source| fsx::Error::read(&loader.path, source))?;
    let blobs = BootBlob::parse_loader(&loader.path, &bytes)?;
    let total = blobs.iter().map(|blob| blob.data.len() as u64).sum();
    let mut device = open_device(&plan.target).await?;
    let mut progress = Progress::new(Some(total), &mut progress);
    download_boot(&mut device, &blobs, &mut progress).await
}

pub(super) async fn write_lba(
    specs: &[LbaSpec],
    plan: &FlashPlan,
    mut progress: impl FnMut(FlashUpdate),
) -> Result<(), Error> {
    let specs = resolve_writes(specs, &plan.artifacts)?;
    let mut writes = Vec::with_capacity(specs.len());
    let mut total = 0u64;
    for spec in specs {
        let file = File::open(&spec.artifact.path)
            .await
            .map_err(|source| fsx::Error::read(&spec.artifact.path, source))?;
        let size = file
            .metadata()
            .await
            .map_err(|source| fsx::Error::read(&spec.artifact.path, source))?
            .len();

        if let Some(limit) = spec.max_bytes
            && size > limit
        {
            return Err(Error::InvalidPlan(format!(
                "`{}` ({size} bytes) exceeds allocated region limit ({limit} bytes)",
                spec.artifact.path.display()
            )));
        }
        total = total
            .checked_add(size)
            .ok_or_else(|| Error::InvalidPlan("total write size overflows".into()))?;
        writes.push((
            spec.sector,
            spec.artifact.path.as_path(),
            file,
            spec.max_bytes,
        ));
    }

    let mut device = open_device(&plan.target).await?;
    write_images(&mut device, writes, total, &mut progress).await
}

pub(super) async fn write_root(
    plan: &FlashPlan,
    mut progress: impl FnMut(FlashUpdate),
) -> Result<(), Error> {
    let artifact = require_artifact(&plan.artifacts, Role::Root)?;
    let file = File::open(&artifact.path)
        .await
        .map_err(|source| fsx::Error::read(&artifact.path, source))?;
    let root_size = file
        .metadata()
        .await
        .map_err(|source| fsx::Error::read(&artifact.path, source))?
        .len();

    let sized = Artifact {
        size: root_size,
        ..artifact.clone()
    };
    let mut device = open_device(&plan.target).await?;
    let info = device
        .flash_info()
        .await
        .map_err(|err| Error::Rockusb(format!("failed to read flash info: {err}")))?;
    let (gpt, writes) = partitions::RK_ROOT.partition_in_memory(&[sized], info.sectors())?;
    let [spec] = writes.as_slice() else {
        return Err(Error::InvalidPlan(
            "unexpected rk-root partition layout".into(),
        ));
    };
    let root_sector = u32::try_from(spec.sector)
        .map_err(|_| Error::InvalidPlan("root partition sector overflows".into()))?;

    device
        .write_lba(0, &gpt.primary)
        .await
        .map_err(|err| Error::Rockusb(format!("failed to write primary GPT: {err}")))?;
    device
        .write_lba(gpt.backup_sector, &gpt.backup)
        .await
        .map_err(|err| {
            Error::Rockusb(format!(
                "failed to write backup GPT at sector {:#x}: {err}",
                gpt.backup_sector
            ))
        })?;

    write_images(
        &mut device,
        vec![(root_sector, spec.path.as_path(), file, Some(spec.max_bytes))],
        root_size,
        &mut progress,
    )
    .await
}

async fn write_images<F>(
    device: &mut platform::Device,
    writes: Vec<(u32, &Path, File, Option<u64>)>,
    total: u64,
    progress: &mut F,
) -> Result<(), Error>
where
    F: FnMut(FlashUpdate) + ?Sized,
{
    let mut progress = Progress::new(Some(total), progress);
    let mut buffer = vec![0u8; WRITE_CHUNK_SIZE];
    for (sector, path, mut file, max_bytes) in writes {
        write_lba_file(
            device,
            path,
            &mut file,
            sector,
            max_bytes,
            &mut buffer,
            &mut progress,
        )
        .await?;
    }

    device
        .reset()
        .await
        .map_err(|err| Error::Rockusb(format!("failed to reset device: {err}")))
}

async fn download_boot<F>(
    device: &mut platform::Device,
    blobs: &[BootBlob],
    progress: &mut Progress<'_, F>,
) -> Result<(), Error>
where
    F: FnMut(FlashUpdate) + ?Sized,
{
    for blob in blobs {
        device
            .write_maskrom_area(blob.area, &blob.data)
            .await
            .map_err(|err| {
                Error::Rockusb(format!(
                    "failed to write maskrom area {:#x}: {err}",
                    blob.area
                ))
            })?;
        progress.advance(blob.data.len() as u64);

        if !blob.delay.is_zero() {
            sleep(blob.delay).await;
        }
    }

    Ok(())
}

async fn write_lba_file<F>(
    device: &mut platform::Device,
    path: &Path,
    file: &mut File,
    mut sector: u32,
    max_bytes: Option<u64>,
    buffer: &mut [u8],
    progress: &mut Progress<'_, F>,
) -> Result<(), Error>
where
    F: FnMut(FlashUpdate) + ?Sized,
{
    let mut written = 0u64;
    loop {
        let read = read_chunk(file, path, buffer).await?;
        if read == 0 {
            break;
        }

        let padded = read.next_multiple_of(SECTOR_SIZE);
        written = written
            .checked_add(padded as u64)
            .ok_or_else(|| Error::InvalidPlan("total write size overflows".into()))?;
        if let Some(limit) = max_bytes
            && written > limit
        {
            return Err(Error::InvalidPlan(format!(
                "`{}` exceeds allocated region limit ({limit} bytes)",
                path.display()
            )));
        }

        if padded > read {
            buffer[read..padded].fill(0);
        }

        let sectors = u32::try_from(padded / SECTOR_SIZE).expect("chunk sectors fit in u32");
        device
            .write_lba(sector, &buffer[..padded])
            .await
            .map_err(|err| {
                Error::Rockusb(format!("failed to write LBA at sector {sector:#x}: {err}"))
            })?;

        sector = sector
            .checked_add(sectors)
            .ok_or_else(|| Error::InvalidPlan("LBA sector offset overflow".into()))?;
        progress.advance(read as u64);
    }

    Ok(())
}

async fn read_chunk(file: &mut File, path: &Path, buf: &mut [u8]) -> Result<usize, Error> {
    let mut offset = 0;
    while offset < buf.len() {
        let read = file
            .read(&mut buf[offset..])
            .await
            .map_err(|source| fsx::Error::read(path, source))?;
        if read == 0 {
            break;
        }
        offset += read;
    }
    Ok(offset)
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;

    use super::*;

    fn artifact(role: Role, size: u64) -> Artifact {
        Artifact {
            path: PathBuf::from(format!("/tmp/{role}.bin")),
            role,
            size,
        }
    }

    #[test]
    fn builds_writes_for_all_rk_lba_modes() {
        let spi_only = [artifact(Role::Uboot, 512)];
        let writes = resolve_writes(SPI, &spi_only).unwrap();
        assert_eq!(writes.len(), 1);
        assert_eq!(writes[0].sector, SPI_UBOOT_SECTOR);

        let idb_uboot = [artifact(Role::Idbloader, 512), artifact(Role::Uboot, 1024)];
        let writes = resolve_writes(IDBLOADER_UBOOT, &idb_uboot).unwrap();
        assert_eq!(writes.len(), 2);
        assert_eq!(writes[0].sector, IDBLOADER_SECTOR);
        assert_eq!(
            writes[0].max_bytes,
            Some(u64::from(UBOOT_SECTOR - IDBLOADER_SECTOR) * SECTOR_SIZE as u64)
        );
        assert_eq!(writes[1].sector, UBOOT_SECTOR);
        assert_eq!(writes[1].max_bytes, None);
    }

    #[test]
    fn rejects_invalid_or_empty_loader_bytes() {
        let path = Path::new("/tmp/loader.bin");
        assert!(matches!(
            BootBlob::parse_loader(path, b"short"),
            Err(Error::InvalidPlan(_))
        ));

        let invalid_magic = vec![0u8; size_of::<RkBootHeaderBytes>()];
        assert!(matches!(
            BootBlob::parse_loader(path, &invalid_magic),
            Err(Error::InvalidPlan(_))
        ));

        let mut empty_header = vec![0u8; size_of::<RkBootHeaderBytes>()];
        empty_header[0..4].copy_from_slice(b"BOOT");
        empty_header[4..6].copy_from_slice(&(size_of::<RkBootHeaderBytes>() as u16).to_le_bytes());
        assert!(matches!(
            BootBlob::parse_loader(path, &empty_header),
            Err(Error::InvalidPlan(_))
        ));
    }
}

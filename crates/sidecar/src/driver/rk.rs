//! `rk`: RockUSB driver for loading the MaskROM SPL loader (`rk-loader`) and
//! writing `root` (`0x40000`), SPI U-Boot (`0`), or `idbloader` (`0x40`) +
//! U-Boot (`0x4000`).

use std::path::Path;
use std::time::Duration;

use rockfile::boot::{
    RkBootEntry, RkBootEntryBytes, RkBootHeader, RkBootHeaderBytes, RkBootHeaderEntry,
};
use rockusb::device::{DeviceAsync, TransportAsync};
use rockusb::protocol::ResetOpcode;
use shared::catalog::{Artifact, Role};
use shared::fsx;
use shared::sidecar_protocol::{FlashPlan, FlashUpdate};
use tokio::fs::File;
use tokio::io::AsyncReadExt;
use tokio::time::sleep;

use super::{Progress, open_usb_device, require_artifact};
use crate::Error;

const CODE_471: u16 = 0x471;
const CODE_472: u16 = 0x472;
const SPI_UBOOT_SECTOR: u32 = 0;
const IDBLOADER_SECTOR: u32 = 0x40;
const UBOOT_SECTOR: u32 = 0x4000;
const ROOT_SECTOR: u32 = 0x40000;
const SECTOR_SIZE: usize = rockusb::protocol::SECTOR_SIZE as usize;
const MAX_WRITE_SECTORS: usize = 128;
const WRITE_CHUNK_SIZE: usize = MAX_WRITE_SECTORS * SECTOR_SIZE;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Mode {
    Loader,
    Root,
    Spi,
    IdbloaderUboot,
}

struct LbaWrite<'a> {
    sector: u32,
    artifact: &'a Artifact,
    max_bytes: Option<u64>,
}

impl Mode {
    fn build_writes(self, artifacts: &[Artifact]) -> Result<Vec<LbaWrite<'_>>, Error> {
        match self {
            Mode::Root => Ok(vec![LbaWrite {
                sector: ROOT_SECTOR,
                artifact: require_artifact(artifacts, Role::Root)?,
                max_bytes: None,
            }]),
            Mode::Spi => Ok(vec![LbaWrite {
                sector: SPI_UBOOT_SECTOR,
                artifact: require_artifact(artifacts, Role::Uboot)?,
                max_bytes: None,
            }]),
            Mode::IdbloaderUboot => {
                let max_idbloader = u64::from(UBOOT_SECTOR - IDBLOADER_SECTOR) * SECTOR_SIZE as u64;
                Ok(vec![
                    LbaWrite {
                        sector: IDBLOADER_SECTOR,
                        artifact: require_artifact(artifacts, Role::Idbloader)?,
                        max_bytes: Some(max_idbloader),
                    },
                    LbaWrite {
                        sector: UBOOT_SECTOR,
                        artifact: require_artifact(artifacts, Role::Uboot)?,
                        max_bytes: None,
                    },
                ])
            }
            Mode::Loader => Err(Error::InvalidPlan(
                "rk-loader does not produce LBA writes".into(),
            )),
        }
    }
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

        let mut blobs = Self::parse_entry(header.entry_471, CODE_471, bytes)
            .map_err(|err| invalid(&err))?;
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

async fn open_device(target: &Path) -> Result<rockusb::nusb::Device, Error> {
    let (device, _) = open_usb_device(
        target,
        "rockusb",
        Error::Rockusb,
        rockusb::nusb::devices,
        rockusb::nusb::Device::from_usb_device_info,
    )
    .await?;
    Ok(device)
}

pub(super) async fn write(
    mode: Mode,
    plan: &FlashPlan,
    mut progress: impl FnMut(FlashUpdate),
) -> Result<(), Error> {
    if mode == Mode::Loader {
        let loader = require_artifact(&plan.artifacts, Role::Loader)?;
        let bytes = tokio::fs::read(&loader.path)
            .await
            .map_err(|source| fsx::Error::read(&loader.path, source))?;
        let blobs = BootBlob::parse_loader(&loader.path, &bytes)?;
        let total = blobs.iter().map(|blob| blob.data.len() as u64).sum();
        let mut device = open_device(&plan.target).await?;
        let mut progress = Progress::new(Some(total), &mut progress);
        return download_boot(&mut device, &blobs, &mut progress).await;
    }

    let specs = mode.build_writes(&plan.artifacts)?;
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
        writes.push((spec.sector, &spec.artifact.path, file));
    }

    let mut device = open_device(&plan.target).await?;
    let mut progress = Progress::new(Some(total), &mut progress);

    let mut buffer = vec![0u8; WRITE_CHUNK_SIZE];
    for (sector, path, mut file) in writes {
        write_lba_file(&mut device, path, &mut file, sector, &mut buffer, &mut progress).await?;
    }

    device
        .reset_device(ResetOpcode::Reset)
        .await
        .map_err(|err| Error::Rockusb(format!("failed to reset device: {err}")))
}

async fn download_boot<T, F>(
    device: &mut DeviceAsync<T>,
    blobs: &[BootBlob],
    progress: &mut Progress<'_, F>,
) -> Result<(), Error>
where
    T: TransportAsync,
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

async fn write_lba_file<T, F>(
    device: &mut DeviceAsync<T>,
    path: &Path,
    file: &mut File,
    mut sector: u32,
    buffer: &mut [u8],
    progress: &mut Progress<'_, F>,
) -> Result<(), Error>
where
    T: TransportAsync,
    F: FnMut(FlashUpdate) + ?Sized,
{
    loop {
        let read = read_chunk(file, path, buffer).await?;
        if read == 0 {
            break;
        }

        let padded = read.next_multiple_of(SECTOR_SIZE);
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
        let root_only = [artifact(Role::Root, 512)];
        let writes = Mode::Root.build_writes(&root_only).unwrap();
        assert_eq!(writes.len(), 1);
        assert_eq!(writes[0].sector, ROOT_SECTOR);
        assert_eq!(writes[0].max_bytes, None);

        let spi_only = [artifact(Role::Uboot, 512)];
        let writes = Mode::Spi.build_writes(&spi_only).unwrap();
        assert_eq!(writes.len(), 1);
        assert_eq!(writes[0].sector, SPI_UBOOT_SECTOR);

        let idb_uboot = [artifact(Role::Idbloader, 512), artifact(Role::Uboot, 1024)];
        let writes = Mode::IdbloaderUboot.build_writes(&idb_uboot).unwrap();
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
        empty_header[4..6]
            .copy_from_slice(&(size_of::<RkBootHeaderBytes>() as u16).to_le_bytes());
        assert!(matches!(
            BootBlob::parse_loader(path, &empty_header),
            Err(Error::InvalidPlan(_))
        ));
    }
}

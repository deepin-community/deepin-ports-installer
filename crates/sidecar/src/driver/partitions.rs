//! Partitioned block-device writes (`dd-boot-root`, `dd-efi-root`, `dd-root`, `dd-th1520`, `dd-a733`)
//! and in-memory GPT buffer construction for non-block writers (such as RockUSB `rk-root`):
//! lay out a GPT partition table, then write each partition image and any extra bootloader.

use std::io::{self, Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};

use gptman::{GPT, GPTPartitionEntry};
use shared::catalog::{Artifact, Role, SectorSize};
use shared::fsx::{self, BUFFER_SIZE};
use shared::sidecar::{FlashPlan, FlashUpdate};
use tokio::fs::File;
use uuid::{Builder, Uuid};

use super::{Progress, block, require_artifact};
use crate::Error;

const GPT_ENTRY_ARRAY_BYTES: u64 = 128 * 128;

const TYPE_LINUX_FS: [u8; 16] =
    Uuid::from_u128(0x0fc63daf_8483_4772_8e79_3d69d8477de4).to_bytes_le();
const TYPE_EFI_SYSTEM: [u8; 16] =
    Uuid::from_u128(0xc12a7328_f81f_11d2_ba4b_00a0c93ec93b).to_bytes_le();
const TYPE_LINUX_SWAP: [u8; 16] =
    Uuid::from_u128(0x0657fd6d_a4ab_43c4_84e5_0933c84b4f4f).to_bytes_le();

const A733_BOOT0_OFFSET: u64 = 256 * 512;
const A733_UBOOT_OFFSET: u64 = 24576 * 512;
const A733_ROOT_OFFSET: u64 = 65536 * 512;
const RK_ROOT_OFFSET: u64 = 0x40000 * 512;

#[derive(Clone, Copy)]
pub(super) struct LayoutRecipe(fn(&[Artifact], &mut LayoutBuilder) -> Result<(), Error>);

pub(super) const ROOT: LayoutRecipe = LayoutRecipe(root_layout);
pub(super) const BOOT_ROOT: LayoutRecipe = LayoutRecipe(boot_root_layout);
pub(super) const EFI_ROOT: LayoutRecipe = LayoutRecipe(efi_root_layout);
pub(super) const TH1520: LayoutRecipe = LayoutRecipe(th1520_layout);
pub(super) const A733: LayoutRecipe = LayoutRecipe(a733_layout);
pub(super) const RK_ROOT: LayoutRecipe = LayoutRecipe(rk_root_layout);

impl LayoutRecipe {
    async fn partition_target(self, plan: &FlashPlan) -> Result<PreparedDisk, Error> {
        let plan = plan.clone();
        let sector_size = plan.sector_size;
        let sector_bytes = sector_size.bytes();

        tokio::task::spawn_blocking(move || -> Result<PreparedDisk, Error> {
            let mut target = block::Target::open(&plan.target, true)?;

            let disk_bytes = target.size_bytes(&plan.target)?;
            if disk_bytes < Layout::min_gpt_sectors(sector_size) * sector_bytes {
                return Err(Error::InvalidPlan(format!(
                    "target `{}` ({disk_bytes} bytes) is too small for a GPT partition table",
                    plan.target.display()
                )));
            }

            let writes = target.with_io(&plan.target, |rw| {
                self.write_gpt_layout(&plan.artifacts, sector_size, rw)
            })?;

            Ok(PreparedDisk {
                target,
                sector_size,
                writes,
            })
        })
        .await
        .map_err(|err| Error::Io(std::io::Error::other(err)))?
    }

    pub(super) fn partition_in_memory(
        self,
        artifacts: &[Artifact],
        total_sectors: u32,
    ) -> Result<(GptDisk, Vec<WriteSpec>), Error> {
        let sector_size = SectorSize::Bytes512;
        let sector_bytes = sector_size.bytes();
        if u64::from(total_sectors) < Layout::min_gpt_sectors(sector_size) {
            return Err(Error::InvalidPlan(format!(
                "target storage ({} bytes) is too small for a GPT partition table",
                u64::from(total_sectors) * sector_bytes
            )));
        }

        let entry_sectors = GPT_ENTRY_ARRAY_BYTES.div_ceil(sector_bytes);
        let primary_sectors = (entry_sectors + 2) as usize;
        let backup_sectors = (entry_sectors + 1) as u32;
        let mut disk = GptDisk {
            primary: vec![0u8; primary_sectors * sector_bytes as usize],
            backup: vec![0u8; backup_sectors as usize * sector_bytes as usize],
            backup_sector: total_sectors - backup_sectors,
            total_bytes: u64::from(total_sectors) * sector_bytes,
            pos: 0,
        };
        let writes = self.write_gpt_layout(artifacts, sector_size, &mut disk)?;
        Ok((disk, writes))
    }

    fn write_gpt_layout<RW>(
        self,
        artifacts: &[Artifact],
        sector_size: SectorSize,
        mut rw: &mut RW,
    ) -> Result<Vec<WriteSpec>, Error>
    where
        RW: Read + Write + Seek + ?Sized,
    {
        let sector_bytes = sector_size.bytes();
        GPT::write_protective_mbr_into(&mut rw, sector_bytes)?;
        let mut gpt = GPT::new_from(&mut rw, sector_bytes, random_guid()?)?;
        let Layout { partitions, writes } = self.build_layout(
            artifacts,
            gpt.header.first_usable_lba,
            gpt.header.last_usable_lba,
            sector_size,
        )?;

        for (index, part) in partitions.into_iter().enumerate() {
            let number = u32::try_from(index + 1)
                .map_err(|_| Error::InvalidPlan("too many partitions".into()))?;
            gpt[number] = GPTPartitionEntry {
                partition_type_guid: part.type_guid,
                unique_partition_guid: random_guid()?,
                starting_lba: part.starting_lba,
                ending_lba: part.ending_lba,
                attribute_bits: 0,
                partition_name: part.name.into(),
            };
        }

        gpt.write_into(rw)?;
        Ok(writes)
    }

    fn build_layout(
        self,
        artifacts: &[Artifact],
        first_usable: u64,
        last_usable: u64,
        sector_size: SectorSize,
    ) -> Result<Layout, Error> {
        let mut builder = LayoutBuilder::new(first_usable, last_usable, sector_size);
        (self.0)(artifacts, &mut builder)?;
        Ok(builder.finish())
    }
}

fn root_layout(artifacts: &[Artifact], builder: &mut LayoutBuilder) -> Result<(), Error> {
    let root = require_artifact(artifacts, Role::Root)?;
    builder.add_rest("root", TYPE_LINUX_FS, root)
}

fn boot_root_layout(artifacts: &[Artifact], builder: &mut LayoutBuilder) -> Result<(), Error> {
    let boot = require_artifact(artifacts, Role::Boot)?;
    let root = require_artifact(artifacts, Role::Root)?;
    let boot_sectors = builder.gib(2).max(builder.sectors_for(boot.size));
    builder.add_fixed("boot", TYPE_LINUX_FS, boot_sectors, Some(boot))?;
    builder.add_rest("root", TYPE_LINUX_FS, root)
}

fn efi_root_layout(artifacts: &[Artifact], builder: &mut LayoutBuilder) -> Result<(), Error> {
    let efi = require_artifact(artifacts, Role::Efi)?;
    let root = require_artifact(artifacts, Role::Root)?;
    let efi_sectors = builder.mib(512).max(builder.sectors_for(efi.size));
    builder.add_fixed("efi", TYPE_EFI_SYSTEM, efi_sectors, Some(efi))?;
    builder.add_rest("root", TYPE_LINUX_FS, root)
}

fn th1520_layout(artifacts: &[Artifact], builder: &mut LayoutBuilder) -> Result<(), Error> {
    let boot = require_artifact(artifacts, Role::Boot)?;
    let root = require_artifact(artifacts, Role::Root)?;
    let reserved_sectors = builder.mib(2);
    let boot_sectors = builder.mib(500).max(builder.sectors_for(boot.size));
    let swap_sectors = builder.gib(4);
    builder.add_fixed("reserved", TYPE_LINUX_FS, reserved_sectors, None)?;
    builder.add_fixed("boot", TYPE_LINUX_FS, boot_sectors, Some(boot))?;
    builder.add_fixed("swap", TYPE_LINUX_SWAP, swap_sectors, None)?;
    builder.add_rest("root", TYPE_LINUX_FS, root)
}

fn a733_layout(artifacts: &[Artifact], builder: &mut LayoutBuilder) -> Result<(), Error> {
    let boot0 = require_artifact(artifacts, Role::Boot0)?;
    let uboot = require_artifact(artifacts, Role::Uboot)?;
    let root = require_artifact(artifacts, Role::Root)?;

    let boot0_sector = A733_BOOT0_OFFSET / builder.sector_size;
    let uboot_sector = A733_UBOOT_OFFSET / builder.sector_size;
    let root_sector = A733_ROOT_OFFSET / builder.sector_size;

    if boot0_sector < builder.first_usable {
        return Err(Error::InvalidPlan(
            "a733 boot0 sector overlaps the primary GPT header".into(),
        ));
    }
    if builder.sectors_for(boot0.size) > uboot_sector - boot0_sector {
        return Err(Error::InvalidPlan(
            "a733 boot0 image exceeds the gap before uboot".into(),
        ));
    }
    if builder.sectors_for(uboot.size) > root_sector - uboot_sector {
        return Err(Error::InvalidPlan(
            "a733 uboot image exceeds the gap before root partition".into(),
        ));
    }

    builder.add_raw_region(boot0_sector, uboot_sector - boot0_sector, boot0);
    builder.add_raw_region(uboot_sector, root_sector - uboot_sector, uboot);
    builder.seek_to_byte(A733_ROOT_OFFSET);
    builder.add_rest("root", TYPE_LINUX_FS, root)
}

fn rk_root_layout(artifacts: &[Artifact], builder: &mut LayoutBuilder) -> Result<(), Error> {
    let root = require_artifact(artifacts, Role::Root)?;
    builder.seek_to_byte(RK_ROOT_OFFSET);
    builder.add_rest("root", TYPE_LINUX_FS, root)
}

#[derive(Debug, PartialEq, Eq)]
struct PartitionSpec {
    name: &'static str,
    type_guid: [u8; 16],
    starting_lba: u64,
    ending_lba: u64,
}

#[derive(Debug, PartialEq, Eq)]
pub(super) struct WriteSpec {
    pub(super) sector: u64,
    pub(super) max_bytes: u64,
    pub(super) path: PathBuf,
}

#[derive(Debug, PartialEq, Eq)]
struct Layout {
    partitions: Vec<PartitionSpec>,
    writes: Vec<WriteSpec>,
}

impl Layout {
    fn min_gpt_sectors(sector_size: SectorSize) -> u64 {
        2 * GPT_ENTRY_ARRAY_BYTES.div_ceil(sector_size.bytes()) + 4
    }
}

struct PreparedDisk {
    target: block::Target,
    sector_size: SectorSize,
    writes: Vec<WriteSpec>,
}

impl PreparedDisk {
    async fn write_all(
        self,
        target_path: &Path,
        progress: &mut impl FnMut(FlashUpdate),
    ) -> Result<(), Error> {
        let sector_bytes = self.sector_size.bytes();
        let mut total = 0u64;
        for spec in &self.writes {
            let actual = tokio::fs::metadata(&spec.path)
                .await
                .map_err(|source| fsx::Error::read(&spec.path, source))?
                .len();
            if actual > spec.max_bytes {
                return Err(Error::InvalidPlan(format!(
                    "`{}` ({actual} bytes) exceeds allocated region ({} bytes)",
                    spec.path.display(),
                    spec.max_bytes
                )));
            }
            total += actual;
        }

        let mut target = block::AsyncTarget::from(self.target);
        let mut progress = Progress::new(Some(total), progress);
        let mut buffer = vec![0u8; BUFFER_SIZE];

        for spec in &self.writes {
            target
                .seek(SeekFrom::Start(spec.sector * sector_bytes), target_path)
                .await?;

            let mut source = File::open(&spec.path)
                .await
                .map_err(|source| fsx::Error::read(&spec.path, source))?;

            target
                .copy_from(
                    &mut source,
                    &spec.path,
                    target_path,
                    &mut buffer,
                    Some(spec.max_bytes),
                    |read| progress.advance(read),
                )
                .await?;
        }

        target.finish(target_path, &mut progress).await?;

        Ok(())
    }
}

struct LayoutBuilder {
    sector_size: u64,
    first_usable: u64,
    cursor: u64,
    last_usable: u64,
    partitions: Vec<PartitionSpec>,
    writes: Vec<WriteSpec>,
}

impl LayoutBuilder {
    fn new(first_usable: u64, last_usable: u64, sector_size: SectorSize) -> Self {
        Self {
            sector_size: sector_size.bytes(),
            first_usable,
            cursor: first_usable,
            last_usable,
            partitions: Vec::new(),
            writes: Vec::new(),
        }
    }

    fn sectors_for(&self, bytes: u64) -> u64 {
        bytes.div_ceil(self.sector_size).max(1)
    }

    fn mib(&self, count: u64) -> u64 {
        count * ((1024 * 1024) / self.sector_size)
    }

    fn gib(&self, count: u64) -> u64 {
        self.mib(count * 1024)
    }

    fn seek_to_byte(&mut self, byte_offset: u64) -> u64 {
        let sector = byte_offset / self.sector_size;
        self.cursor = sector;
        sector
    }

    fn add_fixed(
        &mut self,
        name: &'static str,
        type_guid: [u8; 16],
        sectors: u64,
        artifact: Option<&Artifact>,
    ) -> Result<(), Error> {
        let start = self.cursor;
        let end = start
            .checked_add(sectors - 1)
            .ok_or_else(|| Error::InvalidPlan(format!("partition `{name}` size overflows")))?;
        if end > self.last_usable {
            return Err(Error::InvalidPlan(format!(
                "target is too small for partition `{name}`"
            )));
        }
        self.cursor = end + 1;
        self.push_partition(name, type_guid, start, end, artifact);
        Ok(())
    }

    fn add_rest(
        &mut self,
        name: &'static str,
        type_guid: [u8; 16],
        artifact: &Artifact,
    ) -> Result<(), Error> {
        let start = self.cursor;
        let min_sectors = self.sectors_for(artifact.size);
        if start > self.last_usable || self.last_usable - start + 1 < min_sectors {
            return Err(Error::InvalidPlan(format!(
                "target is too small for partition `{name}`"
            )));
        }
        let end = self.last_usable;
        self.cursor = end + 1;
        self.push_partition(name, type_guid, start, end, Some(artifact));
        Ok(())
    }

    fn add_raw_region(&mut self, sector: u64, sectors: u64, artifact: &Artifact) {
        self.writes.push(WriteSpec {
            sector,
            max_bytes: sectors * self.sector_size,
            path: artifact.path.clone(),
        });
    }

    fn push_partition(
        &mut self,
        name: &'static str,
        type_guid: [u8; 16],
        starting_lba: u64,
        ending_lba: u64,
        artifact: Option<&Artifact>,
    ) {
        self.partitions.push(PartitionSpec {
            name,
            type_guid,
            starting_lba,
            ending_lba,
        });
        if let Some(artifact) = artifact {
            self.writes.push(WriteSpec {
                sector: starting_lba,
                max_bytes: (ending_lba - starting_lba + 1) * self.sector_size,
                path: artifact.path.clone(),
            });
        }
    }

    fn finish(self) -> Layout {
        Layout {
            partitions: self.partitions,
            writes: self.writes,
        }
    }
}

pub(super) async fn write(
    recipe: LayoutRecipe,
    plan: &FlashPlan,
    mut progress: impl FnMut(FlashUpdate),
) -> Result<(), Error> {
    recipe
        .partition_target(plan)
        .await?
        .write_all(&plan.target, &mut progress)
        .await
}

pub(super) struct GptDisk {
    pub(super) primary: Vec<u8>,
    pub(super) backup: Vec<u8>,
    pub(super) backup_sector: u32,
    total_bytes: u64,
    pos: u64,
}

impl Seek for GptDisk {
    fn seek(&mut self, pos: SeekFrom) -> io::Result<u64> {
        let target: i128 = match pos {
            SeekFrom::Start(offset) => i128::from(offset),
            SeekFrom::Current(delta) => i128::from(self.pos) + i128::from(delta),
            SeekFrom::End(delta) => i128::from(self.total_bytes) + i128::from(delta),
        };
        self.pos = u64::try_from(target)
            .map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "invalid seek position"))?;
        Ok(self.pos)
    }
}

impl Read for GptDisk {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if buf.is_empty() || self.pos >= self.total_bytes {
            return Ok(0);
        }
        let backup_offset = self.total_bytes - self.backup.len() as u64;
        let count = if self.pos < self.primary.len() as u64 {
            let region = &self.primary[self.pos as usize..];
            let count = buf.len().min(region.len());
            buf[..count].copy_from_slice(&region[..count]);
            count
        } else if self.pos >= backup_offset {
            let region = &self.backup[(self.pos - backup_offset) as usize..];
            let count = buf.len().min(region.len());
            buf[..count].copy_from_slice(&region[..count]);
            count
        } else {
            // `gptman::GPTPartitionEntry::read_from` reads `size_of::<GPTPartitionEntry>()`
            // bytes, so reading entry 128 in tests crosses slightly past LBA 33.
            let gap = usize::try_from(backup_offset - self.pos).unwrap_or(buf.len());
            let count = buf.len().min(gap);
            buf[..count].fill(0);
            count
        };
        self.pos += count as u64;
        Ok(count)
    }
}

impl Write for GptDisk {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        if buf.is_empty() {
            return Ok(0);
        }
        let backup_offset = self.total_bytes - self.backup.len() as u64;
        let region = if self.pos < self.primary.len() as u64 {
            &mut self.primary[self.pos as usize..]
        } else if self.pos >= backup_offset && self.pos < self.total_bytes {
            &mut self.backup[(self.pos - backup_offset) as usize..]
        } else {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                format!("unexpected GPT write at byte offset {}", self.pos),
            ));
        };
        if buf.len() > region.len() {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                format!(
                    "GPT write of {} bytes at offset {} crosses region boundary",
                    buf.len(),
                    self.pos
                ),
            ));
        }
        region[..buf.len()].copy_from_slice(buf);
        self.pos += buf.len() as u64;
        Ok(buf.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

fn random_guid() -> Result<[u8; 16], Error> {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes)?;
    Ok(Builder::from_random_bytes(bytes).into_uuid().to_bytes_le())
}

#[cfg(test)]
mod tests {
    use std::fs;
    use std::path::Path;

    use shared::catalog::FlashVia;

    use super::*;
    use crate::testutils::TestDir;

    fn artifact(role: Role, size: u64) -> Artifact {
        Artifact {
            path: PathBuf::from(format!("/tmp/{role}.img")),
            role,
            size,
        }
    }

    #[test]
    fn builds_boot_root_and_efi_root_layouts_for_512_and_4k_sectors() {
        let boot_root = [artifact(Role::Boot, 1024), artifact(Role::Root, 4096)];
        let last_512 = 20_000_000;
        let layout = BOOT_ROOT
            .build_layout(&boot_root, 34, last_512, SectorSize::Bytes512)
            .unwrap();
        assert_eq!(layout.partitions.len(), 2);
        assert_eq!(layout.partitions[0].name, "boot");
        assert_eq!(layout.partitions[0].type_guid, TYPE_LINUX_FS);
        assert_eq!(layout.partitions[0].starting_lba, 34);
        assert_eq!(
            layout.partitions[0].ending_lba - layout.partitions[0].starting_lba + 1,
            2 * 1024 * 2048
        );
        assert_eq!(layout.partitions[1].name, "root");
        assert_eq!(layout.partitions[1].ending_lba, last_512);
        assert_eq!(layout.writes.len(), 2);

        let efi_root = [artifact(Role::Efi, 1024), artifact(Role::Root, 4096)];
        let last_4k = 2_000_000;
        let layout = EFI_ROOT
            .build_layout(&efi_root, 6, last_4k, SectorSize::Bytes4096)
            .unwrap();
        assert_eq!(layout.partitions[0].name, "efi");
        assert_eq!(layout.partitions[0].type_guid, TYPE_EFI_SYSTEM);
        assert_eq!(layout.partitions[0].starting_lba, 6);
        assert_eq!(
            layout.partitions[0].ending_lba - layout.partitions[0].starting_lba + 1,
            512 * 256
        );
        assert_eq!(layout.partitions[1].ending_lba, last_4k);
    }

    #[test]
    fn builds_th1520_layout_with_reserved_and_swap_partitions() {
        let artifacts = [artifact(Role::Boot, 1024), artifact(Role::Root, 4096)];
        let last_lba = 30_000_000;
        let layout = TH1520
            .build_layout(&artifacts, 34, last_lba, SectorSize::Bytes512)
            .unwrap();

        let names: Vec<&str> = layout.partitions.iter().map(|p| p.name).collect();
        assert_eq!(names, ["reserved", "boot", "swap", "root"]);
        assert_eq!(layout.partitions[2].type_guid, TYPE_LINUX_SWAP);
        // Only boot and root are written; reserved and swap are partition-only.
        assert_eq!(layout.writes.len(), 2);
        assert_eq!(layout.writes[0].sector, layout.partitions[1].starting_lba);
        assert_eq!(layout.writes[1].sector, layout.partitions[3].starting_lba);
    }

    #[test]
    fn builds_a733_layout_and_checks_bootloader_gaps() {
        let artifacts = [
            artifact(Role::Boot0, 1024),
            artifact(Role::Uboot, 2048),
            artifact(Role::Root, 4096),
        ];
        let layout = A733
            .build_layout(&artifacts, 34, 200_000, SectorSize::Bytes512)
            .unwrap();
        assert_eq!(layout.partitions.len(), 1);
        assert_eq!(layout.partitions[0].starting_lba, 65536);
        assert_eq!(layout.writes.len(), 3);
        assert_eq!(layout.writes[0].sector, 256);
        assert_eq!(layout.writes[1].sector, 24576);
        assert_eq!(layout.writes[2].sector, 65536);

        let oversized_boot0 = [
            artifact(Role::Boot0, (24576 - 256) * 512 + 1),
            artifact(Role::Uboot, 2048),
            artifact(Role::Root, 4096),
        ];
        assert!(matches!(
            A733.build_layout(&oversized_boot0, 34, 200_000, SectorSize::Bytes512),
            Err(Error::InvalidPlan(_))
        ));

        let oversized_uboot = [
            artifact(Role::Boot0, 1024),
            artifact(Role::Uboot, (65536 - 24576) * 512 + 1),
            artifact(Role::Root, 4096),
        ];
        assert!(matches!(
            A733.build_layout(&oversized_uboot, 34, 200_000, SectorSize::Bytes512),
            Err(Error::InvalidPlan(_))
        ));
    }

    #[test]
    fn rejects_undersized_disk_for_partition() {
        let artifacts = [artifact(Role::Root, 100 * 512)];
        assert!(matches!(
            ROOT.build_layout(&artifacts, 34, 50, SectorSize::Bytes512),
            Err(Error::InvalidPlan(_))
        ));
    }

    #[tokio::test]
    async fn rejects_region_write_when_file_exceeds_allocated_limit() {
        let dir = TestDir::new("partitions", "oversized-region");
        let source_path = dir.join("root.img");
        let target_path = dir.join("disk.img");

        fs::write(&source_path, vec![0xABu8; 512]).unwrap();
        fs::write(&target_path, vec![0u8; 256 * 1024]).unwrap();

        let plan = FlashPlan {
            via: FlashVia::DdRoot,
            target: target_path.clone(),
            sector_size: SectorSize::Bytes512,
            artifacts: vec![Artifact {
                path: source_path.clone(),
                role: Role::Root,
                size: 512,
            }],
        };

        let mut prepared = ROOT.partition_target(&plan).await.unwrap();
        prepared.writes[0].max_bytes = 512;
        fs::write(&source_path, vec![0xCDu8; 1024]).unwrap();

        let err = prepared
            .write_all(Path::new(&target_path), &mut |_| {})
            .await
            .unwrap_err();
        assert!(matches!(err, Error::InvalidPlan(_)));
    }

    #[tokio::test]
    async fn writes_4k_sector_gpt_table_and_aligned_root_partition() {
        let dir = TestDir::new("partitions", "gpt-4k");
        let source_path = dir.join("root.img");
        let target_path = dir.join("disk.img");

        let payload: Vec<u8> = (0..5000).map(|i| (i % 251) as u8).collect();
        fs::write(&source_path, &payload).unwrap();
        fs::write(&target_path, vec![0u8; 256 * 1024]).unwrap();

        let plan = FlashPlan {
            via: FlashVia::DdRoot,
            target: target_path.clone(),
            sector_size: SectorSize::Bytes4096,
            artifacts: vec![Artifact {
                path: source_path,
                role: Role::Root,
                size: payload.len() as u64,
            }],
        };

        let mut reports = Vec::new();
        write(ROOT, &plan, |update| reports.push(update))
            .await
            .unwrap();
        assert_eq!(reports.last(), Some(&FlashUpdate::Sync));
        assert!(matches!(
            reports.iter().rev().nth(1),
            Some(FlashUpdate::Write(amount))
                if amount.done == payload.len() as u64 && amount.total == Some(payload.len() as u64)
        ));

        let mut file = fs::File::open(&target_path).unwrap();
        let gpt = GPT::read_from(&mut file, 4096).unwrap();
        assert_eq!(gpt.header.first_usable_lba, 6);
        let root_entry = &gpt[1];
        assert_eq!(root_entry.starting_lba, 6);
        assert_eq!(root_entry.starting_lba * 4096, 24_576);

        let disk = fs::read(&target_path).unwrap();
        assert_eq!(&disk[24_576..24_576 + payload.len()], payload.as_slice());
    }

    #[test]
    fn partitions_rk_root_in_memory_with_primary_and_backup_gpt() {
        let sector_bytes = SectorSize::Bytes512.bytes();
        let start_sector = RK_ROOT_OFFSET / sector_bytes;
        let total_sectors = 120_832_000u32;
        let root = [artifact(Role::Root, 4 * 1024 * 1024)];

        let (mut disk, writes) = RK_ROOT.partition_in_memory(&root, total_sectors).unwrap();
        assert_eq!(disk.backup_sector, total_sectors - 33);
        assert_eq!(writes.len(), 1);
        assert_eq!(writes[0].sector, start_sector);
        assert_eq!(
            writes[0].max_bytes,
            (u64::from(total_sectors) - 34 - start_sector + 1) * sector_bytes
        );

        let gpt = GPT::read_from(&mut disk, sector_bytes).unwrap();
        assert_eq!(gpt.header.primary_lba, 1);
        assert_eq!(gpt[1].starting_lba, start_sector);
        assert_eq!(gpt[1].ending_lba, u64::from(total_sectors) - 34);
        assert_eq!(gpt[1].partition_name.as_str(), "root");

        // Corrupt primary GPT header to verify backup GPT recovery.
        disk.primary[512..520].fill(0);
        let recovered = GPT::read_from(&mut disk, sector_bytes).unwrap();
        assert_eq!(recovered.header.primary_lba, u64::from(total_sectors) - 1);
        assert_eq!(recovered[1], gpt[1]);

        let (mut max_disk, _) = RK_ROOT
            .partition_in_memory(&[artifact(Role::Root, 512)], u32::MAX)
            .unwrap();
        let max_gpt = GPT::read_from(&mut max_disk, sector_bytes).unwrap();
        assert_eq!(max_gpt[1].ending_lba, u64::from(u32::MAX) - 34);

        let min_fit = start_sector as u32 + 33 + 10;
        assert!(matches!(
            RK_ROOT.partition_in_memory(&[artifact(Role::Root, 512)], 0),
            Err(Error::InvalidPlan(_))
        ));
        assert!(matches!(
            RK_ROOT.partition_in_memory(&[artifact(Role::Root, 512)], start_sector as u32 + 33),
            Err(Error::InvalidPlan(_))
        ));
        assert!(matches!(
            RK_ROOT.partition_in_memory(&[artifact(Role::Root, 10 * sector_bytes + 1)], min_fit),
            Err(Error::InvalidPlan(_))
        ));
    }
}

//! Partitioned block-device writes (`dd-boot-root`, `dd-efi-root`, `dd-root`, `dd-th1520`, `dd-a733`):
//! lay out a GPT partition table, then write each partition image and any extra bootloader.

use std::io::{Seek, SeekFrom};
use std::path::{Path, PathBuf};

use gptman::{GPT, GPTPartitionEntry};
use shared::catalog::{Artifact, Role};
use shared::fsx::{self, BUFFER_SIZE};
use shared::sidecar_protocol::{FlashPlan, FlashUpdate, SectorSize};
use tokio::fs::File;
use tokio::io::AsyncSeekExt;
use uuid::{Builder, Uuid};

use super::{Progress, copy, require_artifact, sync_target};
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

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Mode {
    BootRoot,
    EfiRoot,
    Root,
    Th1520,
    A733,
}

impl Mode {
    async fn partition_target(self, plan: &FlashPlan) -> Result<PreparedDisk, Error> {
        let plan = plan.clone();
        let sector_size = plan.sector_size;
        let sector_bytes = sector_size.bytes();

        tokio::task::spawn_blocking(move || -> Result<PreparedDisk, Error> {
            let mut target = std::fs::OpenOptions::new()
                .read(true)
                .write(true)
                .open(&plan.target)
                .map_err(|source| fsx::Error::write(&plan.target, source))?;

            let disk_bytes = target
                .seek(SeekFrom::End(0))
                .map_err(|source| fsx::Error::write(&plan.target, source))?;
            if disk_bytes < Layout::min_gpt_sectors(sector_size) * sector_bytes {
                return Err(Error::InvalidPlan(format!(
                    "target `{}` ({disk_bytes} bytes) is too small for a GPT partition table",
                    plan.target.display()
                )));
            }

            GPT::write_protective_mbr_into(&mut target, sector_bytes)?;
            let mut gpt = GPT::new_from(&mut target, sector_bytes, random_guid()?)?;

            let Layout { partitions, writes } = self.build_layout(
                &plan.artifacts,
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

            gpt.write_into(&mut target)?;
            Ok(PreparedDisk {
                file: target,
                sector_size,
                writes,
            })
        })
        .await
        .map_err(|err| Error::Io(std::io::Error::other(err)))?
    }

    fn build_layout(
        self,
        artifacts: &[Artifact],
        first_usable: u64,
        last_usable: u64,
        sector_size: SectorSize,
    ) -> Result<Layout, Error> {
        let mut builder = LayoutBuilder::new(first_usable, last_usable, sector_size);

        match self {
            Mode::Root => {
                let root = require_artifact(artifacts, Role::Root)?;
                builder.add_rest("root", TYPE_LINUX_FS, root)?;
            }
            Mode::BootRoot => {
                let boot = require_artifact(artifacts, Role::Boot)?;
                let root = require_artifact(artifacts, Role::Root)?;
                let boot_sectors = builder.gib(2).max(builder.sectors_for(boot.size));
                builder.add_fixed("boot", TYPE_LINUX_FS, boot_sectors, Some(boot))?;
                builder.add_rest("root", TYPE_LINUX_FS, root)?;
            }
            Mode::EfiRoot => {
                let efi = require_artifact(artifacts, Role::Efi)?;
                let root = require_artifact(artifacts, Role::Root)?;
                let efi_sectors = builder.mib(512).max(builder.sectors_for(efi.size));
                builder.add_fixed("efi", TYPE_EFI_SYSTEM, efi_sectors, Some(efi))?;
                builder.add_rest("root", TYPE_LINUX_FS, root)?;
            }
            Mode::Th1520 => {
                let boot = require_artifact(artifacts, Role::Boot)?;
                let root = require_artifact(artifacts, Role::Root)?;
                let reserved_sectors = builder.mib(2);
                let boot_sectors = builder.mib(500).max(builder.sectors_for(boot.size));
                let swap_sectors = builder.gib(4);
                builder.add_fixed("reserved", TYPE_LINUX_FS, reserved_sectors, None)?;
                builder.add_fixed("boot", TYPE_LINUX_FS, boot_sectors, Some(boot))?;
                builder.add_fixed("swap", TYPE_LINUX_SWAP, swap_sectors, None)?;
                builder.add_rest("root", TYPE_LINUX_FS, root)?;
            }
            Mode::A733 => {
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
                builder.add_rest("root", TYPE_LINUX_FS, root)?;
            }
        }

        Ok(builder.finish())
    }
}

#[derive(Debug, PartialEq, Eq)]
struct PartitionSpec {
    name: &'static str,
    type_guid: [u8; 16],
    starting_lba: u64,
    ending_lba: u64,
}

#[derive(Debug, PartialEq, Eq)]
struct WriteSpec {
    sector: u64,
    max_bytes: u64,
    path: PathBuf,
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
    file: std::fs::File,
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

        let mut target = File::from_std(self.file);
        let mut progress = Progress::new(Some(total), progress);
        let mut buffer = vec![0u8; BUFFER_SIZE];

        for spec in &self.writes {
            target
                .seek(SeekFrom::Start(spec.sector * sector_bytes))
                .await
                .map_err(|source| fsx::Error::write(target_path, source))?;

            let mut source = File::open(&spec.path)
                .await
                .map_err(|source| fsx::Error::read(&spec.path, source))?;

            copy(
                &mut source,
                &spec.path,
                &mut target,
                target_path,
                &mut buffer,
                Some(spec.max_bytes),
                |read| progress.advance(read),
            )
            .await?;
        }

        sync_target(&target, target_path, &mut progress).await?;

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
    mode: Mode,
    plan: &FlashPlan,
    mut progress: impl FnMut(FlashUpdate),
) -> Result<(), Error> {
    mode.partition_target(plan)
        .await?
        .write_all(&plan.target, &mut progress)
        .await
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
        let layout = Mode::BootRoot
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
        let layout = Mode::EfiRoot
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
        let layout = Mode::Th1520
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
        let layout = Mode::A733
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
            Mode::A733.build_layout(&oversized_boot0, 34, 200_000, SectorSize::Bytes512),
            Err(Error::InvalidPlan(_))
        ));

        let oversized_uboot = [
            artifact(Role::Boot0, 1024),
            artifact(Role::Uboot, (65536 - 24576) * 512 + 1),
            artifact(Role::Root, 4096),
        ];
        assert!(matches!(
            Mode::A733.build_layout(&oversized_uboot, 34, 200_000, SectorSize::Bytes512),
            Err(Error::InvalidPlan(_))
        ));
    }

    #[test]
    fn rejects_undersized_disk_for_partition() {
        let artifacts = [artifact(Role::Root, 100 * 512)];
        assert!(matches!(
            Mode::Root.build_layout(&artifacts, 34, 50, SectorSize::Bytes512),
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

        let mut prepared = Mode::Root.partition_target(&plan).await.unwrap();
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
        write(Mode::Root, &plan, |update| reports.push(update))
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
        assert_eq!(
            &disk[24_576..24_576 + payload.len()],
            payload.as_slice()
        );
    }
}

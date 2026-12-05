//! Partitioned block-device writes (`dd-boot-root`, `dd-efi-root`, `dd-root`, `dd-th1520`, `dd-a733`):
//! lay out a GPT partition table, then write each partition image and any extra bootloader.

mod a733;
mod th1520;

use std::io::{Seek, SeekFrom};
use std::path::{Path, PathBuf};

use gptman::{GPT, GPTPartitionEntry};
use shared::catalog::{Artifact, FlashVia, Role};
use shared::fsx::{self, BUFFER_SIZE};
use shared::sidecar_protocol::{FlashPlan, FlashUpdate, is_supported_sector_size};
use tokio::fs::File;
use tokio::io::AsyncSeekExt;
use uuid::{Builder, Uuid};

use super::{Progress, copy, sync_target};
use crate::{Error, Result};

const GPT_ENTRY_ARRAY_BYTES: u64 = 128 * 128;

fn validate_sector_size(sector_size: u64) -> Result<u64> {
    if is_supported_sector_size(sector_size) {
        Ok(sector_size)
    } else {
        Err(Error::InvalidPlan(format!(
            "unsupported GPT sector size `{sector_size}`; expected 512 or 4096"
        )))
    }
}

fn mib_sectors(sector_size: u64) -> u64 {
    (1024 * 1024) / sector_size
}

fn gib_sectors(sector_size: u64) -> u64 {
    1024 * mib_sectors(sector_size)
}

fn min_gpt_sectors(sector_size: u64) -> u64 {
    2 * GPT_ENTRY_ARRAY_BYTES.div_ceil(sector_size) + 4
}

const TYPE_LINUX_FS: [u8; 16] =
    Uuid::from_u128(0x0fc63daf_8483_4772_8e79_3d69d8477de4).to_bytes_le();
const TYPE_EFI_SYSTEM: [u8; 16] =
    Uuid::from_u128(0xc12a7328_f81f_11d2_ba4b_00a0c93ec93b).to_bytes_le();
const TYPE_LINUX_SWAP: [u8; 16] =
    Uuid::from_u128(0x0657fd6d_a4ab_43c4_84e5_0933c84b4f4f).to_bytes_le();

struct PartitionSpec {
    name: &'static str,
    type_guid: [u8; 16],
    starting_lba: u64,
    ending_lba: u64,
}

impl PartitionSpec {
    fn new(
        name: &'static str,
        type_guid: [u8; 16],
        (starting_lba, ending_lba): (u64, u64),
    ) -> Self {
        Self {
            name,
            type_guid,
            starting_lba,
            ending_lba,
        }
    }
}

struct WriteSpec {
    sector: u64,
    max_bytes: u64,
    path: PathBuf,
}

impl WriteSpec {
    fn partition((start, end): (u64, u64), artifact: &Artifact, sector_size: u64) -> Self {
        Self {
            sector: start,
            max_bytes: (end - start + 1) * sector_size,
            path: artifact.path.clone(),
        }
    }

    fn region(sector: u64, sectors: u64, artifact: &Artifact, sector_size: u64) -> Self {
        Self {
            sector,
            max_bytes: sectors * sector_size,
            path: artifact.path.clone(),
        }
    }
}

struct Layout {
    partitions: Vec<PartitionSpec>,
    writes: Vec<WriteSpec>,
}

struct TwoParts {
    role: Role,
    name: &'static str,
    type_guid: [u8; 16],
    min_sectors: u64,
}

pub(super) async fn write(plan: &FlashPlan, mut progress: impl FnMut(FlashUpdate)) -> Result<()> {
    let sector_size = validate_sector_size(plan.sector_size)?;
    let (file, writes) = partition_target(plan, sector_size).await?;
    write_regions(&plan.target, file, sector_size, &writes, &mut progress).await
}

async fn partition_target(
    plan: &FlashPlan,
    sector_size: u64,
) -> Result<(std::fs::File, Vec<WriteSpec>)> {
    let plan = plan.clone();

    tokio::task::spawn_blocking(move || -> Result<(std::fs::File, Vec<WriteSpec>)> {
        let mut target = std::fs::OpenOptions::new()
            .read(true)
            .write(true)
            .open(&plan.target)
            .map_err(|source| fsx::Error::write(&plan.target, source))?;

        let disk_bytes = target
            .seek(SeekFrom::End(0))
            .map_err(|source| fsx::Error::write(&plan.target, source))?;
        if disk_bytes < min_gpt_sectors(sector_size) * sector_size {
            return Err(Error::InvalidPlan(format!(
                "target `{}` ({disk_bytes} bytes) is too small for a GPT partition table",
                plan.target.display()
            )));
        }

        GPT::write_protective_mbr_into(&mut target, sector_size)?;
        let mut gpt = GPT::new_from(&mut target, sector_size, random_guid()?)?;

        let Layout { partitions, writes } = build_layout(
            plan.via,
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
        Ok((target, writes))
    })
    .await
    .map_err(|err| Error::Io(std::io::Error::other(err)))?
}

async fn write_regions(
    target_path: &Path,
    file: std::fs::File,
    sector_size: u64,
    writes: &[WriteSpec],
    progress: &mut impl FnMut(FlashUpdate),
) -> Result<()> {
    let mut total = 0u64;
    for spec in writes {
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

    let mut target = File::from_std(file);
    let mut progress = Progress::new(Some(total), progress);
    let mut buffer = vec![0u8; BUFFER_SIZE];

    for spec in writes {
        target
            .seek(SeekFrom::Start(spec.sector * sector_size))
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

fn build_layout(
    via: FlashVia,
    artifacts: &[Artifact],
    first_usable: u64,
    last_usable: u64,
    sector_size: u64,
) -> Result<Layout> {
    match via {
        FlashVia::DdBootRoot => layout_two_partitions(
            artifacts,
            first_usable,
            last_usable,
            sector_size,
            TwoParts {
                role: Role::Boot,
                name: "boot",
                type_guid: TYPE_LINUX_FS,
                min_sectors: 2 * gib_sectors(sector_size),
            },
        ),
        FlashVia::DdEfiRoot => layout_two_partitions(
            artifacts,
            first_usable,
            last_usable,
            sector_size,
            TwoParts {
                role: Role::Efi,
                name: "efi",
                type_guid: TYPE_EFI_SYSTEM,
                min_sectors: 512 * mib_sectors(sector_size),
            },
        ),
        FlashVia::DdRoot => layout_root(artifacts, first_usable, last_usable, sector_size),
        FlashVia::DdTh1520 => th1520::layout(artifacts, first_usable, last_usable, sector_size),
        FlashVia::DdA733 => a733::layout(artifacts, first_usable, last_usable, sector_size),
        other => Err(Error::InvalidPlan(format!(
            "partitions driver does not support `{other}`"
        ))),
    }
}

fn layout_root(
    artifacts: &[Artifact],
    first_usable: u64,
    last_usable: u64,
    sector_size: u64,
) -> Result<Layout> {
    let root = Artifact::by_role(artifacts, Role::Root)?;
    let mut cursor = first_usable;
    let p1 = allocate_rest(
        &mut cursor,
        sectors_for(root.size, sector_size),
        last_usable,
        "root",
    )?;

    Ok(Layout {
        partitions: vec![PartitionSpec::new("root", TYPE_LINUX_FS, p1)],
        writes: vec![WriteSpec::partition(p1, root, sector_size)],
    })
}

fn layout_two_partitions(
    artifacts: &[Artifact],
    first_usable: u64,
    last_usable: u64,
    sector_size: u64,
    first_spec: TwoParts,
) -> Result<Layout> {
    let first = Artifact::by_role(artifacts, first_spec.role)?;
    let root = Artifact::by_role(artifacts, Role::Root)?;

    let mut cursor = first_usable;
    let first_sectors = first_spec
        .min_sectors
        .max(sectors_for(first.size, sector_size));
    let p1 = allocate_fixed(&mut cursor, first_sectors, last_usable, first_spec.name)?;
    let p2 = allocate_rest(
        &mut cursor,
        sectors_for(root.size, sector_size),
        last_usable,
        "root",
    )?;

    Ok(Layout {
        partitions: vec![
            PartitionSpec::new(first_spec.name, first_spec.type_guid, p1),
            PartitionSpec::new("root", TYPE_LINUX_FS, p2),
        ],
        writes: vec![
            WriteSpec::partition(p1, first, sector_size),
            WriteSpec::partition(p2, root, sector_size),
        ],
    })
}

fn sectors_for(bytes: u64, sector_size: u64) -> u64 {
    bytes.div_ceil(sector_size).max(1)
}

fn allocate_fixed(
    cursor: &mut u64,
    sectors: u64,
    last_usable: u64,
    label: &str,
) -> Result<(u64, u64)> {
    let start = *cursor;
    let end = start
        .checked_add(sectors - 1)
        .ok_or_else(|| Error::InvalidPlan(format!("partition `{label}` size overflows")))?;
    if end > last_usable {
        return Err(Error::InvalidPlan(format!(
            "target is too small for partition `{label}`"
        )));
    }
    *cursor = end + 1;
    Ok((start, end))
}

fn allocate_rest(
    cursor: &mut u64,
    min_sectors: u64,
    last_usable: u64,
    label: &str,
) -> Result<(u64, u64)> {
    let start = *cursor;
    if start > last_usable || last_usable - start + 1 < min_sectors {
        return Err(Error::InvalidPlan(format!(
            "target is too small for partition `{label}`"
        )));
    }
    *cursor = last_usable + 1;
    Ok((start, last_usable))
}

fn random_guid() -> Result<[u8; 16]> {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes)?;
    Ok(Builder::from_random_bytes(bytes).into_uuid().to_bytes_le())
}

#[cfg(test)]
mod tests {
    use std::fs;
    use std::path::Path;

    use shared::sidecar_protocol::{DEFAULT_SECTOR_SIZE, SECTOR_SIZE_4K};

    use super::*;
    use crate::testutils::TestDir;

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
            sector_size: DEFAULT_SECTOR_SIZE,
            artifacts: vec![Artifact {
                path: source_path.clone(),
                role: Role::Root,
                size: 512,
            }],
        };

        let (file, mut writes) = partition_target(&plan, DEFAULT_SECTOR_SIZE).await.unwrap();
        writes[0].max_bytes = 512;
        fs::write(&source_path, vec![0xCDu8; 1024]).unwrap();

        let err = write_regions(
            Path::new(&target_path),
            file,
            DEFAULT_SECTOR_SIZE,
            &writes,
            &mut |_| {},
        )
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
            sector_size: SECTOR_SIZE_4K,
            artifacts: vec![Artifact {
                path: source_path,
                role: Role::Root,
                size: payload.len() as u64,
            }],
        };

        let mut reports = Vec::new();
        write(&plan, |update| reports.push(update)).await.unwrap();
        assert_eq!(reports.last(), Some(&FlashUpdate::Sync));
        assert!(matches!(
            reports.iter().rev().nth(1),
            Some(FlashUpdate::Write(amount))
                if amount.done == payload.len() as u64 && amount.total == Some(payload.len() as u64)
        ));

        let mut file = fs::File::open(&target_path).unwrap();
        let gpt = GPT::read_from(&mut file, SECTOR_SIZE_4K).unwrap();
        assert_eq!(gpt.header.first_usable_lba, 6);
        let root_entry = &gpt[1];
        assert_eq!(root_entry.starting_lba, 6);
        assert_eq!(root_entry.starting_lba * SECTOR_SIZE_4K, 24_576);

        let disk = fs::read(&target_path).unwrap();
        assert_eq!(
            &disk[24_576..24_576 + payload.len()],
            payload.as_slice()
        );
    }
}

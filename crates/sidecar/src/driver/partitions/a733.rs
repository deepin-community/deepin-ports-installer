use shared::catalog::{Artifact, Role};

use super::{Layout, PartitionSpec, TYPE_LINUX_FS, WriteSpec, allocate_rest, sectors_for};
use crate::{Error, Result};

const BOOT0_OFFSET: u64 = 256 * 512;
const UBOOT_OFFSET: u64 = 24576 * 512;
const ROOT_OFFSET: u64 = 65536 * 512;

pub(super) fn layout(
    artifacts: &[Artifact],
    first_usable: u64,
    last_usable: u64,
    sector_size: u64,
) -> Result<Layout> {
    let boot0 = Artifact::by_role(artifacts, Role::Boot0)?;
    let uboot = Artifact::by_role(artifacts, Role::Uboot)?;
    let root = Artifact::by_role(artifacts, Role::Root)?;

    let boot0_sector = BOOT0_OFFSET / sector_size;
    let uboot_sector = UBOOT_OFFSET / sector_size;
    let root_sector = ROOT_OFFSET / sector_size;

    if boot0_sector < first_usable {
        return Err(Error::InvalidPlan(
            "a733 boot0 sector overlaps the primary GPT header".into(),
        ));
    }
    if sectors_for(boot0.size, sector_size) > uboot_sector - boot0_sector {
        return Err(Error::InvalidPlan(
            "a733 boot0 image exceeds the gap before uboot".into(),
        ));
    }
    if sectors_for(uboot.size, sector_size) > root_sector - uboot_sector {
        return Err(Error::InvalidPlan(
            "a733 uboot image exceeds the gap before root partition".into(),
        ));
    }

    let mut cursor = root_sector;
    let p1 = allocate_rest(
        &mut cursor,
        sectors_for(root.size, sector_size),
        last_usable,
        "root",
    )?;

    Ok(Layout {
        partitions: vec![PartitionSpec::new("root", TYPE_LINUX_FS, p1)],
        writes: vec![
            WriteSpec::region(boot0_sector, uboot_sector - boot0_sector, boot0, sector_size),
            WriteSpec::region(uboot_sector, root_sector - uboot_sector, uboot, sector_size),
            WriteSpec::partition(p1, root, sector_size),
        ],
    })
}

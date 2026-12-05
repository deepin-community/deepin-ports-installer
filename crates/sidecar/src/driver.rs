//! The write drivers, one per `flash_via` method of the device index.
//!
//! `iso-write` is a separate method because a bootable ISO is its own kind of
//! artifact, but it writes like a whole-disk image and shares [`whole::write`].
//!
//! The only parts of the installer that touch a block device, USB fastboot, or
//! USB RockUSB device, and they only run inside the privileged helper.

use shared::Amount;
use shared::catalog::{Artifact, FlashVia, Role};
use shared::sidecar_protocol::{FlashPlan, FlashUpdate};

use crate::Error;

mod block;
mod fastboot;
mod partitions;
mod rk;
mod usb;
mod whole;

pub(super) struct Progress<'a, F: ?Sized> {
    done: u64,
    total: Option<u64>,
    last_reported: Option<u64>,
    report: &'a mut F,
}

impl<'a, F: FnMut(FlashUpdate) + ?Sized> Progress<'a, F> {
    pub(super) fn new(total: Option<u64>, report: &'a mut F) -> Self {
        Self {
            done: 0,
            total,
            last_reported: None,
            report,
        }
    }

    fn emit(&mut self, done: u64) {
        if self.last_reported != Some(done) {
            self.last_reported = Some(done);
            (self.report)(FlashUpdate::Write(Amount::new(done, self.total)));
        }
    }

    pub(super) fn report_offset(&mut self, current: u64) {
        self.emit(self.done + current);
    }

    pub(super) fn advance(&mut self, delta: u64) {
        self.done += delta;
        self.emit(self.done);
    }

    pub(super) fn sync(&mut self) {
        (self.report)(FlashUpdate::Sync);
    }
}

pub(super) fn require_artifact(artifacts: &[Artifact], role: Role) -> Result<&Artifact, Error> {
    Artifact::by_role(artifacts, role)
        .ok_or_else(|| Error::InvalidPlan(format!("missing `{role}` artifact")))
}

pub(crate) async fn write(
    plan: &FlashPlan,
    mut progress: impl FnMut(FlashUpdate),
) -> Result<(), Error> {
    match plan.via {
        FlashVia::DdWhole | FlashVia::IsoWrite => whole::write(plan, &mut progress).await,
        FlashVia::DdBootRoot => partitions::write(partitions::BOOT_ROOT, plan, &mut progress).await,
        FlashVia::DdEfiRoot => partitions::write(partitions::EFI_ROOT, plan, &mut progress).await,
        FlashVia::DdRoot => partitions::write(partitions::ROOT, plan, &mut progress).await,
        FlashVia::DdTh1520 => partitions::write(partitions::TH1520, plan, &mut progress).await,
        FlashVia::DdA733 => partitions::write(partitions::A733, plan, &mut progress).await,
        FlashVia::Fastboot => fastboot::write(fastboot::STANDARD, plan, &mut progress).await,
        FlashVia::FastbootTh1520 => fastboot::write(fastboot::TH1520, plan, &mut progress).await,
        FlashVia::FastbootSpacemit => {
            fastboot::write(fastboot::SPACEMIT, plan, &mut progress).await
        }
        FlashVia::RkLoader => rk::load_loader(plan, &mut progress).await,
        FlashVia::RkRoot => rk::write_lba(rk::ROOT, plan, &mut progress).await,
        FlashVia::RkSpi => rk::write_lba(rk::SPI, plan, &mut progress).await,
        FlashVia::RkIdbloaderUboot => rk::write_lba(rk::IDBLOADER_UBOOT, plan, &mut progress).await,
    }
}

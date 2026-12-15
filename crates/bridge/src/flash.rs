mod reporter;

use std::path::{Path, PathBuf};
use std::sync::Mutex;

use shared::Amount;
use shared::catalog::{Arch, FlashVia, ImageFilter, Role};
use shared::fetch::{self, DownloadOptions};
use shared::flash::{self, Error, PlanRequest, PrepareOptions, Prepared, SectorSize, Source};
use tokio::sync::watch;

use crate::api::flash::{FlashEventDto, FlashPhaseDto, FlashRequestDto};
use reporter::{Reporter, build_steps};

static ACTIVE_FLASH: Mutex<Option<watch::Sender<bool>>> = Mutex::new(None);

struct ActiveFlashGuard(watch::Sender<bool>);

impl ActiveFlashGuard {
    fn register(cancel: &watch::Sender<bool>) -> Self {
        if let Ok(mut slot) = ACTIVE_FLASH.lock() {
            *slot = Some(cancel.clone());
        }
        Self(cancel.clone())
    }
}

impl Drop for ActiveFlashGuard {
    fn drop(&mut self) {
        if let Ok(mut slot) = ACTIVE_FLASH.lock()
            && slot.as_ref().is_some_and(|active| active.same_channel(&self.0))
        {
            *slot = None;
        }
    }
}

pub(crate) fn is_active() -> bool {
    ACTIVE_FLASH
        .lock()
        .map(|slot| slot.is_some())
        .unwrap_or(false)
}

pub(crate) fn cancel() -> bool {
    if let Ok(slot) = ACTIVE_FLASH.lock()
        && let Some(active) = slot.as_ref()
    {
        active.send_replace(true);
        return true;
    }
    false
}

#[derive(Debug, PartialEq, Eq)]
pub(crate) enum RunError {
    Cancelled,
    Failed(String),
}

struct FlashJob {
    source: Source,
    downloaded: PathBuf,
    extras: Vec<(Role, PathBuf)>,
    via: Option<FlashVia>,
    sector_size: Option<SectorSize>,
    target: PathBuf,
    needs_image: bool,
    needs_download: bool,
    skip_verify: bool,
}

impl FlashJob {
    fn from_request(request: FlashRequestDto) -> Result<Self, RunError> {
        if request.target.trim().is_empty() {
            return Err(RunError::Failed("target path must not be empty".to_owned()));
        }

        let arch = request.arch.map(Arch::from);
        let filter = ImageFilter {
            arch,
            variant: request.variant.as_deref().map(str::trim).filter(|s| !s.is_empty()),
            date: request.date.as_deref().map(str::trim).filter(|s| !s.is_empty()),
        };
        let source = Source::resolve(&request.source, &filter)
            .map_err(|e| RunError::Failed(shared::format_error_chain(&e)))?;
        let downloaded = source
            .cache_path()
            .map_err(|e| RunError::Failed(shared::format_error_chain(&e)))?;

        let via = request.via.map(FlashVia::from);
        let sector_size = request
            .sector_size
            .map(SectorSize::try_from)
            .transpose()
            .map_err(|e| RunError::Failed(e.to_string()))?;
        let extras = request
            .extras
            .into_iter()
            .map(|extra| (Role::from(extra.role), PathBuf::from(extra.path)))
            .collect();

        let needs_image = via.is_none_or(FlashVia::needs_image);
        let needs_download =
            needs_image && matches!(source, Source::Remote(_)) && !downloaded.is_file();

        Ok(Self {
            source,
            downloaded,
            extras,
            via,
            sector_size,
            target: PathBuf::from(request.target),
            needs_image,
            needs_download,
            skip_verify: request.skip_verify,
        })
    }

    fn initial_steps(&self) -> Vec<FlashPhaseDto> {
        build_steps(
            &self.downloaded,
            self.needs_image,
            self.needs_download,
            self.skip_verify,
            self.via,
        )
    }

    async fn execute<F: FnMut(FlashEventDto)>(
        &self,
        reporter: &mut Reporter<F>,
    ) -> Result<(), RunError> {
        reporter.emit(FlashPhaseDto::Preparing, Amount::default());
        tokio::task::yield_now().await;

        if self.needs_download
            && let Source::Remote(remote) = &self.source
        {
            let expected_size = (remote.image.size > 0).then_some(remote.image.size);
            reporter.emit(FlashPhaseDto::Downloading, Amount::new(0, expected_size));
            let options = DownloadOptions {
                expected_size,
                force: false,
            };
            match fetch::download(&remote.image.link, &self.downloaded, options, |amount| {
                reporter.emit(FlashPhaseDto::Downloading, amount);
            })
            .await
            {
                Ok(()) | Err(fetch::Error::AlreadyExists { .. }) => {}
                Err(e) => return Err(RunError::Failed(shared::format_error_chain(&e))),
            }
        }

        let is_local = matches!(self.source, Source::Local { .. });
        let prepared = if self.needs_image {
            prepare_image(&self.downloaded, is_local, self.skip_verify, reporter).await?
        } else {
            Prepared::default()
        };

        if !prepared.verified {
            reporter.drop_phase(FlashPhaseDto::Verifying);
        }

        let plan = PlanRequest {
            source: &self.source,
            prepared: &prepared,
            extras: &self.extras,
            via: self.via,
            target: &self.target,
            sector_size: self.sector_size,
        }
        .build()
        .map_err(|e| RunError::Failed(shared::format_error_chain(&e)))?;

        match plan
            .execute(|progress| reporter.flash_progress(progress))
            .await
        {
            Ok(()) => {
                reporter.emit(FlashPhaseDto::Completed, Amount::new(1, Some(1)));
                Ok(())
            }
            Err(err) => Err(RunError::Failed(shared::format_error_chain(&err))),
        }
    }
}

pub(crate) fn run<F: FnMut(FlashEventDto) -> bool>(
    request: FlashRequestDto,
    mut emit: F,
) -> Result<(), RunError> {
    let (cancel_tx, mut cancel_rx) = watch::channel(false);
    let _guard = ActiveFlashGuard::register(&cancel_tx);

    let job = FlashJob::from_request(request)?;
    let mut reporter = Reporter::new(job.initial_steps(), |event| {
        if !emit(event) {
            cancel_tx.send_replace(true);
        }
    });
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|e| RunError::Failed(format!("failed to start async runtime: {e}")))?;

    let outcome = runtime.block_on(async {
        tokio::select! {
            biased;
            _ = cancel_rx.wait_for(|&cancelled| cancelled) => Err(RunError::Cancelled),
            res = job.execute(&mut reporter) => res,
        }
    });
    drop(runtime);

    if matches!(outcome, Err(RunError::Cancelled)) {
        reporter.emit_cancelled();
    }
    outcome
}

async fn prepare_image<F: FnMut(FlashEventDto)>(
    image: &Path,
    local: bool,
    skip_verify: bool,
    reporter: &mut Reporter<F>,
) -> Result<Prepared, RunError> {
    let options = PrepareOptions {
        force: false,
        skip_verify,
    };
    match flash::prepare(image, &options, |p| reporter.flash_progress(p)).await {
        Ok(prepared) => Ok(prepared),
        Err(Error::Unverified { path }) if local => {
            log::warn!(
                "local image {} has no checksum manifest; retrying without verification",
                path.display()
            );
            let fallback = PrepareOptions {
                force: false,
                skip_verify: true,
            };
            flash::prepare(image, &fallback, |p| reporter.flash_progress(p))
                .await
                .map_err(|e| RunError::Failed(shared::format_error_chain(&e)))
        }
        Err(Error::Unverified { path }) => Err(RunError::Failed(format!(
            "`{}` is not covered by any checksum manifest; disable file checksum verification to continue",
            path.display()
        ))),
        Err(e) if !local && e.is_corrupted() => {
            log::warn!(
                "evicting corrupted cached image {} after preparation failure: {e}",
                image.display()
            );
            evict_remote_cache(image);
            Err(RunError::Failed(shared::format_error_chain(&e)))
        }
        Err(e) => Err(RunError::Failed(shared::format_error_chain(&e))),
    }
}

fn evict_remote_cache(image: &Path) {
    if let Err(err) = std::fs::remove_file(image)
        && err.kind() != std::io::ErrorKind::NotFound
    {
        log::warn!(
            "failed to remove corrupted cached image {}: {err}",
            image.display()
        );
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn prepare_image_falls_back_when_local_unverified_but_rejects_online_and_mismatches() {
        let dir = std::env::temp_dir().join(format!("bridge-flash-test-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let img = dir.join("disk.img");
        std::fs::write(&img, b"payload").unwrap();

        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let mut reporter = Reporter::new(vec![FlashPhaseDto::Preparing], |_| {});
        let local_ok = runtime
            .block_on(prepare_image(&img, true, false, &mut reporter))
            .unwrap();
        assert!(!local_ok.verified);

        let online_err = runtime
            .block_on(prepare_image(&img, false, false, &mut reporter))
            .unwrap_err();
        assert!(
            matches!(online_err, RunError::Failed(msg) if msg.contains("not covered by any checksum manifest"))
        );
        assert!(img.is_file());

        std::fs::write(dir.join("disk.img.sha256sum"), format!("{}\n", "0".repeat(64))).unwrap();
        let local_mismatch = runtime
            .block_on(prepare_image(&img, true, false, &mut reporter))
            .unwrap_err();
        assert!(matches!(local_mismatch, RunError::Failed(msg) if msg.contains("sha256")));
        assert!(img.is_file());

        let remote_mismatch = runtime
            .block_on(prepare_image(&img, false, false, &mut reporter))
            .unwrap_err();
        assert!(matches!(remote_mismatch, RunError::Failed(msg) if msg.contains("sha256")));
        assert!(!img.exists());

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn run_stops_cleanly_and_emits_cancelled() {
        let dir = std::env::temp_dir().join(format!("bridge-flash-cancel-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let img = dir.join("disk.img");
        std::fs::write(&img, b"payload").unwrap();

        let request = FlashRequestDto {
            source: img.to_string_lossy().into_owned(),
            target: dir.join("target.bin").to_string_lossy().into_owned(),
            arch: None,
            variant: None,
            date: None,
            via: None,
            extras: Vec::new(),
            sector_size: None,
            skip_verify: false,
        };

        let mut events = Vec::new();
        let outcome = run(request, |ev| {
            if ev.phase == FlashPhaseDto::Preparing {
                assert!(cancel());
            }
            events.push(ev);
            true
        });

        assert_eq!(outcome, Err(RunError::Cancelled));
        assert_eq!(
            events.iter().map(|e| e.phase).collect::<Vec<_>>(),
            vec![FlashPhaseDto::Preparing, FlashPhaseDto::Cancelled]
        );
        assert!(!cancel());

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn prepare_image_evicts_corrupted_remote_archive_but_keeps_local_archive() {
        let dir = std::env::temp_dir().join(format!("bridge-flash-archive-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let mut reporter = Reporter::new(vec![FlashPhaseDto::Preparing], |_| {});

        let corrupt_archive = dir.join("corrupt.tar.xz");
        std::fs::write(&corrupt_archive, b"not a valid xz archive").unwrap();
        assert!(prepare_image(&corrupt_archive, true, false, &mut reporter).await.is_err());
        assert!(corrupt_archive.is_file());
        assert!(prepare_image(&corrupt_archive, false, false, &mut reporter).await.is_err());
        assert!(!corrupt_archive.exists());

        let local_archive = dir.join("local.tar.xz");
        let local_dir = dir.join("local");
        std::fs::write(&local_archive, b"placeholder").unwrap();
        std::fs::create_dir_all(&local_dir).unwrap();
        assert!(prepare_image(&local_archive, true, false, &mut reporter).await.is_err());
        assert!(local_archive.is_file());
        assert!(!local_dir.exists());

        let remote_archive = dir.join("remote.tar.xz");
        let remote_dir = dir.join("remote");
        std::fs::write(&remote_archive, b"placeholder").unwrap();
        std::fs::create_dir_all(&remote_dir).unwrap();
        assert!(prepare_image(&remote_archive, false, false, &mut reporter).await.is_err());
        assert!(!remote_archive.exists());
        assert!(!remote_dir.exists());

        let _ = std::fs::remove_dir_all(&dir);
    }
}

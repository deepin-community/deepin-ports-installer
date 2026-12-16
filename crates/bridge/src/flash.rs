mod reporter;

use std::future::Future;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU8, Ordering};

use shared::Amount;
use shared::catalog::{Arch, FlashVia, ImageFilter, Role};
use shared::fetch::{self, DownloadOptions};
use shared::flash::{self, Error, PlanRequest, PrepareOptions, Prepared, SectorSize, Source};
use tokio::sync::Notify;

use crate::api::flash::{FlashEventDto, FlashPhaseDto, FlashRequestDto};
use reporter::{Reporter, build_steps};

#[repr(u8)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum FlashState {
    Idle = 0,
    Running = 1,
    Cancelling = 2,
}

impl FlashState {
    fn from_u8(raw: u8) -> Self {
        match raw {
            0 => Self::Idle,
            1 => Self::Running,
            2 => Self::Cancelling,
            _ => unreachable!("invalid FlashState: {raw}"),
        }
    }
}

struct FlashControl {
    state: AtomicU8,
    cancel_notify: Notify,
}

static CONTROL: FlashControl = FlashControl::new();

impl FlashControl {
    const fn new() -> Self {
        Self {
            state: AtomicU8::new(FlashState::Idle as u8),
            cancel_notify: Notify::const_new(),
        }
    }

    fn load(&self) -> FlashState {
        FlashState::from_u8(self.state.load(Ordering::Acquire))
    }

    fn try_acquire(&self) -> Result<ActiveFlashGuard<'_>, RunError> {
        self.state
            .compare_exchange(
                FlashState::Idle as u8,
                FlashState::Running as u8,
                Ordering::AcqRel,
                Ordering::Acquire,
            )
            .map(|_| ActiveFlashGuard(self))
            .map_err(|_| {
                RunError::Failed("another flash operation is already in progress".to_owned())
            })
    }

    fn is_active(&self) -> bool {
        self.load() != FlashState::Idle
    }

    fn is_cancelling(&self) -> bool {
        self.load() == FlashState::Cancelling
    }

    fn cancel(&self) -> bool {
        match self.state.compare_exchange(
            FlashState::Running as u8,
            FlashState::Cancelling as u8,
            Ordering::AcqRel,
            Ordering::Acquire,
        ) {
            Ok(_) => {
                self.cancel_notify.notify_waiters();
                true
            }
            Err(raw) => FlashState::from_u8(raw) == FlashState::Cancelling,
        }
    }

    async fn wait_cancel(&self) {
        loop {
            let notified = self.cancel_notify.notified();
            tokio::pin!(notified);
            notified.as_mut().enable();
            if self.is_cancelling() {
                return;
            }
            notified.await;
        }
    }

    async fn run_cancellable<T>(&self, fut: impl Future<Output = T>) -> Result<T, RunError> {
        tokio::select! {
            biased;
            () = self.wait_cancel() => Err(RunError::Cancelled),
            res = fut => {
                if self.is_cancelling() {
                    Err(RunError::Cancelled)
                } else {
                    Ok(res)
                }
            }
        }
    }
}

struct ActiveFlashGuard<'a>(&'a FlashControl);

impl Drop for ActiveFlashGuard<'_> {
    fn drop(&mut self) {
        self.0
            .state
            .store(FlashState::Idle as u8, Ordering::Release);
    }
}

pub(crate) fn is_active() -> bool {
    CONTROL.is_active()
}

pub(crate) fn cancel() -> bool {
    CONTROL.cancel()
}

#[derive(Debug, PartialEq, Eq)]
pub(crate) enum RunError {
    Cancelled,
    Failed(String),
}

fn fail(err: &dyn std::error::Error) -> RunError {
    RunError::Failed(shared::format_error_chain(err))
}

enum ImageInput {
    None,
    Local {
        path: PathBuf,
        source: Source,
    },
    Remote {
        source: Source,
        cache_path: PathBuf,
        needs_download: bool,
    },
}

impl ImageInput {
    fn resolve(
        needs_image: bool,
        raw_source: &str,
        filter: &ImageFilter<'_>,
    ) -> Result<Self, RunError> {
        if !needs_image {
            return Ok(Self::None);
        }

        if Source::is_local_path(raw_source) {
            let path = PathBuf::from(raw_source);
            let source = Source::resolve_local(path.clone(), filter).map_err(|e| fail(&e))?;
            return Ok(Self::Local { path, source });
        }

        let index = crate::api::catalog::current_image_index().map_err(RunError::Failed)?;
        let source = Source::resolve(&index, raw_source, filter).map_err(|e| fail(&e))?;
        let cache_path = source.cache_path().map_err(|e| fail(&e))?;
        let needs_download = !cache_path.is_file();

        Ok(Self::Remote {
            source,
            cache_path,
            needs_download,
        })
    }

    fn source(&self) -> Option<&Source> {
        match self {
            Self::None => None,
            Self::Local { source, .. } | Self::Remote { source, .. } => Some(source),
        }
    }

    fn image_path(&self) -> Option<&Path> {
        match self {
            Self::None => None,
            Self::Local { path, .. } => Some(path),
            Self::Remote { cache_path, .. } => Some(cache_path),
        }
    }

    fn needs_download(&self) -> bool {
        matches!(
            self,
            Self::Remote {
                needs_download: true,
                ..
            }
        )
    }

    fn remote(&self) -> Option<(&shared::flash::RemoteSource, &Path, bool)> {
        match self {
            Self::Remote {
                source: Source::Remote(remote),
                cache_path,
                needs_download,
            } => Some((remote, cache_path, *needs_download)),
            _ => None,
        }
    }
}

struct FlashJob {
    input: ImageInput,
    extras: Vec<(Role, PathBuf)>,
    via: Option<FlashVia>,
    sector_size: Option<SectorSize>,
    target: PathBuf,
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
            variant: request
                .variant
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty()),
            date: request
                .date
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty()),
        };
        let via = request.via.map(FlashVia::from);
        let input = ImageInput::resolve(
            via.is_none_or(FlashVia::needs_image),
            &request.source,
            &filter,
        )?;

        let sector_size = request
            .sector_size
            .map(SectorSize::try_from)
            .transpose()
            .map_err(|e| RunError::Failed(e.to_string()))?;
        let extras: Vec<(Role, PathBuf)> = request
            .extras
            .into_iter()
            .map(|extra| (Role::from(extra.role), PathBuf::from(extra.path)))
            .collect();
        let target = PathBuf::from(request.target);

        PlanRequest {
            source: input.source(),
            prepared: &Prepared::default(),
            extras: &extras,
            via,
            target: &target,
            sector_size,
        }
        .validate_preconditions()
        .map_err(|e| fail(&e))?;

        Ok(Self {
            input,
            extras,
            via,
            sector_size,
            target,
            skip_verify: request.skip_verify,
        })
    }

    fn resolved_via(&self) -> Option<FlashVia> {
        self.via.or_else(|| {
            self.input
                .remote()
                .and_then(|(remote, _, _)| remote.flash_via.first().copied())
        })
    }

    fn initial_steps(&self) -> Vec<FlashPhaseDto> {
        build_steps(
            self.input.image_path(),
            self.input.needs_download(),
            self.skip_verify,
            self.resolved_via(),
        )
    }

    async fn execute<F: FnMut(FlashEventDto)>(
        &self,
        control: &FlashControl,
        reporter: &mut Reporter<F>,
    ) -> Result<(), RunError> {
        reporter.emit(FlashPhaseDto::Preparing, Amount::default());
        control.run_cancellable(tokio::task::yield_now()).await?;

        if let Some((remote, cache_path, true)) = self.input.remote() {
            let expected_size = (remote.image.size > 0).then_some(remote.image.size);
            reporter.emit(FlashPhaseDto::Downloading, Amount::new(0, expected_size));
            let options = DownloadOptions {
                expected_size,
                force: false,
            };
            match control
                .run_cancellable(fetch::download(
                    &remote.image.link,
                    cache_path,
                    options,
                    |amount| {
                        reporter.emit(FlashPhaseDto::Downloading, amount);
                    },
                ))
                .await?
            {
                Ok(()) | Err(fetch::Error::AlreadyExists { .. }) => {}
                Err(e) => return Err(fail(&e)),
            }
        }

        let prepared = match &self.input {
            ImageInput::None => Prepared::default(),
            ImageInput::Local { path, .. } => {
                prepare_image(control, path, true, self.skip_verify, reporter).await?
            }
            ImageInput::Remote { cache_path, .. } => {
                prepare_image(control, cache_path, false, self.skip_verify, reporter).await?
            }
        };

        if !prepared.verified {
            reporter.drop_phase(FlashPhaseDto::Verifying);
        }

        let plan = PlanRequest {
            source: self.input.source(),
            prepared: &prepared,
            extras: &self.extras,
            via: self.via,
            target: &self.target,
            sector_size: self.sector_size,
        }
        .build()
        .map_err(|e| fail(&e))?;

        match control
            .run_cancellable(plan.execute(|progress| reporter.flash_progress(progress)))
            .await?
        {
            Ok(()) => {
                reporter.emit(FlashPhaseDto::Completed, Amount::new(1, Some(1)));
                Ok(())
            }
            Err(err) => Err(fail(&err)),
        }
    }
}

pub(crate) async fn run<F: FnMut(FlashEventDto) -> bool>(
    request: FlashRequestDto,
    emit: F,
) -> Result<(), RunError> {
    run_with_control(&CONTROL, request, emit).await
}

async fn run_with_control<F: FnMut(FlashEventDto) -> bool>(
    control: &FlashControl,
    request: FlashRequestDto,
    mut emit: F,
) -> Result<(), RunError> {
    let _guard = control.try_acquire()?;

    let job = FlashJob::from_request(request)?;
    let mut reporter = Reporter::new(job.initial_steps(), |event| {
        if !emit(event) {
            control.cancel();
        }
    });

    let outcome = job.execute(control, &mut reporter).await;
    if matches!(outcome, Err(RunError::Cancelled)) {
        reporter.emit_cancelled();
    }
    outcome
}

async fn run_prepare<F: FnMut(FlashEventDto)>(
    control: &FlashControl,
    image: &Path,
    options: &PrepareOptions,
    reporter: &mut Reporter<F>,
) -> Result<Result<Prepared, Error>, RunError> {
    let result = flash::prepare_until(image, options, control.wait_cancel(), |p| {
        reporter.flash_progress(p);
    })
    .await;
    if control.is_cancelling() || result.as_ref().is_err_and(Error::is_cancelled) {
        return Err(RunError::Cancelled);
    }
    Ok(result)
}

async fn prepare_image<F: FnMut(FlashEventDto)>(
    control: &FlashControl,
    image: &Path,
    local: bool,
    skip_verify: bool,
    reporter: &mut Reporter<F>,
) -> Result<Prepared, RunError> {
    let options = PrepareOptions {
        force: false,
        skip_verify,
    };
    match run_prepare(control, image, &options, reporter).await? {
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
            run_prepare(control, image, &fallback, reporter)
                .await?
                .map_err(|e| fail(&e))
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
            Err(fail(&e))
        }
        Err(e) => Err(fail(&e)),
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
    use std::ops::Deref;
    use std::sync::atomic::{AtomicUsize, Ordering};

    use super::*;

    static NEXT_ID: AtomicUsize = AtomicUsize::new(0);

    struct TempDir(PathBuf);

    impl TempDir {
        fn new(label: &str) -> Self {
            let id = NEXT_ID.fetch_add(1, Ordering::Relaxed);
            let path = std::env::temp_dir()
                .join(format!("bridge-flash-{label}-{}-{id}", std::process::id()));
            let _ = std::fs::remove_dir_all(&path);
            std::fs::create_dir_all(&path).unwrap();
            Self(path)
        }
    }

    impl Deref for TempDir {
        type Target = Path;

        fn deref(&self) -> &Path {
            &self.0
        }
    }

    impl Drop for TempDir {
        fn drop(&mut self) {
            let _ = std::fs::remove_dir_all(&self.0);
        }
    }

    #[tokio::test(flavor = "current_thread")]
    async fn prepare_image_falls_back_when_local_unverified_but_rejects_online_and_mismatches() {
        let dir = TempDir::new("prepare");
        let img = dir.join("disk.img");
        std::fs::write(&img, b"payload").unwrap();

        let control = FlashControl::new();
        let mut reporter = Reporter::new(vec![FlashPhaseDto::Preparing], |_| {});
        let local_ok = prepare_image(&control, &img, true, false, &mut reporter)
            .await
            .unwrap();
        assert!(!local_ok.verified);

        let online_err = prepare_image(&control, &img, false, false, &mut reporter)
            .await
            .unwrap_err();
        assert!(
            matches!(online_err, RunError::Failed(msg) if msg.contains("not covered by any checksum manifest"))
        );
        assert!(img.is_file());

        std::fs::write(
            dir.join("disk.img.sha256sum"),
            format!("{}\n", "0".repeat(64)),
        )
        .unwrap();
        let local_mismatch = prepare_image(&control, &img, true, false, &mut reporter)
            .await
            .unwrap_err();
        assert!(matches!(local_mismatch, RunError::Failed(msg) if msg.contains("sha256")));
        assert!(img.is_file());

        let remote_mismatch = prepare_image(&control, &img, false, false, &mut reporter)
            .await
            .unwrap_err();
        assert!(matches!(remote_mismatch, RunError::Failed(msg) if msg.contains("sha256")));
        assert!(!img.exists());
    }

    #[tokio::test(flavor = "current_thread")]
    async fn run_stops_cleanly_and_emits_cancelled() {
        let dir = TempDir::new("cancel");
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

        let control = FlashControl::new();
        let mut events = Vec::new();
        let outcome = run_with_control(&control, request, |ev| {
            if ev.phase == FlashPhaseDto::Preparing {
                assert!(control.cancel());
            }
            events.push(ev);
            true
        })
        .await;

        assert_eq!(outcome, Err(RunError::Cancelled));
        assert_eq!(
            events.iter().map(|e| e.phase).collect::<Vec<_>>(),
            vec![FlashPhaseDto::Preparing, FlashPhaseDto::Cancelled]
        );
        assert!(!control.cancel());
    }

    #[tokio::test(flavor = "current_thread")]
    async fn prepare_image_evicts_corrupted_remote_archive_but_keeps_local_archive() {
        let dir = TempDir::new("archive");
        let control = FlashControl::new();
        let mut reporter = Reporter::new(vec![FlashPhaseDto::Preparing], |_| {});

        let corrupt_archive = dir.join("corrupt.tar.xz");
        std::fs::write(&corrupt_archive, b"not a valid xz archive").unwrap();
        assert!(
            prepare_image(&control, &corrupt_archive, true, false, &mut reporter)
                .await
                .is_err()
        );
        assert!(corrupt_archive.is_file());
        assert!(
            prepare_image(&control, &corrupt_archive, false, false, &mut reporter)
                .await
                .is_err()
        );
        assert!(!corrupt_archive.exists());

        let local_archive = dir.join("local.tar.xz");
        let local_dir = dir.join("local");
        std::fs::write(&local_archive, b"placeholder").unwrap();
        std::fs::create_dir_all(&local_dir).unwrap();
        assert!(
            prepare_image(&control, &local_archive, true, false, &mut reporter)
                .await
                .is_err()
        );
        assert!(local_archive.is_file());
        assert!(!local_dir.exists());

        let remote_archive = dir.join("remote.tar.xz");
        let remote_dir = dir.join("remote");
        std::fs::write(&remote_archive, b"placeholder").unwrap();
        std::fs::create_dir_all(&remote_dir).unwrap();
        assert!(
            prepare_image(&control, &remote_archive, false, false, &mut reporter)
                .await
                .is_err()
        );
        assert!(!remote_archive.exists());
        assert!(!remote_dir.exists());
    }
}

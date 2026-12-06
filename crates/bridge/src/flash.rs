use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use shared::Amount;
use shared::archive::Archive;
use shared::catalog::{Arch, FlashVia, ImageFilter, Role};
use shared::fetch::{self, DownloadOptions};
use shared::flash::{self, Error, Phase, PlanRequest, PrepareOptions, Prepared, Progress, SectorSize, Source};
use shared::targets::TargetKind;

use crate::api::{FlashEventDto, FlashPhaseDto, FlashRequestDto};

const PROGRESS_INTERVAL: Duration = Duration::from_millis(50);

pub(crate) fn run<F: FnMut(FlashEventDto)>(request: FlashRequestDto, emit: F) -> Result<(), String> {
    if request.target.trim().is_empty() {
        return Err("target path must not be empty".to_owned());
    }

    let arch = request.arch.map(Arch::from);
    let filter = ImageFilter {
        arch,
        variant: request.variant.as_deref().map(str::trim).filter(|s| !s.is_empty()),
        date: request.date.as_deref().map(str::trim).filter(|s| !s.is_empty()),
    };
    let source = Source::resolve(&request.source, &filter).map_err(|e| shared::format_error_chain(&e))?;
    let downloaded = source.cache_path().map_err(|e| shared::format_error_chain(&e))?;

    let via = request.via.map(FlashVia::from);
    let sector_size = request
        .sector_size
        .map(SectorSize::try_from)
        .transpose()
        .map_err(|e| e.to_string())?;
    let extras: Vec<(Role, PathBuf)> = request
        .extras
        .into_iter()
        .map(|extra| (Role::from(extra.role), PathBuf::from(extra.path)))
        .collect();

    let needs_image = via.is_none_or(FlashVia::needs_image);
    let needs_download = needs_image && matches!(source, Source::Remote(_)) && !downloaded.is_file();

    let mut reporter = Reporter::new(
        build_steps(&downloaded, needs_image, needs_download, request.skip_verify, via),
        emit,
    );
    reporter.emit(FlashPhaseDto::Preparing, Amount::default());

    if needs_download && let Source::Remote(remote) = &source {
        let expected_size = (remote.image.size > 0).then_some(remote.image.size);
        reporter.emit(FlashPhaseDto::Downloading, Amount::new(0, expected_size));
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(|e| format!("failed to start async runtime: {e}"))?;
        let options = DownloadOptions { expected_size, force: false };
        match runtime.block_on(fetch::download(&remote.image.link, &downloaded, options, |amount| {
            reporter.emit(FlashPhaseDto::Downloading, amount);
        })) {
            Ok(()) | Err(fetch::Error::AlreadyExists { .. }) => {}
            Err(e) => return Err(shared::format_error_chain(&e)),
        }
    }

    let is_local = matches!(source, Source::Local { .. });
    let prepared = if needs_image {
        prepare_image(&downloaded, is_local, request.skip_verify, &mut reporter)?
    } else {
        Prepared::default()
    };

    if !prepared.verified {
        reporter.drop_phase(FlashPhaseDto::Verifying);
    }

    let plan = PlanRequest {
        source: &source,
        prepared: &prepared,
        extras: &extras,
        via,
        target: Path::new(&request.target),
        sector_size,
    }
    .build()
    .map_err(|e| shared::format_error_chain(&e))?;

    plan.execute(|progress| reporter.flash_progress(progress))
        .map_err(|e| shared::format_error_chain(&e))?;
    reporter.emit(FlashPhaseDto::Completed, Amount::new(1, Some(1)));
    Ok(())
}

fn prepare_image<F: FnMut(FlashEventDto)>(
    image: &Path,
    local: bool,
    skip_verify: bool,
    reporter: &mut Reporter<F>,
) -> Result<Prepared, String> {
    let options = PrepareOptions { force: false, skip_verify };
    match flash::prepare(image, &options, |p| reporter.flash_progress(p)) {
        Ok(prepared) => Ok(prepared),
        Err(Error::Unverified { path }) if local => {
            log::warn!(
                "local image {} has no checksum manifest; retrying without verification",
                path.display()
            );
            let fallback = PrepareOptions { force: false, skip_verify: true };
            flash::prepare(image, &fallback, |p| reporter.flash_progress(p))
                .map_err(|e| shared::format_error_chain(&e))
        }
        Err(Error::Unverified { path }) => Err(format!(
            "`{}` is not covered by any checksum manifest; disable file checksum verification to continue",
            path.display()
        )),
        Err(e) => Err(shared::format_error_chain(&e)),
    }
}

fn build_steps(
    image: &Path,
    needs_image: bool,
    needs_download: bool,
    skip_verify: bool,
    via: Option<FlashVia>,
) -> Vec<FlashPhaseDto> {
    let mut steps = vec![FlashPhaseDto::Preparing];
    if needs_download {
        steps.push(FlashPhaseDto::Downloading);
    }
    if needs_image && Archive::new(image).is_some_and(|a| !a.extraction_dir().exists()) {
        steps.push(FlashPhaseDto::Extracting);
    }
    if needs_image && !skip_verify {
        steps.push(FlashPhaseDto::Verifying);
    }
    steps.push(FlashPhaseDto::Writing);
    if via.is_none_or(|v| v.target_kind() == TargetKind::Block) {
        steps.push(FlashPhaseDto::Syncing);
    }
    steps
}

struct Reporter<F> {
    steps: Vec<FlashPhaseDto>,
    sink: F,
    last: Option<(FlashPhaseDto, u64, Option<u64>)>,
    last_sent: Option<Instant>,
}

impl<F: FnMut(FlashEventDto)> Reporter<F> {
    fn new(steps: Vec<FlashPhaseDto>, sink: F) -> Self {
        Self { steps, sink, last: None, last_sent: None }
    }

    fn drop_phase(&mut self, phase: FlashPhaseDto) {
        self.steps.retain(|&p| p != phase);
    }

    fn flash_progress(&mut self, progress: Progress) {
        let phase = match progress.phase {
            Phase::Extract => FlashPhaseDto::Extracting,
            Phase::Verify => FlashPhaseDto::Verifying,
            Phase::Write => FlashPhaseDto::Writing,
            Phase::Sync => FlashPhaseDto::Syncing,
        };
        self.emit(phase, progress.amount);
    }

    fn emit(&mut self, phase: FlashPhaseDto, amount: Amount) {
        let key = (phase, amount.done, amount.total);
        if self.last == Some(key) {
            return;
        }
        let phase_changed = self.last.is_none_or(|(prev, _, _)| prev != phase);
        let immediate = phase_changed
            || amount.total.is_some_and(|total| amount.done >= total)
            || matches!(phase, FlashPhaseDto::Syncing | FlashPhaseDto::Completed);
        let now = Instant::now();
        if !immediate && self.last_sent.is_some_and(|prev| now.duration_since(prev) < PROGRESS_INTERVAL) {
            return;
        }

        let (step_index, total_steps) = if phase == FlashPhaseDto::Completed {
            let total = self.steps.len() as u32;
            (total, total)
        } else {
            let idx = self.steps.iter().position(|&p| p == phase).unwrap_or_else(|| {
                self.steps.push(phase);
                self.steps.len() - 1
            });
            ((idx + 1) as u32, self.steps.len() as u32)
        };
        (self.sink)(FlashEventDto {
            phase,
            done_bytes: amount.done,
            total_bytes: amount.total,
            step_index,
            total_steps,
        });
        self.last = Some(key);
        self.last_sent = Some(now);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reporter_tracks_steps_drops_phase_and_flushes_terminal_updates() {
        let steps = vec![
            FlashPhaseDto::Preparing,
            FlashPhaseDto::Verifying,
            FlashPhaseDto::Writing,
            FlashPhaseDto::Syncing,
        ];
        let mut events = Vec::new();
        let mut reporter = Reporter::new(steps, |ev| events.push(ev));

        reporter.emit(FlashPhaseDto::Preparing, Amount::default());
        reporter.drop_phase(FlashPhaseDto::Verifying);
        reporter.emit(FlashPhaseDto::Writing, Amount::new(1, Some(10)));
        reporter.emit(FlashPhaseDto::Writing, Amount::new(2, Some(10))); // throttled
        reporter.emit(FlashPhaseDto::Writing, Amount::new(10, Some(10))); // terminal flushed
        reporter.emit(FlashPhaseDto::Syncing, Amount::default());
        reporter.emit(FlashPhaseDto::Completed, Amount::new(1, Some(1)));

        let summary: Vec<(FlashPhaseDto, u32, u32)> =
            events.iter().map(|e| (e.phase, e.step_index, e.total_steps)).collect();
        assert_eq!(
            summary,
            vec![
                (FlashPhaseDto::Preparing, 1, 4),
                (FlashPhaseDto::Writing, 2, 3),
                (FlashPhaseDto::Writing, 2, 3),
                (FlashPhaseDto::Syncing, 3, 3),
                (FlashPhaseDto::Completed, 3, 3),
            ]
        );
    }

    #[test]
    fn prepare_image_falls_back_when_local_unverified_but_rejects_online_and_mismatches() {
        let dir = std::env::temp_dir().join(format!("bridge-flash-test-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let img = dir.join("disk.img");
        std::fs::write(&img, b"payload").unwrap();

        let mut reporter = Reporter::new(vec![FlashPhaseDto::Preparing], |_| {});
        let local_ok = prepare_image(&img, true, false, &mut reporter).unwrap();
        assert!(!local_ok.verified);

        let online_err = prepare_image(&img, false, false, &mut reporter).unwrap_err();
        assert!(online_err.contains("not covered by any checksum manifest"), "{online_err}");

        std::fs::write(dir.join("disk.img.sha256sum"), format!("{}\n", "0".repeat(64))).unwrap();
        let mismatch_err = prepare_image(&img, true, false, &mut reporter).unwrap_err();
        assert!(mismatch_err.contains("sha256"), "{mismatch_err}");

        let _ = std::fs::remove_dir_all(&dir);
    }
}

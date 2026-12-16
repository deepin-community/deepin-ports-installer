use std::path::Path;
use std::time::{Duration, Instant};

use shared::Amount;
use shared::archive::Archive;
use shared::catalog::FlashVia;
use shared::flash::{Phase, Progress};
use shared::targets::TargetKind;

use crate::api::flash::{FlashEventDto, FlashPhaseDto};

const PROGRESS_INTERVAL: Duration = Duration::from_millis(50);

pub(super) fn build_steps(
    image: Option<&Path>,
    needs_download: bool,
    skip_verify: bool,
    via: Option<FlashVia>,
) -> Vec<FlashPhaseDto> {
    let mut steps = vec![FlashPhaseDto::Preparing];
    if needs_download {
        steps.push(FlashPhaseDto::Downloading);
    }
    if let Some(image) = image {
        if Archive::new(image).is_some_and(|a| !a.extraction_dir().exists()) {
            steps.push(FlashPhaseDto::Extracting);
        }
        if !skip_verify {
            steps.push(FlashPhaseDto::Verifying);
        }
    }
    steps.push(FlashPhaseDto::Writing);
    if via.is_none_or(|v| v.target_kind() == TargetKind::Block) {
        steps.push(FlashPhaseDto::Syncing);
    }
    steps
}

pub(super) struct Reporter<F> {
    steps: Vec<FlashPhaseDto>,
    sink: F,
    last_event: Option<FlashEventDto>,
    last_sent: Option<Instant>,
}

impl<F: FnMut(FlashEventDto)> Reporter<F> {
    pub(super) fn new(steps: Vec<FlashPhaseDto>, sink: F) -> Self {
        Self {
            steps,
            sink,
            last_event: None,
            last_sent: None,
        }
    }

    pub(super) fn drop_phase(&mut self, phase: FlashPhaseDto) {
        self.steps.retain(|&p| p != phase);
    }

    pub(super) fn flash_progress(&mut self, progress: Progress) {
        let phase = match progress.phase {
            Phase::Extract => FlashPhaseDto::Extracting,
            Phase::Verify => FlashPhaseDto::Verifying,
            Phase::Write => FlashPhaseDto::Writing,
            Phase::Sync => FlashPhaseDto::Syncing,
        };
        self.emit(phase, progress.amount);
    }

    pub(super) fn emit(&mut self, phase: FlashPhaseDto, amount: Amount) {
        self.emit_at(phase, amount, Instant::now());
    }

    pub(super) fn emit_at(&mut self, phase: FlashPhaseDto, amount: Amount, now: Instant) {
        if self.last_event.as_ref().is_some_and(|prev| {
            prev.phase == phase
                && prev.done_bytes == amount.done
                && prev.total_bytes == amount.total
        }) {
            return;
        }
        let phase_changed = self
            .last_event
            .as_ref()
            .is_none_or(|prev| prev.phase != phase);
        let immediate = phase_changed
            || amount.total.is_some_and(|total| amount.done >= total)
            || matches!(phase, FlashPhaseDto::Syncing | FlashPhaseDto::Completed);
        if !immediate
            && self
                .last_sent
                .is_some_and(|prev| now.duration_since(prev) < PROGRESS_INTERVAL)
        {
            return;
        }

        let (step_index, total_steps) = if phase == FlashPhaseDto::Completed {
            let total = self.steps.len() as u32;
            (total, total)
        } else {
            let idx = self
                .steps
                .iter()
                .position(|&p| p == phase)
                .unwrap_or_else(|| {
                    self.steps.push(phase);
                    self.steps.len() - 1
                });
            ((idx + 1) as u32, self.steps.len() as u32)
        };
        let event = FlashEventDto {
            phase,
            done_bytes: amount.done,
            total_bytes: amount.total,
            step_index,
            total_steps,
        };
        (self.sink)(event.clone());
        self.last_event = Some(event);
        self.last_sent = Some(now);
    }

    pub(super) fn emit_cancelled(&mut self) {
        if self
            .last_event
            .as_ref()
            .is_some_and(|prev| prev.phase == FlashPhaseDto::Cancelled)
        {
            return;
        }
        let default_total = self.steps.len().max(1) as u32;
        let event = match &self.last_event {
            Some(prev) => FlashEventDto {
                phase: FlashPhaseDto::Cancelled,
                done_bytes: prev.done_bytes,
                total_bytes: prev.total_bytes,
                step_index: prev.step_index,
                total_steps: prev.total_steps,
            },
            None => FlashEventDto {
                phase: FlashPhaseDto::Cancelled,
                done_bytes: 0,
                total_bytes: None,
                step_index: 1,
                total_steps: default_total,
            },
        };
        (self.sink)(event.clone());
        self.last_event = Some(event);
        self.last_sent = Some(Instant::now());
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
        let t0 = Instant::now();

        reporter.emit_at(FlashPhaseDto::Preparing, Amount::default(), t0);
        reporter.drop_phase(FlashPhaseDto::Verifying);
        reporter.emit_at(FlashPhaseDto::Writing, Amount::new(1, Some(10)), t0);
        reporter.emit_at(
            FlashPhaseDto::Writing,
            Amount::new(2, Some(10)),
            t0 + Duration::from_millis(10),
        );
        reporter.emit_at(
            FlashPhaseDto::Writing,
            Amount::new(3, Some(10)),
            t0 + Duration::from_millis(60),
        );
        reporter.emit_at(
            FlashPhaseDto::Writing,
            Amount::new(10, Some(10)),
            t0 + Duration::from_millis(70),
        );
        reporter.emit_at(
            FlashPhaseDto::Syncing,
            Amount::default(),
            t0 + Duration::from_millis(75),
        );
        reporter.emit_at(
            FlashPhaseDto::Completed,
            Amount::new(1, Some(1)),
            t0 + Duration::from_millis(80),
        );

        let summary: Vec<(FlashPhaseDto, u32, u32, u64)> = events
            .iter()
            .map(|e| (e.phase, e.step_index, e.total_steps, e.done_bytes))
            .collect();
        assert_eq!(
            summary,
            vec![
                (FlashPhaseDto::Preparing, 1, 4, 0),
                (FlashPhaseDto::Writing, 2, 3, 1),
                (FlashPhaseDto::Writing, 2, 3, 3),
                (FlashPhaseDto::Writing, 2, 3, 10),
                (FlashPhaseDto::Syncing, 3, 3, 0),
                (FlashPhaseDto::Completed, 3, 3, 1),
            ]
        );
    }

    #[test]
    fn reporter_emits_cancelled_without_mutating_steps() {
        let steps = vec![
            FlashPhaseDto::Preparing,
            FlashPhaseDto::Verifying,
            FlashPhaseDto::Writing,
        ];
        let mut events = Vec::new();
        let mut reporter = Reporter::new(steps, |ev| events.push(ev));

        reporter.emit(FlashPhaseDto::Preparing, Amount::default());
        reporter.emit(FlashPhaseDto::Verifying, Amount::new(4, Some(10)));
        reporter.emit_cancelled();

        let last = events.last().unwrap();
        assert_eq!(last.phase, FlashPhaseDto::Cancelled);
        assert_eq!(last.done_bytes, 4);
        assert_eq!(last.total_bytes, Some(10));
        assert_eq!(last.step_index, 2);
        assert_eq!(last.total_steps, 3);
    }
}

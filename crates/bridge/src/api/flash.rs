use crate::api::catalog::{ArtifactRoleDto, DeviceArchDto, FlashViaDto};
use crate::frb_generated::StreamSink;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FlashFileDto {
    pub role: ArtifactRoleDto,
    pub path: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FlashRequestDto {
    pub source: Option<String>,
    pub target: String,
    pub arch: Option<DeviceArchDto>,
    pub variant: Option<String>,
    pub date: Option<String>,
    pub via: Option<FlashViaDto>,
    pub files: Vec<FlashFileDto>,
    pub sector_size: Option<u64>,
    pub skip_verify: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FlashPhaseDto {
    Preparing,
    Downloading,
    Extracting,
    Verifying,
    Writing,
    Syncing,
    Completed,
    Cancelled,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FlashEventDto {
    pub phase: FlashPhaseDto,
    pub done_bytes: u64,
    pub total_bytes: Option<u64>,
    pub step_index: u32,
    pub total_steps: u32,
}

#[flutter_rust_bridge::frb(sync)]
pub fn cancel_flash() -> bool {
    crate::flash::cancel()
}

pub async fn flash(request: FlashRequestDto, sink: StreamSink<FlashEventDto>) {
    match crate::flash::run(request, |event| sink.add(event).is_ok()).await {
        Ok(()) => {}
        Err(crate::flash::RunError::Cancelled) => {
            log::info!("flash cancelled");
        }
        Err(crate::flash::RunError::Failed(err)) => {
            log::error!("flash failed: {err}");
            let _ = sink.add_error(err);
        }
    }
}

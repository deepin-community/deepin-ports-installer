//! Shared USB device open and reconnect helpers for Fastboot and RockUSB drivers.

use std::fmt::Display;
use std::path::Path;
use std::time::Duration;

use shared::targets::usb::{self, DeviceInfo};
use tokio::time::{Instant, sleep};

use crate::Error;

const RECONNECT_SETTLE: Duration = Duration::from_secs(1);
const RECONNECT_POLL: Duration = Duration::from_millis(250);
const RECONNECT_TIMEOUT: Duration = Duration::from_secs(30);

pub(super) async fn open<D, I, E1, E2>(
    target: &Path,
    kind: &str,
    wrap_err: fn(String) -> Error,
    mut enumerate: impl AsyncFnMut() -> Result<I, E1>,
    mut open: impl AsyncFnMut(DeviceInfo) -> Result<D, E2>,
) -> Result<(D, DeviceInfo), Error>
where
    I: Iterator<Item = DeviceInfo>,
    E1: Display,
    E2: Display,
{
    let mut devices = enumerate()
        .await
        .map_err(|err| wrap_err(format!("failed to enumerate USB devices: {err}")))?;
    let info = devices
        .find(|info| usb::matches(info, target))
        .ok_or_else(|| {
            wrap_err(format!(
                "no {kind} USB device matching `{}` found",
                target.display()
            ))
        })?;

    let device = open(info.clone())
        .await
        .map_err(|err| wrap_err(format!("failed to open {kind} USB device: {err}")))?;
    Ok((device, info))
}

pub(super) async fn reconnect<D, I, E1, E2>(
    previous: &DeviceInfo,
    kind: &str,
    wrap_err: fn(String) -> Error,
    mut enumerate: impl AsyncFnMut() -> Result<I, E1>,
    mut open: impl AsyncFnMut(DeviceInfo) -> Result<D, E2>,
) -> Result<(D, DeviceInfo), Error>
where
    I: Iterator<Item = DeviceInfo>,
{
    sleep(RECONNECT_SETTLE).await;
    let deadline = Instant::now() + RECONNECT_TIMEOUT;

    loop {
        if let Ok(mut devices) = enumerate().await
            && let Some(info) = devices.find(|info| {
                usb::same_port(previous, info)
                    && (cfg!(target_os = "windows") || info.id() != previous.id())
            })
            && let Ok(device) = open(info.clone()).await
        {
            return Ok((device, info));
        }
        if Instant::now() >= deadline {
            return Err(wrap_err(format!(
                "timed out waiting for {kind} device to reconnect"
            )));
        }

        sleep(RECONNECT_POLL).await;
    }
}

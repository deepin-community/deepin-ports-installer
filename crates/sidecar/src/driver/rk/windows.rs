//! RockUSB device access on Windows.
//!
//! Rockchip boards may be bound either to the vendor's Rockusb driver or to
//! WinUSB. WinUSB is reached through `nusb`; the vendor driver exposes its own
//! user-mode interface, implemented in [`native`]. [`open`] selects the
//! backend that matches the driver currently bound to the device.

mod native;

use std::path::Path;

use rockusb::device::DeviceAsync;
use rockusb::protocol::{FlashInfo, ResetOpcode};
use shared::targets::usb::DeviceInfo;

use crate::Error;
use crate::driver::usb;

pub(super) struct Device(Backend);

enum Backend {
    WinUsb(rockusb::nusb::Device),
    Rockusb(DeviceAsync<native::Transport>),
}

pub(super) async fn open(target: &Path) -> Result<Device, Error> {
    let (backend, _) = usb::open(
        target,
        "rockusb",
        Error::Rockusb,
        rockusb::nusb::devices,
        open_backend,
    )
    .await?;
    Ok(Device(backend))
}

async fn open_backend(info: DeviceInfo) -> Result<Backend, String> {
    if info
        .driver()
        .is_some_and(|driver| driver.eq_ignore_ascii_case("Rockusb"))
    {
        return native::Transport::open(info.instance_id())
            .map(|transport| Backend::Rockusb(DeviceAsync::new(transport)))
            .map_err(|err| format!("failed to open the Rockchip Rockusb driver: {err}"));
    }

    rockusb::nusb::Device::from_usb_device_info(info)
        .await
        .map(Backend::WinUsb)
        .map_err(|err| format!("failed to open the device through WinUSB: {err}"))
}

impl Device {
    pub(super) async fn flash_info(&mut self) -> Result<FlashInfo, String> {
        match &mut self.0 {
            Backend::WinUsb(device) => device.flash_info().await.map_err(|err| err.to_string()),
            Backend::Rockusb(device) => device.flash_info().await.map_err(|err| err.to_string()),
        }
    }

    pub(super) async fn write_maskrom_area(
        &mut self,
        area: u16,
        data: &[u8],
    ) -> Result<(), String> {
        match &mut self.0 {
            Backend::WinUsb(device) => device
                .write_maskrom_area(area, data)
                .await
                .map_err(|err| err.to_string()),
            Backend::Rockusb(device) => device
                .write_maskrom_area(area, data)
                .await
                .map_err(|err| err.to_string()),
        }
    }

    pub(super) async fn write_lba(&mut self, sector: u32, data: &[u8]) -> Result<(), String> {
        match &mut self.0 {
            Backend::WinUsb(device) => device
                .write_lba(sector, data)
                .await
                .map(|_| ())
                .map_err(|err| err.to_string()),
            Backend::Rockusb(device) => device
                .write_lba(sector, data)
                .await
                .map(|_| ())
                .map_err(|err| err.to_string()),
        }
    }

    pub(super) async fn reset(&mut self) -> Result<(), String> {
        match &mut self.0 {
            Backend::WinUsb(device) => device
                .reset_device(ResetOpcode::Reset)
                .await
                .map_err(|err| err.to_string()),
            Backend::Rockusb(device) => device
                .reset_device(ResetOpcode::Reset)
                .await
                .map_err(|err| err.to_string()),
        }
    }
}

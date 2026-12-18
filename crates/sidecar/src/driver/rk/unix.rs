//! RockUSB device access on Unix hosts through `nusb`.

use std::path::Path;

use rockusb::protocol::{FlashInfo, ResetOpcode};

use crate::Error;
use crate::driver::usb;

pub(super) struct Device(rockusb::nusb::Device);

pub(super) async fn open(target: &Path) -> Result<Device, Error> {
    let (device, _) = usb::open(
        target,
        "rockusb",
        Error::Rockusb,
        rockusb::nusb::devices,
        rockusb::nusb::Device::from_usb_device_info,
    )
    .await?;
    Ok(Device(device))
}

impl Device {
    pub(super) async fn flash_info(&mut self) -> Result<FlashInfo, String> {
        self.0.flash_info().await.map_err(|err| err.to_string())
    }

    pub(super) async fn write_maskrom_area(
        &mut self,
        area: u16,
        data: &[u8],
    ) -> Result<(), String> {
        self.0
            .write_maskrom_area(area, data)
            .await
            .map_err(|err| err.to_string())
    }

    pub(super) async fn write_lba(&mut self, sector: u32, data: &[u8]) -> Result<(), String> {
        self.0
            .write_lba(sector, data)
            .await
            .map(|_| ())
            .map_err(|err| err.to_string())
    }

    pub(super) async fn reset(&mut self) -> Result<(), String> {
        self.0
            .reset_device(ResetOpcode::Reset)
            .await
            .map_err(|err| err.to_string())
    }
}

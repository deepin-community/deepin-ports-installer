//! USB Fastboot and RockUSB target discovery and port matching via `nusb`.

use std::path::{Path, PathBuf};

pub use nusb::DeviceInfo;

use super::{BusType, Enumerator, Target};

const FASTBOOT_CLASS: u8 = 0xff;
const FASTBOOT_SUBCLASS: u8 = 0x42;
const FASTBOOT_PROTOCOL: u8 = 0x03;
const ROCKCHIP_VENDOR_ID: u16 = 0x2207;

pub(crate) fn scan() -> Vec<Target> {
    use nusb::MaybeFuture;

    let Ok(devices) = nusb::list_devices().wait() else {
        return Vec::new();
    };

    devices
        .filter_map(|info| {
            if is_fastboot_device(&info) {
                Some(usb_target(info, Enumerator::UsbFastboot, "USB Fastboot"))
            } else if info.vendor_id() == ROCKCHIP_VENDOR_ID {
                Some(usb_target(info, Enumerator::UsbRockusb, "USB Rockusb"))
            } else {
                None
            }
        })
        .collect()
}

fn is_fastboot_device(info: &DeviceInfo) -> bool {
    info.interfaces().any(|iface| {
        iface.class() == FASTBOOT_CLASS
            && iface.subclass() == FASTBOOT_SUBCLASS
            && iface.protocol() == FASTBOOT_PROTOCOL
    })
}

pub fn matches(info: &DeviceInfo, target: &Path) -> bool {
    let (device, device_path) = target_paths(info);
    target == device || device_path.as_deref() == Some(target)
}

pub fn same_port(left: &DeviceInfo, right: &DeviceInfo) -> bool {
    left.bus_id() == right.bus_id() && left.port_chain() == right.port_chain()
}

#[cfg(target_os = "linux")]
fn target_paths(info: &DeviceInfo) -> (PathBuf, Option<PathBuf>) {
    let device = PathBuf::from(format!(
        "/dev/bus/usb/{:03}/{:03}",
        info.busnum(),
        info.device_address()
    ));
    let device_path = Some(info.sysfs_path().to_path_buf());
    (device, device_path)
}

#[cfg(not(target_os = "linux"))]
fn target_paths(info: &DeviceInfo) -> (PathBuf, Option<PathBuf>) {
    (PathBuf::from(usb_port_id(info)), None)
}

#[cfg(not(target_os = "linux"))]
fn usb_port_id(info: &DeviceInfo) -> String {
    if info.port_chain().is_empty() {
        format!("usb:{}:{}", info.bus_id(), info.device_address())
    } else {
        let ports = info
            .port_chain()
            .iter()
            .map(u8::to_string)
            .collect::<Vec<_>>()
            .join(".");
        format!("usb:{}-{ports}", info.bus_id())
    }
}

fn usb_target(info: DeviceInfo, enumerator: Enumerator, fallback_label: &str) -> Target {
    let (device, device_path) = target_paths(&info);
    let description = format_description(
        info.manufacturer_string(),
        info.product_string(),
        info.serial_number(),
        info.vendor_id(),
        info.product_id(),
        fallback_label,
    );

    Target {
        enumerator,
        bus_type: BusType::Usb,
        bus_version: format_usb_version(info.usb_version()),
        device,
        device_path,
        description,
        size: None,
        block_size: 0,
        logical_block_size: 0,
        mountpoints: Vec::new(),
        is_read_only: false,
        is_system: false,
        is_virtual: false,
        is_removable: true,
        partition_table: None,
    }
}

fn format_usb_version(bcd: u16) -> Option<String> {
    if bcd == 0 {
        return None;
    }

    let major = ((bcd >> 12) & 0xf) * 10 + ((bcd >> 8) & 0xf);
    let minor_tens = (bcd >> 4) & 0xf;
    let minor_ones = bcd & 0xf;

    if minor_ones == 0 {
        Some(format!("{major}.{minor_tens}"))
    } else {
        Some(format!("{major}.{minor_tens}{minor_ones}"))
    }
}

fn format_description(
    manufacturer: Option<&str>,
    product: Option<&str>,
    serial: Option<&str>,
    vendor_id: u16,
    product_id: u16,
    fallback_label: &str,
) -> String {
    let label = super::join_words(&[manufacturer, product, serial], fallback_label);
    format!("{label} ({vendor_id:04x}:{product_id:04x})")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_usb_bcd_versions() {
        assert_eq!(format_usb_version(0), None);
        assert_eq!(format_usb_version(0x0200).as_deref(), Some("2.0"));
        assert_eq!(format_usb_version(0x0210).as_deref(), Some("2.1"));
        assert_eq!(format_usb_version(0x0321).as_deref(), Some("3.21"));
    }

    #[test]
    fn formats_usb_descriptions_with_fallback() {
        assert_eq!(
            format_description(
                Some("Rockchip"),
                Some("MaskROM  Device"),
                Some("1234"),
                0x2207,
                0x350b,
                "USB Rockusb"
            ),
            "Rockchip MaskROM Device 1234 (2207:350b)"
        );
        assert_eq!(
            format_description(None, Some("  "), None, 0x2207, 0x350b, "USB Rockusb"),
            "USB Rockusb (2207:350b)"
        );
    }
}

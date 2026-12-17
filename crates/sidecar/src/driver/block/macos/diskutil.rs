use std::path::Path;
use std::process::Command;

use serde::Deserialize;

use crate::Error;

const DISKUTIL: &str = "/usr/sbin/diskutil";

const EXACT_SYSTEM_MOUNTPOINTS: &[&str] = &["/"];
const SYSTEM_MOUNTPOINT_PREFIXES: &[&str] = &[
    "/System",
    "/Library",
    "/Applications",
    "/Users",
    "/usr",
    "/bin",
    "/sbin",
    "/etc",
    "/var",
    "/private",
];

#[derive(Debug, Clone, Copy)]
pub(super) struct DiskGeometry {
    pub(super) size_bytes: Option<u64>,
    pub(super) block_size: Option<u64>,
}

#[derive(Debug, Deserialize)]
struct DiskutilList {
    #[serde(rename = "AllDisksAndPartitions", default)]
    all_disks_and_partitions: Vec<ListEntry>,
}

#[derive(Debug, Deserialize)]
struct ListEntry {
    #[serde(rename = "DeviceIdentifier")]
    device_identifier: Option<String>,
    #[serde(rename = "Content")]
    content: Option<String>,
    #[serde(rename = "MountPoint")]
    mount_point: Option<String>,
    #[serde(rename = "Partitions", default)]
    partitions: Vec<ListPartition>,
    #[serde(rename = "APFSPhysicalStores", default)]
    apfs_physical_stores: Vec<ApfsPhysicalStore>,
    #[serde(rename = "APFSVolumes", default)]
    apfs_volumes: Vec<ApfsVolume>,
}

impl ListEntry {
    fn is_apfs_synthesized(&self) -> bool {
        !self.apfs_physical_stores.is_empty()
            || self
                .content
                .as_deref()
                .is_some_and(|c| c == "Apple_APFS_Container")
    }
}

#[derive(Debug, Deserialize)]
struct ListPartition {
    #[serde(rename = "MountPoint")]
    mount_point: Option<String>,
}

#[derive(Debug, Deserialize)]
struct ApfsPhysicalStore {
    #[serde(rename = "DeviceIdentifier")]
    device_identifier: Option<String>,
}

#[derive(Debug, Deserialize)]
struct ApfsVolume {
    #[serde(rename = "MountPoint")]
    mount_point: Option<String>,
    #[serde(rename = "MountedSnapshots", default)]
    mounted_snapshots: Vec<MountedSnapshot>,
}

#[derive(Debug, Deserialize)]
struct MountedSnapshot {
    #[serde(rename = "MountPoint")]
    mount_point: Option<String>,
}

#[derive(Debug, Deserialize)]
struct DiskInfo {
    #[serde(rename = "WholeDisk")]
    whole_disk: Option<bool>,
    #[serde(rename = "BusProtocol")]
    bus_protocol: Option<String>,
    #[serde(rename = "Content")]
    content: Option<String>,
    #[serde(rename = "MountPoint")]
    mount_point: Option<String>,
    #[serde(rename = "TotalSize")]
    total_size: Option<u64>,
    #[serde(rename = "Size")]
    size: Option<u64>,
    #[serde(rename = "IOKitSize")]
    io_kit_size: Option<u64>,
    #[serde(rename = "DeviceBlockSize")]
    device_block_size: Option<u64>,
    #[serde(rename = "Internal")]
    internal: Option<bool>,
    #[serde(rename = "Removable")]
    removable: Option<bool>,
    #[serde(rename = "RemovableMedia")]
    removable_media: Option<bool>,
    #[serde(rename = "RemovableMediaOrExternalDevice")]
    removable_media_or_external_device: Option<bool>,
    #[serde(rename = "VirtualOrPhysical")]
    virtual_or_physical: Option<String>,
    #[serde(rename = "SystemImage")]
    system_image: Option<bool>,
    #[serde(rename = "OSInternalMedia")]
    os_internal_media: Option<bool>,
    #[serde(rename = "Writable")]
    writable: Option<bool>,
    #[serde(rename = "WritableMedia")]
    writable_media: Option<bool>,
    #[serde(rename = "APFSContainerReference")]
    apfs_container_reference: Option<String>,
    #[serde(rename = "APFSPhysicalStores", default)]
    apfs_physical_stores: Vec<ApfsPhysicalStore>,
}

fn run_diskutil(args: &[&str]) -> Result<Vec<u8>, Error> {
    let output = Command::new(DISKUTIL).args(args).output().map_err(|err| {
        Error::Io(std::io::Error::new(
            err.kind(),
            format!("failed to run `{DISKUTIL}`: {err}"),
        ))
    })?;

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr).trim().to_owned();
        let detail = if stderr.is_empty() {
            String::from_utf8_lossy(&output.stdout).trim().to_owned()
        } else {
            stderr
        };
        let kind = if detail.to_ascii_lowercase().contains("busy")
            || detail.to_ascii_lowercase().contains("in use")
            || detail.to_ascii_lowercase().contains("dissent")
        {
            std::io::ErrorKind::ResourceBusy
        } else {
            std::io::ErrorKind::Other
        };
        return Err(Error::Io(std::io::Error::new(
            kind,
            format!("`{DISKUTIL} {}` failed: {detail}", args.join(" ")),
        )));
    }

    Ok(output.stdout)
}

pub(super) fn validate_writable_disk(disk_id: &str) -> Result<DiskGeometry, Error> {
    let info_bytes = run_diskutil(&["info", "-plist", disk_id])?;
    let info: DiskInfo = plist::from_bytes(&info_bytes).map_err(|err| {
        Error::Io(std::io::Error::other(format!(
            "invalid diskutil info plist: {err}"
        )))
    })?;

    let list_bytes = run_diskutil(&["list", "-plist"])?;
    let list: DiskutilList = plist::from_bytes(&list_bytes).map_err(|err| {
        Error::Io(std::io::Error::other(format!(
            "invalid diskutil list plist: {err}"
        )))
    })?;

    validate_disk_info(disk_id, &info, &list)
}

fn validate_disk_info(
    disk_id: &str,
    info: &DiskInfo,
    list: &DiskutilList,
) -> Result<DiskGeometry, Error> {
    if info.whole_disk != Some(true) {
        return Err(Error::InvalidPlan(format!(
            "`/dev/{disk_id}` is not a whole disk"
        )));
    }

    if info.apfs_container_reference.is_some()
        || !info.apfs_physical_stores.is_empty()
        || info
            .content
            .as_deref()
            .is_some_and(|c| c == "Apple_APFS_Container")
    {
        return Err(Error::InvalidPlan(format!(
            "refusing to write to synthesized APFS container `/dev/{disk_id}`"
        )));
    }

    if info.os_internal_media == Some(true) {
        return Err(Error::InvalidPlan(format!(
            "refusing to write to OS-internal disk `/dev/{disk_id}`"
        )));
    }

    let is_virtual = info
        .virtual_or_physical
        .as_deref()
        .is_some_and(|v| v.eq_ignore_ascii_case("virtual"))
        || info.system_image == Some(true)
        || info
            .bus_protocol
            .as_deref()
            .is_some_and(|b| b.eq_ignore_ascii_case("disk image"));
    if is_virtual {
        return Err(Error::InvalidPlan(format!(
            "refusing to write to virtual disk `/dev/{disk_id}`"
        )));
    }

    let is_removable = info.removable_media_or_external_device.unwrap_or(false)
        || info.removable.unwrap_or(false)
        || info.removable_media.unwrap_or(false)
        || info.internal == Some(false);
    if !is_removable {
        return Err(Error::InvalidPlan(format!(
            "refusing to write to internal non-removable disk `/dev/{disk_id}`"
        )));
    }

    if info.writable_media == Some(false) || info.writable == Some(false) {
        return Err(Error::InvalidPlan(format!(
            "target disk `/dev/{disk_id}` is read-only"
        )));
    }

    let mut mountpoints = collect_disk_mountpoints(disk_id, list);
    if let Some(mp) = info
        .mount_point
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        mountpoints.push(mp.to_owned());
    }
    if let Some(sys_mp) = mountpoints
        .iter()
        .find(|mp| is_system_mountpoint(Path::new(mp)))
    {
        return Err(Error::InvalidPlan(format!(
            "refusing to write to system disk `/dev/{disk_id}` (mounted at `{sys_mp}`)"
        )));
    }

    let size_bytes = info.total_size.or(info.size).or(info.io_kit_size);
    if size_bytes == Some(0) {
        return Err(Error::InvalidPlan(format!(
            "target disk `/dev/{disk_id}` has zero size"
        )));
    }

    Ok(DiskGeometry {
        size_bytes,
        block_size: info.device_block_size.filter(|&n| n > 0),
    })
}

pub(super) fn unmount_disk(disk_id: &str) -> Result<(), Error> {
    let dev_path = format!("/dev/{disk_id}");
    if run_diskutil(&["unmountDisk", &dev_path]).is_err() {
        run_diskutil(&["unmountDisk", "force", &dev_path])?;
    }

    if has_active_mountpoints(disk_id)? {
        run_diskutil(&["unmountDisk", "force", &dev_path])?;
        if has_active_mountpoints(disk_id)? {
            return Err(Error::Io(std::io::Error::from_raw_os_error(libc::EBUSY)));
        }
    }

    Ok(())
}

fn has_active_mountpoints(disk_id: &str) -> Result<bool, Error> {
    let list_bytes = run_diskutil(&["list", "-plist"])?;
    let list: DiskutilList = plist::from_bytes(&list_bytes).map_err(|err| {
        Error::Io(std::io::Error::other(format!(
            "invalid diskutil list plist: {err}"
        )))
    })?;
    Ok(!collect_disk_mountpoints(disk_id, &list).is_empty())
}

fn whole_disk_id(id: &str) -> Option<&str> {
    let digits = id.strip_prefix("disk")?;
    let whole_end = digits
        .find(|ch: char| !ch.is_ascii_digit())
        .unwrap_or(digits.len());
    if whole_end == 0 {
        return None;
    }
    if whole_end < digits.len() {
        let rest = &digits[whole_end..];
        let after_s = rest.strip_prefix('s')?;
        if after_s.is_empty()
            || !after_s
                .split('s')
                .all(|seg| !seg.is_empty() && seg.bytes().all(|b| b.is_ascii_digit()))
        {
            return None;
        }
    }
    Some(&id[.."disk".len() + whole_end])
}

fn collect_disk_mountpoints(disk_id: &str, list: &DiskutilList) -> Vec<String> {
    let mut mounts = Vec::new();

    for entry in &list.all_disks_and_partitions {
        if entry.is_apfs_synthesized() {
            let backed_by_disk = entry
                .apfs_physical_stores
                .iter()
                .filter_map(|store| store.device_identifier.as_deref())
                .filter_map(whole_disk_id)
                .any(|id| id == disk_id);
            if !backed_by_disk {
                continue;
            }
            for vol in &entry.apfs_volumes {
                push_non_empty(&mut mounts, vol.mount_point.as_deref());
                for snap in &vol.mounted_snapshots {
                    push_non_empty(&mut mounts, snap.mount_point.as_deref());
                }
            }
            continue;
        }

        if entry.device_identifier.as_deref() == Some(disk_id) {
            push_non_empty(&mut mounts, entry.mount_point.as_deref());
            for part in &entry.partitions {
                push_non_empty(&mut mounts, part.mount_point.as_deref());
            }
        }
    }

    mounts
}

fn push_non_empty(list: &mut Vec<String>, path: Option<&str>) {
    if let Some(trimmed) = path.map(str::trim).filter(|p| !p.is_empty()) {
        list.push(trimmed.to_owned());
    }
}

fn is_system_mountpoint(path: &Path) -> bool {
    EXACT_SYSTEM_MOUNTPOINTS
        .iter()
        .any(|exact| path == Path::new(exact))
        || SYSTEM_MOUNTPOINT_PREFIXES
            .iter()
            .any(|prefix| path.starts_with(prefix))
}

#[cfg(test)]
mod tests {
    use super::*;

    const LIST_PLIST: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>AllDisksAndPartitions</key>
    <array>
        <dict>
            <key>Content</key><string>GUID_partition_scheme</string>
            <key>DeviceIdentifier</key><string>disk0</string>
            <key>Partitions</key>
            <array>
                <dict><key>DeviceIdentifier</key><string>disk0s2</string></dict>
            </array>
        </dict>
        <dict>
            <key>APFSPhysicalStores</key>
            <array><dict><key>DeviceIdentifier</key><string>disk0s2</string></dict></array>
            <key>APFSVolumes</key>
            <array>
                <dict><key>MountPoint</key><string>/</string></dict>
            </array>
            <key>Content</key><string>Apple_APFS_Container</string>
            <key>DeviceIdentifier</key><string>disk3</string>
        </dict>
        <dict>
            <key>Content</key><string>GUID_partition_scheme</string>
            <key>DeviceIdentifier</key><string>disk4</string>
            <key>Partitions</key>
            <array>
                <dict>
                    <key>DeviceIdentifier</key><string>disk4s1</string>
                    <key>MountPoint</key><string>/Volumes/USB</string>
                </dict>
            </array>
        </dict>
        <dict>
            <key>APFSPhysicalStores</key>
            <array><dict><key>DeviceIdentifier</key><string>disk5s2</string></dict></array>
            <key>APFSVolumes</key>
            <array>
                <dict><key>MountPoint</key><string>/</string></dict>
            </array>
            <key>Content</key><string>Apple_APFS_Container</string>
            <key>DeviceIdentifier</key><string>disk6</string>
        </dict>
    </array>
</dict>
</plist>"#;

    const REMOVABLE_USB_INFO: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>BusProtocol</key><string>USB</string>
    <key>Content</key><string>GUID_partition_scheme</string>
    <key>DeviceBlockSize</key><integer>512</integer>
    <key>Internal</key><false/>
    <key>OSInternalMedia</key><false/>
    <key>Removable</key><true/>
    <key>RemovableMedia</key><true/>
    <key>RemovableMediaOrExternalDevice</key><true/>
    <key>SystemImage</key><false/>
    <key>TotalSize</key><integer>63864569856</integer>
    <key>VirtualOrPhysical</key><string>Physical</string>
    <key>WholeDisk</key><true/>
    <key>Writable</key><true/>
    <key>WritableMedia</key><true/>
    <key>WritableVolume</key><false/>
</dict>
</plist>"#;

    #[test]
    fn accepts_removable_usb_whole_disk() {
        let list: DiskutilList = plist::from_bytes(LIST_PLIST.as_bytes()).unwrap();
        let info: DiskInfo = plist::from_bytes(REMOVABLE_USB_INFO.as_bytes()).unwrap();
        let geom = validate_disk_info("disk4", &info, &list).unwrap();
        assert_eq!(geom.size_bytes, Some(63864569856));
        assert_eq!(geom.block_size, Some(512));
        assert_eq!(
            collect_disk_mountpoints("disk4", &list),
            vec!["/Volumes/USB"]
        );
    }

    #[test]
    fn rejects_system_synthesized_virtual_and_readonly_disks() {
        let list: DiskutilList = plist::from_bytes(LIST_PLIST.as_bytes()).unwrap();
        let base: DiskInfo = plist::from_bytes(REMOVABLE_USB_INFO.as_bytes()).unwrap();

        // External USB hosting `/` via APFS container.
        assert!(matches!(
            validate_disk_info("disk5", &base, &list),
            Err(Error::InvalidPlan(_))
        ));

        // Internal non-removable disk.
        let mut internal: DiskInfo = plist::from_bytes(REMOVABLE_USB_INFO.as_bytes()).unwrap();
        internal.internal = Some(true);
        internal.removable = Some(false);
        internal.removable_media = Some(false);
        internal.removable_media_or_external_device = Some(false);
        assert!(matches!(
            validate_disk_info("disk0", &internal, &list),
            Err(Error::InvalidPlan(_))
        ));

        // Synthesized APFS container.
        let mut apfs: DiskInfo = plist::from_bytes(REMOVABLE_USB_INFO.as_bytes()).unwrap();
        apfs.apfs_container_reference = Some("disk3".to_owned());
        assert!(matches!(
            validate_disk_info("disk3", &apfs, &list),
            Err(Error::InvalidPlan(_))
        ));

        // Virtual disk image.
        let mut virt: DiskInfo = plist::from_bytes(REMOVABLE_USB_INFO.as_bytes()).unwrap();
        virt.virtual_or_physical = Some("Virtual".to_owned());
        assert!(matches!(
            validate_disk_info("disk8", &virt, &list),
            Err(Error::InvalidPlan(_))
        ));

        // Read-only media.
        let mut ro: DiskInfo = plist::from_bytes(REMOVABLE_USB_INFO.as_bytes()).unwrap();
        ro.writable_media = Some(false);
        assert!(matches!(
            validate_disk_info("disk4", &ro, &list),
            Err(Error::InvalidPlan(_))
        ));
    }
}

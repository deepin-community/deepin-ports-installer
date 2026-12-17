//! macOS block device enumeration via `diskutil -plist`.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::process::Command;

use serde::Deserialize;

use crate::targets::{BusType, Enumerator, Error, Mountpoint, PartitionTable, Target, join_words};

const DISKUTIL: &str = "/usr/sbin/diskutil";
const DEFAULT_BLOCK_SIZE: u64 = 512;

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

pub(crate) fn scan() -> Result<Vec<Target>, Error> {
    let list_bytes = run_diskutil(&["list", "-plist"])?;
    let list: DiskutilList =
        plist::from_bytes(&list_bytes).map_err(|err| Error::DiskutilPlist(err.to_string()))?;

    let candidates = collect_candidates(&list);
    let mut infos = Vec::with_capacity(candidates.len());
    for candidate in candidates {
        // A removable disk can disappear between `list` and `info`; skip transient failures.
        let Ok(info_bytes) = run_diskutil(&["info", "-plist", &candidate.id]) else {
            continue;
        };
        let info: DiskInfo =
            plist::from_bytes(&info_bytes).map_err(|err| Error::DiskutilPlist(err.to_string()))?;
        infos.push((candidate, info));
    }

    Ok(build_targets(infos))
}

fn run_diskutil(args: &[&str]) -> Result<Vec<u8>, Error> {
    let output = Command::new(DISKUTIL)
        .args(args)
        .output()
        .map_err(|source| Error::Command {
            program: DISKUTIL.to_owned(),
            source,
        })?;

    if !output.status.success() {
        return Err(Error::CommandFailed {
            program: DISKUTIL.to_owned(),
            status: output.status,
            stderr: String::from_utf8_lossy(&output.stderr).trim().to_owned(),
        });
    }

    Ok(output.stdout)
}

#[derive(Debug, Deserialize)]
struct DiskutilList {
    #[serde(rename = "AllDisksAndPartitions", default)]
    all_disks_and_partitions: Vec<DiskEntry>,
}

#[derive(Debug, Deserialize)]
struct DiskEntry {
    #[serde(rename = "DeviceIdentifier")]
    device_identifier: Option<String>,
    #[serde(rename = "Content")]
    content: Option<String>,
    #[serde(rename = "MountPoint")]
    mount_point: Option<String>,
    #[serde(rename = "VolumeName")]
    volume_name: Option<String>,
    #[serde(rename = "OSInternal")]
    os_internal: Option<bool>,
    #[serde(rename = "Partitions", default)]
    partitions: Vec<PartitionEntry>,
    #[serde(rename = "APFSPhysicalStores", default)]
    apfs_physical_stores: Vec<ApfsPhysicalStore>,
    #[serde(rename = "APFSVolumes", default)]
    apfs_volumes: Vec<ApfsVolume>,
}

impl DiskEntry {
    fn is_apfs_synthesized(&self) -> bool {
        !self.apfs_physical_stores.is_empty()
            || self
                .content
                .as_deref()
                .is_some_and(|c| c == "Apple_APFS_Container")
    }
}

#[derive(Debug, Deserialize)]
struct PartitionEntry {
    #[serde(rename = "MountPoint")]
    mount_point: Option<String>,
    #[serde(rename = "VolumeName")]
    volume_name: Option<String>,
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
    #[serde(rename = "VolumeName")]
    volume_name: Option<String>,
    #[serde(rename = "MountedSnapshots", default)]
    mounted_snapshots: Vec<MountedSnapshot>,
}

#[derive(Debug, Deserialize)]
struct MountedSnapshot {
    #[serde(rename = "MountPoint")]
    mount_point: Option<String>,
    #[serde(rename = "SnapshotName")]
    snapshot_name: Option<String>,
}

#[derive(Debug, Deserialize)]
struct DiskInfo {
    #[serde(rename = "WholeDisk")]
    whole_disk: Option<bool>,
    #[serde(rename = "DeviceIdentifier")]
    device_identifier: Option<String>,
    #[serde(rename = "DeviceNode")]
    device_node: Option<String>,
    #[serde(rename = "DeviceTreePath")]
    device_tree_path: Option<String>,
    #[serde(rename = "BusProtocol")]
    bus_protocol: Option<String>,
    #[serde(rename = "Content")]
    content: Option<String>,
    #[serde(rename = "MediaName")]
    media_name: Option<String>,
    #[serde(rename = "IORegistryEntryName")]
    io_registry_entry_name: Option<String>,
    #[serde(rename = "VolumeName")]
    volume_name: Option<String>,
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

struct CandidateDisk {
    id: String,
    content: Option<String>,
    mountpoints: Vec<Mountpoint>,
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

fn push_mountpoint(list: &mut Vec<Mountpoint>, path: Option<&str>, label: Option<&str>) {
    let Some(path) = path.map(str::trim).filter(|p| !p.is_empty()) else {
        return;
    };
    let path_buf = PathBuf::from(path);
    if list.iter().any(|existing| existing.path == path_buf) {
        return;
    }
    let label = label
        .map(str::trim)
        .filter(|l| !l.is_empty())
        .map(str::to_owned);
    list.push(Mountpoint {
        path: path_buf,
        label,
    });
}

fn collect_candidates(list: &DiskutilList) -> Vec<CandidateDisk> {
    let mut mountpoints_by_disk: HashMap<String, Vec<Mountpoint>> = HashMap::new();
    let mut candidates = Vec::new();
    let mut seen_ids = HashSet::new();

    for entry in &list.all_disks_and_partitions {
        let Some(id) = entry.device_identifier.as_deref() else {
            continue;
        };

        if entry.is_apfs_synthesized() {
            let mut apfs_mounts = Vec::new();
            for vol in &entry.apfs_volumes {
                let vol_label = vol.volume_name.as_deref();
                push_mountpoint(&mut apfs_mounts, vol.mount_point.as_deref(), vol_label);
                for snap in &vol.mounted_snapshots {
                    push_mountpoint(
                        &mut apfs_mounts,
                        snap.mount_point.as_deref(),
                        vol_label.or(snap.snapshot_name.as_deref()),
                    );
                }
            }
            for store in &entry.apfs_physical_stores {
                if let Some(backing) = store.device_identifier.as_deref().and_then(whole_disk_id) {
                    let target_mounts = mountpoints_by_disk.entry(backing.to_owned()).or_default();
                    for mp in &apfs_mounts {
                        push_mountpoint(target_mounts, mp.path.to_str(), mp.label.as_deref());
                    }
                }
            }
            continue;
        }

        if entry.os_internal == Some(true) {
            continue;
        }

        let Some(whole_id) = whole_disk_id(id) else {
            continue;
        };
        if whole_id != id {
            continue;
        }

        let disk_mounts = mountpoints_by_disk.entry(id.to_owned()).or_default();
        push_mountpoint(
            disk_mounts,
            entry.mount_point.as_deref(),
            entry.volume_name.as_deref(),
        );
        for part in &entry.partitions {
            push_mountpoint(
                disk_mounts,
                part.mount_point.as_deref(),
                part.volume_name.as_deref(),
            );
        }

        if seen_ids.insert(id.to_owned()) {
            candidates.push((id.to_owned(), entry.content.clone()));
        }
    }

    candidates
        .into_iter()
        .map(|(id, content)| CandidateDisk {
            mountpoints: mountpoints_by_disk.remove(&id).unwrap_or_default(),
            id,
            content,
        })
        .collect()
}

fn build_targets(entries: Vec<(CandidateDisk, DiskInfo)>) -> Vec<Target> {
    let mut keyed: Vec<(u64, Target)> = entries
        .into_iter()
        .filter_map(|(candidate, info)| {
            let disk_num = disk_number(&candidate.id).unwrap_or(u64::MAX);
            into_target(candidate, info).map(|target| (disk_num, target))
        })
        .collect();

    keyed.sort_by_key(|(disk_num, _)| *disk_num);
    keyed.into_iter().map(|(_, target)| target).collect()
}

fn into_target(candidate: CandidateDisk, info: DiskInfo) -> Option<Target> {
    if info.whole_disk != Some(true) || info.os_internal_media == Some(true) {
        return None;
    }

    if info.apfs_container_reference.is_some()
        || !info.apfs_physical_stores.is_empty()
        || info
            .content
            .as_deref()
            .is_some_and(|c| c == "Apple_APFS_Container")
    {
        return None;
    }

    let size = info.total_size.or(info.size).or(info.io_kit_size)?;
    if size == 0 {
        return None;
    }

    let id = info
        .device_identifier
        .as_deref()
        .filter(|s| !s.is_empty())
        .unwrap_or(&candidate.id);
    let device = info
        .device_node
        .as_deref()
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(format!("/dev/{id}")));
    let device_path = info
        .device_tree_path
        .as_deref()
        .filter(|s| !s.is_empty())
        .map(PathBuf::from);

    let block_size = info
        .device_block_size
        .filter(|&n| n > 0)
        .unwrap_or(DEFAULT_BLOCK_SIZE);

    let mut mountpoints = candidate.mountpoints;
    push_mountpoint(
        &mut mountpoints,
        info.mount_point.as_deref(),
        info.volume_name.as_deref(),
    );

    let is_virtual = info
        .virtual_or_physical
        .as_deref()
        .is_some_and(|v| v.eq_ignore_ascii_case("virtual"))
        || info.system_image == Some(true)
        || info
            .bus_protocol
            .as_deref()
            .is_some_and(|b| b.eq_ignore_ascii_case("disk image"));

    let is_removable = !is_virtual
        && (info.removable_media_or_external_device.unwrap_or(false)
            || info.removable.unwrap_or(false)
            || info.removable_media.unwrap_or(false)
            || info.internal == Some(false));

    let is_read_only = !(info.writable_media.unwrap_or(true) && info.writable.unwrap_or(true));
    let is_system = info.os_internal_media.unwrap_or(false)
        || (!is_removable && !is_virtual)
        || has_system_mountpoint(&mountpoints);

    let fallback = device.display().to_string();
    let media_name = non_empty(info.media_name.as_deref());
    let io_reg_name = non_empty(info.io_registry_entry_name.as_deref())
        .map(|name| name.strip_suffix(" Media").unwrap_or(name));
    let description = join_words(&[media_name.or(io_reg_name)], &fallback);

    let bus_type = info
        .bus_protocol
        .as_deref()
        .map(BusType::from)
        .unwrap_or_else(BusType::unreported);

    let partition_table = partition_table(info.content.as_deref().or(candidate.content.as_deref()));

    Some(Target {
        enumerator: Enumerator::MacosDiskutil,
        bus_type,
        bus_version: None,
        device,
        device_path,
        description,
        size: Some(size),
        block_size,
        logical_block_size: block_size,
        mountpoints,
        is_read_only,
        is_system,
        is_virtual,
        is_removable,
        partition_table,
    })
}

fn non_empty(value: Option<&str>) -> Option<&str> {
    value.map(str::trim).filter(|s| !s.is_empty())
}

fn disk_number(id: &str) -> Option<u64> {
    id.strip_prefix("disk")?.parse().ok()
}

fn partition_table(content: Option<&str>) -> Option<PartitionTable> {
    match content?.trim() {
        "GUID_partition_scheme" => Some(PartitionTable::Gpt),
        "FDisk_partition_scheme" => Some(PartitionTable::Mbr),
        _ => None,
    }
}

fn has_system_mountpoint(mountpoints: &[Mountpoint]) -> bool {
    mountpoints.iter().any(|mp| is_system_mountpoint(&mp.path))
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
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>AllDisksAndPartitions</key>
    <array>
        <dict>
            <key>Content</key><string>GUID_partition_scheme</string>
            <key>DeviceIdentifier</key><string>disk0</string>
            <key>OSInternal</key><false/>
            <key>Partitions</key>
            <array>
                <dict>
                    <key>Content</key><string>Apple_APFS</string>
                    <key>DeviceIdentifier</key><string>disk0s2</string>
                    <key>Size</key><integer>245107195904</integer>
                </dict>
            </array>
            <key>Size</key><integer>251000193024</integer>
        </dict>
        <dict>
            <key>APFSPhysicalStores</key>
            <array>
                <dict><key>DeviceIdentifier</key><string>disk0s2</string></dict>
            </array>
            <key>APFSVolumes</key>
            <array>
                <dict>
                    <key>DeviceIdentifier</key><string>disk3s1s1</string>
                    <key>MountPoint</key><string>/</string>
                    <key>VolumeName</key><string>Macintosh HD</string>
                </dict>
                <dict>
                    <key>DeviceIdentifier</key><string>disk3s5</string>
                    <key>MountPoint</key><string>/System/Volumes/Data</string>
                    <key>VolumeName</key><string>Macintosh HD - Data</string>
                </dict>
            </array>
            <key>Content</key><string>Apple_APFS_Container</string>
            <key>DeviceIdentifier</key><string>disk3</string>
            <key>OSInternal</key><false/>
            <key>Partitions</key><array/>
            <key>Size</key><integer>245107195904</integer>
        </dict>
        <dict>
            <key>Content</key><string>GUID_partition_scheme</string>
            <key>DeviceIdentifier</key><string>disk4</string>
            <key>OSInternal</key><false/>
            <key>Partitions</key>
            <array>
                <dict>
                    <key>Content</key><string>Linux Filesystem</string>
                    <key>DeviceIdentifier</key><string>disk4s1</string>
                    <key>MountPoint</key><string>/Volumes/DEEPIN</string>
                    <key>VolumeName</key><string>DEEPIN</string>
                    <key>Size</key><integer>63830998528</integer>
                </dict>
            </array>
            <key>Size</key><integer>63864569856</integer>
        </dict>
        <dict>
            <key>Content</key><string>FDisk_partition_scheme</string>
            <key>DeviceIdentifier</key><string>disk10</string>
            <key>OSInternal</key><false/>
            <key>Partitions</key><array/>
            <key>Size</key><integer>1073741824</integer>
        </dict>
    </array>
</dict>
</plist>"#;

    const DISK0_INFO: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>BusProtocol</key><string>Apple Fabric</string>
    <key>Content</key><string>GUID_partition_scheme</string>
    <key>DeviceBlockSize</key><integer>4096</integer>
    <key>DeviceIdentifier</key><string>disk0</string>
    <key>DeviceNode</key><string>/dev/disk0</string>
    <key>DeviceTreePath</key><string>IODeviceTree:/arm-io/ans</string>
    <key>Internal</key><true/>
    <key>MediaName</key><string>APPLE SSD AP0256Z</string>
    <key>MountPoint</key><string></string>
    <key>OSInternalMedia</key><false/>
    <key>Removable</key><false/>
    <key>RemovableMedia</key><false/>
    <key>RemovableMediaOrExternalDevice</key><false/>
    <key>SystemImage</key><false/>
    <key>TotalSize</key><integer>251000193024</integer>
    <key>VirtualOrPhysical</key><string>Unknown</string>
    <key>WholeDisk</key><true/>
    <key>Writable</key><true/>
    <key>WritableMedia</key><true/>
    <key>WritableVolume</key><false/>
</dict>
</plist>"#;

    const DISK4_INFO: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>BusProtocol</key><string>USB</string>
    <key>Content</key><string>GUID_partition_scheme</string>
    <key>DeviceBlockSize</key><integer>512</integer>
    <key>DeviceIdentifier</key><string>disk4</string>
    <key>DeviceNode</key><string>/dev/disk4</string>
    <key>DeviceTreePath</key><string>IODeviceTree:/arm-io/usb-drd1</string>
    <key>Internal</key><false/>
    <key>MediaName</key><string>Storage Device</string>
    <key>MountPoint</key><string></string>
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

    const DISK10_VIRTUAL_DMG_INFO: &str = r#"<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>BusProtocol</key><string>Disk Image</string>
    <key>Content</key><string>FDisk_partition_scheme</string>
    <key>DeviceBlockSize</key><integer>512</integer>
    <key>DeviceIdentifier</key><string>disk10</string>
    <key>DeviceNode</key><string>/dev/disk10</string>
    <key>Internal</key><false/>
    <key>MediaName</key><string>Disk Image</string>
    <key>Removable</key><true/>
    <key>RemovableMediaOrExternalDevice</key><true/>
    <key>SystemImage</key><false/>
    <key>TotalSize</key><integer>1073741824</integer>
    <key>VirtualOrPhysical</key><string>Virtual</string>
    <key>WholeDisk</key><true/>
    <key>Writable</key><false/>
    <key>WritableMedia</key><false/>
</dict>
</plist>"#;

    #[test]
    fn parses_whole_disk_ids() {
        assert_eq!(whole_disk_id("disk0"), Some("disk0"));
        assert_eq!(whole_disk_id("disk4s1"), Some("disk4"));
        assert_eq!(whole_disk_id("disk12s1s2"), Some("disk12"));
        assert_eq!(whole_disk_id("disk"), None);
        assert_eq!(whole_disk_id("disk4s"), None);
        assert_eq!(whole_disk_id("rdisk4"), None);
    }

    #[test]
    fn classifies_system_apfs_removable_usb_and_virtual_disks() {
        let list: DiskutilList = plist::from_bytes(LIST_PLIST.as_bytes()).unwrap();
        let candidates = collect_candidates(&list);
        let ids: Vec<&str> = candidates.iter().map(|c| c.id.as_str()).collect();
        assert_eq!(ids, ["disk0", "disk4", "disk10"]);

        let mut iter = candidates.into_iter();
        let c0 = iter.next().unwrap();
        let c4 = iter.next().unwrap();
        let c10 = iter.next().unwrap();

        let targets = build_targets(vec![
            (
                c10,
                plist::from_bytes(DISK10_VIRTUAL_DMG_INFO.as_bytes()).unwrap(),
            ),
            (c4, plist::from_bytes(DISK4_INFO.as_bytes()).unwrap()),
            (c0, plist::from_bytes(DISK0_INFO.as_bytes()).unwrap()),
        ]);

        assert_eq!(targets.len(), 3);
        assert_eq!(targets[0].device, PathBuf::from("/dev/disk0"));
        assert_eq!(targets[0].enumerator, Enumerator::MacosDiskutil);
        assert_eq!(targets[0].block_size, 4096);
        assert!(!targets[0].is_virtual);
        assert!(!targets[0].is_removable);
        assert!(targets[0].is_system);
        assert!(!targets[0].is_read_only);
        assert!(!targets[0].is_flashable());
        assert_eq!(targets[0].mountpoints[0].path, PathBuf::from("/"));

        assert_eq!(targets[1].device, PathBuf::from("/dev/disk4"));
        assert_eq!(targets[1].bus_type, BusType::Usb);
        assert_eq!(targets[1].partition_table, Some(PartitionTable::Gpt));
        assert_eq!(targets[1].description, "Storage Device");
        assert!(targets[1].is_removable);
        assert!(!targets[1].is_system);
        assert!(!targets[1].is_virtual);
        assert!(!targets[1].is_read_only);
        assert!(targets[1].is_flashable());
        assert_eq!(
            targets[1].mountpoints[0].path,
            PathBuf::from("/Volumes/DEEPIN")
        );

        assert_eq!(targets[2].device, PathBuf::from("/dev/disk10"));
        assert_eq!(targets[2].partition_table, Some(PartitionTable::Mbr));
        assert!(targets[2].is_virtual);
        assert!(!targets[2].is_removable);
        assert!(targets[2].is_read_only);
        assert!(!targets[2].is_flashable());
    }

    #[test]
    fn excludes_synthesized_zero_size_and_os_internal_and_flags_external_root() {
        let mut ext_root_info: DiskInfo = plist::from_bytes(DISK4_INFO.as_bytes()).unwrap();
        let ext_root_candidate = CandidateDisk {
            id: "disk5".to_owned(),
            content: None,
            mountpoints: vec![Mountpoint {
                path: PathBuf::from("/"),
                label: Some("External macOS".to_owned()),
            }],
        };
        ext_root_info.device_identifier = Some("disk5".to_owned());
        ext_root_info.device_node = Some("/dev/disk5".to_owned());
        let ext_target = into_target(ext_root_candidate, ext_root_info).unwrap();
        assert!(ext_target.is_system);
        assert!(!ext_target.is_flashable());

        let mut ro_info: DiskInfo = plist::from_bytes(DISK4_INFO.as_bytes()).unwrap();
        ro_info.writable_media = Some(false);
        let ro_target = into_target(
            CandidateDisk {
                id: "disk6".to_owned(),
                content: None,
                mountpoints: Vec::new(),
            },
            ro_info,
        )
        .unwrap();
        assert!(ro_target.is_read_only);
        assert!(!ro_target.is_flashable());

        let mut empty_slot: DiskInfo = plist::from_bytes(DISK4_INFO.as_bytes()).unwrap();
        empty_slot.total_size = Some(0);
        assert!(
            into_target(
                CandidateDisk {
                    id: "disk7".to_owned(),
                    content: None,
                    mountpoints: Vec::new(),
                },
                empty_slot,
            )
            .is_none()
        );

        let mut apfs_info: DiskInfo = plist::from_bytes(DISK0_INFO.as_bytes()).unwrap();
        apfs_info.apfs_container_reference = Some("disk3".to_owned());
        assert!(
            into_target(
                CandidateDisk {
                    id: "disk3".to_owned(),
                    content: None,
                    mountpoints: Vec::new(),
                },
                apfs_info,
            )
            .is_none()
        );
    }
}

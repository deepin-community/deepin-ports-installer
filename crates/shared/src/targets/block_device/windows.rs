//! Windows block device enumeration via SetupAPI and `DeviceIoControl`.

use std::collections::{HashMap, HashSet};
use std::ffi::{OsString, c_void};
use std::fs::{File, OpenOptions};
use std::io;
use std::mem::{size_of, zeroed};
use std::os::windows::ffi::{OsStrExt, OsStringExt};
use std::os::windows::fs::OpenOptionsExt;
use std::os::windows::io::AsRawHandle;
use std::path::PathBuf;
use std::ptr::{null, null_mut};

use windows_sys::Win32::Devices::DeviceAndDriverInstallation::{
    CM_REMOVAL_POLICY_EXPECT_ORDERLY_REMOVAL, CM_REMOVAL_POLICY_EXPECT_SURPRISE_REMOVAL,
    DIGCF_DEVICEINTERFACE, DIGCF_PRESENT, HDEVINFO, SP_DEVICE_INTERFACE_DATA,
    SP_DEVICE_INTERFACE_DETAIL_DATA_W, SP_DEVINFO_DATA, SPDRP_ENUMERATOR_NAME, SPDRP_FRIENDLYNAME,
    SPDRP_HARDWAREID, SPDRP_REMOVAL_POLICY, SetupDiDestroyDeviceInfoList, SetupDiEnumDeviceInfo,
    SetupDiEnumDeviceInterfaces, SetupDiGetClassDevsW, SetupDiGetDeviceInterfaceDetailW,
    SetupDiGetDeviceRegistryPropertyW,
};
use windows_sys::Win32::Foundation::{
    ERROR_INSUFFICIENT_BUFFER, ERROR_MORE_DATA, ERROR_NO_MORE_ITEMS, ERROR_WRITE_PROTECT,
    GetLastError, HANDLE, INVALID_HANDLE_VALUE, MAX_PATH, S_OK,
};
use windows_sys::Win32::Storage::FileSystem::{
    BusType1394, BusTypeAta, BusTypeAtapi, BusTypeFibre, BusTypeFileBackedVirtual, BusTypeMmc,
    BusTypeNvme, BusTypeRAID, BusTypeSCM, BusTypeSas, BusTypeSata, BusTypeScsi, BusTypeSd,
    BusTypeSpaces, BusTypeSsa, BusTypeUfs, BusTypeUsb, BusTypeVirtual, BusTypeiScsi,
    FILE_SHARE_READ, FILE_SHARE_WRITE, GetDriveTypeW, GetLogicalDrives, GetVolumeInformationW,
    IOCTL_VOLUME_GET_VOLUME_DISK_EXTENTS, STORAGE_BUS_TYPE,
};
use windows_sys::Win32::System::Com::CoTaskMemFree;
use windows_sys::Win32::System::IO::DeviceIoControl;
use windows_sys::Win32::System::Ioctl::{
    DISK_GEOMETRY_EX, DRIVE_LAYOUT_INFORMATION_EX, GUID_DEVINTERFACE_DISK,
    IOCTL_DISK_GET_DRIVE_GEOMETRY_EX, IOCTL_DISK_GET_DRIVE_LAYOUT_EX, IOCTL_DISK_IS_WRITABLE,
    IOCTL_STORAGE_GET_DEVICE_NUMBER, IOCTL_STORAGE_QUERY_PROPERTY, PARTITION_INFORMATION_EX,
    PARTITION_STYLE_GPT, PARTITION_STYLE_MBR, PropertyStandardQuery, RemovableMedia,
    STORAGE_ACCESS_ALIGNMENT_DESCRIPTOR, STORAGE_ADAPTER_DESCRIPTOR, STORAGE_DEVICE_NUMBER,
    STORAGE_PROPERTY_ID, STORAGE_PROPERTY_QUERY, StorageAccessAlignmentProperty,
    StorageAdapterProperty, VOLUME_DISK_EXTENTS,
};
use windows_sys::Win32::System::WindowsProgramming::{DRIVE_FIXED, DRIVE_REMOVABLE};
use windows_sys::Win32::UI::Shell::{
    FOLDERID_Profile, FOLDERID_ProgramFiles, FOLDERID_ProgramFilesX86, FOLDERID_Windows,
    SHGetKnownFolderPath,
};
use windows_sys::core::GUID;

use crate::targets::{BusType, Enumerator, Error, Mountpoint, PartitionTable, Target, join_words};

const VHD_HARDWARE_IDS: &[&str] = &[
    "Arsenal_________Virtual_",
    "KernSafeVirtual_________",
    "Msft____Virtual_Disk____",
    "VMware__VMware_Virtual_S",
];

const KNOWN_FOLDER_IDS: &[GUID] = &[
    FOLDERID_Windows,
    FOLDERID_Profile,
    FOLDERID_ProgramFiles,
    FOLDERID_ProgramFilesX86,
];

const DEFAULT_SECTOR_SIZE: u64 = 512;
const MAX_LAYOUT_PARTITIONS: usize = 256;

struct DevInfoSet(HDEVINFO);

impl Drop for DevInfoSet {
    fn drop(&mut self) {
        unsafe { SetupDiDestroyDeviceInfoList(self.0) };
    }
}

pub(crate) fn scan() -> Result<Vec<Target>, Error> {
    let raw_set = unsafe {
        SetupDiGetClassDevsW(
            &GUID_DEVINTERFACE_DISK,
            null(),
            null_mut(),
            DIGCF_PRESENT | DIGCF_DEVICEINTERFACE,
        )
    };
    if raw_set == INVALID_HANDLE_VALUE as isize {
        return Err(Error::Win32 {
            api: "SetupDiGetClassDevsW",
            source: io::Error::last_os_error(),
        });
    }
    let dev_info = DevInfoSet(raw_set);

    let mut volume_map = volume_mountpoints();
    let system_dirs = system_folders();
    let mut seen_disks = HashSet::new();
    let mut entries: Vec<(u32, Target)> = Vec::new();

    for index in 0u32.. {
        let mut dev_data: SP_DEVINFO_DATA = unsafe { zeroed() };
        dev_data.cbSize = size_of::<SP_DEVINFO_DATA>() as u32;

        if unsafe { SetupDiEnumDeviceInfo(dev_info.0, index, &mut dev_data) } == 0 {
            let err = unsafe { GetLastError() };
            if err == ERROR_NO_MORE_ITEMS {
                break;
            }
            return Err(Error::Win32 {
                api: "SetupDiEnumDeviceInfo",
                source: io::Error::from_raw_os_error(err as i32),
            });
        }

        if registry_string(dev_info.0, &dev_data, SPDRP_ENUMERATOR_NAME)
            .is_none_or(|name| name.trim().is_empty())
        {
            continue;
        }

        let Some(interface_path) = disk_interface_path(dev_info.0, &dev_data) else {
            continue;
        };
        let Some(disk) = open_metadata(&interface_path) else {
            continue;
        };
        let Some(disk_num) = query_device_number(&disk) else {
            continue;
        };
        if !seen_disks.insert(disk_num) {
            continue;
        }

        let Ok(geometry) = ioctl_out::<DISK_GEOMETRY_EX>(&disk, IOCTL_DISK_GET_DRIVE_GEOMETRY_EX)
        else {
            continue;
        };
        if geometry.DiskSize <= 0 {
            continue;
        }

        let geom_sector = u64::from(geometry.Geometry.BytesPerSector);
        let alignment = ioctl_query::<STORAGE_ACCESS_ALIGNMENT_DESCRIPTOR>(
            &disk,
            StorageAccessAlignmentProperty,
        )
        .ok();
        let block_size = alignment
            .and_then(|d| {
                (d.BytesPerPhysicalSector > 0).then_some(u64::from(d.BytesPerPhysicalSector))
            })
            .or((geom_sector > 0).then_some(geom_sector))
            .unwrap_or(DEFAULT_SECTOR_SIZE);
        let logical_block_size = alignment
            .and_then(|d| {
                (d.BytesPerLogicalSector > 0).then_some(u64::from(d.BytesPerLogicalSector))
            })
            .or((geom_sector > 0).then_some(geom_sector))
            .unwrap_or(DEFAULT_SECTOR_SIZE);

        let (bus_type, bus_version) = query_bus_info(&disk);
        let is_virtual =
            has_vhd_hardware_id(&registry_multi_sz(dev_info.0, &dev_data, SPDRP_HARDWAREID))
                || matches!(bus_type.as_str(), "VIRTUAL" | "FILEBACKEDVIRTUAL");
        let is_removable = matches!(
            registry_u32(dev_info.0, &dev_data, SPDRP_REMOVAL_POLICY),
            Some(
                CM_REMOVAL_POLICY_EXPECT_SURPRISE_REMOVAL
                    | CM_REMOVAL_POLICY_EXPECT_ORDERLY_REMOVAL
            )
        ) || geometry.Geometry.MediaType == RemovableMedia;

        let mountpoints = volume_map.remove(&disk_num).unwrap_or_default();
        let is_system =
            (!is_removable && !is_virtual) || has_system_mountpoint(&mountpoints, &system_dirs);

        // Unelevated processes can receive `ERROR_ACCESS_DENIED`; only treat explicit
        // `ERROR_WRITE_PROTECT` as read-only.
        let is_read_only = matches!(
            ioctl::<(), ()>(&disk, IOCTL_DISK_IS_WRITABLE, None, None),
            Err(err) if err.raw_os_error() == Some(ERROR_WRITE_PROTECT as i32)
        );

        let device = PathBuf::from(format!(r"\\.\PhysicalDrive{disk_num}"));
        let friendly_name = registry_string(dev_info.0, &dev_data, SPDRP_FRIENDLYNAME);
        let description = join_words(&[friendly_name.as_deref()], &device.display().to_string());

        entries.push((
            disk_num,
            Target {
                enumerator: Enumerator::Win32SetupApi,
                bus_type,
                bus_version,
                device,
                device_path: Some(PathBuf::from(interface_path)),
                description,
                size: Some(geometry.DiskSize as u64),
                block_size,
                logical_block_size,
                mountpoints,
                is_read_only,
                is_system,
                is_virtual,
                is_removable,
                partition_table: query_partition_table(&disk),
            },
        ));
    }

    entries.sort_by_key(|(disk_num, _)| *disk_num);
    Ok(entries.into_iter().map(|(_, target)| target).collect())
}

fn open_metadata(path: &str) -> Option<File> {
    OpenOptions::new()
        .access_mode(0)
        .share_mode(FILE_SHARE_READ | FILE_SHARE_WRITE)
        .open(path)
        .ok()
}

unsafe fn ioctl_raw(
    file: &File,
    code: u32,
    in_ptr: *const c_void,
    in_len: u32,
    out_ptr: *mut c_void,
    out_len: u32,
) -> io::Result<u32> {
    let mut returned = 0u32;
    let ok = unsafe {
        DeviceIoControl(
            file.as_raw_handle() as HANDLE,
            code,
            in_ptr,
            in_len,
            out_ptr,
            out_len,
            &mut returned,
            null_mut(),
        )
    };
    if ok == 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(returned)
    }
}

fn ioctl<In, Out>(
    file: &File,
    code: u32,
    input: Option<&In>,
    output: Option<&mut Out>,
) -> io::Result<u32> {
    let (in_ptr, in_len) = input.map_or((null(), 0), |v| {
        ((&raw const *v).cast(), size_of::<In>() as u32)
    });
    let (out_ptr, out_len) = output.map_or((null_mut(), 0), |v| {
        ((&raw mut *v).cast(), size_of::<Out>() as u32)
    });
    unsafe { ioctl_raw(file, code, in_ptr, in_len, out_ptr, out_len) }
}

fn ioctl_out<Out>(file: &File, code: u32) -> io::Result<Out> {
    let mut out: Out = unsafe { zeroed() };
    ioctl::<(), Out>(file, code, None, Some(&mut out))?;
    Ok(out)
}

fn ioctl_query<Out>(file: &File, property_id: STORAGE_PROPERTY_ID) -> io::Result<Out> {
    let query = STORAGE_PROPERTY_QUERY {
        PropertyId: property_id,
        QueryType: PropertyStandardQuery,
        AdditionalParameters: [0],
    };
    let mut out: Out = unsafe { zeroed() };
    ioctl(
        file,
        IOCTL_STORAGE_QUERY_PROPERTY,
        Some(&query),
        Some(&mut out),
    )?;
    Ok(out)
}

fn wide(s: &str) -> Vec<u16> {
    std::ffi::OsStr::new(s)
        .encode_wide()
        .chain(std::iter::once(0))
        .collect()
}

fn decode_utf16_nul(units: &[u16]) -> String {
    let end = units.iter().position(|&c| c == 0).unwrap_or(units.len());
    OsString::from_wide(&units[..end])
        .to_string_lossy()
        .into_owned()
}

fn decode_multi_sz(units: &[u16]) -> Vec<String> {
    units
        .split(|&c| c == 0)
        .take_while(|part| !part.is_empty())
        .map(|part| OsString::from_wide(part).to_string_lossy().into_owned())
        .collect()
}

fn bytes_to_u16_vec(bytes: &[u8]) -> Vec<u16> {
    bytes
        .as_chunks::<2>()
        .0
        .iter()
        .copied()
        .map(u16::from_le_bytes)
        .collect()
}

fn registry_property_bytes(
    dev_info: HDEVINFO,
    dev_data: &SP_DEVINFO_DATA,
    property: u32,
) -> Option<Vec<u8>> {
    let mut required = 0u32;
    let ok = unsafe {
        SetupDiGetDeviceRegistryPropertyW(
            dev_info,
            dev_data,
            property,
            null_mut(),
            null_mut(),
            0,
            &mut required,
        )
    };
    if (ok == 0 && unsafe { GetLastError() } != ERROR_INSUFFICIENT_BUFFER) || required == 0 {
        return None;
    }

    let mut buf = vec![0u8; required as usize];
    let ok = unsafe {
        SetupDiGetDeviceRegistryPropertyW(
            dev_info,
            dev_data,
            property,
            null_mut(),
            buf.as_mut_ptr(),
            required,
            &mut required,
        )
    };
    (ok != 0).then(|| {
        buf.truncate(required as usize);
        buf
    })
}

fn registry_string(dev_info: HDEVINFO, dev_data: &SP_DEVINFO_DATA, prop: u32) -> Option<String> {
    let s = decode_utf16_nul(&bytes_to_u16_vec(&registry_property_bytes(
        dev_info, dev_data, prop,
    )?));
    (!s.is_empty()).then_some(s)
}

fn registry_multi_sz(dev_info: HDEVINFO, dev_data: &SP_DEVINFO_DATA, prop: u32) -> Vec<String> {
    registry_property_bytes(dev_info, dev_data, prop)
        .map(|bytes| decode_multi_sz(&bytes_to_u16_vec(&bytes)))
        .unwrap_or_default()
}

fn registry_u32(dev_info: HDEVINFO, dev_data: &SP_DEVINFO_DATA, prop: u32) -> Option<u32> {
    registry_property_bytes(dev_info, dev_data, prop)?
        .get(..4)
        .map(|s| u32::from_le_bytes([s[0], s[1], s[2], s[3]]))
}

fn disk_interface_path(dev_info: HDEVINFO, dev_data: &SP_DEVINFO_DATA) -> Option<String> {
    let mut iface: SP_DEVICE_INTERFACE_DATA = unsafe { zeroed() };
    iface.cbSize = size_of::<SP_DEVICE_INTERFACE_DATA>() as u32;
    if unsafe {
        SetupDiEnumDeviceInterfaces(dev_info, dev_data, &GUID_DEVINTERFACE_DISK, 0, &mut iface)
    } == 0
    {
        return None;
    }

    let mut required = 0u32;
    unsafe {
        SetupDiGetDeviceInterfaceDetailW(
            dev_info,
            &iface,
            null_mut(),
            0,
            &mut required,
            null_mut(),
        );
    }
    if unsafe { GetLastError() } != ERROR_INSUFFICIENT_BUFFER
        || (required as usize) < size_of::<SP_DEVICE_INTERFACE_DETAIL_DATA_W>()
    {
        return None;
    }

    let mut buf = vec![0u32; (required as usize).div_ceil(size_of::<u32>())];
    let detail = buf.as_mut_ptr().cast::<SP_DEVICE_INTERFACE_DETAIL_DATA_W>();
    // `cbSize` must equal `size_of::<SP_DEVICE_INTERFACE_DETAIL_DATA_W>()` (not `required`).
    unsafe {
        (*detail).cbSize = size_of::<SP_DEVICE_INTERFACE_DETAIL_DATA_W>() as u32;
        if SetupDiGetDeviceInterfaceDetailW(
            dev_info,
            &iface,
            detail,
            required,
            &mut required,
            null_mut(),
        ) == 0
        {
            return None;
        }
    }

    let offset = std::mem::offset_of!(SP_DEVICE_INTERFACE_DETAIL_DATA_W, DevicePath);
    let max_units = (required as usize).saturating_sub(offset) / size_of::<u16>();
    let units = unsafe {
        std::slice::from_raw_parts(detail.cast::<u8>().add(offset).cast::<u16>(), max_units)
    };
    let path = decode_utf16_nul(units);
    (!path.is_empty()).then_some(path)
}

fn volume_mountpoints() -> HashMap<u32, Vec<Mountpoint>> {
    let mut map: HashMap<u32, Vec<Mountpoint>> = HashMap::new();
    let mask = unsafe { GetLogicalDrives() };
    for bit in 0..26u32 {
        if (mask & (1 << bit)) == 0 {
            continue;
        }
        let letter = (b'A' + bit as u8) as char;
        let root_path = format!(r"{letter}:\");
        let root_wide = wide(&root_path);

        let drive_type = unsafe { GetDriveTypeW(root_wide.as_ptr()) };
        if drive_type != DRIVE_FIXED && drive_type != DRIVE_REMOVABLE {
            continue;
        }

        let Some(file) = open_metadata(&format!(r"\\.\{letter}:")) else {
            continue;
        };
        let Some(disk_num) = query_volume_disk_number(&file) else {
            continue;
        };

        map.entry(disk_num).or_default().push(Mountpoint {
            path: PathBuf::from(root_path),
            label: query_volume_label(&root_wide),
        });
    }
    map
}

fn query_volume_label(root_wide: &[u16]) -> Option<String> {
    let mut name_buf = [0u16; MAX_PATH as usize + 1];
    let ok = unsafe {
        GetVolumeInformationW(
            root_wide.as_ptr(),
            name_buf.as_mut_ptr(),
            name_buf.len() as u32,
            null_mut(),
            null_mut(),
            null_mut(),
            null_mut(),
            0,
        )
    };
    if ok == 0 {
        return None;
    }
    let label = decode_utf16_nul(&name_buf);
    let trimmed = label.trim();
    (!trimmed.is_empty()).then(|| trimmed.to_owned())
}

fn query_volume_disk_number(file: &File) -> Option<u32> {
    // Check extents first so spanned/RAID volumes are excluded rather than attributed to one disk.
    match ioctl_out::<VOLUME_DISK_EXTENTS>(file, IOCTL_VOLUME_GET_VOLUME_DISK_EXTENTS) {
        Ok(extents) if extents.NumberOfDiskExtents >= 2 => return None,
        Ok(extents) if extents.NumberOfDiskExtents == 1 => {
            return Some(extents.Extents[0].DiskNumber);
        }
        Err(err) if err.raw_os_error() == Some(ERROR_MORE_DATA as i32) => return None,
        _ => {}
    }
    ioctl_out::<STORAGE_DEVICE_NUMBER>(file, IOCTL_STORAGE_GET_DEVICE_NUMBER)
        .ok()
        .map(|d| d.DeviceNumber)
}

fn query_device_number(file: &File) -> Option<u32> {
    ioctl_out::<STORAGE_DEVICE_NUMBER>(file, IOCTL_STORAGE_GET_DEVICE_NUMBER)
        .ok()
        .map(|d| d.DeviceNumber)
}

fn query_bus_info(file: &File) -> (BusType, Option<String>) {
    match ioctl_query::<STORAGE_ADAPTER_DESCRIPTOR>(file, StorageAdapterProperty) {
        Ok(adapter) => (
            map_storage_bus_type(STORAGE_BUS_TYPE::from(adapter.BusType)),
            format_bus_version(adapter.BusMajorVersion, adapter.BusMinorVersion),
        ),
        Err(_) => (BusType::unreported(), None),
    }
}

fn query_partition_table(file: &File) -> Option<PartitionTable> {
    let layout_bytes = size_of::<DRIVE_LAYOUT_INFORMATION_EX>()
        + MAX_LAYOUT_PARTITIONS * size_of::<PARTITION_INFORMATION_EX>();
    let mut buf = vec![0u64; layout_bytes.div_ceil(size_of::<u64>())];
    let returned = unsafe {
        ioctl_raw(
            file,
            IOCTL_DISK_GET_DRIVE_LAYOUT_EX,
            null(),
            0,
            buf.as_mut_ptr().cast(),
            (buf.len() * size_of::<u64>()) as u32,
        )
    }
    .ok()?;
    if (returned as usize) < size_of::<DRIVE_LAYOUT_INFORMATION_EX>() {
        return None;
    }

    let layout = unsafe { &*buf.as_ptr().cast::<DRIVE_LAYOUT_INFORMATION_EX>() };
    parse_partition_table(layout.PartitionStyle, layout.PartitionCount)
}

fn system_folders() -> Vec<String> {
    KNOWN_FOLDER_IDS
        .iter()
        .filter_map(|folder_id| {
            let mut raw: *mut u16 = null_mut();
            let hr = unsafe { SHGetKnownFolderPath(folder_id, 0, null_mut(), &mut raw) };
            if raw.is_null() {
                return None;
            }
            let path = (hr == S_OK).then(|| unsafe {
                let mut len = 0usize;
                while *raw.add(len) != 0 {
                    len += 1;
                }
                OsString::from_wide(std::slice::from_raw_parts(raw, len))
                    .to_string_lossy()
                    .into_owned()
            });
            unsafe { CoTaskMemFree(raw.cast()) };
            path.filter(|p| !p.is_empty())
        })
        .collect()
}

#[allow(non_upper_case_globals)]
fn map_storage_bus_type(bus_type: STORAGE_BUS_TYPE) -> BusType {
    let name = match bus_type {
        BusTypeScsi => Some("SCSI"),
        BusTypeAtapi => Some("ATAPI"),
        BusTypeAta => Some("ATA"),
        BusType1394 => Some("1394"),
        BusTypeSsa => Some("SSA"),
        BusTypeFibre => Some("FIBRE"),
        BusTypeUsb => Some("USB"),
        BusTypeRAID => Some("RAID"),
        BusTypeiScsi => Some("ISCSI"),
        BusTypeSas => Some("SAS"),
        BusTypeSata => Some("SATA"),
        BusTypeSd => Some("SD"),
        BusTypeMmc => Some("MMC"),
        BusTypeVirtual => Some("VIRTUAL"),
        BusTypeFileBackedVirtual => Some("FILEBACKEDVIRTUAL"),
        BusTypeNvme => Some("NVME"),
        BusTypeSpaces => Some("SPACES"),
        BusTypeSCM => Some("SCM"),
        BusTypeUfs => Some("UFS"),
        _ => None,
    };
    name.map_or_else(BusType::unreported, BusType::from)
}

fn format_bus_version(major: u16, minor: u16) -> Option<String> {
    (major != 0 || minor != 0).then(|| format!("{major}.{minor}"))
}

fn parse_partition_table(style: u32, partition_count: u32) -> Option<PartitionTable> {
    if style == PARTITION_STYLE_GPT as u32 {
        Some(PartitionTable::Gpt)
    } else if style == PARTITION_STYLE_MBR as u32
        && partition_count > 0
        && partition_count.is_multiple_of(4)
    {
        // Windows reports `PARTITION_STYLE_MBR` with `PartitionCount == 1` for raw/zeroed media.
        Some(PartitionTable::Mbr)
    } else {
        None
    }
}

fn has_vhd_hardware_id(hardware_ids: &[String]) -> bool {
    hardware_ids
        .iter()
        .any(|id| VHD_HARDWARE_IDS.iter().any(|vhd| id.contains(vhd)))
}

fn has_system_mountpoint(mountpoints: &[Mountpoint], system_folders: &[String]) -> bool {
    mountpoints.iter().any(|mp| {
        let mp_str = mp.path.to_string_lossy().to_ascii_lowercase();
        !mp_str.is_empty()
            && system_folders
                .iter()
                .any(|dir| dir.to_ascii_lowercase().starts_with(&mp_str))
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use windows_sys::Win32::System::Ioctl::PARTITION_STYLE_RAW;

    #[test]
    fn parses_partition_table_styles() {
        assert_eq!(
            parse_partition_table(PARTITION_STYLE_GPT as u32, 5),
            Some(PartitionTable::Gpt)
        );
        assert_eq!(
            parse_partition_table(PARTITION_STYLE_MBR as u32, 4),
            Some(PartitionTable::Mbr)
        );
        assert_eq!(
            parse_partition_table(PARTITION_STYLE_MBR as u32, 8),
            Some(PartitionTable::Mbr)
        );
        assert_eq!(parse_partition_table(PARTITION_STYLE_MBR as u32, 1), None);
        assert_eq!(parse_partition_table(PARTITION_STYLE_MBR as u32, 0), None);
        assert_eq!(parse_partition_table(PARTITION_STYLE_RAW as u32, 0), None);
    }

    #[test]
    fn matches_system_mountpoints_case_insensitively() {
        let folders = vec![r"C:\WINDOWS".to_owned(), r"C:\Users\leo".to_owned()];
        let system = vec![Mountpoint {
            path: PathBuf::from(r"c:\"),
            label: Some("Windows".into()),
        }];
        let usb = vec![Mountpoint {
            path: PathBuf::from(r"E:\"),
            label: Some("DEEPIN".into()),
        }];

        assert!(has_system_mountpoint(&system, &folders));
        assert!(!has_system_mountpoint(&usb, &folders));
    }
}

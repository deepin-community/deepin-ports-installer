//! User-mode I/O through the Windows Rockchip Rockusb driver.
//!
//! The vendor driver publishes the device under the USB device interface
//! class. Bulk traffic uses the driver's `\PIPE00` (IN) and `\PIPE01` (OUT)
//! endpoints, while MaskROM downloads use the driver's `0x471`/`0x472` IOCTLs.

use std::ffi::{OsStr, OsString};
use std::io;
use std::os::windows::ffi::{OsStrExt, OsStringExt};
use std::os::windows::io::{AsRawHandle, FromRawHandle, OwnedHandle};
use std::ptr::{null, null_mut};
use std::time::{Duration, Instant};

use rockusb::device::{DeviceResultAsync, Error as RockusbError, TransportAsync};
use rockusb::operation::{OperationSteps, UsbStep};
use windows_sys::Win32::Devices::DeviceAndDriverInstallation::{
    CM_GET_DEVICE_INTERFACE_LIST_PRESENT, CM_Get_Device_Interface_List_SizeW,
    CM_Get_Device_Interface_ListW, CM_MapCrToWin32Err, CR_BUFFER_SMALL, CR_SUCCESS,
};
use windows_sys::Win32::Foundation::{
    ERROR_GEN_FAILURE, ERROR_IO_PENDING, GENERIC_READ, GENERIC_WRITE, HANDLE, INVALID_HANDLE_VALUE,
    WAIT_OBJECT_0, WAIT_TIMEOUT,
};
use windows_sys::Win32::Storage::FileSystem::{
    CreateFileW, FILE_FLAG_OVERLAPPED, FILE_SHARE_READ, FILE_SHARE_WRITE, OPEN_EXISTING, ReadFile,
    WriteFile,
};
use windows_sys::Win32::System::IO::{
    CancelIoEx, DeviceIoControl, GetOverlappedResult, OVERLAPPED,
};
use windows_sys::Win32::System::Threading::{CreateEventW, INFINITE, WaitForSingleObject};
use windows_sys::core::{BOOL, GUID};

const USB_DEVICE_INTERFACE: GUID = GUID::from_u128(0xa5dcbf10_6530_11d2_901f_00c04fb951ed);
const GET_CONFIGURATION: u32 = 0x0022_0000;
const DOWNLOAD_471: u32 = 0x8000_a000;
const DOWNLOAD_472: u32 = 0x8000_a004;
const TRANSFER_TIMEOUT: Duration = Duration::from_secs(60);
const MAX_BULK_TRANSFER: usize = 1024 * 1024;

pub(super) struct Transport(Device);

impl Transport {
    pub(super) fn open(instance_id: &OsStr) -> io::Result<Self> {
        Device::open(instance_id).map(Self)
    }
}

impl TransportAsync for Transport {
    type TransportError = io::Error;

    async fn handle_operation<O, T>(&mut self, mut operation: O) -> DeviceResultAsync<T, Self>
    where
        O: OperationSteps<T> + Send,
        T: Send,
    {
        loop {
            match operation.step() {
                UsbStep::WriteBulk { data } => self
                    .0
                    .write(data, TRANSFER_TIMEOUT)
                    .map_err(RockusbError::UsbError)?,
                UsbStep::ReadBulk { data } => {
                    let packet = self
                        .0
                        .read_packet(data.len(), Some(TRANSFER_TIMEOUT))
                        .map_err(RockusbError::UsbError)?;
                    let copy = data.len().min(packet.len());
                    data[..copy].copy_from_slice(&packet[..copy]);
                }
                UsbStep::WriteControl { index, data, .. } => self
                    .0
                    .control_download(index, data, TRANSFER_TIMEOUT)
                    .map_err(RockusbError::UsbError)?,
                UsbStep::Finished(result) => return result.map_err(RockusbError::from),
            }

            // The vendor driver only offers synchronous overlapped I/O. Yield
            // between bounded USB transfers so progress updates and
            // cancellation keep flowing on the sidecar's async runtime.
            tokio::task::yield_now().await;
        }
    }
}

struct Device {
    control: OwnedHandle,
    input: OwnedHandle,
    output: OwnedHandle,
    input_packet_size: usize,
}

impl Device {
    fn open(instance_id: &OsStr) -> io::Result<Self> {
        let path = device_path(instance_id)?;
        let control = open_handle(
            &path,
            GENERIC_READ | GENERIC_WRITE,
            FILE_SHARE_READ | FILE_SHARE_WRITE,
        )?;

        let mut configuration = vec![0u8; usize::from(u16::MAX)];
        let actual = perform(
            &control,
            Some(TRANSFER_TIMEOUT),
            |overlapped, actual| unsafe {
                DeviceIoControl(
                    control.as_raw_handle() as HANDLE,
                    GET_CONFIGURATION,
                    null(),
                    0,
                    configuration.as_mut_ptr().cast(),
                    configuration.len() as u32,
                    actual,
                    overlapped,
                )
            },
        )?;
        configuration.truncate(actual as usize);
        let input_packet_size = packet_size(&configuration)?;

        let mut input_path = path.clone();
        input_path.push("\\PIPE00");
        let input = open_handle(&input_path, GENERIC_READ, FILE_SHARE_READ)?;
        let mut output_path = path;
        output_path.push("\\PIPE01");
        let output = open_handle(&output_path, GENERIC_WRITE, FILE_SHARE_WRITE)?;

        Ok(Self {
            control,
            input,
            output,
            input_packet_size,
        })
    }

    fn write(&mut self, data: &[u8], timeout: Duration) -> io::Result<()> {
        u32::try_from(data.len()).map_err(|_| invalid("Rockusb bulk transfer is too large"))?;

        let started = Instant::now();
        for chunk in data.chunks(MAX_BULK_TRANSFER) {
            let remaining = timeout
                .checked_sub(started.elapsed())
                .ok_or_else(timed_out)?;
            let actual = perform(&self.output, Some(remaining), |overlapped, actual| unsafe {
                WriteFile(
                    self.output.as_raw_handle() as HANDLE,
                    chunk.as_ptr(),
                    chunk.len() as u32,
                    actual,
                    overlapped,
                )
            })?;
            if actual as usize != chunk.len() {
                return Err(io::Error::new(
                    io::ErrorKind::WriteZero,
                    "short Rockusb bulk write",
                ));
            }
        }

        Ok(())
    }

    fn read_packet(&mut self, length: usize, timeout: Option<Duration>) -> io::Result<Vec<u8>> {
        if length == 0 {
            return Err(invalid("zero-length Rockusb bulk read"));
        }
        let capacity = length
            .checked_add(self.input_packet_size - 1)
            .map(|length| length / self.input_packet_size * self.input_packet_size)
            .filter(|length| u32::try_from(*length).is_ok())
            .ok_or_else(|| invalid("Rockusb bulk transfer is too large"))?;

        let mut data = vec![0; capacity];
        let started = Instant::now();
        let mut total = 0;
        for chunk in data.chunks_mut(MAX_BULK_TRANSFER) {
            let remaining = timeout
                .map(|timeout| timeout.checked_sub(started.elapsed()).ok_or_else(timed_out))
                .transpose()?;
            let actual = perform(&self.input, remaining, |overlapped, actual| unsafe {
                ReadFile(
                    self.input.as_raw_handle() as HANDLE,
                    chunk.as_mut_ptr(),
                    chunk.len() as u32,
                    actual,
                    overlapped,
                )
            })? as usize;
            if actual > chunk.len() {
                return Err(io::Error::new(
                    io::ErrorKind::InvalidData,
                    "oversized Rockusb bulk read",
                ));
            }

            total += actual;
            if actual < chunk.len() {
                break;
            }
        }
        data.truncate(total);
        Ok(data)
    }

    fn control_download(&self, index: u16, data: &[u8], timeout: Duration) -> io::Result<()> {
        let code = match index {
            0x471 => DOWNLOAD_471,
            0x472 => DOWNLOAD_472,
            _ => return Err(invalid("unsupported Rockusb Maskrom request")),
        };
        if data.len() > 4096 {
            return Err(invalid("Rockusb Maskrom blocks cannot exceed 4096 bytes"));
        }

        let actual = perform(&self.control, Some(timeout), |overlapped, actual| unsafe {
            DeviceIoControl(
                self.control.as_raw_handle() as HANDLE,
                code,
                data.as_ptr().cast(),
                data.len() as u32,
                null_mut(),
                0,
                actual,
                overlapped,
            )
        })?;
        if actual as usize != data.len() {
            return Err(io::Error::new(
                io::ErrorKind::WriteZero,
                "short Rockusb Maskrom download",
            ));
        }

        Ok(())
    }
}

fn invalid(message: &'static str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidInput, message)
}

fn timed_out() -> io::Error {
    io::Error::new(io::ErrorKind::TimedOut, "Rockusb transfer timed out")
}

fn device_path(instance_id: &OsStr) -> io::Result<OsString> {
    let mut instance = instance_id.encode_wide().collect::<Vec<_>>();
    if instance.is_empty() || instance.contains(&0) {
        return Err(invalid("invalid Windows device instance ID"));
    }
    instance.push(0);

    loop {
        let mut length = 0;
        let result = unsafe {
            CM_Get_Device_Interface_List_SizeW(
                &mut length,
                &USB_DEVICE_INTERFACE,
                instance.as_ptr(),
                CM_GET_DEVICE_INTERFACE_LIST_PRESENT,
            )
        };
        cm_result(result)?;

        let mut paths = vec![0; length as usize];
        let result = unsafe {
            CM_Get_Device_Interface_ListW(
                &USB_DEVICE_INTERFACE,
                instance.as_ptr(),
                paths.as_mut_ptr(),
                length,
                CM_GET_DEVICE_INTERFACE_LIST_PRESENT,
            )
        };
        if result == CR_BUFFER_SMALL {
            continue;
        }
        cm_result(result)?;

        let end = paths.iter().position(|unit| *unit == 0).unwrap_or(0);
        if end == 0 {
            return Err(io::Error::new(
                io::ErrorKind::NotFound,
                "Rockusb device interface not found",
            ));
        }
        return Ok(OsString::from_wide(&paths[..end]));
    }
}

fn cm_result(result: u32) -> io::Result<()> {
    if result == CR_SUCCESS {
        Ok(())
    } else {
        Err(io::Error::from_raw_os_error(
            unsafe { CM_MapCrToWin32Err(result, ERROR_GEN_FAILURE) } as i32,
        ))
    }
}

fn open_handle(path: &OsStr, access: u32, sharing: u32) -> io::Result<OwnedHandle> {
    let path = path.encode_wide().chain(Some(0)).collect::<Vec<_>>();
    let handle = unsafe {
        CreateFileW(
            path.as_ptr(),
            access,
            sharing,
            null(),
            OPEN_EXISTING,
            FILE_FLAG_OVERLAPPED,
            null_mut(),
        )
    };
    owned_handle(handle)
}

fn owned_handle(handle: HANDLE) -> io::Result<OwnedHandle> {
    if handle.is_null() || handle == INVALID_HANDLE_VALUE {
        Err(io::Error::last_os_error())
    } else {
        Ok(unsafe { OwnedHandle::from_raw_handle(handle) })
    }
}

fn perform(
    handle: &OwnedHandle,
    timeout: Option<Duration>,
    operation: impl FnOnce(*mut OVERLAPPED, *mut u32) -> BOOL,
) -> io::Result<u32> {
    let event = owned_handle(unsafe { CreateEventW(null(), 1, 0, null()) })?;
    let mut overlapped = OVERLAPPED {
        hEvent: event.as_raw_handle() as HANDLE,
        ..OVERLAPPED::default()
    };
    let mut actual = 0;

    let immediate = operation(&mut overlapped, &mut actual);
    if immediate == 0 {
        let error = io::Error::last_os_error();
        if error.raw_os_error() != Some(ERROR_IO_PENDING as i32) {
            return Err(error);
        }

        let waited = unsafe {
            WaitForSingleObject(event.as_raw_handle() as HANDLE, timeout_millis(timeout))
        };
        if waited != WAIT_OBJECT_0 {
            let error = if waited == WAIT_TIMEOUT {
                timed_out()
            } else {
                io::Error::last_os_error()
            };
            // Cancellation can race completion. Drain the request before the
            // buffer, event, and OVERLAPPED storage are released.
            unsafe {
                CancelIoEx(handle.as_raw_handle() as HANDLE, &overlapped);
                GetOverlappedResult(
                    handle.as_raw_handle() as HANDLE,
                    &overlapped,
                    &mut actual,
                    1,
                );
            }
            return Err(error);
        }
    }

    if unsafe {
        GetOverlappedResult(
            handle.as_raw_handle() as HANDLE,
            &overlapped,
            &mut actual,
            0,
        )
    } == 0
    {
        return Err(io::Error::last_os_error());
    }
    Ok(actual)
}

fn timeout_millis(timeout: Option<Duration>) -> u32 {
    timeout.map_or(INFINITE, |duration| {
        let millis = duration
            .as_millis()
            .saturating_add(u128::from(duration.subsec_nanos() % 1_000_000 != 0));
        millis.min(u128::from(INFINITE - 1)) as u32
    })
}

fn packet_size(configuration: &[u8]) -> io::Result<usize> {
    let invalid = || {
        io::Error::new(
            io::ErrorKind::InvalidData,
            "unsupported Rockusb configuration",
        )
    };

    if configuration.len() < 9
        || configuration[0] != 9
        || configuration[1] != 2
        || configuration[4] != 1
        || usize::from(u16::from_le_bytes([configuration[2], configuration[3]]))
            != configuration.len()
    {
        return Err(invalid());
    }

    let mut offset = 9;
    let mut interface = false;
    let mut endpoints = Vec::new();
    while offset < configuration.len() {
        let remaining = &configuration[offset..];
        let length = usize::from(remaining[0]);
        if length < 2 || length > remaining.len() {
            return Err(invalid());
        }

        let descriptor = &remaining[..length];
        match descriptor[1] {
            4 if descriptor.len() >= 9 => {
                if interface || descriptor[2..8] != [0, 0, 2, 0xff, 6, 5] {
                    return Err(invalid());
                }
                interface = true;
            }
            5 if interface && descriptor.len() >= 7 => {
                if descriptor[3] & 3 != 2 {
                    return Err(invalid());
                }
                endpoints.push((
                    descriptor[2],
                    usize::from(u16::from_le_bytes([descriptor[4], descriptor[5]])) & 0x7ff,
                ));
            }
            _ => {}
        }
        offset += length;
    }

    if endpoints.len() != 2
        || endpoints[0].0 & 0x80 == 0
        || endpoints[1].0 & 0x80 != 0
        || !endpoints[0].1.is_power_of_two()
        || endpoints[0].1 > 1024
    {
        return Err(invalid());
    }

    Ok(endpoints[0].1)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn configuration(packet_size: u16) -> Vec<u8> {
        let mut configuration = vec![
            9, 2, 0, 0, 1, 1, 0, 0x80, 0x32, // configuration descriptor
            9, 4, 0, 0, 2, 0xff, 6, 5, 0, // interface descriptor
            7, 5, 0x81, 2, 0, 0, 0, // bulk IN endpoint
            7, 5, 0x01, 2, 0, 0, 0, // bulk OUT endpoint
        ];
        let total = configuration.len() as u16;
        configuration[2..4].copy_from_slice(&total.to_le_bytes());
        configuration[22..24].copy_from_slice(&packet_size.to_le_bytes());
        configuration[29..31].copy_from_slice(&packet_size.to_le_bytes());
        configuration
    }

    #[test]
    fn parses_rockusb_packet_size() {
        assert_eq!(packet_size(&configuration(512)).unwrap(), 512);
        assert!(packet_size(&configuration(1000)).is_err());
        assert!(packet_size(&[]).is_err());
    }

    #[test]
    fn converts_transfer_timeouts() {
        assert_eq!(timeout_millis(None), INFINITE);
        assert_eq!(timeout_millis(Some(Duration::ZERO)), 0);
        assert_eq!(timeout_millis(Some(Duration::from_millis(1500))), 1500);
        assert_eq!(timeout_millis(Some(Duration::from_nanos(1))), 1);
    }
}

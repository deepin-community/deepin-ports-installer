//! Per-platform block device enumeration.
//!
//! Every backend fills the shared [`Target`](crate::targets::Target) model, so only the
//! parts that talk to the operating system live here. Exactly one backend is
//! compiled for the host platform: Linux shells out to `lsblk`, macOS and
//! Windows are scaffolded with `todo!()`.

#[cfg(target_os = "linux")]
mod linux;

#[cfg(target_os = "linux")]
pub(crate) use linux::scan;

#[cfg(target_os = "macos")]
pub(crate) fn scan() -> Result<Vec<crate::targets::Target>, crate::targets::Error> {
    todo!("enumerate block devices on macOS via IORegistry / DiskArbitration")
}

#[cfg(target_os = "windows")]
pub(crate) fn scan() -> Result<Vec<crate::targets::Target>, crate::targets::Error> {
    todo!("enumerate block devices on Windows via SetupDi / DeviceIoControl")
}

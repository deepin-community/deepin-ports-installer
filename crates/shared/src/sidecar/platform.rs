//! Per-platform sidecar elevation and peer identity.
//!
//! All platforms communicate over a unified local socket (abstract Unix Domain
//! Socket on Linux, Named Pipe on Windows, UDS on macOS). Linux elevates via
//! `pkexec`, Windows elevates via `ShellExecuteExW` (`runas`), and macOS spawns
//! the helper directly as the current user (block-device authorization happens
//! per-open via `authopen`).

#[cfg(target_os = "linux")]
mod linux;
#[cfg(target_os = "linux")]
use linux as backend;

#[cfg(target_os = "windows")]
mod windows;
#[cfg(target_os = "windows")]
use windows as backend;

#[cfg(target_os = "macos")]
mod macos;
#[cfg(target_os = "macos")]
use macos as backend;

pub(super) use backend::{ExpectedPeer, Process, SOCKET_PREFIX, SYSTEM_HELPER_PATHS, spawn};

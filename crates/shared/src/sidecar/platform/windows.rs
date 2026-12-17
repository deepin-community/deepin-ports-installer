//! Windows sidecar launcher using `ShellExecuteExW` (`runas`).

use std::ffi::OsStr;
use std::io;
use std::mem::{size_of, zeroed};
use std::os::windows::ffi::OsStrExt;
use std::os::windows::io::{AsRawHandle, FromRawHandle, OwnedHandle};
use std::os::windows::process::CommandExt;
use std::path::Path;
use std::process::{Command, Stdio};
use std::ptr::{null, null_mut};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use windows_sys::Win32::Foundation::{HANDLE, S_FALSE, S_OK, WAIT_OBJECT_0};
use windows_sys::Win32::Security::{
    GetTokenInformation, TOKEN_ELEVATION, TOKEN_QUERY, TokenElevation,
};
use windows_sys::Win32::System::Com::{
    COINIT_APARTMENTTHREADED, COINIT_DISABLE_OLE1DDE, CoInitializeEx, CoUninitialize,
};
use windows_sys::Win32::System::Threading::{
    CREATE_NO_WINDOW, GetCurrentProcess, GetProcessId, OpenProcessToken, TerminateProcess,
    WaitForSingleObject,
};
use windows_sys::Win32::UI::Shell::{
    SEE_MASK_FLAG_NO_UI, SEE_MASK_NOASYNC, SEE_MASK_NOCLOSEPROCESS, SHELLEXECUTEINFOW,
    ShellExecuteExW,
};
use windows_sys::Win32::UI::WindowsAndMessaging::SW_HIDE;

use super::super::client::Error;
use super::super::ipc::PeerCreds;
use super::super::protocol::SOCKET_ARG;

pub(in super::super) const SOCKET_PREFIX: &str = super::super::client::HELPER_NAME;
pub(in super::super) const SYSTEM_HELPER_PATHS: &[&str] = &[];

#[derive(Debug, Clone, Copy)]
pub(in super::super) struct ExpectedPeer {
    pid: Option<u32>,
}

impl ExpectedPeer {
    pub(in super::super) fn matches(self, creds: &PeerCreds) -> bool {
        self.pid.is_none_or(|pid| creds.pid() == Some(pid))
    }
}

const GRACEFUL_EXIT_TIMEOUT: Duration = Duration::from_secs(5);
const ELEVATED_EXIT_POLL_MS: u32 = 50;

pub(in super::super) struct Process {
    handle: Arc<OwnedHandle>,
    expected_pid: Option<u32>,
    connected: bool,
}

impl Process {
    pub(in super::super) fn expected_peer(&self) -> ExpectedPeer {
        ExpectedPeer {
            pid: self.expected_pid,
        }
    }

    pub(in super::super) fn mark_connected(&mut self) {
        self.connected = true;
    }

    pub(in super::super) async fn wait_graceful(&mut self) {
        let handle = Arc::clone(&self.handle);
        let _ = tokio::task::spawn_blocking(move || unsafe {
            WaitForSingleObject(
                handle.as_raw_handle() as HANDLE,
                GRACEFUL_EXIT_TIMEOUT.as_millis() as u32,
            );
        })
        .await;
    }

    pub(in super::super) async fn wait_exit(&mut self) {
        struct StopOnDrop(Arc<AtomicBool>);
        impl Drop for StopOnDrop {
            fn drop(&mut self) {
                self.0.store(true, Ordering::Relaxed);
            }
        }

        let stop = Arc::new(AtomicBool::new(false));
        let _guard = StopOnDrop(Arc::clone(&stop));
        let handle = Arc::clone(&self.handle);

        let _ = tokio::task::spawn_blocking(move || {
            while !stop.load(Ordering::Relaxed) {
                let status = unsafe {
                    WaitForSingleObject(handle.as_raw_handle() as HANDLE, ELEVATED_EXIT_POLL_MS)
                };
                if status == WAIT_OBJECT_0 {
                    break;
                }
            }
        })
        .await;
    }
}

impl Drop for Process {
    fn drop(&mut self) {
        let raw = self.handle.as_raw_handle() as HANDLE;
        if self.connected {
            let status =
                unsafe { WaitForSingleObject(raw, GRACEFUL_EXIT_TIMEOUT.as_millis() as u32) };
            if status == WAIT_OBJECT_0 {
                return;
            }
        }
        // `TerminateProcess` can return `ERROR_ACCESS_DENIED` across UAC boundaries
        // from an unelevated parent; ignore errors after the graceful wait.
        unsafe { TerminateProcess(raw, 1) };
    }
}

pub(in super::super) async fn spawn(program: &Path, socket_name: &str) -> Result<Process, Error> {
    if let Err(source) = std::fs::metadata(program) {
        return Err(Error::Spawn {
            program: program.display().to_string(),
            source,
        });
    }

    let handle = if is_elevated() {
        spawn_direct(program, socket_name)?
    } else {
        spawn_elevated(program, socket_name).await?
    };

    let pid = unsafe { GetProcessId(handle.as_raw_handle() as HANDLE) };
    let expected_pid = (pid != 0).then_some(pid);

    Ok(Process {
        handle,
        expected_pid,
        connected: false,
    })
}

fn is_elevated() -> bool {
    let mut raw_token: HANDLE = null_mut();
    if unsafe { OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut raw_token) } == 0
        || raw_token.is_null()
    {
        return false;
    }
    let token = unsafe { OwnedHandle::from_raw_handle(raw_token as _) };

    let mut elevation = TOKEN_ELEVATION { TokenIsElevated: 0 };
    let mut len = 0u32;
    let ok = unsafe {
        GetTokenInformation(
            token.as_raw_handle() as HANDLE,
            TokenElevation,
            (&raw mut elevation).cast(),
            size_of::<TOKEN_ELEVATION>() as u32,
            &mut len,
        )
    };
    ok != 0 && elevation.TokenIsElevated != 0
}

fn spawn_direct(program: &Path, socket_name: &str) -> Result<Arc<OwnedHandle>, Error> {
    let child = Command::new(program)
        .arg(SOCKET_ARG)
        .arg(socket_name)
        .creation_flags(CREATE_NO_WINDOW)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::inherit())
        .spawn()
        .map_err(|source| Error::Spawn {
            program: program.display().to_string(),
            source,
        })?;
    Ok(Arc::new(OwnedHandle::from(child)))
}

async fn spawn_elevated(program: &Path, socket_name: &str) -> Result<Arc<OwnedHandle>, Error> {
    let program = program.to_path_buf();
    let socket_name = socket_name.to_owned();

    tokio::task::spawn_blocking(move || {
        struct CoInitGuard(bool);
        impl Drop for CoInitGuard {
            fn drop(&mut self) {
                if self.0 {
                    unsafe { CoUninitialize() };
                }
            }
        }

        let hr = unsafe {
            CoInitializeEx(
                null(),
                (COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE) as u32,
            )
        };
        let _co_guard = CoInitGuard(hr == S_OK || hr == S_FALSE);

        let verb = wide("runas");
        let file = wide(&program);
        let params = wide(format!("{SOCKET_ARG} {socket_name}"));

        let mut info: SHELLEXECUTEINFOW = unsafe { zeroed() };
        info.cbSize = size_of::<SHELLEXECUTEINFOW>() as u32;
        info.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC | SEE_MASK_FLAG_NO_UI;
        info.lpVerb = verb.as_ptr();
        info.lpFile = file.as_ptr();
        info.lpParameters = params.as_ptr();
        info.nShow = SW_HIDE;

        if unsafe { ShellExecuteExW(&mut info) } == 0 {
            return Err(Error::Spawn {
                program: program.display().to_string(),
                source: io::Error::last_os_error(),
            });
        }
        if info.hProcess.is_null() {
            return Err(Error::ExitedBeforeConnect);
        }

        Ok(Arc::new(unsafe {
            OwnedHandle::from_raw_handle(info.hProcess as _)
        }))
    })
    .await
    .map_err(|err| Error::Io(io::Error::other(err.to_string())))?
}

fn wide(s: impl AsRef<OsStr>) -> Vec<u16> {
    s.as_ref().encode_wide().chain(std::iter::once(0)).collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sidecar::client::accept_helper;
    use crate::sidecar::ipc::Listener;

    #[tokio::test(flavor = "current_thread")]
    async fn returns_exited_before_connect_when_direct_process_exits_early() {
        let name = format!("deepin-ports-win-early-exit-{}", std::process::id());
        let listener = Listener::bind(&name).unwrap();

        let child = Command::new("cmd")
            .args(["/C", "exit", "1"])
            .creation_flags(CREATE_NO_WINDOW)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .unwrap();
        let handle = Arc::new(OwnedHandle::from(child));
        let pid = unsafe { GetProcessId(handle.as_raw_handle() as HANDLE) };
        let mut process = Process {
            handle,
            expected_pid: (pid != 0).then_some(pid),
            connected: false,
        };

        let result = accept_helper(&listener, &mut process).await;
        assert!(matches!(result, Err(Error::ExitedBeforeConnect)));
    }
}

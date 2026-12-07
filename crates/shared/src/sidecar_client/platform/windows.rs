//! Windows sidecar launcher using `ShellExecuteExW` (`runas`) and a Named Pipe handshake.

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

use tokio::net::windows::named_pipe::ServerOptions;
use windows_sys::Win32::Foundation::{HANDLE, S_FALSE, S_OK, WAIT_OBJECT_0};
use windows_sys::Win32::Security::{GetTokenInformation, TOKEN_ELEVATION, TOKEN_QUERY, TokenElevation};
use windows_sys::Win32::System::Com::{
    COINIT_APARTMENTTHREADED, COINIT_DISABLE_OLE1DDE, CoInitializeEx, CoUninitialize,
};
use windows_sys::Win32::System::Threading::{
    CREATE_NO_WINDOW, GetCurrentProcess, OpenProcessToken, TerminateProcess, WaitForSingleObject,
};
use windows_sys::Win32::UI::Shell::{
    SEE_MASK_FLAG_NO_UI, SEE_MASK_NOASYNC, SEE_MASK_NOCLOSEPROCESS, SHELLEXECUTEINFOW,
    ShellExecuteExW,
};
use windows_sys::Win32::UI::WindowsAndMessaging::SW_HIDE;

use crate::sidecar_client::Error;
use crate::sidecar_protocol::Handshake;

pub(crate) const SYSTEM_HELPER_PATHS: &[&str] = &[];

const GRACEFUL_EXIT_TIMEOUT: Duration = Duration::from_secs(5);
const HANDSHAKE_TIMEOUT: Duration = Duration::from_secs(30);
const ELEVATED_EXIT_POLL_MS: u32 = 50;

pub(crate) struct Process {
    handle: Arc<OwnedHandle>,
    connected: bool,
}

impl Process {
    pub(crate) fn mark_connected(&mut self) {
        self.connected = true;
    }

    pub(crate) async fn wait_graceful(&mut self) {
        let handle = Arc::clone(&self.handle);
        let _ = tokio::task::spawn_blocking(move || unsafe {
            WaitForSingleObject(
                handle.as_raw_handle() as HANDLE,
                GRACEFUL_EXIT_TIMEOUT.as_millis() as u32,
            );
        })
        .await;
    }

    async fn wait_exit(&self) {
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
            let status = unsafe {
                WaitForSingleObject(raw, GRACEFUL_EXIT_TIMEOUT.as_millis() as u32)
            };
            if status == WAIT_OBJECT_0 {
                return;
            }
        }
        // `TerminateProcess` can return `ERROR_ACCESS_DENIED` across UAC boundaries
        // from an unelevated parent; ignore errors after the graceful wait.
        unsafe { TerminateProcess(raw, 1) };
    }
}

pub(crate) async fn spawn(program: &Path) -> Result<(Process, Handshake), Error> {
    if let Err(source) = std::fs::metadata(program) {
        return Err(Error::Spawn {
            program: program.display().to_string(),
            source,
        });
    }

    let pipe_name = unique_pipe_name()?;
    let server = ServerOptions::new()
        .first_pipe_instance(true)
        .max_instances(1)
        .access_inbound(true)
        .access_outbound(false)
        .create(&pipe_name)
        .map_err(Error::Io)?;

    let handle = if is_elevated() {
        spawn_direct(program, &pipe_name)?
    } else {
        spawn_elevated(program, &pipe_name).await?
    };

    let process = Process {
        handle,
        connected: false,
    };

    let handshake = tokio::select! {
        res = async {
            server.connect().await.map_err(Error::Io)?;
            super::read_handshake(server).await
        } => res?,
        () = process.wait_exit() => return Err(Error::NoHandshake),
        () = tokio::time::sleep(HANDSHAKE_TIMEOUT) => return Err(Error::NoHandshake),
    };

    Ok((process, handshake))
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

fn unique_pipe_name() -> Result<String, Error> {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes).map_err(|err| Error::Io(io::Error::other(err.to_string())))?;
    Ok(format!(
        r"\\.\pipe\deepin-ports-installer-helper-{}-{}",
        std::process::id(),
        crate::encode_hex(&bytes)
    ))
}

fn spawn_direct(program: &Path, pipe_name: &str) -> Result<Arc<OwnedHandle>, Error> {
    let child = Command::new(program)
        .arg("--handshake-pipe")
        .arg(pipe_name)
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

async fn spawn_elevated(program: &Path, pipe_name: &str) -> Result<Arc<OwnedHandle>, Error> {
    let program = program.to_path_buf();
    let pipe_name = pipe_name.to_owned();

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
        let params = wide(format!("--handshake-pipe {pipe_name}"));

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
            return Err(Error::NoHandshake);
        }

        Ok(Arc::new(unsafe { OwnedHandle::from_raw_handle(info.hProcess as _) }))
    })
    .await
    .map_err(|err| Error::Io(io::Error::other(err.to_string())))?
}

fn wide(s: impl AsRef<OsStr>) -> Vec<u16> {
    s.as_ref()
        .encode_wide()
        .chain(std::iter::once(0))
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test(flavor = "current_thread")]
    async fn returns_no_handshake_when_direct_process_exits_early() {
        let pipe_name = unique_pipe_name().unwrap();
        let server = ServerOptions::new()
            .first_pipe_instance(true)
            .max_instances(1)
            .access_inbound(true)
            .access_outbound(false)
            .create(&pipe_name)
            .unwrap();

        let child = Command::new("cmd")
            .args(["/C", "exit", "1"])
            .creation_flags(CREATE_NO_WINDOW)
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn()
            .unwrap();
        let process = Process {
            handle: Arc::new(OwnedHandle::from(child)),
            connected: false,
        };

        let result: Result<Handshake, Error> = tokio::select! {
            res = async {
                server.connect().await.map_err(Error::Io)?;
                super::super::read_handshake(server).await
            } => res,
            () = process.wait_exit() => Err(Error::NoHandshake),
            () = tokio::time::sleep(Duration::from_secs(5)) => panic!("timed out waiting for child exit"),
        };

        assert!(matches!(result, Err(Error::NoHandshake)));
    }
}

//! Unprivileged client for the `deepin-ports-installer-helper` sidecar.
//!
//! Protocol: the client binds a local socket (abstract UDS on Linux, Named
//! Pipe on Windows, UDS on macOS), launches the helper with `--socket <NAME>`,
//! verifies peer credentials on accept, and exchanges newline-delimited JSON
//! frames (`Request` / `Reply`) over the stream.

use std::io;
use std::path::{Path, PathBuf};
use std::time::Duration;

use super::ipc::{Connection, FrameError, Listener};
use super::platform;
use super::protocol::{FlashPlan, FlashUpdate, Reply, Request};

const HELPER_ENV: &str = "DEEPIN_PORTS_INSTALLER_HELPER";
pub(super) const HELPER_NAME: &str = "deepin-ports-installer-helper";
const CONNECT_TIMEOUT: Duration = Duration::from_secs(120);

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("failed to start `{program}`")]
    Spawn {
        program: String,
        #[source]
        source: io::Error,
    },

    #[error("sidecar I/O failed")]
    Io(#[source] io::Error),

    #[error("no supported privilege escalation mechanism is available")]
    ElevationUnavailable,

    #[error("the sidecar exited before connecting")]
    ExitedBeforeConnect,

    #[error("timed out waiting for the sidecar to connect")]
    ConnectTimeout,

    #[error("sidecar protocol error: {0}")]
    Protocol(String),

    #[error("sidecar reported an error: {0}")]
    Reported(String),

    #[error("failed to serialize JSON: {0}")]
    SerializeJson(#[from] serde_json::Error),
}

fn default_helper_path() -> PathBuf {
    let env_override = std::env::var_os(HELPER_ENV)
        .filter(|value| !value.is_empty())
        .map(PathBuf::from);
    let binary_name = format!("{HELPER_NAME}{}", std::env::consts::EXE_SUFFIX);
    let sibling = std::env::current_exe()
        .ok()
        .and_then(|exe| exe.parent().map(|dir| dir.join(&binary_name)));

    resolve_helper_path(
        env_override,
        sibling,
        platform::SYSTEM_HELPER_PATHS,
        &binary_name,
    )
}

fn resolve_helper_path(
    env_override: Option<PathBuf>,
    sibling: Option<PathBuf>,
    system_paths: &[&str],
    binary_name: &str,
) -> PathBuf {
    if let Some(path) = env_override {
        return path;
    }

    if let Some(path) = sibling.as_ref().filter(|path| path.is_file()) {
        return path.clone();
    }

    if let Some(path) = system_paths
        .iter()
        .map(Path::new)
        .find(|path| path.is_file())
    {
        return path.to_path_buf();
    }

    sibling.unwrap_or_else(|| PathBuf::from(binary_name))
}

pub(super) fn unique_socket_name() -> Result<String, Error> {
    let mut bytes = [0u8; 16];
    getrandom::fill(&mut bytes).map_err(|err| Error::Io(io::Error::other(err.to_string())))?;

    Ok(format!(
        "{}-{}-{}",
        platform::SOCKET_PREFIX,
        std::process::id(),
        crate::encode_hex(&bytes)
    ))
}

async fn accept_verified(
    listener: &Listener,
    expected: platform::ExpectedPeer,
) -> Result<Connection, Error> {
    loop {
        let mut conn = listener.accept().await.map_err(Error::Io)?;
        let creds = conn.peer_creds().map_err(Error::Io)?;
        if expected.matches(&creds) {
            return Ok(conn);
        }
    }
}

pub(super) async fn accept_helper(
    listener: &Listener,
    process: &mut platform::Process,
) -> Result<Connection, Error> {
    let expected = process.expected_peer();
    tokio::select! {
        res = accept_verified(listener, expected) => res,
        () = process.wait_exit() => Err(Error::ExitedBeforeConnect),
        () = tokio::time::sleep(CONNECT_TIMEOUT) => Err(Error::ConnectTimeout),
    }
}

/// An open session with a sidecar.
///
/// Dropping the client closes the local socket, which makes the helper exit,
/// and reaps the spawned process.
pub struct Client {
    // Declared before `process` so Rust closes and drops the local socket
    // before `Process::drop` reaps the spawned sidecar.
    conn: Connection,
    process: Option<platform::Process>,
}

impl Drop for Client {
    fn drop(&mut self) {
        self.conn.close_immediately();
    }
}

impl Client {
    pub async fn launch() -> Result<Self, Error> {
        let program = default_helper_path();
        let name = unique_socket_name()?;
        let listener = Listener::bind(&name).map_err(Error::Io)?;

        let mut process = platform::spawn(&program, listener.name()).await?;
        let conn = accept_helper(&listener, &mut process).await?;
        process.mark_connected();

        Ok(Self {
            conn,
            process: Some(process),
        })
    }

    pub async fn shutdown(&mut self) -> Result<(), Error> {
        self.send(&Request::Shutdown).await?;
        if let Some(process) = self.process.as_mut() {
            process.wait_graceful().await;
        }
        Ok(())
    }

    pub async fn flash<F>(&mut self, plan: &FlashPlan, mut progress: F) -> Result<(), Error>
    where
        F: FnMut(FlashUpdate),
    {
        self.send(&Request::Flash { plan: plan.clone() }).await?;

        loop {
            match self.recv().await? {
                Reply::Progress { amount } => progress(FlashUpdate::Write(amount)),
                Reply::Sync => progress(FlashUpdate::Sync),
                Reply::Ok => return Ok(()),
                Reply::Error { message } => return Err(Error::Reported(message)),
            }
        }
    }

    async fn send(&mut self, request: &Request) -> Result<(), Error> {
        self.conn.send(request).await.map_err(|err| match err {
            FrameError::Io(err) => Error::Io(err),
            FrameError::Json(err) => Error::SerializeJson(err),
        })
    }

    async fn recv(&mut self) -> Result<Reply, Error> {
        match self.conn.recv::<Reply>().await {
            Ok(Some(reply)) => Ok(reply),
            Ok(None) => Err(Error::Protocol(
                "sidecar closed the connection before replying".to_owned(),
            )),
            Err(FrameError::Io(err)) => Err(Error::Io(err)),
            Err(FrameError::Json(err)) => Err(Error::Protocol(format!("invalid reply: {err}"))),
        }
    }
}

#[cfg(test)]
mod tests {
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::time::Duration;

    use crate::Amount;
    use crate::catalog::{Artifact, FlashVia, Role, SectorSize};

    use super::*;

    static NEXT_SOCKET_ID: AtomicUsize = AtomicUsize::new(0);

    fn test_socket_name(label: &str) -> String {
        let id = NEXT_SOCKET_ID.fetch_add(1, Ordering::Relaxed);
        format!("deepin-ports-client-{label}-{}-{id}", std::process::id())
    }

    fn sample_plan() -> FlashPlan {
        FlashPlan {
            via: FlashVia::DdWhole,
            target: PathBuf::from("/dev/sdb"),
            sector_size: SectorSize::default(),
            artifacts: vec![Artifact {
                path: PathBuf::from("/tmp/disk.img"),
                role: Role::Disk,
                size: 1024,
            }],
        }
    }

    async fn spawn_mock_server(replies: Vec<Reply>) -> (Client, tokio::task::JoinHandle<Request>) {
        let name = test_socket_name("mock");
        let listener = Listener::bind(&name).unwrap();

        let server = tokio::spawn(async move {
            let mut conn = listener.accept().await.unwrap();
            let request: Request = conn.recv().await.unwrap().unwrap();

            for reply in replies {
                conn.send(&reply).await.unwrap();
            }

            request
        });

        let conn = Connection::connect(&name).await.unwrap();
        let client = Client {
            conn,
            process: None,
        };
        (client, server)
    }

    #[tokio::test(flavor = "current_thread")]
    async fn streams_flash_progress_and_sync_until_ok() {
        let replies = vec![
            Reply::Progress {
                amount: Amount::new(512, Some(1024)),
            },
            Reply::Progress {
                amount: Amount::new(1024, Some(1024)),
            },
            Reply::Sync,
            Reply::Ok,
        ];
        let (mut client, server) = spawn_mock_server(replies).await;
        let plan = sample_plan();

        let mut reports = Vec::new();
        client
            .flash(&plan, |update| reports.push(update))
            .await
            .unwrap();

        assert_eq!(
            reports,
            [
                FlashUpdate::Write(Amount::new(512, Some(1024))),
                FlashUpdate::Write(Amount::new(1024, Some(1024))),
                FlashUpdate::Sync,
            ]
        );
        assert_eq!(server.await.unwrap(), Request::Flash { plan });
    }

    #[tokio::test(flavor = "current_thread")]
    async fn returns_reported_error_from_helper() {
        let replies = vec![
            Reply::Progress {
                amount: Amount::new(256, Some(1024)),
            },
            Reply::Error {
                message: "permission denied".to_owned(),
            },
        ];
        let (mut client, server) = spawn_mock_server(replies).await;
        let plan = sample_plan();

        let mut reports = Vec::new();
        let err = client
            .flash(&plan, |update| reports.push(update))
            .await
            .unwrap_err();

        assert_eq!(reports, [FlashUpdate::Write(Amount::new(256, Some(1024)))]);
        assert!(matches!(err, Error::Reported(msg) if msg == "permission denied"));
        assert_eq!(server.await.unwrap(), Request::Flash { plan });
    }

    #[tokio::test(flavor = "current_thread")]
    async fn cancels_while_waiting_for_silent_server_and_closes_socket() {
        let name = test_socket_name("silent");
        let listener = Listener::bind(&name).unwrap();

        let server = tokio::spawn(async move {
            let mut conn = listener.accept().await.unwrap();
            let _ = conn.recv::<Request>().await;
            while matches!(conn.recv::<Request>().await, Ok(Some(_))) {}
            true
        });

        let conn = Connection::connect(&name).await.unwrap();
        let mut client = Client {
            conn,
            process: None,
        };

        let plan = sample_plan();
        let cancelled = tokio::select! {
            _ = client.flash(&plan, |_| {}) => false,
            _ = tokio::time::sleep(Duration::from_millis(50)) => true,
        };
        assert!(cancelled);
        drop(client);
        assert!(server.await.unwrap());
    }

    #[test]
    fn resolves_helper_path_by_precedence() {
        let dir = crate::testutils::Workspace::new("shared-sidecar", "helper-path");
        let sibling_path = dir.join("sibling-helper");
        let system_path = dir.join("system-helper");
        let system_str = system_path.to_str().unwrap();

        assert_eq!(
            resolve_helper_path(
                Some(PathBuf::from("/custom/helper")),
                Some(sibling_path.clone()),
                &[system_str],
                HELPER_NAME,
            ),
            PathBuf::from("/custom/helper")
        );

        assert_eq!(
            resolve_helper_path(None, Some(sibling_path.clone()), &[system_str], HELPER_NAME),
            sibling_path
        );

        assert_eq!(
            resolve_helper_path(None, None, &[system_str], HELPER_NAME),
            PathBuf::from(HELPER_NAME)
        );

        std::fs::write(&system_path, b"helper").unwrap();
        assert_eq!(
            resolve_helper_path(None, Some(sibling_path.clone()), &[system_str], HELPER_NAME),
            system_path
        );

        std::fs::write(&sibling_path, b"helper").unwrap();
        assert_eq!(
            resolve_helper_path(None, Some(sibling_path.clone()), &[system_str], HELPER_NAME),
            sibling_path
        );
    }

    #[test]
    fn unique_socket_name_is_non_empty() {
        let name = unique_socket_name().unwrap();
        assert!(!name.is_empty());
    }
}

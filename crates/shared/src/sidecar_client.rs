//! Unprivileged client for the `deepin-ports-installer-helper` sidecar.
//!
//! Protocol: the helper prints `{ "address", "token" }` on stdout, serves
//! `ws://<address>/?token=<token>`, and exits on `shutdown` or disconnect.

mod platform;

use std::net::TcpStream;
use std::path::{Path, PathBuf};

use tungstenite::stream::MaybeTlsStream;

use crate::sidecar_protocol::{FlashPlan, FlashUpdate, Reply, Request};

const HELPER_ENV: &str = "DEEPIN_PORTS_INSTALLER_HELPER";
const HELPER_NAME: &str = "deepin-ports-installer-helper";

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("failed to start `{program}`")]
    Spawn {
        program: String,
        #[source]
        source: std::io::Error,
    },

    #[error("sidecar I/O failed")]
    Io(#[source] std::io::Error),

    #[error("no supported privilege escalation mechanism is available")]
    ElevationUnavailable,

    #[error("the sidecar exited without announcing its WebSocket address")]
    NoHandshake,

    #[error("sidecar websocket failed")]
    WebSocket(#[source] tungstenite::Error),

    #[error("sidecar protocol error: {0}")]
    Protocol(String),

    #[error("sidecar reported an error: {0}")]
    Reported(String),

    #[error("failed to serialize JSON: {0}")]
    SerializeJson(#[from] serde_json::Error),

    #[error("launching the sidecar is not supported on this platform")]
    UnsupportedPlatform,
}

/// How to start the sidecar.
#[derive(Debug, Clone)]
pub struct LaunchOptions {
    /// Path to the helper executable.
    pub program: PathBuf,

    /// Elevate through the platform mechanism (for example `pkexec` on Linux)
    /// unless the current process is already privileged.
    pub elevate: bool,
}

impl LaunchOptions {
    /// Launch `program`, elevating unless the caller is already privileged.
    pub fn new(program: impl Into<PathBuf>) -> Self {
        Self {
            program: program.into(),
            elevate: true,
        }
    }
}

impl Default for LaunchOptions {
    fn default() -> Self {
        Self::new(default_helper_path())
    }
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

/// An open session with a sidecar.
///
/// Dropping the client closes the WebSocket, which makes the helper exit, and
/// reaps the spawned process.
pub struct Client {
    // Declared before `_process` so Rust closes and drops the TCP stream
    // before `Process::drop` reaps the spawned sidecar.
    socket: tungstenite::WebSocket<MaybeTlsStream<TcpStream>>,
    _process: Option<platform::Process>,
}

impl Client {
    /// Spawn and connect to a sidecar.
    pub fn launch(options: LaunchOptions) -> Result<Self, Error> {
        #[cfg(any(target_os = "linux", target_os = "macos", target_os = "windows"))]
        {
            let (process, handshake) = platform::spawn(&options.program, options.elevate)?;
            let (socket, _response) =
                tungstenite::connect(handshake.url()).map_err(Error::WebSocket)?;

            Ok(Self {
                socket,
                _process: Some(process),
            })
        }

        #[cfg(not(any(target_os = "linux", target_os = "macos", target_os = "windows")))]
        {
            let _ = options;
            Err(Error::UnsupportedPlatform)
        }
    }

    /// Ask the helper to stop.
    pub fn shutdown(&mut self) -> Result<(), Error> {
        self.send(Request::Shutdown)
    }

    /// Run a flash job through the helper, reporting its write and sync updates.
    pub fn flash<F>(&mut self, plan: &FlashPlan, mut progress: F) -> Result<(), Error>
    where
        F: FnMut(FlashUpdate),
    {
        self.send(Request::Flash { plan: plan.clone() })?;

        loop {
            match self.recv()? {
                Reply::Progress { amount } => progress(FlashUpdate::Write(amount)),
                Reply::Sync => progress(FlashUpdate::Sync),
                Reply::Ok => return Ok(()),
                Reply::Error { message } => return Err(Error::Reported(message)),
            }
        }
    }

    fn send(&mut self, request: Request) -> Result<(), Error> {
        let json = serde_json::to_string(&request)?;
        self.socket
            .send(tungstenite::Message::Text(json.into()))
            .map_err(Error::WebSocket)
    }

    fn recv(&mut self) -> Result<Reply, Error> {
        loop {
            match self.socket.read().map_err(Error::WebSocket)? {
                tungstenite::Message::Text(text) => {
                    return serde_json::from_str::<Reply>(text.as_str())
                        .map_err(|err| Error::Protocol(format!("invalid reply: {err}")));
                }
                tungstenite::Message::Close(_) => {
                    return Err(Error::Protocol(
                        "sidecar closed the connection before replying".to_owned(),
                    ));
                }
                _ => continue,
            }
        }
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        // Closing the socket makes the helper leave its request loop and exit
        // on its own, even when the spawned process is only the elevator.
        let _ = self.socket.close(None);
        let _ = self.socket.flush();
    }
}

#[cfg(test)]
mod tests {
    use std::net::{Ipv4Addr, TcpListener};
    use std::thread;

    use crate::Amount;
    use crate::catalog::{Artifact, FlashVia, Role};
    use crate::sidecar_protocol::SectorSize;

    use super::*;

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

    fn spawn_mock_server(replies: Vec<Reply>) -> (Client, thread::JoinHandle<Request>) {
        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).unwrap();
        let addr = listener.local_addr().unwrap();

        let server = thread::spawn(move || {
            let (stream, _) = listener.accept().unwrap();
            let mut ws = tungstenite::accept(stream).unwrap();

            let msg = ws.read().unwrap();
            let request: Request = serde_json::from_str(msg.to_text().unwrap()).unwrap();

            for reply in replies {
                let json = serde_json::to_string(&reply).unwrap();
                ws.send(tungstenite::Message::Text(json.into())).unwrap();
            }
            let _ = ws.close(None);
            let _ = ws.flush();

            request
        });

        let (socket, _) = tungstenite::connect(format!("ws://{addr}/")).unwrap();
        let client = Client {
            socket,
            _process: None,
        };
        (client, server)
    }

    #[test]
    fn streams_flash_progress_and_sync_until_ok() {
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
        let (mut client, server) = spawn_mock_server(replies);
        let plan = sample_plan();

        let mut reports = Vec::new();
        client.flash(&plan, |update| reports.push(update)).unwrap();

        assert_eq!(
            reports,
            [
                FlashUpdate::Write(Amount::new(512, Some(1024))),
                FlashUpdate::Write(Amount::new(1024, Some(1024))),
                FlashUpdate::Sync,
            ]
        );
        assert_eq!(server.join().unwrap(), Request::Flash { plan });
    }

    #[test]
    fn returns_reported_error_from_helper() {
        let replies = vec![
            Reply::Progress {
                amount: Amount::new(256, Some(1024)),
            },
            Reply::Error {
                message: "permission denied".to_owned(),
            },
        ];
        let (mut client, server) = spawn_mock_server(replies);
        let plan = sample_plan();

        let mut reports = Vec::new();
        let err = client
            .flash(&plan, |update| reports.push(update))
            .unwrap_err();

        assert_eq!(reports, [FlashUpdate::Write(Amount::new(256, Some(1024)))]);
        assert!(matches!(err, Error::Reported(msg) if msg == "permission denied"));
        assert_eq!(server.join().unwrap(), Request::Flash { plan });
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
}

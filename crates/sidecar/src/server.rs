//! Privileged side of the helper protocol.
//!
//! The sidecar runs as root (through the platform elevation mechanism: `pkexec`
//! on Linux). It binds a loopback WebSocket, announces its address and a per-run
//! token on stdout, and serves the closed set of operations in
//! [`shared::sidecar_protocol::Request`].

use std::future::Future;
use std::io::{self, Write};
use std::net::Ipv4Addr;
use std::pin::{Pin, pin};

use futures_util::{SinkExt, StreamExt};
use shared::Amount;
use shared::sidecar_protocol::{FlashUpdate, Handshake, Reply, Request};
use tokio::net::{TcpListener, TcpStream};
use tokio::time::{Duration, Instant, timeout};
use tokio_tungstenite::tungstenite::Message;
use tokio_tungstenite::tungstenite::handshake::server::{
    ErrorResponse, Request as HandshakeRequest, Response as HandshakeResponse,
};
use tokio_tungstenite::tungstenite::http::{Response as HttpResponse, StatusCode};
use tokio_tungstenite::{WebSocketStream, accept_hdr_async};

use crate::driver;
use crate::Error;

const ACCEPT_TIMEOUT: Duration = Duration::from_secs(120);
const PROGRESS_INTERVAL: Duration = Duration::from_millis(50);

enum Flow {
    Continue,
    Stop,
}

pub fn serve() -> Result<(), Error> {
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(Error::Io)?;

    runtime.block_on(async {
        let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0))
            .await
            .map_err(Error::Io)?;

        let handshake = Handshake {
            address: listener.local_addr().map_err(Error::Io)?.to_string(),
            token: random_token()?,
        };

        let json = serde_json::to_string(&handshake)?;
        let mut stdout = io::stdout().lock();
        writeln!(stdout, "{json}").map_err(Error::Io)?;
        stdout.flush().map_err(Error::Io)?;
        drop(stdout);

        Session::accept(listener, &handshake.token)
            .await?
            .serve()
            .await
    })
}

struct Session(WebSocketStream<TcpStream>);

impl Session {
    // The tungstenite handshake callback must return a full HTTP response as its
    // error type; boxing it would require wrapping the callback.
    #[allow(clippy::result_large_err)]
    async fn accept(listener: TcpListener, token: &str) -> Result<Self, Error> {
        let (stream, _) = timeout(ACCEPT_TIMEOUT, listener.accept())
            .await
            .map_err(|_| Error::Timeout)?
            .map_err(Error::Io)?;

        let socket = accept_hdr_async(
            stream,
            |request: &HandshakeRequest, response: HandshakeResponse| {
                if authorized(request, token) {
                    Ok(response)
                } else {
                    Err(unauthorized())
                }
            },
        )
        .await
        .map_err(|err| Error::Protocol(format!("handshake failed: {err}")))?;

        Ok(Self(socket))
    }

    async fn serve(mut self) -> Result<(), Error> {
        while let Some(request) = self.next_request().await? {
            if matches!(self.handle_request(request).await?, Flow::Stop) {
                break;
            }
        }

        Ok(())
    }

    async fn next_request(&mut self) -> Result<Option<Request>, Error> {
        while let Some(message) = self.0.next().await {
            match message.map_err(Error::WebSocket)? {
                Message::Text(text) => {
                    let request = serde_json::from_str(text.as_str())
                        .map_err(|err| Error::Protocol(format!("invalid request: {err}")))?;
                    return Ok(Some(request));
                }
                Message::Close(_) => return Ok(None),
                _ => continue,
            }
        }

        Ok(None)
    }

    async fn handle_request(&mut self, request: Request) -> Result<Flow, Error> {
        match request {
            Request::Flash { plan } => {
                let (tx, rx) = tokio::sync::watch::channel(FlashState::default());
                self.drive_flash(
                    rx,
                    driver::write(&plan, |update| {
                        tx.send_modify(|state| match update {
                            FlashUpdate::Write(amount) => state.write = Some(amount),
                            FlashUpdate::Sync => state.syncing = true,
                        });
                    }),
                )
                .await
            }
            Request::Shutdown => Ok(Flow::Stop),
        }
    }

    async fn send_reply(&mut self, reply: &Reply) -> Result<(), Error> {
        let json = serde_json::to_string(reply)?;
        self.0
            .send(Message::Text(json.into()))
            .await
            .map_err(Error::WebSocket)
    }

    async fn drive_flash(
        &mut self,
        mut rx: tokio::sync::watch::Receiver<FlashState>,
        write: impl Future<Output = Result<(), Error>>,
    ) -> Result<Flow, Error> {
        let mut write = pin!(write);
        let mut progress_open = true;
        let mut relay = ProgressRelay::default();
        let mut throttle = pin!(tokio::time::sleep(Duration::ZERO));

        let outcome = loop {
            tokio::select! {
                result = &mut write => break result,
                changed = rx.changed(), if progress_open => {
                    match changed {
                        Ok(()) => {
                            let state = *rx.borrow_and_update();
                            relay.flush(self, state, &mut throttle, false).await?;
                        }
                        Err(_) => progress_open = false,
                    }
                }
                () = &mut throttle, if relay.pending_progress => {
                    relay.pending_progress = false;
                    let state = *rx.borrow_and_update();
                    relay.flush(self, state, &mut throttle, true).await?;
                }
                incoming = self.next_request() => match incoming? {
                    None | Some(Request::Shutdown) => return Ok(Flow::Stop),
                    Some(Request::Flash { .. }) => {}
                }
            }
        };

        let state = *rx.borrow_and_update();
        relay.flush(self, state, &mut throttle, true).await?;

        let reply = match outcome {
            Ok(()) => Reply::Ok,
            Err(err) => Reply::Error {
                message: shared::format_error_chain(&err),
            },
        };

        self.send_reply(&reply).await?;
        Ok(Flow::Continue)
    }
}

#[derive(Clone, Copy, Default)]
struct FlashState {
    write: Option<Amount>,
    syncing: bool,
}

#[derive(Default)]
struct ProgressRelay {
    last_sent: Option<Instant>,
    last_sent_write: Option<Amount>,
    pending_progress: bool,
    sent_sync: bool,
}

impl ProgressRelay {
    async fn flush(
        &mut self,
        session: &mut Session,
        state: FlashState,
        throttle: &mut Pin<&mut tokio::time::Sleep>,
        force_write: bool,
    ) -> Result<(), Error> {
        if let Some(amount) = state.write
            && self.last_sent_write != Some(amount)
        {
            let now = Instant::now();
            let can_send = force_write
                || state.syncing
                || match self.last_sent {
                    Some(prev) => now.duration_since(prev) >= PROGRESS_INTERVAL,
                    None => true,
                };

            if can_send {
                session.send_reply(&Reply::Progress { amount }).await?;
                self.last_sent_write = Some(amount);
                self.last_sent = Some(now);
                self.pending_progress = false;
            } else if !self.pending_progress {
                let prev = self.last_sent.expect("last_sent is Some when throttled");
                self.pending_progress = true;
                throttle.as_mut().reset(prev + PROGRESS_INTERVAL);
            }
        }

        if state.syncing && !self.sent_sync {
            session.send_reply(&Reply::Sync).await?;
            self.sent_sync = true;
        }

        Ok(())
    }
}

fn authorized(request: &HandshakeRequest, token: &str) -> bool {
    request.uri().query().is_some_and(|query| {
        query
            .split('&')
            .any(|pair| pair.strip_prefix("token=") == Some(token))
    })
}

fn unauthorized() -> ErrorResponse {
    HttpResponse::builder()
        .status(StatusCode::UNAUTHORIZED)
        .body(Some("unauthorized".to_owned()))
        .expect("the unauthorized response is always valid")
}

fn random_token() -> Result<String, Error> {
    let mut bytes = [0u8; 32];
    getrandom::fill(&mut bytes)?;
    Ok(shared::encode_hex(&bytes))
}

#[cfg(test)]
mod tests {
    use std::net::TcpStream as StdTcpStream;
    use std::sync::Arc;
    use std::thread;

    use shared::sidecar_protocol::{FlashPlan, SectorSize};
    use tokio_tungstenite::tungstenite;

    use super::*;
    use crate::testutils::TestDir;

    type Socket = tungstenite::WebSocket<tungstenite::stream::MaybeTlsStream<StdTcpStream>>;

    fn spawn_server<T, F, Fut>(task: F) -> (Handshake, thread::JoinHandle<Result<T, Error>>)
    where
        T: Send + 'static,
        F: FnOnce(Session) -> Fut + Send + 'static,
        Fut: Future<Output = Result<T, Error>>,
    {
        let (tx, rx) = std::sync::mpsc::channel();
        let server = thread::spawn(move || {
            tokio::runtime::Builder::new_current_thread()
                .enable_all()
                .build()
                .unwrap()
                .block_on(async move {
                    let listener = TcpListener::bind((Ipv4Addr::LOCALHOST, 0)).await.unwrap();
                    let handshake = Handshake {
                        address: listener.local_addr().unwrap().to_string(),
                        token: "test-token".into(),
                    };
                    let token = handshake.token.clone();
                    tx.send(handshake).unwrap();
                    let session = Session::accept(listener, &token).await?;
                    task(session).await
                })
        });

        (rx.recv().unwrap(), server)
    }

    fn start() -> (Handshake, thread::JoinHandle<Result<(), Error>>) {
        spawn_server(Session::serve)
    }

    fn connect(handshake: &Handshake) -> Socket {
        tungstenite::connect(handshake.url()).unwrap().0
    }

    #[test]
    fn rejects_a_missing_token() {
        let (handshake, server) = start();
        let url = format!("ws://{}/", handshake.address);

        assert!(tungstenite::connect(url).is_err());
        assert!(server.join().unwrap().is_err());
    }

    fn send_request(socket: &mut Socket, request: &Request) {
        socket
            .send(Message::Text(
                serde_json::to_string(request).unwrap().into(),
            ))
            .unwrap();
    }

    fn read_reply(socket: &mut Socket) -> Reply {
        serde_json::from_str(socket.read().unwrap().to_text().unwrap()).unwrap()
    }

    #[test]
    fn streams_flash_progress_and_finishes_with_ok() {
        let dir = TestDir::new("server", "flash-ok");
        let image = dir.join("disk.img");
        let target = dir.join("target.bin");
        let payload = b"whole-disk-payload";
        std::fs::write(&image, payload).unwrap();
        std::fs::write(&target, vec![0u8; payload.len()]).unwrap();

        let (handshake, server) = start();
        let mut socket = connect(&handshake);

        let plan = FlashPlan {
            via: shared::catalog::FlashVia::DdWhole,
            target: target.clone(),
            sector_size: SectorSize::default(),
            artifacts: vec![shared::catalog::Artifact {
                path: image,
                role: shared::catalog::Role::Disk,
                size: payload.len() as u64,
            }],
        };
        send_request(&mut socket, &Request::Flash { plan });

        let mut progress = Vec::new();
        let mut saw_sync = false;
        loop {
            match read_reply(&mut socket) {
                Reply::Progress { amount } => {
                    assert!(!saw_sync, "write progress arrived after sync started");
                    progress.push(amount);
                }
                Reply::Sync => saw_sync = true,
                Reply::Ok => break,
                other => panic!("unexpected reply: {other:?}"),
            }
        }

        assert!(saw_sync);
        assert_eq!(
            progress.last(),
            Some(&Amount::new(
                payload.len() as u64,
                Some(payload.len() as u64)
            ))
        );
        assert_eq!(std::fs::read(&target).unwrap(), payload);

        send_request(&mut socket, &Request::Shutdown);
        server.join().unwrap().unwrap();
    }

    #[test]
    fn returns_error_reply_for_invalid_flash_plan_and_stays_alive() {
        let dir = TestDir::new("server", "flash-err");
        let target = dir.join("target.bin");
        std::fs::write(&target, b"placeholder").unwrap();

        let (handshake, server) = start();
        let mut socket = connect(&handshake);

        let plan = FlashPlan {
            via: shared::catalog::FlashVia::DdWhole,
            target,
            sector_size: SectorSize::default(),
            artifacts: Vec::new(),
        };
        send_request(&mut socket, &Request::Flash { plan });

        match read_reply(&mut socket) {
            Reply::Error { message } => assert!(!message.is_empty()),
            other => panic!("unexpected reply: {other:?}"),
        }

        send_request(&mut socket, &Request::Shutdown);
        server.join().unwrap().unwrap();
    }

    #[test]
    fn error_reply_includes_underlying_source_cause() {
        let dir = TestDir::new("server", "error-chain");
        let missing_image = dir.join("missing.img");
        let target = dir.join("target.bin");
        std::fs::write(&target, b"placeholder").unwrap();

        let (handshake, server) = start();
        let mut socket = connect(&handshake);

        let plan = FlashPlan {
            via: shared::catalog::FlashVia::DdWhole,
            target,
            sector_size: SectorSize::default(),
            artifacts: vec![shared::catalog::Artifact {
                path: missing_image.clone(),
                role: shared::catalog::Role::Disk,
                size: 16,
            }],
        };
        send_request(&mut socket, &Request::Flash { plan });

        match read_reply(&mut socket) {
            Reply::Error { message } => {
                assert!(message.contains("failed to read"), "{message}");
                assert!(message.contains(':'), "expected chained cause in `{message}`");
            }
            other => panic!("unexpected reply: {other:?}"),
        }

        send_request(&mut socket, &Request::Shutdown);
        server.join().unwrap().unwrap();
    }

    #[test]
    fn throttles_burst_progress_and_flushes_final_amount() {
        let (handshake, server) = spawn_server(|mut session| async move {
            let (tx, rx) = tokio::sync::watch::channel(FlashState::default());
            let write = async move {
                for done in 1..=20u64 {
                    tx.send_modify(|state| state.write = Some(Amount::new(done, Some(20))));
                    tokio::task::yield_now().await;
                }
                Ok(())
            };
            session.drive_flash(rx, write).await
        });

        let mut client = connect(&handshake);
        let mut progress = Vec::new();
        loop {
            match read_reply(&mut client) {
                Reply::Progress { amount } => progress.push(amount),
                Reply::Ok => break,
                other => panic!("unexpected reply: {other:?}"),
            }
        }

        assert_eq!(progress.last(), Some(&Amount::new(20, Some(20))));
        assert!(progress.len() < 20);
        assert!(matches!(server.join().unwrap(), Ok(Flow::Continue)));
    }

    #[test]
    fn emits_sync_immediately_without_waiting_for_throttle() {
        let first_received = Arc::new(tokio::sync::Notify::new());
        let notify_server = Arc::clone(&first_received);

        let (handshake, server) = spawn_server(|mut session| async move {
            let (tx, rx) = tokio::sync::watch::channel(FlashState::default());
            let write = async move {
                tx.send_modify(|state| state.write = Some(Amount::new(10, Some(20))));
                notify_server.notified().await;
                tx.send_modify(|state| state.write = Some(Amount::new(20, Some(20))));
                tx.send_modify(|state| state.syncing = true);
                tokio::time::sleep(Duration::from_millis(200)).await;
                Ok(())
            };
            session.drive_flash(rx, write).await
        });

        let mut client = connect(&handshake);
        let mut replies = Vec::new();
        let first = read_reply(&mut client);
        assert_eq!(
            first,
            Reply::Progress {
                amount: Amount::new(10, Some(20))
            }
        );
        replies.push(first);
        first_received.notify_one();

        let sync_start = Instant::now();
        let mut sync_elapsed = None;
        loop {
            let reply = read_reply(&mut client);
            if matches!(reply, Reply::Sync) {
                sync_elapsed = Some(sync_start.elapsed());
            }
            let done = matches!(reply, Reply::Ok);
            replies.push(reply);
            if done {
                break;
            }
        }

        assert_eq!(
            replies,
            vec![
                Reply::Progress {
                    amount: Amount::new(10, Some(20)),
                },
                Reply::Progress {
                    amount: Amount::new(20, Some(20)),
                },
                Reply::Sync,
                Reply::Ok,
            ]
        );
        assert!(sync_elapsed.unwrap() < Duration::from_millis(100));
        assert!(matches!(server.join().unwrap(), Ok(Flow::Continue)));
    }

    fn run_disconnect_case(close_cleanly: bool) -> (Result<Flow, Error>, bool) {
        use std::sync::atomic::{AtomicBool, Ordering};

        struct DropFlag(Arc<AtomicBool>);

        impl Drop for DropFlag {
            fn drop(&mut self) {
                self.0.store(true, Ordering::Relaxed);
            }
        }

        let cancelled = Arc::new(AtomicBool::new(false));
        let worker_cancelled = Arc::clone(&cancelled);

        let (handshake, server) = spawn_server(move |mut session| async move {
            let (tx, rx) = tokio::sync::watch::channel(FlashState::default());
            let write = async move {
                let _guard = DropFlag(worker_cancelled);
                tx.send_modify(|state| state.write = Some(Amount::new(1, Some(2))));
                std::future::pending::<Result<(), Error>>().await
            };
            session.drive_flash(rx, write).await
        });

        let mut client = connect(&handshake);
        assert!(matches!(
            read_reply(&mut client),
            Reply::Progress { amount } if amount == Amount::new(1, Some(2))
        ));

        if close_cleanly {
            client.close(None).unwrap();
            client.flush().unwrap();
        } else {
            drop(client);
        }

        let outcome = server.join().unwrap();
        (outcome, cancelled.load(Ordering::Relaxed))
    }

    #[test]
    fn cancels_flash_when_client_closes_cleanly() {
        let (outcome, cancelled) = run_disconnect_case(true);
        assert!(matches!(outcome, Ok(Flow::Stop)));
        assert!(cancelled);
    }

    #[test]
    fn cancels_flash_when_client_drops_connection() {
        let (outcome, cancelled) = run_disconnect_case(false);
        assert!(matches!(outcome, Err(Error::WebSocket(_))));
        assert!(cancelled);
    }
}

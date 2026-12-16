//! Privileged side of the helper protocol.
//!
//! The sidecar connects to the unprivileged client's local socket, verifies
//! the peer identity on Unix, and serves the closed set of operations in
//! [`shared::sidecar::Request`].

use std::future::Future;
use std::pin::{Pin, pin};

use shared::Amount;
use shared::sidecar::{Connection, FlashUpdate, Reply, Request};
use tokio::time::{Duration, Instant, timeout};

use crate::{Error, driver};

const CONNECT_TIMEOUT: Duration = Duration::from_secs(30);
const PROGRESS_INTERVAL: Duration = Duration::from_millis(50);

enum Flow {
    Continue,
    Stop,
}

pub(crate) fn serve(name: &str) -> Result<(), Error> {
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(Error::Io)?;

    runtime.block_on(async { Session::connect(name).await?.serve().await })
}

struct Session(Connection);

impl Session {
    async fn connect(name: &str) -> Result<Self, Error> {
        let mut conn = timeout(CONNECT_TIMEOUT, Connection::connect(name))
            .await
            .map_err(|_| Error::Timeout)?
            .map_err(Error::Io)?;

        crate::peer::verify(&mut conn)?;
        Ok(Self(conn))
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
        Ok(self.0.recv().await?)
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
        Ok(self.0.send(reply).await?)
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

#[cfg(test)]
mod tests {
    use std::sync::Arc;
    use std::sync::atomic::{AtomicUsize, Ordering};

    use shared::catalog::SectorSize;
    use shared::sidecar::{FlashPlan, FrameError, Listener};

    use super::*;
    use crate::testutils::TestDir;

    static NEXT_SOCKET_ID: AtomicUsize = AtomicUsize::new(0);

    fn test_socket_name(label: &str) -> String {
        let id = NEXT_SOCKET_ID.fetch_add(1, Ordering::Relaxed);
        format!("deepin-ports-server-{label}-{}-{id}", std::process::id())
    }

    async fn spawn_server<T, F, Fut>(
        label: &str,
        task: F,
    ) -> (Connection, tokio::task::JoinHandle<Result<T, Error>>)
    where
        T: Send + 'static,
        F: FnOnce(Session) -> Fut + Send + 'static,
        Fut: Future<Output = Result<T, Error>> + Send,
    {
        let name = test_socket_name(label);
        let listener = Listener::bind(&name).unwrap();

        let server = tokio::spawn(async move {
            let session = Session::connect(&name).await?;
            task(session).await
        });

        let conn = listener.accept().await.unwrap();
        (conn, server)
    }

    async fn start(label: &str) -> (Connection, tokio::task::JoinHandle<Result<(), Error>>) {
        spawn_server(label, Session::serve).await
    }

    async fn send_request(conn: &mut Connection, request: &Request) {
        conn.send(request).await.unwrap();
    }

    async fn read_reply(conn: &mut Connection) -> Reply {
        conn.recv().await.unwrap().unwrap()
    }

    #[tokio::test(flavor = "current_thread")]
    async fn streams_flash_progress_and_finishes_with_ok() {
        let dir = TestDir::new("server", "flash-ok");
        let image = dir.join("disk.img");
        let target = dir.join("target.bin");
        let payload = b"whole-disk-payload";
        std::fs::write(&image, payload).unwrap();
        std::fs::write(&target, vec![0u8; payload.len()]).unwrap();

        let (mut conn, server) = start("flash-ok").await;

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
        send_request(&mut conn, &Request::Flash { plan }).await;

        let mut progress = Vec::new();
        let mut saw_sync = false;
        loop {
            match read_reply(&mut conn).await {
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

        send_request(&mut conn, &Request::Shutdown).await;
        server.await.unwrap().unwrap();
    }

    #[tokio::test(flavor = "current_thread")]
    async fn returns_error_reply_for_invalid_flash_plan_and_stays_alive() {
        let dir = TestDir::new("server", "flash-err");
        let target = dir.join("target.bin");
        std::fs::write(&target, b"placeholder").unwrap();

        let (mut conn, server) = start("flash-err").await;

        let plan = FlashPlan {
            via: shared::catalog::FlashVia::DdWhole,
            target,
            sector_size: SectorSize::default(),
            artifacts: Vec::new(),
        };
        send_request(&mut conn, &Request::Flash { plan }).await;

        match read_reply(&mut conn).await {
            Reply::Error { message } => assert!(!message.is_empty()),
            other => panic!("unexpected reply: {other:?}"),
        }

        send_request(&mut conn, &Request::Shutdown).await;
        server.await.unwrap().unwrap();
    }

    #[tokio::test(flavor = "current_thread")]
    async fn error_reply_includes_underlying_source_cause() {
        let dir = TestDir::new("server", "error-chain");
        let missing_image = dir.join("missing.img");
        let target = dir.join("target.bin");
        std::fs::write(&target, b"placeholder").unwrap();

        let (mut conn, server) = start("error-chain").await;

        let plan = FlashPlan {
            via: shared::catalog::FlashVia::DdWhole,
            target,
            sector_size: SectorSize::default(),
            artifacts: vec![shared::catalog::Artifact {
                path: missing_image,
                role: shared::catalog::Role::Disk,
                size: 16,
            }],
        };
        send_request(&mut conn, &Request::Flash { plan }).await;

        match read_reply(&mut conn).await {
            Reply::Error { message } => {
                assert!(message.contains("failed to read"), "{message}");
                assert!(
                    message.contains(':'),
                    "expected chained cause in `{message}`"
                );
            }
            other => panic!("unexpected reply: {other:?}"),
        }

        send_request(&mut conn, &Request::Shutdown).await;
        server.await.unwrap().unwrap();
    }

    #[tokio::test(flavor = "current_thread")]
    async fn throttles_burst_progress_and_flushes_final_amount() {
        let (mut conn, server) = spawn_server("throttle", |mut session| async move {
            let (tx, rx) = tokio::sync::watch::channel(FlashState::default());
            let write = async move {
                for done in 1..=20u64 {
                    tx.send_modify(|state| state.write = Some(Amount::new(done, Some(20))));
                    tokio::task::yield_now().await;
                }
                Ok(())
            };
            session.drive_flash(rx, write).await
        })
        .await;

        let mut progress = Vec::new();
        loop {
            match read_reply(&mut conn).await {
                Reply::Progress { amount } => progress.push(amount),
                Reply::Ok => break,
                other => panic!("unexpected reply: {other:?}"),
            }
        }

        assert_eq!(progress.last(), Some(&Amount::new(20, Some(20))));
        assert!(progress.len() < 20);
        assert!(matches!(server.await.unwrap(), Ok(Flow::Continue)));
    }

    #[tokio::test(flavor = "current_thread")]
    async fn emits_sync_immediately_without_waiting_for_throttle() {
        let first_received = Arc::new(tokio::sync::Notify::new());
        let notify_server = Arc::clone(&first_received);

        let (mut conn, server) = spawn_server("sync", |mut session| async move {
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
        })
        .await;

        let mut replies = Vec::new();
        let first = read_reply(&mut conn).await;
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
            let reply = read_reply(&mut conn).await;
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
        assert!(matches!(server.await.unwrap(), Ok(Flow::Continue)));
    }

    async fn run_disconnect_case(send_shutdown: bool) -> (Result<Flow, Error>, bool) {
        use std::sync::atomic::AtomicBool;

        struct DropFlag(Arc<AtomicBool>);

        impl Drop for DropFlag {
            fn drop(&mut self) {
                self.0.store(true, Ordering::Relaxed);
            }
        }

        let cancelled = Arc::new(AtomicBool::new(false));
        let worker_cancelled = Arc::clone(&cancelled);

        let (mut conn, server) = spawn_server(
            if send_shutdown { "shutdown" } else { "drop" },
            move |mut session| async move {
                let (tx, rx) = tokio::sync::watch::channel(FlashState::default());
                let write = async move {
                    let _guard = DropFlag(worker_cancelled);
                    tx.send_modify(|state| state.write = Some(Amount::new(1, Some(2))));
                    std::future::pending::<Result<(), Error>>().await
                };
                session.drive_flash(rx, write).await
            },
        )
        .await;

        assert!(matches!(
            read_reply(&mut conn).await,
            Reply::Progress { amount } if amount == Amount::new(1, Some(2))
        ));

        if send_shutdown {
            send_request(&mut conn, &Request::Shutdown).await;
        } else {
            drop(conn);
        }

        let outcome = server.await.unwrap();
        (outcome, cancelled.load(Ordering::Relaxed))
    }

    #[tokio::test(flavor = "current_thread")]
    async fn cancels_flash_when_client_sends_shutdown() {
        let (outcome, cancelled) = run_disconnect_case(true).await;
        assert!(matches!(outcome, Ok(Flow::Stop)));
        assert!(cancelled);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn cancels_flash_when_client_drops_connection() {
        let (outcome, cancelled) = run_disconnect_case(false).await;
        assert!(matches!(
            outcome,
            Ok(Flow::Stop) | Err(Error::Frame(FrameError::Io(_)))
        ));
        assert!(cancelled);
    }
}

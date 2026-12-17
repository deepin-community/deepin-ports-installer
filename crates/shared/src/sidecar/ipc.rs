//! Local-socket transport and newline-delimited JSON framing for the sidecar.
//!
//! Encapsulates `interprocess::local_socket::tokio` behind [`Listener`],
//! [`Connection`], and [`PeerCreds`].

#[cfg(target_os = "macos")]
mod macos;
#[cfg(target_os = "macos")]
use macos as backend;

#[cfg(not(target_os = "macos"))]
mod other;
#[cfg(not(target_os = "macos"))]
use other as backend;

use std::io;

use interprocess::local_socket::tokio::{
    Listener as LocalSocketListener, Stream as LocalSocketStream,
};
use interprocess::local_socket::traits::StreamCommon;
use interprocess::local_socket::traits::tokio::Listener as _;
use serde::{Serialize, de::DeserializeOwned};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader, Lines};

pub use interprocess::local_socket::PeerCreds;

#[derive(Debug, thiserror::Error)]
pub enum FrameError {
    #[error("sidecar I/O failed")]
    Io(#[from] io::Error),
    #[error("invalid JSON frame: {0}")]
    Json(#[from] serde_json::Error),
}

/// Server-side local-socket listener bound by the unprivileged client.
pub struct Listener {
    inner: LocalSocketListener,
    name: String,
}

impl Listener {
    pub fn bind(name: &str) -> io::Result<Self> {
        let (inner, name) = backend::bind(name)?;
        Ok(Self { inner, name })
    }

    pub fn name(&self) -> &str {
        &self.name
    }

    pub async fn accept(&self) -> io::Result<Connection> {
        let stream = self.inner.accept().await?;
        Ok(Connection::new(stream))
    }
}

/// Newline-delimited JSON connection over a local socket stream.
pub struct Connection {
    lines: Lines<BufReader<LocalSocketStream>>,
}

impl Connection {
    fn new(stream: LocalSocketStream) -> Self {
        Self {
            lines: BufReader::new(stream).lines(),
        }
    }

    pub async fn connect(name: &str) -> io::Result<Self> {
        let stream = backend::connect(name).await?;
        Ok(Self::new(stream))
    }

    pub fn peer_creds(&mut self) -> io::Result<PeerCreds> {
        self.lines.get_mut().get_mut().peer_creds()
    }

    pub fn close_immediately(&mut self) {
        #[cfg(windows)]
        {
            // Skip interprocess's `linger_pool` flush when tearing down from
            // the client side (e.g., on cancellation) so the Named Pipe closes
            // immediately.
            let LocalSocketStream::NamedPipe(pipe) = self.lines.get_mut().get_mut();
            pipe.inner().assume_flushed();
        }
    }

    pub async fn send<T: Serialize>(&mut self, message: &T) -> Result<(), FrameError> {
        let mut line = serde_json::to_string(message)?;
        line.push('\n');
        let writer = self.lines.get_mut().get_mut();
        writer.write_all(line.as_bytes()).await?;
        writer.flush().await?;
        Ok(())
    }

    pub async fn recv<T: DeserializeOwned>(&mut self) -> Result<Option<T>, FrameError> {
        match self.lines.next_line().await? {
            Some(line) => Ok(Some(serde_json::from_str(&line)?)),
            None => Ok(None),
        }
    }
}

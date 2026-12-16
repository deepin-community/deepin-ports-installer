//! Privileged sidecar protocol, local-socket IPC transport, and unprivileged client.

mod protocol;

#[cfg(feature = "ipc")]
mod ipc;

#[cfg(feature = "full")]
mod client;
#[cfg(feature = "full")]
mod platform;

pub use protocol::{FlashPlan, FlashUpdate, Reply, Request, SOCKET_ARG};

#[cfg(feature = "ipc")]
pub use ipc::{Connection, FrameError, Listener, PeerCreds};

#[cfg(feature = "full")]
pub use client::{Client, Error};

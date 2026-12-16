//! Per-platform client peer verification for the sidecar.

#[cfg(unix)]
mod unix;
#[cfg(unix)]
use unix as backend;

#[cfg(not(unix))]
mod other;
#[cfg(not(unix))]
use other as backend;

pub(crate) use backend::verify;

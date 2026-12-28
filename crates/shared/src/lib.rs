//! Core library for the deepin Ports installer.
//!
//! Consolidates the shared data model (`catalog`), filesystem primitives
//! (`fsx`), progress counter (`progress`), sidecar IPC/protocol/client
//! (`sidecar`), drive discovery (`targets`), and—under the `full` feature—the
//! download, extraction, verification, and flash orchestration modules.

pub mod catalog;
pub mod fsx;
pub mod progress;
pub mod sidecar;
pub mod targets;

#[cfg(feature = "full")]
pub mod archive;
#[cfg(feature = "full")]
pub mod cache;
#[cfg(feature = "full")]
pub mod checksum;
#[cfg(feature = "full")]
pub mod config;
#[cfg(feature = "full")]
pub mod fetch;
#[cfg(feature = "full")]
pub mod flash;
#[cfg(feature = "full")]
pub mod labels;
#[cfg(feature = "full")]
pub mod manifest;

#[cfg(test)]
mod testutils;

/// Unified workspace version of deepin Ports Installer.
pub const VERSION: &str = env!("CARGO_PKG_VERSION");

pub use progress::Amount;

/// Render `bytes` as lowercase hexadecimal.
pub fn encode_hex(bytes: &[u8]) -> String {
    use std::fmt::Write as _;

    let mut out = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        let _ = write!(out, "{byte:02x}");
    }
    out
}

pub fn format_error_chain(err: &dyn std::error::Error) -> String {
    use std::fmt::Write as _;

    let mut out = err.to_string();
    let mut current = err.source();
    while let Some(source) = current {
        let _ = write!(out, ": {source}");
        current = source.source();
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodes_hex_lowercase() {
        assert_eq!(encode_hex(&[]), "");
        assert_eq!(encode_hex(&[0x00, 0x0f, 0xa5, 0xff]), "000fa5ff");
    }

    #[test]
    fn formats_error_chain_with_sources() {
        #[derive(Debug, thiserror::Error)]
        #[error("outer")]
        struct Outer(#[source] Inner);

        #[derive(Debug, thiserror::Error)]
        #[error("inner")]
        struct Inner;

        assert_eq!(format_error_chain(&Inner), "inner");
        assert_eq!(format_error_chain(&Outer(Inner)), "outer: inner");
    }
}

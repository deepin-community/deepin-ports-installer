//! Privileged sidecar for the deepin Ports installer.
//!
//! The installer spawns this binary through the platform elevation mechanism;
//! it announces a loopback WebSocket and serves the closed protocol implemented
//! in `sidecar_protocol`. It is deliberately its own small binary so that the
//! elevated process contains as little code (and as few dependencies) as
//! possible.

use std::process::ExitCode;

fn main() -> ExitCode {
    match sidecar::serve(std::env::args_os().skip(1)) {
        Ok(()) => ExitCode::SUCCESS,
        Err(err) => {
            eprintln!("deepin-ports-installer-helper: {err}");
            ExitCode::FAILURE
        }
    }
}

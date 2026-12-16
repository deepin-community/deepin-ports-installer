//! Privileged helper (`deepin-ports-installer-helper`), spawned via
//! platform elevation (`pkexec` on Linux, `ShellExecuteExW` `runas` on Windows).
//!
//! Links `shared` with `default-features = false, features = ["ipc"]` so
//! HTTP/archive/UI code stays out of the elevated process. Write drivers live
//! in `driver/`.

mod driver;
mod peer;
mod server;
#[cfg(test)]
mod testutils;

use std::ffi::OsString;

use shared::sidecar::SOCKET_ARG;

pub fn serve(args: impl IntoIterator<Item = OsString>) -> Result<(), Error> {
    let socket_name = parse_socket_name(args)?;
    server::serve(&socket_name)
}

fn parse_socket_name(args: impl IntoIterator<Item = OsString>) -> Result<String, Error> {
    let args: Vec<OsString> = args.into_iter().collect();
    match args.as_slice() {
        [flag, name] if flag == SOCKET_ARG && !name.is_empty() => name
            .clone()
            .into_string()
            .map_err(|_| Error::InvalidArgs("socket name must be valid UTF-8".to_owned())),
        _ => Err(Error::InvalidArgs(format!(
            "usage: deepin-ports-installer-helper {SOCKET_ARG} <NAME>"
        ))),
    }
}

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("{0}")]
    InvalidArgs(String),

    #[error("sidecar I/O failed")]
    Io(#[source] std::io::Error),

    #[error(transparent)]
    Fs(#[from] shared::fsx::Error),

    #[error("invalid flash plan: {0}")]
    InvalidPlan(String),

    #[error("timed out connecting to the sidecar client")]
    Timeout,

    #[error("sidecar protocol error: {0}")]
    Protocol(String),

    #[error(transparent)]
    Frame(#[from] shared::sidecar::FrameError),

    #[error("failed to generate random bytes: {0}")]
    Random(#[from] getrandom::Error),

    #[error("failed to write GPT partition table: {0}")]
    Gpt(#[from] gptman::Error),

    #[error("fastboot failed: {0}")]
    Fastboot(String),

    #[error("rockusb failed: {0}")]
    Rockusb(String),
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_socket_argument() {
        assert_eq!(
            parse_socket_name([OsString::from("--socket"), OsString::from("my-sock")]).unwrap(),
            "my-sock"
        );
        assert!(parse_socket_name(std::iter::empty()).is_err());
        assert!(parse_socket_name([OsString::from("--unknown")]).is_err());
        assert!(parse_socket_name([OsString::from("--socket")]).is_err());
        assert!(parse_socket_name([OsString::from("--socket"), OsString::new()]).is_err());
        assert!(
            parse_socket_name([
                OsString::from("--socket"),
                OsString::from("a"),
                OsString::from("b"),
            ])
            .is_err()
        );
    }
}

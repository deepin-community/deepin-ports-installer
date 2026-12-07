//! Windows sidecar handshake delivery over stdout or a Named Pipe.

use std::ffi::OsString;
use std::fs::{File, OpenOptions};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::time::{Duration, Instant};

use windows_sys::Win32::Foundation::ERROR_PIPE_BUSY;

use crate::Error;

pub(crate) enum Channel {
    Stdout,
    Pipe(PathBuf),
}

impl Channel {
    pub(crate) fn from_args(args: impl IntoIterator<Item = OsString>) -> Result<Self, Error> {
        let args: Vec<OsString> = args.into_iter().collect();
        match args.as_slice() {
            [] => Ok(Self::Stdout),
            [flag, path] if flag == "--handshake-pipe" && !path.is_empty() => {
                Ok(Self::Pipe(PathBuf::from(path)))
            }
            _ => Err(Error::InvalidArgs(
                "usage: deepin-ports-installer-helper [--handshake-pipe <PATH>]".to_owned(),
            )),
        }
    }

    pub(crate) fn announce(&self, json: &str) -> Result<(), Error> {
        match self {
            Self::Stdout => {
                let mut stdout = io::stdout().lock();
                writeln!(stdout, "{json}").map_err(Error::Io)?;
                stdout.flush().map_err(Error::Io)
            }
            Self::Pipe(path) => {
                let mut pipe = open_pipe(path).map_err(Error::Io)?;
                writeln!(pipe, "{json}").map_err(Error::Io)?;
                pipe.flush().map_err(Error::Io)
            }
        }
    }
}

fn open_pipe(path: &Path) -> io::Result<File> {
    let deadline = Instant::now() + Duration::from_secs(1);
    loop {
        match OpenOptions::new().write(true).open(path) {
            Ok(file) => return Ok(file),
            Err(err)
                if err.raw_os_error() == Some(ERROR_PIPE_BUSY as i32)
                    && Instant::now() < deadline =>
            {
                std::thread::sleep(Duration::from_millis(10));
            }
            Err(err) => return Err(err),
        }
    }
}

#[cfg(test)]
mod tests {
    use std::thread;

    use tokio::io::AsyncReadExt;
    use tokio::net::windows::named_pipe::ServerOptions;

    use super::*;

    #[test]
    fn parses_stdout_and_handshake_pipe_args() {
        assert!(matches!(
            Channel::from_args(std::iter::empty()),
            Ok(Channel::Stdout)
        ));
        assert!(matches!(
            Channel::from_args([OsString::from("--handshake-pipe"), OsString::from(r"\\.\pipe\x")]),
            Ok(Channel::Pipe(p)) if p == Path::new(r"\\.\pipe\x")
        ));
        assert!(Channel::from_args([OsString::from("--unknown")]).is_err());
        assert!(Channel::from_args([OsString::from("--handshake-pipe")]).is_err());
        assert!(Channel::from_args([OsString::from("--handshake-pipe"), OsString::new()]).is_err());
    }

    #[test]
    fn writes_handshake_to_named_pipe() {
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();

        runtime.block_on(async {
            let pipe_name = format!(
                r"\\.\pipe\deepin-ports-sidecar-test-{}",
                std::process::id()
            );
            let mut server = ServerOptions::new()
                .first_pipe_instance(true)
                .max_instances(1)
                .access_inbound(true)
                .access_outbound(false)
                .create(&pipe_name)
                .unwrap();

            let channel = Channel::Pipe(PathBuf::from(&pipe_name));
            let writer = thread::spawn(move || {
                channel.announce(r#"{"address":"127.0.0.1:9999","token":"pipe-tok"}"#)
            });

            server.connect().await.unwrap();
            let mut received = String::new();
            server.read_to_string(&mut received).await.unwrap();
            writer.join().unwrap().unwrap();

            assert_eq!(
                received.trim(),
                r#"{"address":"127.0.0.1:9999","token":"pipe-tok"}"#
            );
        });
    }
}

//! Unix sidecar handshake delivery over stdout.

use std::ffi::OsString;
use std::io::{self, Write};

use crate::Error;

pub(crate) struct Channel;

impl Channel {
    pub(crate) fn from_args(args: impl IntoIterator<Item = OsString>) -> Result<Self, Error> {
        if args.into_iter().next().is_some() {
            return Err(Error::InvalidArgs(
                "usage: deepin-ports-installer-helper".to_owned(),
            ));
        }
        Ok(Self)
    }

    pub(crate) fn announce(&self, json: &str) -> Result<(), Error> {
        let mut stdout = io::stdout().lock();
        writeln!(stdout, "{json}").map_err(Error::Io)?;
        stdout.flush().map_err(Error::Io)
    }
}

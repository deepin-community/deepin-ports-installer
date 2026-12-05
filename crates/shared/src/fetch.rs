//! Fetching remote files into the local cache.
//!
//! Holds the shared HTTP client, platform application directories, and
//! [`download`] which streams a response body to disk with resume support.
//! The library never owns an async runtime: [`download`] and [`get`] are `async fn`s
//! the caller drives.

mod download;

pub use download::{DownloadOptions, destination, download};

use std::path::{Path, PathBuf};
use std::sync::OnceLock;
use std::time::Duration;

use directories::ProjectDirs;
use reqwest::Client;

const QUALIFIER: &str = "";
const ORGANIZATION: &str = "deepin-community";
const APPLICATION: &str = "deepin-ports-installer";

const USER_AGENT: &str = concat!("deepin-ports-installer/", env!("CARGO_PKG_VERSION"));
const CONNECT_TIMEOUT: Duration = Duration::from_secs(30);
const READ_TIMEOUT: Duration = Duration::from_secs(30);

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error(transparent)]
    Io(#[from] crate::fsx::Error),

    #[error("`{path}` already exists")]
    AlreadyExists { path: PathBuf },

    #[error("image link `{0}` has no file name")]
    LinkFileName(String),

    #[error("download of `{url}` ended after {downloaded} of {expected} bytes")]
    Incomplete {
        url: String,
        downloaded: u64,
        expected: u64,
    },

    #[error("failed to determine the platform application directories")]
    ProjectDirs,

    #[error("failed to build HTTP client")]
    HttpClient(#[source] reqwest::Error),

    #[error("request to `{url}` failed")]
    Request {
        url: String,
        #[source]
        source: reqwest::Error,
    },

    #[error("`{url}` returned HTTP {status}")]
    HttpStatus {
        url: String,
        status: reqwest::StatusCode,
    },
}

impl Error {
    pub(crate) fn is_retryable(&self) -> bool {
        match self {
            Error::Request { source, .. } => {
                !source.is_builder()
                    && !source.is_redirect()
                    && source.status().is_none_or(is_retryable_status)
            }
            Error::HttpStatus { status, .. } => is_retryable_status(*status),
            _ => false,
        }
    }
}

fn is_retryable_status(status: reqwest::StatusCode) -> bool {
    use reqwest::StatusCode;
    status == StatusCode::REQUEST_TIMEOUT
        || status == StatusCode::TOO_MANY_REQUESTS
        || status.is_server_error()
}

/// Return the platform default cache directory.
///
/// On Linux this follows `XDG_CACHE_HOME`, on macOS it is under
/// `~/Library/Caches`, and on Windows it is under `%LOCALAPPDATA%`.
pub fn cache_dir() -> Result<PathBuf, Error> {
    ProjectDirs::from(QUALIFIER, ORGANIZATION, APPLICATION)
        .map(|dirs| dirs.cache_dir().to_path_buf())
        .ok_or(Error::ProjectDirs)
}

/// Whether `path` refers to a directory.
///
/// An existing directory matches, as does any path with a trailing separator,
/// even one that does not exist yet.
pub fn is_directory(path: &Path) -> bool {
    path.is_dir() || path.to_string_lossy().ends_with(['/', '\\'])
}

/// The process-wide HTTP client, built lazily on first use.
static CLIENT: OnceLock<Client> = OnceLock::new();

fn client() -> Result<&'static Client, Error> {
    if let Some(client) = CLIENT.get() {
        return Ok(client);
    }

    let client = build()?;
    Ok(CLIENT.get_or_init(|| client))
}

fn build() -> Result<Client, Error> {
    // `reqwest` is built without a bundled TLS provider, so install `ring`
    // before the first client is created. This is idempotent; the process may
    // already have a provider installed by another component.
    let _ = rustls::crypto::ring::default_provider().install_default();

    Client::builder()
        .user_agent(USER_AGENT)
        .connect_timeout(CONNECT_TIMEOUT)
        .read_timeout(READ_TIMEOUT)
        .build()
        .map_err(Error::HttpClient)
}

pub(crate) fn ensure_success(
    response: reqwest::Response,
    url: &str,
) -> Result<reqwest::Response, Error> {
    let status = response.status();
    if status.is_success() {
        Ok(response)
    } else {
        Err(Error::HttpStatus {
            url: url.to_owned(),
            status,
        })
    }
}

/// Fetch `url`, resuming from byte `offset` when it is non-zero.
///
/// Non-success statuses such as `416 Range Not Satisfiable` are returned rather
/// than turned into errors, so resumable downloads can inspect them and recover.
pub(crate) async fn response_from(url: &str, offset: u64) -> Result<reqwest::Response, Error> {
    let mut request = client()?.get(url);
    if offset > 0 {
        request = request.header(reqwest::header::RANGE, format!("bytes={offset}-"));
    }

    request.send().await.map_err(|source| Error::Request {
        url: url.to_owned(),
        source,
    })
}

/// Fetch `url` with the shared client and return its body as text.
pub async fn get(url: &str) -> Result<String, Error> {
    let response = ensure_success(response_from(url, 0).await?, url)?;
    response.text().await.map_err(|source| Error::Request {
        url: url.to_owned(),
        source,
    })
}

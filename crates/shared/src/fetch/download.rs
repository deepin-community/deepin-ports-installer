//! Stream a remote file to a local path, resuming an interrupted transfer when
//! the server supports HTTP `Range` requests.

use std::path::{Path, PathBuf};
use std::time::Duration;

use url::Url;

use crate::Amount;
use crate::fetch::{Error, cache_dir, ensure_success, is_directory, response_from};
use crate::fsx::{Mode, Sibling};

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct DownloadOptions {
    /// Expected total size in bytes, used to detect stale partials and short responses.
    pub expected_size: Option<u64>,
    pub force: bool,
}

#[derive(Clone, Copy)]
struct RetryPolicy {
    /// Consecutive failures without forward byte progress before aborting.
    stalled_retries: u32,
    /// Hard cap on total requests per download call.
    total_attempts: u32,
    initial_backoff: Duration,
    max_backoff: Duration,
}

impl Default for RetryPolicy {
    fn default() -> Self {
        Self {
            stalled_retries: 5,
            total_attempts: 128,
            initial_backoff: Duration::from_millis(500),
            max_backoff: Duration::from_secs(8),
        }
    }
}

impl RetryPolicy {
    fn backoff(&self, stalled: u32) -> Duration {
        let shift = stalled.saturating_sub(1).min(16);
        self.initial_backoff
            .saturating_mul(1u32 << shift)
            .min(self.max_backoff)
    }
}

pub fn destination(output: Option<&Path>, url: &str) -> Result<PathBuf, Error> {
    let file_name = file_name(url).ok_or_else(|| Error::LinkFileName(url.to_owned()))?;

    match output {
        None => Ok(crate::cache::images_dir(&cache_dir()?).join(file_name)),
        Some(path) if is_directory(path) => Ok(path.join(file_name)),
        Some(path) => Ok(path.to_path_buf()),
    }
}

pub async fn download<F>(
    url: &str,
    dest: &Path,
    options: DownloadOptions,
    progress: F,
) -> Result<(), Error>
where
    F: FnMut(Amount),
{
    Downloader {
        url,
        dest,
        options,
        policy: RetryPolicy::default(),
        progress,
    }
    .run()
    .await
}

struct PartialFile(std::fs::File);

impl Drop for PartialFile {
    fn drop(&mut self) {
        let _ = std::io::Write::flush(&mut self.0);
    }
}

struct Downloader<'a, F> {
    url: &'a str,
    dest: &'a Path,
    options: DownloadOptions,
    policy: RetryPolicy,
    progress: F,
}

impl<F: FnMut(Amount)> Downloader<'_, F> {
    async fn run(mut self) -> Result<(), Error> {
        if !self.options.force && self.dest.exists() {
            return Err(Error::AlreadyExists {
                path: self.dest.to_path_buf(),
            });
        }

        crate::fsx::create_parents(self.dest)?;

        let temporary = Sibling::new(self.dest, Mode::Keep);
        let temp = temporary.path();
        let expected = self.options.expected_size.filter(|&size| size > 0);

        // Resume wherever a previous run stopped, unless the leftover is already
        // as large as the file we expect (a stale partial from another build).
        let mut offset = partial_size(temp);
        if expected.is_some_and(|total| offset >= total) {
            let _ = std::fs::remove_file(temp);
            offset = 0;
        }

        let mut high_water_mark = offset;
        let mut stalled = 0u32;
        let mut attempts = 0u32;

        let written = loop {
            attempts += 1;

            let (response, start_offset) = match self.open_response(temp, offset).await {
                Ok(pair) => pair,
                Err(error) => {
                    if !error.is_retryable()
                        || stalled >= self.policy.stalled_retries
                        || attempts >= self.policy.total_attempts
                    {
                        return Err(error);
                    }

                    stalled += 1;
                    tokio::time::sleep(self.policy.backoff(stalled)).await;
                    offset = partial_size(temp);
                    high_water_mark = high_water_mark.min(offset);
                    continue;
                }
            };

            let total = response
                .content_length()
                .and_then(|length| length.checked_add(start_offset))
                .or(expected);

            let mut file = PartialFile(open_partial(temp, start_offset)?);
            (self.progress)(Amount::new(start_offset, total));

            let (written, body_err) = self
                .write_body(&mut file.0, response, temp, start_offset, total)
                .await?;

            match body_err {
                None => {
                    if let Err(source) = std::io::Write::flush(&mut file.0) {
                        drop(file);
                        return Err(crate::fsx::Error::write(temp, source).into());
                    }
                    drop(file);
                    break written;
                }
                Some(error) => {
                    drop(file);

                    if !error.is_retryable() || attempts >= self.policy.total_attempts {
                        return Err(error);
                    }

                    // `reqwest` turns premature TCP/TLS EOF before `Content-Length`
                    // into a body error (`end of file before message length reached`)
                    // and leaves recovery to the caller. Whenever bytes were written
                    // beyond our high-water mark, resume right away via `Range`.
                    if written > high_water_mark {
                        high_water_mark = written;
                        stalled = 0;
                        offset = written;
                    } else {
                        if stalled >= self.policy.stalled_retries {
                            return Err(error);
                        }
                        stalled += 1;
                        tokio::time::sleep(self.policy.backoff(stalled)).await;
                        offset = written;
                    }
                }
            }
        };

        if let Some(expected) = expected
            && written < expected
        {
            return Err(Error::Incomplete {
                url: self.url.to_owned(),
                downloaded: written,
                expected,
            });
        }

        temporary.commit_file()?;
        Ok(())
    }

    async fn open_response(
        &self,
        temp: &Path,
        offset: u64,
    ) -> Result<(reqwest::Response, u64), Error> {
        let response = response_from(self.url, offset).await?;
        self.reconcile(response, temp, offset).await
    }

    /// Reconcile a possibly-ranged response with the offset we asked to resume
    /// from, returning the response to stream and the offset its body starts at.
    ///
    /// A server that ignores the range, or reports it unsatisfiable, is handled by
    /// restarting from the beginning so the resulting file is always contiguous.
    async fn reconcile(
        &self,
        response: reqwest::Response,
        temp: &Path,
        offset: u64,
    ) -> Result<(reqwest::Response, u64), Error> {
        use reqwest::StatusCode;

        if offset == 0 {
            return ensure_success(response, self.url).map(|response| (response, 0));
        }

        match response.status() {
            // A genuine resume: the body starts exactly where the part file ends.
            StatusCode::PARTIAL_CONTENT if content_range_start(&response) == Some(offset) => {
                Ok((response, offset))
            }
            // A partial response we cannot place, or a range the server refuses:
            // drop the part file and fetch the whole file again.
            StatusCode::PARTIAL_CONTENT | StatusCode::RANGE_NOT_SATISFIABLE => {
                let _ = std::fs::remove_file(temp);
                let response = response_from(self.url, 0).await?;
                ensure_success(response, self.url).map(|response| (response, 0))
            }
            // The server ignored the range and sent the whole file; reuse its body.
            status if status.is_success() => Ok((response, 0)),
            status => Err(Error::HttpStatus {
                url: self.url.to_owned(),
                status,
            }),
        }
    }

    /// Stream a response body into `file`, reporting progress.
    ///
    /// `downloaded` seeds the running count with the bytes already on disk so
    /// progress and the returned total include a resumed prefix. Returns
    /// `(downloaded, Some(error))` when reading the body fails mid-stream so the
    /// caller can resume from the bytes already flushed to disk.
    async fn write_body(
        &mut self,
        file: &mut std::fs::File,
        mut response: reqwest::Response,
        temp: &Path,
        mut downloaded: u64,
        total: Option<u64>,
    ) -> Result<(u64, Option<Error>), Error> {
        use std::io::Write;

        loop {
            let chunk = match response.chunk().await {
                Ok(Some(chunk)) => chunk,
                Ok(None) => return Ok((downloaded, None)),
                Err(source) => {
                    return Ok((
                        downloaded,
                        Some(Error::Request {
                            url: self.url.to_owned(),
                            source,
                        }),
                    ));
                }
            };

            file.write_all(&chunk)
                .map_err(|source| crate::fsx::Error::write(temp, source))?;

            downloaded += chunk.len() as u64;
            (self.progress)(Amount::new(downloaded, total));
        }
    }
}

fn content_range_start(response: &reqwest::Response) -> Option<u64> {
    response
        .headers()
        .get(reqwest::header::CONTENT_RANGE)?
        .to_str()
        .ok()
        .and_then(parse_content_range)
}

fn parse_content_range(value: &str) -> Option<u64> {
    let (unit, range) = value.split_once(' ')?;
    // The `bytes` unit is matched case-insensitively, as HTTP tokens are.
    if !unit.eq_ignore_ascii_case("bytes") {
        return None;
    }

    range.split(['-', '/']).next()?.trim().parse().ok()
}

fn open_partial(path: &Path, offset: u64) -> Result<std::fs::File, Error> {
    let file = if offset == 0 {
        std::fs::File::create(path)
    } else {
        std::fs::OpenOptions::new().append(true).open(path)
    };

    file.map_err(|source| crate::fsx::Error::write(path, source).into())
}

fn partial_size(path: &Path) -> u64 {
    std::fs::metadata(path)
        .map(|metadata| metadata.len())
        .unwrap_or(0)
}

fn file_name(link: &str) -> Option<String> {
    Url::parse(link)
        .ok()?
        .path_segments()?
        .next_back()
        .filter(|name| !name.is_empty())
        .map(str::to_owned)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutils::Workspace;
    use std::sync::Arc;
    use std::sync::atomic::{AtomicUsize, Ordering};
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    fn fast_policy(stalled_retries: u32, total_attempts: u32) -> RetryPolicy {
        RetryPolicy {
            stalled_retries,
            total_attempts,
            initial_backoff: Duration::from_millis(1),
            max_backoff: Duration::from_millis(2),
        }
    }

    fn opts(size: u64) -> DownloadOptions {
        DownloadOptions {
            expected_size: Some(size),
            force: false,
        }
    }

    async fn read_request_range(stream: &mut tokio::net::TcpStream) -> Option<u64> {
        let mut buf = Vec::new();
        let mut tmp = [0u8; 1024];
        loop {
            let n = stream.read(&mut tmp).await.unwrap();
            if n == 0 {
                break;
            }
            buf.extend_from_slice(&tmp[..n]);
            if buf.windows(4).any(|w| w == b"\r\n\r\n") {
                break;
            }
        }
        let text = String::from_utf8_lossy(&buf);
        for line in text.lines() {
            if let Some((name, val)) = line.split_once(':')
                && name.eq_ignore_ascii_case("range")
            {
                let range = val.trim().strip_prefix("bytes=")?;
                let start = range.split('-').next()?;
                return start.parse().ok();
            }
        }
        None
    }

    async fn spawn_server<F, Fut>(handler: F) -> (String, Arc<AtomicUsize>)
    where
        F: Fn(usize, Option<u64>, tokio::net::TcpStream) -> Fut + Send + Sync + 'static,
        Fut: std::future::Future<Output = ()> + Send,
    {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let hits = Arc::new(AtomicUsize::new(0));
        let hits_clone = Arc::clone(&hits);
        let handler = Arc::new(handler);

        tokio::spawn(async move {
            loop {
                let Ok((mut stream, _)) = listener.accept().await else {
                    break;
                };
                let attempt = hits_clone.fetch_add(1, Ordering::SeqCst);
                let handler = Arc::clone(&handler);
                tokio::spawn(async move {
                    let range = read_request_range(&mut stream).await;
                    handler(attempt, range, stream).await;
                });
            }
        });

        (format!("http://{addr}/image.bin"), hits)
    }

    #[tokio::test(flavor = "current_thread")]
    async fn resumes_after_multiple_mid_stream_eof_drops() {
        let payload = b"0123456789abcdef";
        let (url, hits) = spawn_server(move |attempt, range, mut stream| async move {
            match (attempt, range) {
                (0, None) => {
                    let headers = format!(
                        "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                        payload.len()
                    );
                    stream.write_all(headers.as_bytes()).await.unwrap();
                    stream.write_all(&payload[..5]).await.unwrap();
                }
                (1, Some(5)) => {
                    let headers = format!(
                        "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes 5-{}/{}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                        payload.len() - 1,
                        payload.len(),
                        payload.len() - 5
                    );
                    stream.write_all(headers.as_bytes()).await.unwrap();
                    stream.write_all(&payload[5..10]).await.unwrap();
                }
                (2, Some(10)) => {
                    let headers = format!(
                        "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes 10-{}/{}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                        payload.len() - 1,
                        payload.len(),
                        payload.len() - 10
                    );
                    stream.write_all(headers.as_bytes()).await.unwrap();
                    stream.write_all(&payload[10..]).await.unwrap();
                }
                other => panic!("unexpected request: {other:?}"),
            }
        })
        .await;

        let root = Workspace::new("deepin-ports-fetch", "resume-eof");
        let dest = root.join("image.bin");
        let mut seen_done = Vec::new();

        Downloader {
            url: &url,
            dest: &dest,
            options: opts(payload.len() as u64),
            policy: fast_policy(1, 10),
            progress: |p: Amount| seen_done.push(p.done),
        }
        .run()
        .await
        .unwrap();

        assert_eq!(hits.load(Ordering::SeqCst), 3);
        assert_eq!(std::fs::read(&dest).unwrap(), payload);
        assert_eq!(*seen_done.last().unwrap(), payload.len() as u64);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn stops_after_stalled_retries_without_progress() {
        let (url, hits) = spawn_server(|_attempt, _range, mut stream| async move {
            let headers = "HTTP/1.1 200 OK\r\nContent-Length: 16\r\nConnection: close\r\n\r\n";
            let _ = stream.write_all(headers.as_bytes()).await;
        })
        .await;

        let root = Workspace::new("deepin-ports-fetch", "stalled");
        let dest = root.join("image.bin");

        let err = Downloader {
            url: &url,
            dest: &dest,
            options: opts(16),
            policy: fast_policy(2, 10),
            progress: |_| {},
        }
        .run()
        .await
        .unwrap_err();

        assert!(matches!(err, Error::Request { .. }));
        assert_eq!(hits.load(Ordering::SeqCst), 3);
        assert!(!dest.exists());
    }

    #[tokio::test(flavor = "current_thread")]
    async fn aborts_when_server_ignores_range_and_drops_without_net_progress() {
        let payload = b"0123456789abcdef";
        let (url, hits) = spawn_server(move |attempt, _range, mut stream| async move {
            let headers = format!(
                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                payload.len()
            );
            stream.write_all(headers.as_bytes()).await.unwrap();
            let take = if attempt == 0 { 5 } else { 4 };
            stream.write_all(&payload[..take]).await.unwrap();
        })
        .await;

        let root = Workspace::new("deepin-ports-fetch", "ignore-range-drop");
        let dest = root.join("image.bin");

        let err = Downloader {
            url: &url,
            dest: &dest,
            options: opts(payload.len() as u64),
            policy: fast_policy(2, 20),
            progress: |_| {},
        }
        .run()
        .await
        .unwrap_err();

        assert!(matches!(err, Error::Request { .. }));
        assert_eq!(hits.load(Ordering::SeqCst), 4);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn recovers_when_server_ignores_range_and_completes() {
        let payload = b"0123456789abcdef";
        let (url, hits) = spawn_server(move |attempt, range, mut stream| async move {
            let headers = format!(
                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                payload.len()
            );
            stream.write_all(headers.as_bytes()).await.unwrap();
            match (attempt, range) {
                (0, None) => stream.write_all(&payload[..5]).await.unwrap(),
                (1, Some(5)) => stream.write_all(payload).await.unwrap(),
                other => panic!("unexpected request: {other:?}"),
            }
        })
        .await;

        let root = Workspace::new("deepin-ports-fetch", "ignore-range-ok");
        let dest = root.join("image.bin");

        Downloader {
            url: &url,
            dest: &dest,
            options: opts(payload.len() as u64),
            policy: fast_policy(2, 10),
            progress: |_| {},
        }
        .run()
        .await
        .unwrap();

        assert_eq!(hits.load(Ordering::SeqCst), 2);
        assert_eq!(std::fs::read(&dest).unwrap(), payload);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn fails_immediately_on_non_retryable_http_status() {
        let (url, hits) = spawn_server(|_attempt, _range, mut stream| async move {
            let response =
                "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
            stream.write_all(response.as_bytes()).await.unwrap();
        })
        .await;

        let root = Workspace::new("deepin-ports-fetch", "not-found");
        let dest = root.join("image.bin");

        let err = Downloader {
            url: &url,
            dest: &dest,
            options: opts(16),
            policy: fast_policy(2, 10),
            progress: |_| {},
        }
        .run()
        .await
        .unwrap_err();

        assert!(matches!(
            err,
            Error::HttpStatus {
                status: reqwest::StatusCode::NOT_FOUND,
                ..
            }
        ));
        assert_eq!(hits.load(Ordering::SeqCst), 1);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn cancels_while_waiting_for_response_headers() {
        let (url, _hits) = spawn_server(|_attempt, _range, stream| async move {
            tokio::time::sleep(Duration::from_secs(5)).await;
            drop(stream);
        })
        .await;

        let root = Workspace::new("deepin-ports-fetch", "cancel-headers");
        let dest = root.join("image.bin");

        let cancelled = tokio::select! {
            _ = Downloader {
                url: &url,
                dest: &dest,
                options: opts(16),
                policy: fast_policy(2, 10),
                progress: |_| {},
            }.run() => false,
            _ = tokio::time::sleep(Duration::from_millis(20)) => true,
        };

        assert!(cancelled);
        assert!(!dest.exists());
    }

    #[tokio::test(flavor = "current_thread")]
    async fn cancels_mid_stream_and_flushes_partial_for_resume() {
        let payload = b"0123456789abcdef";
        let (url, hits) = spawn_server(move |attempt, range, mut stream| async move {
            match (attempt, range) {
                (0, None) => {
                    let headers = format!(
                        "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                        payload.len()
                    );
                    stream.write_all(headers.as_bytes()).await.unwrap();
                    stream.write_all(&payload[..6]).await.unwrap();
                    tokio::time::sleep(Duration::from_secs(5)).await;
                }
                (1, Some(6)) => {
                    let headers = format!(
                        "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes 6-{}/{}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                        payload.len() - 1,
                        payload.len(),
                        payload.len() - 6
                    );
                    stream.write_all(headers.as_bytes()).await.unwrap();
                    stream.write_all(&payload[6..]).await.unwrap();
                }
                other => panic!("unexpected request: {other:?}"),
            }
        })
        .await;

        let root = Workspace::new("deepin-ports-fetch", "cancel-resume");
        let dest = root.join("image.bin");
        let cancel = tokio::sync::Notify::new();

        let cancelled = tokio::select! {
            _ = Downloader {
                url: &url,
                dest: &dest,
                options: opts(payload.len() as u64),
                policy: fast_policy(2, 10),
                progress: |amount: Amount| {
                    if amount.done >= 6 {
                        cancel.notify_one();
                    }
                },
            }.run() => false,
            _ = cancel.notified() => true,
        };

        assert!(cancelled);
        assert!(!dest.exists());
        let part = root.join(".image.bin.part");
        assert_eq!(std::fs::read(&part).unwrap(), &payload[..6]);

        download(&url, &dest, opts(payload.len() as u64), |_| {})
            .await
            .unwrap();

        assert_eq!(hits.load(Ordering::SeqCst), 2);
        assert_eq!(std::fs::read(&dest).unwrap(), payload);
        assert!(!part.exists());
    }

    #[tokio::test(flavor = "current_thread")]
    async fn cancels_during_retry_backoff() {
        let served = Arc::new(tokio::sync::Notify::new());
        let served_tx = Arc::clone(&served);
        let (url, hits) = spawn_server(move |_attempt, _range, mut stream| {
            let served = Arc::clone(&served_tx);
            async move {
                let response =
                    "HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                stream.write_all(response.as_bytes()).await.unwrap();
                served.notify_one();
            }
        })
        .await;

        let root = Workspace::new("deepin-ports-fetch", "cancel-backoff");
        let dest = root.join("image.bin");

        let slow_backoff = RetryPolicy {
            stalled_retries: 5,
            total_attempts: 10,
            initial_backoff: Duration::from_secs(5),
            max_backoff: Duration::from_secs(5),
        };
        let cancelled = tokio::select! {
            _ = Downloader {
                url: &url,
                dest: &dest,
                options: opts(16),
                policy: slow_backoff,
                progress: |_| {},
            }.run() => false,
            _ = async {
                served.notified().await;
                tokio::time::sleep(Duration::from_millis(20)).await;
            } => true,
        };

        assert!(cancelled);
        assert_eq!(hits.load(Ordering::SeqCst), 1);
    }

    #[test]
    fn derives_file_name_from_link() {
        assert_eq!(
            file_name("https://e/a/b.tar.xz").as_deref(),
            Some("b.tar.xz")
        );
        assert_eq!(
            file_name("https://e/a/b.tar.xz?token=1#frag").as_deref(),
            Some("b.tar.xz")
        );
        assert_eq!(file_name("https://e/").as_deref(), None);
        assert_eq!(file_name("https://e").as_deref(), None);
        assert_eq!(file_name("not a url").as_deref(), None);
    }

    #[test]
    fn builds_destination_from_link_and_output() {
        let link = "https://e/20250101/riscv64/deepin-25-crimson-preview-riscv64-k1-20250101-000000.tar.xz";

        assert_eq!(
            destination(None, link).unwrap(),
            cache_dir()
                .unwrap()
                .join("images")
                .join("deepin-25-crimson-preview-riscv64-k1-20250101-000000.tar.xz")
        );

        assert_eq!(
            destination(Some(Path::new("/tmp/custom.img")), link).unwrap(),
            PathBuf::from("/tmp/custom.img")
        );

        assert_eq!(
            destination(Some(&std::env::temp_dir()), link).unwrap(),
            std::env::temp_dir()
                .join("deepin-25-crimson-preview-riscv64-k1-20250101-000000.tar.xz")
        );

        assert!(matches!(
            destination(None, "https://e/"),
            Err(Error::LinkFileName(_))
        ));
    }

    #[test]
    fn parses_content_range_start() {
        assert_eq!(parse_content_range("bytes 100-499/1234"), Some(100));
        assert_eq!(parse_content_range("Bytes 12-34/*"), Some(12));
        assert_eq!(parse_content_range("bytes 0-0/1"), Some(0));
        assert_eq!(parse_content_range("100-499/1234"), None);
        assert_eq!(parse_content_range("bytes */1234"), None);
        assert_eq!(parse_content_range("nonsense"), None);
    }
}

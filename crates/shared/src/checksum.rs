//! SHA-256 checksum manifest parsing and file verification.

use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

use sha2::{Digest as _, Sha256};

use crate::Amount;

const DIGEST_LEN: usize = 64;
const SUFFIXES: [&str; 2] = [".sha256sum", ".sha256"];
const TOOL: &str = "sha256sum";

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error(transparent)]
    Io(#[from] crate::fsx::Error),

    #[error("`{path}` is not a sha256 checksum manifest")]
    NotAManifest { path: PathBuf },

    #[error("`{path}` failed sha256 verification: expected {expected}, got {actual}")]
    Mismatch {
        path: PathBuf,
        expected: String,
        actual: String,
    },

    #[error("operation cancelled")]
    Cancelled,
}

/// Returns the subject stem (e.g. `image.tar.xz` for `image.tar.xz.sha256sum`),
/// or `None` for per-architecture listings like `sha256sum_riscv64.txt`.
fn subject_of(file_name: &str) -> Option<&str> {
    let lower = file_name.to_ascii_lowercase();

    // The suffixes are ASCII, so removing their byte length cannot split a
    // multi-byte character of `file_name`.
    SUFFIXES
        .iter()
        .find_map(|suffix| {
            lower
                .ends_with(suffix)
                .then(|| &file_name[..file_name.len() - suffix.len()])
        })
        .filter(|stem| !stem.is_empty())
}

fn is_manifest(file_name: &str) -> bool {
    subject_of(file_name).is_some() || tool_listing(file_name)
}

fn is_manifest_path(path: &Path) -> bool {
    path.file_name()
        .and_then(|name| name.to_str())
        .is_some_and(is_manifest)
}

fn tool_listing(file_name: &str) -> bool {
    let lower = file_name.to_ascii_lowercase();

    lower
        .strip_prefix(TOOL)
        .is_some_and(|rest| rest.is_empty() || rest.starts_with(['_', '.', '-']))
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct Entry {
    digest: String,
    file: String,
}

impl Entry {
    fn parse(line: &str) -> Option<Self> {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') {
            return None;
        }

        let (digest, file) = match line.split_once(char::is_whitespace) {
            Some((digest, rest)) => (digest, rest.trim_start_matches([' ', '\t', '*'])),
            None => (line, ""),
        };

        let digest = digest.to_ascii_lowercase();
        let valid =
            digest.len() == DIGEST_LEN && digest.bytes().all(|byte| byte.is_ascii_hexdigit());

        valid.then(|| Entry {
            digest,
            file: file.to_owned(),
        })
    }

    /// The file name this entry covers, falling back to `subject` for lone
    /// digests (`<checksum>`, `<checksum>  -`).
    fn target_name<'a>(&'a self, subject: Option<&'a str>) -> Option<&'a str> {
        if self.file.is_empty() || self.file == "-" {
            subject
        } else {
            file_name(&self.file)
        }
    }

    /// Whether this entry covers `name`, the file name of an artifact.
    fn covers(&self, name: &str, subject: Option<&str>) -> bool {
        self.target_name(subject) == Some(name)
    }
}

fn file_name(listed: &str) -> Option<&str> {
    Path::new(listed).file_name().and_then(|name| name.to_str())
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Manifest {
    path: PathBuf,
    entries: Vec<Entry>,
}

impl Manifest {
    pub fn read(path: &Path) -> Result<Self, Error> {
        if !is_manifest_path(path) {
            return Err(Error::NotAManifest {
                path: path.to_path_buf(),
            });
        }

        let text = crate::fsx::read_to_string(path)?;

        Ok(Self::parse(path.to_path_buf(), &text))
    }

    /// Load the manifests among `paths`, ignoring files that are not manifests.
    ///
    /// Callers can pass every file a directory listing produced.
    pub fn load<I>(paths: I) -> Result<Vec<Self>, Error>
    where
        I: IntoIterator<Item = PathBuf>,
    {
        let mut manifests = Vec::new();

        for path in paths {
            if is_manifest_path(&path) {
                manifests.push(Self::read(&path)?);
            }
        }

        Ok(manifests)
    }

    /// Load the manifests in `directory`, ignoring other files.
    ///
    /// The directory is not searched recursively; callers that need manifests
    /// below the top level collect the paths themselves and use [`load`](Self::load).
    pub fn in_directory(directory: &Path) -> Result<Vec<Self>, Error> {
        Self::load(crate::fsx::files_in(directory)?)
    }

    pub(crate) fn parse(path: PathBuf, text: &str) -> Self {
        let entries = text.lines().filter_map(Entry::parse).collect();

        Self { path, entries }
    }

    pub(crate) fn digest(&self, file: &Path) -> Option<&str> {
        let name = file.file_name().and_then(|name| name.to_str())?;
        let subject = self.subject();

        self.entries
            .iter()
            .find(|entry| entry.covers(name, subject))
            .map(|entry| entry.digest.as_str())
    }

    /// The file names this manifest covers, as they appear in the manifest.
    ///
    /// A lone digest covers the file the manifest is named after, e.g.
    /// `image.img` for `image.img.sha256`; other entries cover the file they
    /// list. Entries without a readable file name are skipped.
    pub fn files(&self) -> impl Iterator<Item = &str> + '_ {
        self.entries
            .iter()
            .filter_map(|entry| entry.target_name(self.subject()))
    }

    fn subject(&self) -> Option<&str> {
        let name = self.path.file_name().and_then(|name| name.to_str())?;

        subject_of(name)
    }
}

pub fn find_digest<'a>(manifests: &'a [Manifest], file: &Path) -> Option<&'a str> {
    manifests
        .iter()
        .find_map(|manifest| manifest.digest(file))
}

/// Verify `file` against a known lowercase hex SHA-256 `expected` digest.
pub fn verify_digest<F>(file: &Path, expected: &str, progress: F) -> Result<(), Error>
where
    F: FnMut(Amount),
{
    verify_digest_cancellable(file, expected, &AtomicBool::new(false), progress)
}

pub(crate) fn verify_digest_cancellable<F>(
    file: &Path,
    expected: &str,
    cancel: &AtomicBool,
    progress: F,
) -> Result<(), Error>
where
    F: FnMut(Amount),
{
    let actual = hash(file, cancel, progress)?;

    if actual != expected {
        return Err(Error::Mismatch {
            path: file.to_path_buf(),
            expected: expected.to_owned(),
            actual,
        });
    }

    Ok(())
}

/// Verify `file` against the manifest that covers it.
///
/// A file no manifest covers is left alone. `progress` receives the number of
/// bytes hashed so far in this file, and its size as the total.
pub fn verify<F>(file: &Path, manifests: &[Manifest], progress: F) -> Result<(), Error>
where
    F: FnMut(Amount),
{
    let Some(expected) = find_digest(manifests, file) else {
        return Ok(());
    };

    verify_digest(file, expected, progress)
}

fn hash<F>(file: &Path, cancel: &AtomicBool, progress: F) -> Result<String, Error>
where
    F: FnMut(Amount),
{
    if cancel.load(Ordering::Acquire) {
        return Err(Error::Cancelled);
    }

    let handle = crate::fsx::open(file)?;
    let total = handle.metadata().ok().map(|metadata| metadata.len());
    let mut reader = crate::fsx::Chunked::new(handle, total, progress);

    let mut hasher = Sha256::new();
    let mut buffer = vec![0u8; crate::fsx::BUFFER_SIZE];

    loop {
        if cancel.load(Ordering::Acquire) {
            return Err(Error::Cancelled);
        }

        let read = reader
            .read(&mut buffer)
            .map_err(|source| crate::fsx::Error::read(file, source))?;

        if cancel.load(Ordering::Acquire) {
            return Err(Error::Cancelled);
        }

        if read == 0 {
            break;
        }

        hasher.update(&buffer[..read]);
    }

    Ok(crate::encode_hex(hasher.finalize().as_slice()))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutils::Workspace;

    fn fake() -> String {
        "ab".repeat(DIGEST_LEN / 2)
    }

    fn parse(text: &str) -> Manifest {
        Manifest::parse(PathBuf::from("image.sha256sum"), text)
    }

    #[test]
    fn detects_manifest_names() {
        for name in [
            "image.sha256sum",
            "image.tar.xz.sha256sum",
            "image.SHA256",
            "image.root.ext4.sha256",
            "sha256sum_riscv64.txt",
            "SHA256SUM_arm64.txt",
            "sha256sum",
        ] {
            assert!(is_manifest(name), "{name}");
        }

        for name in ["image.img", "image.tar.xz", "README.md", "sha256sums.txt"] {
            assert!(!is_manifest(name), "{name}");
        }
    }

    #[test]
    fn strips_the_matching_suffix() {
        assert_eq!(subject_of("image.tar.xz.sha256sum"), Some("image.tar.xz"));
        assert_eq!(
            subject_of("image.root.ext4.SHA256"),
            Some("image.root.ext4")
        );
        assert_eq!(subject_of("sha256sum_riscv64.txt"), None);
        assert_eq!(subject_of(".sha256"), None);
    }

    #[test]
    fn parses_coreutils_lines() {
        let sha = fake();
        let text = format!(
            "# generated by sha256sum\n\
             \n\
             {sha}  image.root.ext4\n\
             {sha} *image.boot.ext4\n\
             {sha}\n\
             nonsense\n"
        );

        let manifest = parse(&text);
        let files: Vec<&str> = manifest
            .entries
            .iter()
            .map(|entry| entry.file.as_str())
            .collect();

        assert_eq!(files, ["image.root.ext4", "image.boot.ext4", ""]);
        assert!(manifest.entries.iter().all(|entry| entry.digest == sha));
    }

    #[test]
    fn drops_lines_with_the_wrong_digest_length() {
        let manifest = parse("abcd  image.img\n");
        assert!(manifest.entries.is_empty());
    }

    #[test]
    fn matches_entries_by_file_name() {
        let sha = fake();
        let manifest = parse(&format!(
            "{sha}  ./deepin-k1-riscv64-25-desktop-installer.root.ext4\n"
        ));

        assert_eq!(
            manifest.digest(Path::new(
                "/cache/unpacked/deepin-k1-riscv64-25-desktop-installer.root.ext4"
            )),
            Some(sha.as_str())
        );
        assert_eq!(manifest.digest(Path::new("/cache/other.img")), None);
    }

    #[test]
    fn lone_digests_cover_the_manifest_subject() {
        let sha = fake();
        let manifest = Manifest::parse(
            PathBuf::from("deepin-25-crimson-preview-arm64-phytiumpi.tar.xz.sha256"),
            &sha,
        );

        assert_eq!(
            manifest.digest(Path::new(
                "deepin-25-crimson-preview-arm64-phytiumpi.tar.xz"
            )),
            Some(sha.as_str())
        );
        assert_eq!(manifest.digest(Path::new("something-else.img")), None);
    }

    #[test]
    fn lists_the_files_it_covers() {
        let sha = fake();
        let manifest = parse(&format!(
            "{sha}  image.root.ext4\n\
             {sha}  ./image.boot.ext4\n\
             {sha}  -\n\
             {sha}\n"
        ));

        let files: Vec<&str> = manifest.files().collect();
        assert_eq!(
            files,
            ["image.root.ext4", "image.boot.ext4", "image", "image"]
        );

        let lone = Manifest::parse(PathBuf::from("image.root.ext4.sha256"), &sha);
        let files: Vec<&str> = lone.files().collect();
        assert_eq!(files, ["image.root.ext4"]);
    }

    #[test]
    fn loads_only_manifests_from_paths() {
        let root = Workspace::new("deepin-ports-manifest", "loads");

        let sum = fake();
        std::fs::write(root.join("image.img"), b"payload").unwrap();
        std::fs::write(root.join("image.sha256sum"), format!("{sum}  image.img\n")).unwrap();

        let paths = vec![root.join("image.img"), root.join("image.sha256sum")];
        let manifests = Manifest::load(paths).unwrap();

        assert_eq!(manifests.len(), 1);
        assert_eq!(
            manifests[0].digest(Path::new("image.img")),
            Some(sum.as_str())
        );
    }

    #[test]
    fn loads_manifests_from_a_directory() {
        let root = Workspace::new("deepin-ports-manifest", "in-directory");

        let sum = fake();
        std::fs::write(root.join("image.tar.xz"), b"payload").unwrap();
        std::fs::write(
            root.join("image.tar.xz.sha256sum"),
            format!("{sum}  image.tar.xz\n"),
        )
        .unwrap();
        std::fs::write(
            root.join("sha256sum_riscv64.txt"),
            format!("{sum}  image.tar.xz\n"),
        )
        .unwrap();
        std::fs::write(root.join("README.md"), b"not a manifest").unwrap();
        std::fs::create_dir_all(root.join("subdir")).unwrap();

        let manifests = Manifest::in_directory(&root).unwrap();
        assert_eq!(manifests.len(), 2);
    }

    #[test]
    fn rejects_names_that_are_not_manifests() {
        assert!(matches!(
            Manifest::read(Path::new("/tmp/image.img")),
            Err(Error::NotAManifest { .. })
        ));
    }

    #[test]
    fn computes_matches_coreutils() {
        let root = Workspace::new("deepin-ports-checksum", "coreutils");
        let path = root.join("empty.bin");
        std::fs::write(&path, b"").unwrap();

        let expected = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
        let manifest = Manifest::parse(
            root.join("empty.bin.sha256"),
            &format!("{expected}  empty.bin"),
        );

        verify(&path, &[manifest], |_| {}).unwrap();
    }

    #[test]
    fn reports_mismatches() {
        let root = Workspace::new("deepin-ports-checksum", "mismatch");
        let path = root.join("image.img");
        std::fs::write(&path, b"payload").unwrap();

        let manifest = Manifest::parse(
            root.join("image.img.sha256"),
            &format!("{}  image.img", "0".repeat(64)),
        );

        assert!(matches!(
            verify(&path, &[manifest], |_| {}),
            Err(Error::Mismatch { .. })
        ));
    }

    #[test]
    fn leaves_uncovered_files_alone() {
        let root = Workspace::new("deepin-ports-checksum", "uncovered");
        let path = root.join("image.img");
        std::fs::write(&path, b"payload").unwrap();

        assert!(find_digest(&[], &path).is_none());
        verify(&path, &[], |_| {}).unwrap();
    }

    #[test]
    fn reports_the_bytes_hashed() {
        let root = Workspace::new("deepin-ports-checksum", "progress");
        let path = root.join("image.img");
        std::fs::write(&path, b"payload").unwrap();

        let manifest = Manifest::parse(root.join("image.img.sha256"), &"0".repeat(64));
        let mut reports = Vec::new();

        let _ = verify(&path, &[manifest], |amount| reports.push(amount));

        assert_eq!(reports.last(), Some(&Amount::new(7, Some(7))));
        assert!(reports.iter().all(|amount| amount.total == Some(7)));
    }

    #[test]
    fn cancels_during_hashing() {
        let root = Workspace::new("deepin-ports-checksum", "cancel");
        let path = root.join("image.img");
        std::fs::write(&path, vec![0xAAu8; 2 * crate::fsx::BUFFER_SIZE]).unwrap();

        let cancel = AtomicBool::new(false);
        let mut calls = 0usize;

        let err = verify_digest_cancellable(&path, &"0".repeat(64), &cancel, |_| {
            calls += 1;
            cancel.store(true, Ordering::Release);
        })
        .unwrap_err();

        assert!(matches!(err, Error::Cancelled));
        assert_eq!(calls, 1);
    }
}

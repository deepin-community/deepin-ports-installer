//! Unpacking and verifying a downloaded image.

use std::collections::HashSet;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use crate::Amount;
use crate::archive::Archive;
use crate::catalog::{Artifact, Role};
use crate::checksum::{self, Manifest};
use crate::flash::{Error, Phase, Progress};

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct PrepareOptions {
    pub force: bool,
    pub skip_verify: bool,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Prepared {
    pub artifacts: Vec<Artifact>,
    pub verified: bool,
}

struct CancelOnDrop(Arc<AtomicBool>);

impl Drop for CancelOnDrop {
    fn drop(&mut self) {
        self.0.store(true, Ordering::Release);
    }
}

/// Unpack (if an archive) and verify the image at `image`.
///
/// Reuses an existing extraction unless `options.force` is set.
pub async fn prepare<F>(
    image: &Path,
    options: &PrepareOptions,
    progress: F,
) -> Result<Prepared, Error>
where
    F: FnMut(Progress),
{
    prepare_until(image, options, std::future::pending(), progress).await
}

/// Like [`prepare`], but stops cleanly and awaits worker cleanup when `cancel_signal` resolves.
pub async fn prepare_until<F, C>(
    image: &Path,
    options: &PrepareOptions,
    cancel_signal: C,
    mut progress: F,
) -> Result<Prepared, Error>
where
    F: FnMut(Progress),
    C: std::future::Future<Output = ()>,
{
    let cancel = Arc::new(AtomicBool::new(false));
    let guard = CancelOnDrop(Arc::clone(&cancel));
    let worker_cancel = Arc::clone(&cancel);
    let image = image.to_path_buf();
    let options = *options;
    let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();

    let handle = tokio::task::spawn_blocking(move || {
        let mut emit = |report| {
            let _ = tx.send(report);
        };
        let result = Inputs::load(&image, &options, &worker_cancel, &mut emit)
            .and_then(|inputs| inputs.into_prepared(&image, &options, &worker_cancel, emit));
        if let Err(ref err) = result
            && err.is_corrupted()
            && let Some(archive) = Archive::new(&image)
        {
            let _ = std::fs::remove_dir_all(archive.extraction_dir());
        }
        result
    });

    tokio::pin!(cancel_signal);
    loop {
        tokio::select! {
            biased;
            () = &mut cancel_signal => {
                cancel.store(true, Ordering::Release);
                break;
            }
            report = rx.recv() => match report {
                Some(report) => progress(report),
                None => break,
            }
        }
    }
    drop(rx);

    let result = match handle.await {
        Ok(result) => result,
        Err(err) if err.is_cancelled() => unreachable!("blocking prepare task not aborted"),
        Err(err) => std::panic::resume_unwind(err.into_panic()),
    };
    std::mem::forget(guard);
    result
}

struct Inputs {
    files: Vec<PathBuf>,
    manifests: Vec<Manifest>,
}

impl Inputs {
    fn load<F>(
        image: &Path,
        options: &PrepareOptions,
        cancel: &AtomicBool,
        progress: &mut F,
    ) -> Result<Self, Error>
    where
        F: FnMut(Progress),
    {
        match Archive::new(image) {
            Some(archive) => Self::from_archive(&archive, options, cancel, progress),
            None => Self::in_place(image),
        }
    }

    fn from_archive<F>(
        archive: &Archive<'_>,
        options: &PrepareOptions,
        cancel: &AtomicBool,
        progress: &mut F,
    ) -> Result<Self, Error>
    where
        F: FnMut(Progress),
    {
        let directory = archive.extraction_dir();

        if !directory.exists() || options.force {
            archive.extract(&directory, cancel, |amount| {
                progress(Progress {
                    phase: Phase::Extract,
                    amount,
                });
            })?;
        }

        if cancel.load(Ordering::Acquire) {
            return Err(crate::archive::Error::Cancelled.into());
        }

        let files = crate::fsx::files_below(&directory)?;
        let manifests = Manifest::load(files.iter().cloned())?;
        let inputs = Self { files, manifests };
        inputs.require_listed()?;
        Ok(inputs)
    }

    fn in_place(image: &Path) -> Result<Self, Error> {
        let directory = crate::fsx::parent_or_current(image);

        Ok(Self {
            files: vec![image.to_path_buf()],
            manifests: Manifest::in_directory(directory)?,
        })
    }

    fn require_listed(&self) -> Result<(), Error> {
        let present: HashSet<&str> = self
            .files
            .iter()
            .filter_map(|path| path.file_name().and_then(|file| file.to_str()))
            .collect();

        let listed = self
            .manifests
            .iter()
            .flat_map(|manifest| manifest.files())
            .filter(|name| Role::from_file_name(name).is_some());

        for name in listed {
            if !present.contains(name) {
                return Err(Error::Missing {
                    name: name.to_owned(),
                });
            }
        }

        Ok(())
    }

    fn into_prepared<F>(
        self,
        image: &Path,
        options: &PrepareOptions,
        cancel: &AtomicBool,
        progress: F,
    ) -> Result<Prepared, Error>
    where
        F: FnMut(Progress),
    {
        let artifacts = self.detect_artifacts()?;
        if artifacts.is_empty() {
            return Err(Error::NoArtifacts {
                path: image.to_path_buf(),
            });
        }

        let verified = self.verify_artifacts(&artifacts, options, cancel, progress)?;

        Ok(Prepared {
            artifacts,
            verified,
        })
    }

    fn detect_artifacts(&self) -> Result<Vec<Artifact>, Error> {
        let mut artifacts = Vec::new();
        for path in &self.files {
            let role = path
                .file_name()
                .and_then(|name| name.to_str())
                .and_then(Role::from_file_name);

            let Some(role) = role else {
                continue;
            };

            let metadata = crate::fsx::metadata(path)?;
            if metadata.is_file() {
                artifacts.push(Artifact {
                    path: path.clone(),
                    role,
                    size: metadata.len(),
                });
            }
        }
        artifacts.sort_by(|left, right| (left.role, &left.path).cmp(&(right.role, &right.path)));
        Ok(artifacts)
    }

    /// Returns `true` if every artifact was verified, or `false` when
    /// [`PrepareOptions::skip_verify`] is set.
    fn verify_artifacts<F>(
        &self,
        artifacts: &[Artifact],
        options: &PrepareOptions,
        cancel: &AtomicBool,
        mut progress: F,
    ) -> Result<bool, Error>
    where
        F: FnMut(Progress),
    {
        if options.skip_verify {
            return Ok(false);
        }

        if cancel.load(Ordering::Acquire) {
            return Err(crate::checksum::Error::Cancelled.into());
        }

        let mut targets = Vec::with_capacity(artifacts.len());
        let mut total = 0u64;
        for artifact in artifacts {
            let expected =
                checksum::find_digest(&self.manifests, &artifact.path).ok_or_else(|| {
                    Error::Unverified {
                        path: artifact.path.clone(),
                    }
                })?;
            total += artifact.size;
            targets.push((artifact, expected));
        }

        let mut done = 0u64;
        for (artifact, expected) in targets {
            if cancel.load(Ordering::Acquire) {
                return Err(crate::checksum::Error::Cancelled.into());
            }
            let base = done;
            checksum::verify_digest(&artifact.path, expected, cancel, |amount| {
                progress(Progress {
                    phase: Phase::Verify,
                    amount: Amount::new(base + amount.done, Some(total)),
                });
            })?;
            done += artifact.size;
        }

        Ok(true)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::Role;
    use crate::testutils::{Workspace, manifest, sha256, tar_xz};

    #[tokio::test(flavor = "current_thread")]
    async fn unpacks_and_verifies_an_archive() {
        let root = Workspace::new("deepin-ports-flash", "verified");
        let image = b"the root filesystem";
        let manifest = manifest(&[("deepin-k1-riscv64-25-desktop-installer.root.ext4", image)]);

        let archive = tar_xz(
            &root,
            &[
                ("deepin-k1-riscv64-25-desktop-installer.root.ext4", image),
                (
                    "deepin-k1-riscv64-25-desktop-installer.sha256sum",
                    &manifest,
                ),
            ],
        );

        let destination = root.join("image");
        let options = PrepareOptions::default();

        let prepared = prepare(&archive, &options, |_| {}).await.unwrap();

        assert!(prepared.verified);

        let artifact = prepared
            .artifacts
            .iter()
            .find(|artifact| artifact.role == Role::Root)
            .unwrap();
        assert_eq!(artifact.path.parent().unwrap(), destination);
        assert_eq!(artifact.size, image.len() as u64);
        assert!(artifact.path.is_file());
    }

    #[tokio::test(flavor = "current_thread")]
    async fn reuses_an_existing_extraction() {
        let root = Workspace::new("deepin-ports-flash", "reused");
        let image = b"the root filesystem";
        let manifest = manifest(&[("image.root.ext4", image)]);
        let archive = tar_xz(
            &root,
            &[("image.root.ext4", image), ("image.sha256sum", &manifest)],
        );

        let first = prepare(&archive, &PrepareOptions::default(), |_| {})
            .await
            .unwrap();
        std::fs::remove_file(&archive).unwrap();
        let second = prepare(&archive, &PrepareOptions::default(), |_| {})
            .await
            .unwrap();

        assert_eq!(first.artifacts, second.artifacts);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn rejects_a_mismatched_checksum() {
        let root = Workspace::new("deepin-ports-flash", "mismatch");
        let image = b"corrupted";
        let manifest = manifest(&[("image.root.ext4", b"expected")]);
        let archive = tar_xz(
            &root,
            &[("image.root.ext4", image), ("image.sha256sum", &manifest)],
        );

        let options = PrepareOptions::default();

        assert!(matches!(
            prepare(&archive, &options, |_| {}).await,
            Err(Error::Checksum(crate::checksum::Error::Mismatch { .. }))
        ));
        assert!(!root.join("image").exists());
    }

    #[tokio::test(flavor = "current_thread")]
    async fn requires_a_checksum_by_default() {
        let root = Workspace::new("deepin-ports-flash", "unverified");
        let archive = tar_xz(&root, &[("image.root.ext4", b"payload")]);

        assert!(matches!(
            prepare(&archive, &PrepareOptions::default(), |_| {}).await,
            Err(Error::Unverified { .. })
        ));
        assert!(root.join("image").is_dir());

        let skipped = PrepareOptions {
            skip_verify: true,
            ..PrepareOptions::default()
        };
        let prepared = prepare(&archive, &skipped, |_| {}).await.unwrap();

        assert!(!prepared.verified);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn skips_a_mismatched_checksum_when_asked() {
        let root = Workspace::new("deepin-ports-flash", "skip-mismatch");
        let image = b"corrupted";
        let manifest = manifest(&[("image.root.ext4", b"expected")]);
        let archive = tar_xz(
            &root,
            &[("image.root.ext4", image), ("image.sha256sum", &manifest)],
        );

        let skipped = PrepareOptions {
            skip_verify: true,
            ..PrepareOptions::default()
        };
        let prepared = prepare(&archive, &skipped, |_| {}).await.unwrap();

        assert!(!prepared.verified);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn rejects_a_manifest_listing_a_missing_artifact() {
        let root = Workspace::new("deepin-ports-flash", "missing");
        let manifest = manifest(&[("image.root.ext4", b"the root filesystem")]);
        let archive = tar_xz(&root, &[("image.sha256sum", &manifest)]);

        assert!(matches!(
            prepare(&archive, &PrepareOptions::default(), |_| {}).await,
            Err(Error::Missing { name }) if name == "image.root.ext4"
        ));
        assert!(!root.join("image").exists());
    }

    #[tokio::test(flavor = "current_thread")]
    async fn uses_plain_images_in_place() {
        let root = Workspace::new("deepin-ports-flash", "plain");
        let image = root.join("deepin-k1-riscv64-25-desktop-installer.img");
        std::fs::write(&image, b"whole disk").unwrap();
        std::fs::write(
            root.join("deepin-k1-riscv64-25-desktop-installer.img.sha256sum"),
            format!(
                "{}  deepin-k1-riscv64-25-desktop-installer.img\n",
                sha256(b"whole disk")
            ),
        )
        .unwrap();

        let prepared = prepare(&image, &PrepareOptions::default(), |_| {})
            .await
            .unwrap();

        assert_eq!(prepared.artifacts.len(), 1);
        assert_eq!(prepared.artifacts[0].path.parent().unwrap(), &*root);
        assert_eq!(prepared.artifacts[0].role, Role::Disk);
        assert!(prepared.verified);
    }

    #[tokio::test(flavor = "current_thread")]
    async fn cancels_on_future_drop_without_leaving_partial_dir() {
        let root = Workspace::new("deepin-ports-flash", "cancel");
        let image = vec![0x33u8; 16 * 1024 * 1024];
        let manifest = manifest(&[("image.root.ext4", &image)]);
        let archive = tar_xz(
            &root,
            &[("image.root.ext4", &image), ("image.sha256sum", &manifest)],
        );

        let options = PrepareOptions::default();
        let notify = tokio::sync::Notify::new();
        let cancelled = tokio::select! {
            biased;
            _ = notify.notified() => true,
            _ = prepare(&archive, &options, |progress| {
                if progress.phase == Phase::Extract {
                    notify.notify_one();
                }
            }) => false,
        };
        assert!(cancelled);

        // Give the detached blocking worker a moment to unwind and drop `Sibling`.
        for _ in 0..100 {
            if !root.join(".image.part").exists() {
                break;
            }
            tokio::time::sleep(std::time::Duration::from_millis(10)).await;
        }
        assert!(!root.join("image").exists());
        assert!(!root.join(".image.part").exists());
    }

    #[tokio::test(flavor = "current_thread")]
    async fn removes_corrupted_extraction_dir_so_next_prepare_can_reextract() {
        let root = Workspace::new("deepin-ports-flash", "cleanup-corrupt-dir");
        let image = b"the root filesystem";
        let manifest = manifest(&[("image.root.ext4", image)]);
        let archive = tar_xz(
            &root,
            &[("image.root.ext4", image), ("image.sha256sum", &manifest)],
        );

        prepare(&archive, &PrepareOptions::default(), |_| {})
            .await
            .unwrap();
        let extracted = root.join("image/image.root.ext4");
        std::fs::write(&extracted, b"corrupted").unwrap();

        let err = prepare(&archive, &PrepareOptions::default(), |_| {})
            .await
            .unwrap_err();
        assert!(matches!(
            err,
            Error::Checksum(crate::checksum::Error::Mismatch { .. })
        ));
        assert!(!root.join("image").exists());

        let prepared = prepare(&archive, &PrepareOptions::default(), |_| {})
            .await
            .unwrap();
        assert!(prepared.verified);
        assert_eq!(std::fs::read(&extracted).unwrap(), image);
    }
}

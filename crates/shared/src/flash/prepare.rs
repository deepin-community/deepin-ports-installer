//! Unpacking and verifying a downloaded image.

use std::collections::HashSet;
use std::path::{Path, PathBuf};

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
    pub directory: PathBuf,
    pub artifacts: Vec<Artifact>,
    pub verified: bool,
}

/// Unpack (if an archive) and verify the image at `image`.
///
/// Reuses an existing extraction unless `options.force` is set.
pub fn prepare<F>(image: &Path, options: &PrepareOptions, mut progress: F) -> Result<Prepared, Error>
where
    F: FnMut(Progress),
{
    Inputs::load(image, options, &mut progress)?.into_prepared(image, options, progress)
}

struct Inputs {
    directory: PathBuf,
    files: Vec<PathBuf>,
    manifests: Vec<Manifest>,
}

impl Inputs {
    fn load<F>(image: &Path, options: &PrepareOptions, progress: &mut F) -> Result<Self, Error>
    where
        F: FnMut(Progress),
    {
        match Archive::new(image) {
            Some(archive) => Self::from_archive(&archive, options, progress),
            None => Self::in_place(image),
        }
    }

    fn from_archive<F>(
        archive: &Archive<'_>,
        options: &PrepareOptions,
        progress: &mut F,
    ) -> Result<Self, Error>
    where
        F: FnMut(Progress),
    {
        let directory = archive.extraction_dir();

        if !directory.exists() || options.force {
            archive.extract(&directory, |amount| {
                progress(Progress {
                    phase: Phase::Extract,
                    amount,
                });
            })?;
        }

        let files = crate::fsx::files_below(&directory)?;
        let manifests = Manifest::load(files.iter().cloned())?;
        let inputs = Self {
            directory,
            files,
            manifests,
        };
        inputs.require_listed()?;
        Ok(inputs)
    }

    /// The plain image itself, with whatever manifests its directory holds.
    fn in_place(image: &Path) -> Result<Self, Error> {
        let directory = crate::fsx::parent_or_current(image);

        Ok(Self {
            directory: directory.to_path_buf(),
            files: vec![image.to_path_buf()],
            manifests: Manifest::in_directory(directory)?,
        })
    }

    /// Refuse an extraction that lacks a file its manifest lists.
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

    /// Detect the artifacts among `self` and verify them.
    fn into_prepared<F>(
        self,
        image: &Path,
        options: &PrepareOptions,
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

        let verified = self.verify_artifacts(&artifacts, options, progress)?;

        Ok(Prepared {
            directory: self.directory,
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
        artifacts.sort_by(|left, right| {
            (left.role.rank(), &left.path).cmp(&(right.role.rank(), &right.path))
        });
        Ok(artifacts)
    }

    /// Check every artifact against the manifest that covers it.
    ///
    /// Returns `true` if every artifact was verified, or `false` when
    /// [`PrepareOptions::skip_verify`] is set.
    fn verify_artifacts<F>(
        &self,
        artifacts: &[Artifact],
        options: &PrepareOptions,
        mut progress: F,
    ) -> Result<bool, Error>
    where
        F: FnMut(Progress),
    {
        if options.skip_verify {
            return Ok(false);
        }

        let mut targets = Vec::with_capacity(artifacts.len());
        let mut total = 0u64;
        for artifact in artifacts {
            let expected = checksum::find_digest(&self.manifests, &artifact.path).ok_or_else(|| {
                Error::Unverified {
                    path: artifact.path.clone(),
                }
            })?;
            total += artifact.size;
            targets.push((artifact, expected));
        }

        let mut done = 0u64;
        for (artifact, expected) in targets {
            let base = done;
            checksum::verify_digest(&artifact.path, expected, |amount| {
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
    use crate::flash::Role;
    use crate::test_fixtures::{manifest, sha256, tar_xz};
    use crate::testutils::Workspace;

    #[test]
    fn unpacks_and_verifies_an_archive() {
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

        let prepared = prepare(&archive, &options, |_| {}).unwrap();

        assert_eq!(prepared.directory, destination);
        assert!(prepared.verified);

        let artifact = prepared
            .artifacts
            .iter()
            .find(|artifact| artifact.role == Role::Root)
            .unwrap();
        assert_eq!(artifact.size, image.len() as u64);
        assert!(artifact.path.is_file());
    }

    #[test]
    fn reuses_an_existing_extraction() {
        let root = Workspace::new("deepin-ports-flash", "reused");
        let image = b"the root filesystem";
        let manifest = manifest(&[("image.root.ext4", image)]);
        let archive = tar_xz(
            &root,
            &[("image.root.ext4", image), ("image.sha256sum", &manifest)],
        );

        let first = prepare(&archive, &PrepareOptions::default(), |_| {}).unwrap();
        std::fs::remove_file(&archive).unwrap();
        let second = prepare(&archive, &PrepareOptions::default(), |_| {}).unwrap();

        assert_eq!(first.artifacts, second.artifacts);
    }

    #[test]
    fn rejects_a_mismatched_checksum() {
        let root = Workspace::new("deepin-ports-flash", "mismatch");
        let image = b"corrupted";
        let manifest = manifest(&[("image.root.ext4", b"expected")]);
        let archive = tar_xz(
            &root,
            &[("image.root.ext4", image), ("image.sha256sum", &manifest)],
        );

        let options = PrepareOptions::default();

        assert!(matches!(
            prepare(&archive, &options, |_| {}),
            Err(Error::Checksum(crate::checksum::Error::Mismatch { .. }))
        ));
    }

    #[test]
    fn requires_a_checksum_by_default() {
        let root = Workspace::new("deepin-ports-flash", "unverified");
        let archive = tar_xz(&root, &[("image.root.ext4", b"payload")]);

        assert!(matches!(
            prepare(&archive, &PrepareOptions::default(), |_| {}),
            Err(Error::Unverified { .. })
        ));

        let skipped = PrepareOptions {
            skip_verify: true,
            ..PrepareOptions::default()
        };
        let prepared = prepare(&archive, &skipped, |_| {}).unwrap();

        assert!(!prepared.verified);
    }

    #[test]
    fn skips_a_mismatched_checksum_when_asked() {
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
        let prepared = prepare(&archive, &skipped, |_| {}).unwrap();

        assert!(!prepared.verified);
    }

    #[test]
    fn rejects_a_manifest_listing_a_missing_artifact() {
        let root = Workspace::new("deepin-ports-flash", "missing");
        let manifest = manifest(&[("image.root.ext4", b"the root filesystem")]);
        let archive = tar_xz(&root, &[("image.sha256sum", &manifest)]);

        assert!(matches!(
            prepare(&archive, &PrepareOptions::default(), |_| {}),
            Err(Error::Missing { name }) if name == "image.root.ext4"
        ));
    }

    #[test]
    fn uses_plain_images_in_place() {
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

        let prepared = prepare(&image, &PrepareOptions::default(), |_| {}).unwrap();

        assert_eq!(prepared.directory, &*root);
        assert_eq!(prepared.artifacts.len(), 1);
        assert_eq!(prepared.artifacts[0].role, Role::Disk);
        assert!(prepared.verified);
    }
}

//! Validating flash inputs, turning prepared artifacts into the job the privileged helper runs, and executing it.

use std::path::{Path, PathBuf};

use crate::Amount;
use crate::catalog::{Artifact, FlashVia, Role, SectorSize};
use crate::flash::{Error, Phase, Prepared, Progress, Source};
use crate::sidecar::{Client, FlashPlan, FlashUpdate};

/// Flash plan inputs that are available before the image is prepared.
#[derive(Debug, Clone, Copy)]
pub struct PlanRequest<'a> {
    pub source: Option<&'a Source>,
    pub files: &'a [(Role, PathBuf)],
    pub via: Option<FlashVia>,
    pub target: &'a Path,
    pub sector_size: Option<SectorSize>,
}

/// Validated plan inputs that do not depend on prepared image artifacts.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Preconditions {
    via: ViaPrecondition,
    extras: Vec<Artifact>,
    image_files: Vec<Artifact>,
    target: PathBuf,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ViaPrecondition {
    Known {
        via: FlashVia,
        sector_size: SectorSize,
    },
    Inferred {
        requested_sector_size: Option<SectorSize>,
    },
}

impl PlanRequest<'_> {
    pub fn validate_preconditions(&self) -> Result<Preconditions, Error> {
        let (extras, image_files) = self.check_files()?;
        if self.source.is_some() && !image_files.is_empty() {
            return Err(Error::ConflictingImageSource);
        }

        let known_via = self.known_via(&image_files)?;
        let via = match known_via {
            Some(via) => ViaPrecondition::Known {
                via,
                sector_size: resolve_sector_size(via, self.sector_size)?,
            },
            None => ViaPrecondition::Inferred {
                requested_sector_size: self.sector_size,
            },
        };

        if let Some(via) = known_via {
            validate_extras_for_via(via, &extras)?;
            validate_image_files_for_via(via, &image_files, self.source.is_none())?;
        }

        Ok(Preconditions {
            via,
            extras,
            image_files,
            target: self.target.to_path_buf(),
        })
    }

    fn known_via(&self, image_files: &[Artifact]) -> Result<Option<FlashVia>, Error> {
        let (soc, allowed) = match self.source {
            Some(Source::Remote(remote)) => (
                Some(remote.image.device.as_str()),
                remote.flash_via.as_slice(),
            ),
            Some(Source::Local { .. }) | None => (None, &[][..]),
        };

        if let Some(via) = self.via {
            if !allowed.is_empty() && !allowed.contains(&via) {
                return Err(Error::UnsupportedFlashVia {
                    via,
                    soc: soc.unwrap_or_default().to_owned(),
                });
            }
            return Ok(Some(via));
        }

        if let Some(&via) = allowed.first() {
            return Ok(Some(via));
        }

        if !image_files.is_empty() {
            return infer_via_from_artifacts(image_files).map(Some);
        }

        if self.source.is_none() {
            return Err(Error::MissingFlashVia);
        }

        Ok(None)
    }

    fn check_files(&self) -> Result<(Vec<Artifact>, Vec<Artifact>), Error> {
        let mut seen = Vec::with_capacity(self.files.len());
        let mut extras = Vec::new();
        let mut image_files = Vec::new();

        for (role, path) in self.files {
            if seen.contains(role) {
                return Err(Error::DuplicateFile { role: *role });
            }
            seen.push(*role);

            let artifact = Artifact::from_file(*role, path)?;
            if role.is_extra() {
                extras.push(artifact);
            } else {
                image_files.push(artifact);
            }
        }

        Ok((extras, image_files))
    }
}

impl Preconditions {
    pub fn via(&self) -> Option<FlashVia> {
        match self.via {
            ViaPrecondition::Known { via, .. } => Some(via),
            ViaPrecondition::Inferred { .. } => None,
        }
    }

    /// Whether a remote or local image package still needs to be prepared
    /// before building the flash plan.
    pub fn needs_prepare(&self) -> bool {
        self.image_files.is_empty() && self.via().is_none_or(FlashVia::needs_image)
    }

    pub fn has_custom_image_files(&self) -> bool {
        !self.image_files.is_empty()
    }

    /// Build the [`FlashPlan`] that writes `prepared` and the preflighted files to the target.
    ///
    /// When `via` is known, it must be allowed by the source. Otherwise it is inferred
    /// from a single whole-disk image or ISO.
    pub fn build(&self, prepared: &Prepared) -> Result<FlashPlan, Error> {
        let (via, sector_size) = match self.via {
            ViaPrecondition::Known { via, sector_size } => (via, sector_size),
            ViaPrecondition::Inferred {
                requested_sector_size,
            } => {
                let via = infer_via_from_artifacts(&prepared.artifacts)?;
                validate_extras_for_via(via, &self.extras)?;
                (via, resolve_sector_size(via, requested_sector_size)?)
            }
        };
        let artifacts = self.assemble_artifacts(via, prepared)?;

        Ok(FlashPlan {
            via,
            target: self.target.clone(),
            sector_size,
            artifacts,
        })
    }

    fn assemble_artifacts(
        &self,
        via: FlashVia,
        prepared: &Prepared,
    ) -> Result<Vec<Artifact>, Error> {
        let extra_specs = via.extras();
        let image_roles = via.image_roles();
        let mut artifacts = Vec::with_capacity(extra_specs.len() + image_roles.len());

        for spec in extra_specs {
            let found =
                Artifact::by_role(&self.extras, spec.role)
                    .cloned()
                    .ok_or(Error::MissingFile {
                        via,
                        role: spec.role,
                    })?;
            artifacts.push(found);
        }

        let explicit = !self.image_files.is_empty();
        let image_pool = if explicit {
            &self.image_files
        } else {
            &prepared.artifacts
        };
        for &role in image_roles {
            let found = Artifact::by_role(image_pool, role).cloned().ok_or({
                if explicit {
                    Error::MissingFile { via, role }
                } else {
                    Error::MissingArtifact { via, role }
                }
            })?;
            artifacts.push(found);
        }

        Ok(artifacts)
    }
}

fn infer_via_from_artifacts(artifacts: &[Artifact]) -> Result<FlashVia, Error> {
    match artifacts {
        [artifact] if artifact.role == Role::Disk => Ok(FlashVia::DdWhole),
        [artifact] if artifact.role == Role::Iso => Ok(FlashVia::IsoWrite),
        _ => Err(Error::MissingFlashVia),
    }
}

fn resolve_sector_size(via: FlashVia, requested: Option<SectorSize>) -> Result<SectorSize, Error> {
    let Some(sector_size) = requested else {
        return Ok(SectorSize::default());
    };
    if !via.supports_sector_size() {
        return Err(Error::UnsupportedSectorSize { via });
    }
    Ok(sector_size)
}

fn validate_extras_for_via(via: FlashVia, extras: &[Artifact]) -> Result<(), Error> {
    for artifact in extras {
        if !via.extras().iter().any(|spec| spec.role == artifact.role) {
            return Err(Error::UnexpectedFile {
                via,
                role: artifact.role,
            });
        }
    }
    for spec in via.extras() {
        if Artifact::by_role(extras, spec.role).is_none() {
            return Err(Error::MissingFile {
                via,
                role: spec.role,
            });
        }
    }
    Ok(())
}

fn validate_image_files_for_via(
    via: FlashVia,
    image_files: &[Artifact],
    require_all: bool,
) -> Result<(), Error> {
    for artifact in image_files {
        if !via.image_roles().contains(&artifact.role) {
            return Err(Error::UnexpectedFile {
                via,
                role: artifact.role,
            });
        }
    }
    if require_all {
        for &role in via.image_roles() {
            if Artifact::by_role(image_files, role).is_none() {
                return Err(Error::MissingFile { via, role });
            }
        }
    }
    Ok(())
}

impl FlashPlan {
    pub async fn execute<F>(&self, mut progress: F) -> Result<(), Error>
    where
        F: FnMut(Progress),
    {
        let mut client = Client::launch().await?;
        let result = client
            .flash(self, |update| {
                let report = match update {
                    FlashUpdate::Write(amount) => Progress {
                        phase: Phase::Write,
                        amount,
                    },
                    FlashUpdate::Sync => Progress {
                        phase: Phase::Sync,
                        amount: Amount::default(),
                    },
                };
                progress(report);
            })
            .await;

        let _ = client.shutdown().await;
        result.map_err(Into::into)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::{Arch, BuildDate, Image};
    use crate::flash::{RemoteSource, validate};
    use crate::testutils::Workspace;
    use std::path::PathBuf;

    trait PlanRequestTestExt {
        fn plan(&self, prepared: &Prepared) -> Result<FlashPlan, Error>;
    }

    impl PlanRequestTestExt for PlanRequest<'_> {
        fn plan(&self, prepared: &Prepared) -> Result<FlashPlan, Error> {
            self.validate_preconditions()?.build(prepared)
        }
    }

    fn remote_source(flash_via: &[FlashVia]) -> Source {
        Source::Remote(RemoteSource {
            image: Image {
                arch: Arch::Riscv,
                device: "jh7110".into(),
                variant: "25-crimson".into(),
                size: 42,
                date: BuildDate::new("20250101-000000"),
                link: "https://example.com/image.tar.xz".into(),
            },
            flash_via: flash_via.to_vec(),
        })
    }

    fn local_source() -> Source {
        Source::Local {
            path: PathBuf::from("/cache/deepin.tar.xz"),
            size: 42,
        }
    }

    fn prepared_with(roles: &[Role]) -> Prepared {
        Prepared {
            artifacts: roles
                .iter()
                .map(|&role| Artifact {
                    path: PathBuf::from(format!("/cache/jh7110/{role}.bin")),
                    role,
                    size: 42,
                })
                .collect(),
            verified: true,
        }
    }

    fn write_role_files(workspace: &Workspace, roles: &[Role]) -> Vec<(Role, PathBuf)> {
        roles
            .iter()
            .map(|&role| {
                let (name, contents): (String, Vec<u8>) = match role {
                    Role::Boot => {
                        let mut ext4 = vec![0u8; 0x43A];
                        ext4[0x438..0x43A].copy_from_slice(&[0x53, 0xEF]);
                        ("boot.ext4".to_owned(), ext4)
                    }
                    Role::Root => {
                        let mut ext4 = vec![0u8; 0x43A];
                        ext4[0x438..0x43A].copy_from_slice(&[0x53, 0xEF]);
                        ("root.ext4".to_owned(), ext4)
                    }
                    Role::Efi => {
                        let mut fat32 = vec![0u8; 0x5A];
                        fat32[0x52..0x5A].copy_from_slice(b"FAT32   ");
                        ("efi.fat32".to_owned(), fat32)
                    }
                    Role::Disk => ("disk.img".to_owned(), b"disk".to_vec()),
                    Role::Iso => {
                        let mut iso = vec![0u8; 0x8006];
                        iso[0x8000] = 0x01;
                        iso[0x8001..0x8006].copy_from_slice(b"CD001");
                        ("image.iso".to_owned(), iso)
                    }
                    Role::Idbloader => ("idbloader.img".to_owned(), b"idbloader".to_vec()),
                    Role::Opensbi => ("fw_dynamic.itb".to_owned(), vec![0xD0, 0x0D, 0xFE, 0xED, 0]),
                    other => (format!("{other}.bin"), other.as_str().as_bytes().to_vec()),
                };
                let path = workspace.join(name);
                std::fs::write(&path, contents).unwrap();
                (role, path)
            })
            .collect()
    }

    #[test]
    fn builds_the_job_from_the_device_group() {
        let source = remote_source(&[FlashVia::DdWhole]);
        let prepared = prepared_with(&[Role::Disk]);
        let built = PlanRequest {
            source: Some(&source),
            files: &[],
            via: Some(FlashVia::DdWhole),
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .plan(&prepared)
        .unwrap();

        assert_eq!(built.via, FlashVia::DdWhole);
        assert_eq!(built.target, PathBuf::from("/dev/sdb"));
        assert_eq!(built.sector_size, SectorSize::Bytes512);
        assert_eq!(built.artifacts, prepared.artifacts);
    }

    #[test]
    fn defaults_to_the_device_groups_preferred_method() {
        let source = remote_source(&[FlashVia::DdBootRoot, FlashVia::Fastboot]);
        let prepared = prepared_with(&[Role::Boot, Role::Root]);
        let built = PlanRequest {
            source: Some(&source),
            files: &[],
            via: None,
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .plan(&prepared)
        .unwrap();

        assert_eq!(built.via, FlashVia::DdBootRoot);
        assert_eq!(
            built
                .artifacts
                .iter()
                .map(|artifact| artifact.role)
                .collect::<Vec<_>>(),
            [Role::Boot, Role::Root]
        );
    }

    #[test]
    fn refuses_a_method_the_device_does_not_list() {
        let source = remote_source(&[FlashVia::DdWhole]);
        let prepared = prepared_with(&[Role::Disk]);
        let error = PlanRequest {
            source: Some(&source),
            files: &[],
            via: Some(FlashVia::Fastboot),
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .plan(&prepared)
        .unwrap_err();

        assert!(matches!(
            error,
            Error::UnsupportedFlashVia {
                via: FlashVia::Fastboot,
                soc,
            } if soc == "jh7110"
        ));
    }

    #[test]
    fn infers_the_write_method_for_local_whole_disk_and_iso() {
        let source = local_source();

        let disk_plan = PlanRequest {
            source: Some(&source),
            files: &[],
            via: None,
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .plan(&prepared_with(&[Role::Disk]))
        .unwrap();
        assert_eq!(disk_plan.via, FlashVia::DdWhole);

        let iso_plan = PlanRequest {
            source: Some(&source),
            files: &[],
            via: None,
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .plan(&prepared_with(&[Role::Iso]))
        .unwrap();
        assert_eq!(iso_plan.via, FlashVia::IsoWrite);
    }

    #[test]
    fn supports_custom_split_image_files_and_infers_disk_without_source() {
        let root = Workspace::new("deepin-ports-plan", "custom-files");
        let target = Path::new("/dev/sdb");
        let empty = Prepared::default();

        let split = write_role_files(&root, &[Role::Boot, Role::Root]);
        let pre = PlanRequest {
            source: None,
            files: &split,
            via: Some(FlashVia::DdBootRoot),
            target,
            sector_size: Some(SectorSize::Bytes4096),
        }
        .validate_preconditions()
        .unwrap();
        assert!(!pre.needs_prepare());
        let plan = pre.build(&empty).unwrap();
        assert_eq!(plan.via, FlashVia::DdBootRoot);
        assert_eq!(plan.sector_size, SectorSize::Bytes4096);
        assert_eq!(
            plan.artifacts.iter().map(|a| a.role).collect::<Vec<_>>(),
            [Role::Boot, Role::Root]
        );

        let a733 = write_role_files(&root, &[Role::Boot0, Role::Uboot, Role::Root]);
        let a733_plan = PlanRequest {
            source: None,
            files: &a733,
            via: Some(FlashVia::DdA733),
            target,
            sector_size: None,
        }
        .plan(&empty)
        .unwrap();
        assert_eq!(
            a733_plan
                .artifacts
                .iter()
                .map(|a| a.role)
                .collect::<Vec<_>>(),
            [Role::Boot0, Role::Uboot, Role::Root]
        );

        let disk = write_role_files(&root, &[Role::Disk]);
        let disk_plan = PlanRequest {
            source: None,
            files: &disk,
            via: None,
            target,
            sector_size: None,
        }
        .plan(&empty)
        .unwrap();
        assert_eq!(disk_plan.via, FlashVia::DdWhole);
        assert_eq!(disk_plan.artifacts[0].role, Role::Disk);

        // Missing root image for explicit split flashing.
        let boot_only = write_role_files(&root, &[Role::Boot]);
        assert!(matches!(
            PlanRequest {
                source: None,
                files: &boot_only,
                via: Some(FlashVia::DdBootRoot),
                target,
                sector_size: None,
            }
            .validate_preconditions(),
            Err(Error::MissingFile {
                via: FlashVia::DdBootRoot,
                role: Role::Root,
            })
        ));

        // Combining a package source with explicit image files is rejected.
        let source = local_source();
        assert!(matches!(
            PlanRequest {
                source: Some(&source),
                files: &boot_only,
                via: Some(FlashVia::DdBootRoot),
                target,
                sector_size: None,
            }
            .validate_preconditions(),
            Err(Error::ConflictingImageSource)
        ));

        // Bootloader-only with no source works and does not need preparation.
        let loader = write_role_files(&root, &[Role::Loader]);
        let loader_pre = PlanRequest {
            source: None,
            files: &loader,
            via: Some(FlashVia::RkLoader),
            target: Path::new("/dev/bus/usb/001/005"),
            sector_size: None,
        }
        .validate_preconditions()
        .unwrap();
        assert!(!loader_pre.needs_prepare());
        assert_eq!(loader_pre.build(&empty).unwrap().via, FlashVia::RkLoader);

        // No source, no files, no via -> MissingFlashVia.
        assert!(matches!(
            PlanRequest {
                source: None,
                files: &[],
                via: None,
                target,
                sector_size: None,
            }
            .validate_preconditions(),
            Err(Error::MissingFlashVia)
        ));
    }

    #[test]
    fn requires_explicit_via_when_local_artifacts_are_ambiguous() {
        let source = local_source();
        let prepared = prepared_with(&[Role::Boot, Role::Root]);

        let error = PlanRequest {
            source: Some(&source),
            files: &[],
            via: None,
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .plan(&prepared)
        .unwrap_err();
        assert!(matches!(error, Error::MissingFlashVia));

        let built = PlanRequest {
            source: Some(&source),
            files: &[],
            via: Some(FlashVia::Fastboot),
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .plan(&prepared)
        .unwrap();
        assert_eq!(built.via, FlashVia::Fastboot);
    }

    #[test]
    fn plans_extra_files_in_flash_order() {
        let root = Workspace::new("deepin-ports-plan", "extras-ok");
        let extras = write_role_files(&root, &[Role::Uboot]);
        let prepared = prepared_with(&[Role::Root, Role::Boot]);
        let source = remote_source(&[FlashVia::FastbootTh1520]);
        let pre = PlanRequest {
            source: Some(&source),
            files: &extras,
            via: None,
            target: Path::new("/dev/null"),
            sector_size: None,
        }
        .validate_preconditions()
        .unwrap();
        assert!(pre.needs_prepare());
        let built = pre.build(&prepared).unwrap();

        let roles: Vec<Role> = built
            .artifacts
            .iter()
            .map(|artifact| artifact.role)
            .collect();
        assert_eq!(roles, [Role::Uboot, Role::Boot, Role::Root]);
        assert_eq!(built.artifacts[0].size, Role::Uboot.as_str().len() as u64);
    }

    #[test]
    fn rejects_invalid_extra_and_artifact_combinations() {
        let root = Workspace::new("deepin-ports-plan", "extras-err");
        let rk_loader = remote_source(&[FlashVia::RkLoader]);
        let rk_root = remote_source(&[FlashVia::RkRoot]);
        let target = Path::new("/dev/null");
        let empty = Prepared::default();

        assert!(matches!(
            PlanRequest {
                source: Some(&rk_loader),
                files: &[],
                via: None,
                target,
                sector_size: None,
            }
            .plan(&empty),
            Err(Error::MissingFile {
                via: FlashVia::RkLoader,
                role: Role::Loader,
            })
        ));

        let rk_extras = write_role_files(&root, &[Role::Loader]);
        let boot_only = prepared_with(&[Role::Boot]);
        assert!(matches!(
            PlanRequest {
                source: Some(&rk_root),
                files: &[],
                via: None,
                target,
                sector_size: None,
            }
            .plan(&boot_only),
            Err(Error::MissingArtifact {
                via: FlashVia::RkRoot,
                role: Role::Root,
            })
        ));

        let dd_whole = remote_source(&[FlashVia::DdWhole]);
        let disk_only = prepared_with(&[Role::Disk]);
        assert!(matches!(
            PlanRequest {
                source: Some(&dd_whole),
                files: &rk_extras,
                via: None,
                target: Path::new("/dev/sdb"),
                sector_size: None,
            }
            .plan(&disk_only),
            Err(Error::UnexpectedFile {
                via: FlashVia::DdWhole,
                role: Role::Loader,
            })
        ));

        let loader_path = rk_extras[0].1.clone();
        let dup_extras = [
            (Role::Loader, loader_path.clone()),
            (Role::Loader, loader_path),
        ];
        assert!(matches!(
            PlanRequest {
                source: Some(&rk_loader),
                files: &dup_extras,
                via: None,
                target,
                sector_size: None,
            }
            .plan(&empty),
            Err(Error::DuplicateFile { role: Role::Loader })
        ));

        let dir_extras = [(Role::Loader, root.to_path_buf())];
        assert!(matches!(
            PlanRequest {
                source: Some(&rk_loader),
                files: &dir_extras,
                via: None,
                target,
                sector_size: None,
            }
            .plan(&empty),
            Err(Error::Validation(
                validate::Error::UnsupportedRoleFormat { .. }
            ))
        ));

        let dir_with_bin_name = root.join("dir-loader.bin");
        std::fs::create_dir_all(&dir_with_bin_name).unwrap();
        let dir_named_extras = [(Role::Loader, dir_with_bin_name)];
        assert!(matches!(
            PlanRequest {
                source: Some(&rk_loader),
                files: &dir_named_extras,
                via: None,
                target,
                sector_size: None,
            }
            .plan(&empty),
            Err(Error::Validation(validate::Error::NotAFile { .. }))
        ));

        let wrong_extension = root.join("loader.txt");
        std::fs::write(&wrong_extension, b"not a loader").unwrap();
        let invalid_extras = [(Role::Loader, wrong_extension.clone())];
        assert!(matches!(
            PlanRequest {
                source: Some(&rk_loader),
                files: &invalid_extras,
                via: None,
                target,
                sector_size: None,
            }
            .plan(&empty),
            Err(Error::Validation(validate::Error::UnsupportedRoleFormat {
                role: Role::Loader,
                path,
            })) if path == wrong_extension
        ));
    }

    #[test]
    fn configures_and_validates_sector_size() {
        let source = remote_source(&[FlashVia::DdBootRoot, FlashVia::Fastboot]);
        let prepared = prepared_with(&[Role::Boot, Role::Root]);
        let target = Path::new("/dev/sdb");

        let built_4k = PlanRequest {
            source: Some(&source),
            files: &[],
            via: Some(FlashVia::DdBootRoot),
            target,
            sector_size: Some(SectorSize::Bytes4096),
        }
        .plan(&prepared)
        .unwrap();
        assert_eq!(built_4k.sector_size, SectorSize::Bytes4096);

        let built_512 = PlanRequest {
            source: Some(&source),
            files: &[],
            via: Some(FlashVia::DdBootRoot),
            target,
            sector_size: Some(SectorSize::Bytes512),
        }
        .plan(&prepared)
        .unwrap();
        assert_eq!(built_512.sector_size, SectorSize::Bytes512);

        assert!(matches!(
            PlanRequest {
                source: Some(&source),
                files: &[],
                via: Some(FlashVia::Fastboot),
                target,
                sector_size: Some(SectorSize::Bytes4096),
            }
            .plan(&prepared),
            Err(Error::UnsupportedSectorSize {
                via: FlashVia::Fastboot
            })
        ));
    }
}

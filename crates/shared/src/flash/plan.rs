//! Validating flash inputs, turning prepared artifacts into the job the privileged helper runs, and executing it.

use std::path::{Path, PathBuf};

use crate::Amount;
use crate::catalog::{Artifact, FlashVia, Role, SectorSize};
use crate::flash::validate;
use crate::flash::{Error, Phase, Prepared, Progress, Source};
use crate::sidecar::{Client, FlashPlan, FlashUpdate};

/// Flash plan inputs that are available before the image is prepared.
#[derive(Debug, Clone, Copy)]
pub struct PlanRequest<'a> {
    pub source: Option<&'a Source>,
    pub extras: &'a [(Role, PathBuf)],
    pub via: Option<FlashVia>,
    pub target: &'a Path,
    pub sector_size: Option<SectorSize>,
}

/// Validated plan inputs that do not depend on prepared image artifacts.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Preconditions {
    via: ViaPrecondition,
    extras: Vec<Artifact>,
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
        let known_via = self.known_via()?;
        let via = match known_via {
            Some(via) => ViaPrecondition::Known {
                via,
                sector_size: resolve_sector_size(via, self.sector_size)?,
            },
            None => ViaPrecondition::Inferred {
                requested_sector_size: self.sector_size,
            },
        };
        let extras = self.check_extra_files()?;
        if let Some(via) = known_via {
            validate_extras_for_via(via, &extras)?;
        }

        Ok(Preconditions {
            via,
            extras,
            target: self.target.to_path_buf(),
        })
    }

    fn known_via(&self) -> Result<Option<FlashVia>, Error> {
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

        Ok(allowed.first().copied())
    }

    fn check_extra_files(&self) -> Result<Vec<Artifact>, Error> {
        let mut resolved = Vec::with_capacity(self.extras.len());

        for (role, path) in self.extras {
            if resolved
                .iter()
                .any(|artifact: &Artifact| artifact.role == *role)
            {
                return Err(Error::DuplicateExtra { role: *role });
            }

            resolved.push(validate::selection::extra_artifact(*role, path)?);
        }

        Ok(resolved)
    }
}

impl Preconditions {
    pub fn via(&self) -> Option<FlashVia> {
        match self.via {
            ViaPrecondition::Known { via, .. } => Some(via),
            ViaPrecondition::Inferred { .. } => None,
        }
    }

    /// Build the [`FlashPlan`] that writes `prepared` and the preflighted extras to the target.
    ///
    /// When `via` is known, it must be allowed by the source. Otherwise it is inferred
    /// from a single whole-disk image or ISO.
    pub fn build(&self, prepared: &Prepared) -> Result<FlashPlan, Error> {
        let (via, sector_size) = match self.via {
            ViaPrecondition::Known { via, sector_size } => (via, sector_size),
            ViaPrecondition::Inferred {
                requested_sector_size,
            } => {
                let via = infer_via(prepared)?;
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
                    .ok_or(Error::MissingExtra {
                        via,
                        role: spec.role,
                    })?;
            artifacts.push(found);
        }

        for &role in image_roles {
            let found = Artifact::by_role(&prepared.artifacts, role)
                .cloned()
                .ok_or(Error::MissingArtifact { via, role })?;
            artifacts.push(found);
        }

        Ok(artifacts)
    }
}

fn infer_via(prepared: &Prepared) -> Result<FlashVia, Error> {
    match prepared.artifacts.as_slice() {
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
            return Err(Error::UnexpectedExtra {
                via,
                role: artifact.role,
            });
        }
    }
    for spec in via.extras() {
        if Artifact::by_role(extras, spec.role).is_none() {
            return Err(Error::MissingExtra {
                via,
                role: spec.role,
            });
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
    use crate::flash::RemoteSource;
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
                link: "https://example.com/image.img".into(),
            },
            flash_via: flash_via.to_vec(),
        })
    }

    fn local_source() -> Source {
        Source::Local {
            path: PathBuf::from("/cache/deepin.img"),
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

    fn write_extras(workspace: &Workspace, roles: &[Role]) -> Vec<(Role, PathBuf)> {
        roles
            .iter()
            .map(|&role| {
                let path = workspace.join(format!("{role}.bin"));
                std::fs::write(&path, role.as_str().as_bytes()).unwrap();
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
            extras: &[],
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
            extras: &[],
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
            extras: &[],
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
            extras: &[],
            via: None,
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .plan(&prepared_with(&[Role::Disk]))
        .unwrap();
        assert_eq!(disk_plan.via, FlashVia::DdWhole);

        let iso_plan = PlanRequest {
            source: Some(&source),
            extras: &[],
            via: None,
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .plan(&prepared_with(&[Role::Iso]))
        .unwrap();
        assert_eq!(iso_plan.via, FlashVia::IsoWrite);
    }

    #[test]
    fn requires_explicit_via_when_local_artifacts_are_ambiguous() {
        let source = local_source();
        let prepared = prepared_with(&[Role::Boot, Role::Root]);

        let error = PlanRequest {
            source: Some(&source),
            extras: &[],
            via: None,
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .plan(&prepared)
        .unwrap_err();
        assert!(matches!(error, Error::MissingFlashVia));

        let built = PlanRequest {
            source: Some(&source),
            extras: &[],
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
        let extras = write_extras(&root, &[Role::Uboot]);
        let prepared = prepared_with(&[Role::Root, Role::Boot]);
        let source = remote_source(&[FlashVia::FastbootTh1520]);
        let built = PlanRequest {
            source: Some(&source),
            extras: &extras,
            via: None,
            target: Path::new("/dev/null"),
            sector_size: None,
        }
        .plan(&prepared)
        .unwrap();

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
                extras: &[],
                via: None,
                target,
                sector_size: None,
            }
            .plan(&empty),
            Err(Error::MissingExtra {
                via: FlashVia::RkLoader,
                role: Role::Loader,
            })
        ));

        let rk_extras = write_extras(&root, &[Role::Loader]);
        let boot_only = prepared_with(&[Role::Boot]);
        assert!(matches!(
            PlanRequest {
                source: Some(&rk_root),
                extras: &[],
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
                extras: &rk_extras,
                via: None,
                target: Path::new("/dev/sdb"),
                sector_size: None,
            }
            .plan(&disk_only),
            Err(Error::UnexpectedExtra {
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
                extras: &dup_extras,
                via: None,
                target,
                sector_size: None,
            }
            .plan(&empty),
            Err(Error::DuplicateExtra { role: Role::Loader })
        ));

        let dir_extras = [(Role::Loader, root.to_path_buf())];
        assert!(matches!(
            PlanRequest {
                source: Some(&rk_loader),
                extras: &dir_extras,
                via: None,
                target,
                sector_size: None,
            }
            .plan(&empty),
            Err(Error::Validation(
                validate::Error::UnsupportedExtraFormat { .. }
            ))
        ));

        let dir_with_bin_name = root.join("dir-loader.bin");
        std::fs::create_dir_all(&dir_with_bin_name).unwrap();
        let dir_named_extras = [(Role::Loader, dir_with_bin_name)];
        assert!(matches!(
            PlanRequest {
                source: Some(&rk_loader),
                extras: &dir_named_extras,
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
                extras: &invalid_extras,
                via: None,
                target,
                sector_size: None,
            }
            .plan(&empty),
            Err(Error::Validation(validate::Error::UnsupportedExtraFormat {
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
            extras: &[],
            via: Some(FlashVia::DdBootRoot),
            target,
            sector_size: Some(SectorSize::Bytes4096),
        }
        .plan(&prepared)
        .unwrap();
        assert_eq!(built_4k.sector_size, SectorSize::Bytes4096);

        let built_512 = PlanRequest {
            source: Some(&source),
            extras: &[],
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
                extras: &[],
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

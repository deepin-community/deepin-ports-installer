//! Turning prepared artifacts into the job the privileged helper runs, and executing it.

use std::path::{Path, PathBuf};

use crate::Amount;
use crate::catalog::{Artifact, FlashVia, Role};
use crate::flash::{Error, Phase, Prepared, Progress, Source};
use crate::sidecar_client::{Client, LaunchOptions};
use crate::sidecar_protocol::{FlashPlan, FlashUpdate, SectorSize};

/// Inputs required to build a [`FlashPlan`].
#[derive(Debug, Clone, Copy)]
pub struct PlanRequest<'a> {
    pub source: &'a Source,
    pub prepared: &'a Prepared,
    pub extras: &'a [(Role, PathBuf)],
    pub via: Option<FlashVia>,
    pub target: &'a Path,
    pub sector_size: Option<SectorSize>,
}

impl PlanRequest<'_> {
    /// Build the [`FlashPlan`] that writes `self.prepared` and `self.extras` to `self.target`.
    ///
    /// When `via` is provided and `source` lists allowed `flash_via` methods, `via`
    /// must be one of them. Otherwise, `via` defaults to the first listed method,
    /// or is inferred from a single whole-disk image or ISO.
    ///
    /// When `sector_size` is provided, `via` must be a GPT-partitioned `dd-*` method.
    pub fn build(&self) -> Result<FlashPlan, Error> {
        let via = self.select_via()?;
        let sector_size = self.resolve_sector_size(via)?;
        let extra_artifacts = self.resolve_extras(via)?;
        let artifacts = self.assemble_artifacts(via, &extra_artifacts)?;

        Ok(FlashPlan {
            via,
            target: self.target.to_path_buf(),
            sector_size,
            artifacts,
        })
    }

    fn select_via(&self) -> Result<FlashVia, Error> {
        let (soc, allowed) = match self.source {
            Source::Remote(remote) => (
                Some(remote.image.device.as_str()),
                remote.flash_via.as_slice(),
            ),
            Source::Local { .. } => (None, &[][..]),
        };

        if let Some(via) = self.via {
            if !allowed.is_empty() && !allowed.contains(&via) {
                return Err(Error::UnsupportedFlashVia {
                    via,
                    soc: soc.unwrap_or_default().to_owned(),
                });
            }
            return Ok(via);
        }

        if let Some(&via) = allowed.first() {
            return Ok(via);
        }

        match self.prepared.artifacts.as_slice() {
            [artifact] if artifact.role == Role::Disk => Ok(FlashVia::DdWhole),
            [artifact] if artifact.role == Role::Iso => Ok(FlashVia::IsoWrite),
            _ => Err(Error::MissingFlashVia),
        }
    }

    fn resolve_sector_size(&self, via: FlashVia) -> Result<SectorSize, Error> {
        let Some(sector_size) = self.sector_size else {
            return Ok(SectorSize::default());
        };

        if !via.supports_sector_size() {
            return Err(Error::UnsupportedSectorSize { via });
        }

        Ok(sector_size)
    }

    fn resolve_extras(&self, via: FlashVia) -> Result<Vec<Artifact>, Error> {
        let required = via.required_roles();
        let mut resolved = Vec::with_capacity(self.extras.len());

        for (role, path) in self.extras {
            if resolved
                .iter()
                .any(|artifact: &Artifact| artifact.role == *role)
            {
                return Err(Error::DuplicateExtra { role: *role });
            }
            if !required.contains(role) {
                return Err(Error::UnexpectedExtra { via, role: *role });
            }

            let metadata = crate::fsx::metadata(path)?;
            if !metadata.is_file() {
                return Err(Error::NotAFile { path: path.clone() });
            }

            resolved.push(Artifact {
                path: path.clone(),
                role: *role,
                size: metadata.len(),
            });
        }

        Ok(resolved)
    }

    fn assemble_artifacts(&self, via: FlashVia, extras: &[Artifact]) -> Result<Vec<Artifact>, Error> {
        let required = via.required_roles();
        let mut artifacts = Vec::with_capacity(required.len());

        for &role in required {
            let found = extras
                .iter()
                .chain(self.prepared.artifacts.iter())
                .find(|artifact| artifact.role == role)
                .cloned();

            match found {
                Some(artifact) => artifacts.push(artifact),
                None if role.is_extra() => return Err(Error::MissingExtra { via, role }),
                None => return Err(Error::MissingArtifact { via, role }),
            }
        }

        Ok(artifacts)
    }
}

impl FlashPlan {
    /// Launch the privileged sidecar and execute this plan, reporting write and sync progress.
    pub fn execute<F>(&self, mut progress: F) -> Result<(), Error>
    where
        F: FnMut(Progress),
    {
        let mut client = Client::launch(LaunchOptions::default())?;
        let result = client.flash(self, |update| {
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
        });
        let _ = client.shutdown();
        result.map_err(Into::into)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::{Arch, Image};
    use crate::flash::RemoteSource;
    use crate::testutils::Workspace;
    use std::path::PathBuf;

    fn remote_source(flash_via: &[FlashVia]) -> Source {
        Source::Remote(RemoteSource {
            image: Image {
                arch: Arch::Riscv,
                device: "jh7110".into(),
                variant: "25-crimson".into(),
                size: 42,
                date: "20250101-000000".into(),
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
            directory: PathBuf::from("/cache/jh7110"),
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
            source: &source,
            prepared: &prepared,
            extras: &[],
            via: Some(FlashVia::DdWhole),
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .build()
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
            source: &source,
            prepared: &prepared,
            extras: &[],
            via: None,
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .build()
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
            source: &source,
            prepared: &prepared,
            extras: &[],
            via: Some(FlashVia::Fastboot),
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .build()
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
            source: &source,
            prepared: &prepared_with(&[Role::Disk]),
            extras: &[],
            via: None,
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .build()
        .unwrap();
        assert_eq!(disk_plan.via, FlashVia::DdWhole);

        let iso_plan = PlanRequest {
            source: &source,
            prepared: &prepared_with(&[Role::Iso]),
            extras: &[],
            via: None,
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .build()
        .unwrap();
        assert_eq!(iso_plan.via, FlashVia::IsoWrite);
    }

    #[test]
    fn requires_explicit_via_when_local_artifacts_are_ambiguous() {
        let source = local_source();
        let prepared = prepared_with(&[Role::Boot, Role::Root]);

        let error = PlanRequest {
            source: &source,
            prepared: &prepared,
            extras: &[],
            via: None,
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .build()
        .unwrap_err();
        assert!(matches!(error, Error::MissingFlashVia));

        let built = PlanRequest {
            source: &source,
            prepared: &prepared,
            extras: &[],
            via: Some(FlashVia::Fastboot),
            target: Path::new("/dev/sdb"),
            sector_size: None,
        }
        .build()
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
            source: &source,
            prepared: &prepared,
            extras: &extras,
            via: None,
            target: Path::new("/dev/null"),
            sector_size: None,
        }
        .build()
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
                source: &rk_loader,
                prepared: &empty,
                extras: &[],
                via: None,
                target,
                sector_size: None,
            }
            .build(),
            Err(Error::MissingExtra {
                via: FlashVia::RkLoader,
                role: Role::Loader,
            })
        ));

        let rk_extras = write_extras(&root, &[Role::Loader]);
        let boot_only = prepared_with(&[Role::Boot]);
        assert!(matches!(
            PlanRequest {
                source: &rk_root,
                prepared: &boot_only,
                extras: &[],
                via: None,
                target,
                sector_size: None,
            }
            .build(),
            Err(Error::MissingArtifact {
                via: FlashVia::RkRoot,
                role: Role::Root,
            })
        ));

        let dd_whole = remote_source(&[FlashVia::DdWhole]);
        let disk_only = prepared_with(&[Role::Disk]);
        assert!(matches!(
            PlanRequest {
                source: &dd_whole,
                prepared: &disk_only,
                extras: &rk_extras,
                via: None,
                target: Path::new("/dev/sdb"),
                sector_size: None,
            }
            .build(),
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
                source: &rk_loader,
                prepared: &empty,
                extras: &dup_extras,
                via: None,
                target,
                sector_size: None,
            }
            .build(),
            Err(Error::DuplicateExtra { role: Role::Loader })
        ));

        let dir_extras = [(Role::Loader, root.to_path_buf())];
        assert!(matches!(
            PlanRequest {
                source: &rk_loader,
                prepared: &empty,
                extras: &dir_extras,
                via: None,
                target,
                sector_size: None,
            }
            .build(),
            Err(Error::NotAFile { .. })
        ));
    }

    #[test]
    fn configures_and_validates_sector_size() {
        let source = remote_source(&[FlashVia::DdBootRoot, FlashVia::Fastboot]);
        let prepared = prepared_with(&[Role::Boot, Role::Root]);
        let target = Path::new("/dev/sdb");

        let built_4k = PlanRequest {
            source: &source,
            prepared: &prepared,
            extras: &[],
            via: Some(FlashVia::DdBootRoot),
            target,
            sector_size: Some(SectorSize::Bytes4096),
        }
        .build()
        .unwrap();
        assert_eq!(built_4k.sector_size, SectorSize::Bytes4096);

        let built_512 = PlanRequest {
            source: &source,
            prepared: &prepared,
            extras: &[],
            via: Some(FlashVia::DdBootRoot),
            target,
            sector_size: Some(SectorSize::Bytes512),
        }
        .build()
        .unwrap();
        assert_eq!(built_512.sector_size, SectorSize::Bytes512);

        assert!(matches!(
            PlanRequest {
                source: &source,
                prepared: &prepared,
                extras: &[],
                via: Some(FlashVia::Fastboot),
                target,
                sector_size: Some(SectorSize::Bytes4096),
            }
            .build(),
            Err(Error::UnsupportedSectorSize {
                via: FlashVia::Fastboot
            })
        ));
    }
}

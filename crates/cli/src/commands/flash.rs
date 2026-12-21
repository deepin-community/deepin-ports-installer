use std::path::{Path, PathBuf};
use std::str::FromStr;

use anyhow::{Context, Result, bail, ensure};
use clap::Args;
use humansize::{BINARY, format_size};
use shared::archive::Archive;
use shared::catalog::{FlashVia, ImageFilter, Role};
use shared::flash::{self, FlashPlan, PlanRequest, PrepareOptions, Prepared, SectorSize, Source};

use crate::cli::ImageFilterArgs;
use crate::commands::manifest;
use crate::{render, signal};

#[derive(Debug, Args)]
pub struct FlashArgs {
    /// Device model (e.g. visionfive-2) or a local image or archive
    ///
    /// A value containing a path separator, or naming an existing file, is
    /// treated as a local image; anything else is resolved as a device model.
    #[arg(value_name = "SOURCE")]
    pub source: String,

    /// Target device to write to (e.g. /dev/sdX, /dev/mmcblk0, or /dev/bus/usb/001/004)
    #[arg(value_name = "TARGET")]
    pub target: PathBuf,

    #[command(flatten)]
    pub filters: ImageFilterArgs,

    /// Write method to use (defaults to the device's preferred method or artifact type)
    #[arg(long, value_enum)]
    pub via: Option<FlashVia>,

    /// GPT logical sector size in bytes (512 or 4096; default: 512)
    #[arg(long, value_name = "BYTES")]
    pub sector_size: Option<SectorSize>,

    /// Align GPT partitions to 4 KiB sectors (equivalent to --sector-size 4096)
    #[arg(long = "4k", conflicts_with = "sector_size")]
    pub align_4k: bool,

    /// Extra file required by the write method (repeatable, e.g. --extra uboot=/path/to/u-boot.bin)
    #[arg(long = "extra", value_name = "ROLE=PATH", value_parser = parse_extra)]
    pub extras: Vec<(Role, PathBuf)>,

    /// Unpack the archive again even when an extraction is cached
    #[arg(short, long)]
    pub force: bool,

    /// Skip checksum verification and take the image as it is (e.g. an ISO)
    #[arg(long)]
    pub skip_verify: bool,

    /// Refresh the cached remote image manifest before resolving a device model
    #[arg(long)]
    pub refresh: bool,

    /// Print the resolved source, target and extraction directory without preparing anything
    #[arg(short = 'n', long)]
    pub dry_run: bool,
}

fn plan_error(error: flash::Error) -> anyhow::Error {
    match error {
        flash::Error::MissingFlashVia => anyhow::anyhow!(
            "cannot infer write method from the prepared artifacts; specify `--via`"
        ),
        flash::Error::MissingExtra { via, role } => {
            anyhow::anyhow!("`{via}` requires extra `{role}` file; pass `--extra {role}=<PATH>`")
        }
        flash::Error::UnsupportedSectorSize { via } => anyhow::anyhow!(
            "`{via}` does not use GPT partitioning, so `--sector-size` is not supported"
        ),
        error => anyhow::Error::new(error).context("failed to plan the flash job"),
    }
}

impl FlashArgs {
    fn requested_sector_size(&self) -> Option<SectorSize> {
        if self.align_4k {
            Some(SectorSize::Bytes4096)
        } else {
            self.sector_size
        }
    }

    async fn prepare_image(&self, downloaded: &Path, quiet: bool) -> Result<Prepared> {
        ensure!(
            downloaded.is_file(),
            "{} has not been downloaded yet; run `deepin-ports-installer-cli download {}` first",
            downloaded.display(),
            self.source
        );

        let options = PrepareOptions {
            force: self.force,
            skip_verify: self.skip_verify,
        };

        log::info!("preparing {}", downloaded.display());

        let mut bar = render::PhaseBar::new(quiet);
        let prepared = flash::prepare(downloaded, &options, |progress| {
            bar.update_flash(&progress);
        })
        .await;
        bar.finish_and_clear();

        let prepared = match prepared {
            Ok(prepared) => prepared,
            Err(flash::Error::Unverified { path }) => bail!(
                "`{}` is not covered by any checksum manifest; pass `--skip-verify` to accept it",
                path.display()
            ),
            Err(error) => return Err(error).context("failed to prepare the image"),
        };

        print_prepared(&prepared);
        Ok(prepared)
    }
}

fn parse_extra(spec: &str) -> std::result::Result<(Role, PathBuf), String> {
    let (role, path) = spec
        .split_once('=')
        .ok_or_else(|| format!("invalid `--extra` value `{spec}`; expected `ROLE=PATH`"))?;

    if path.is_empty() {
        return Err(format!(
            "invalid `--extra` value `{spec}`; missing file path after `=`"
        ));
    }

    let role = Role::from_str(role.trim()).map_err(|err| err.to_string())?;
    if !role.is_extra() {
        let valid = Role::extras()
            .map(Role::as_str)
            .collect::<Vec<_>>()
            .join(", ");
        return Err(format!(
            "`{role}` is not a user-supplied extra role; expected one of {valid}"
        ));
    }

    Ok((role, PathBuf::from(path)))
}

pub fn run(args: FlashArgs, quiet: bool) -> Result<()> {
    let filter = ImageFilter::from(&args.filters);
    let source = if Source::is_local_path(&args.source) {
        if args.refresh {
            bail!("`--refresh` only applies when the source is a device model");
        }
        Source::resolve_local(PathBuf::from(&args.source), &filter)
            .context("failed to resolve the flash source")?
    } else {
        let index = manifest::load(args.refresh)?;
        Source::resolve(&index, &args.source, &filter)
            .context("failed to resolve the flash source")?
    };
    let downloaded = source
        .cache_path()
        .context("failed to resolve the download destination")?;

    print_source(&source, &downloaded);
    println!("target: {}", args.target.display());

    let needs_image = args.via.is_none_or(FlashVia::needs_image);
    let requested_sector_size = args.requested_sector_size();

    if args.dry_run {
        print_preparation(&downloaded, needs_image);
        if let Some(sector_size) = requested_sector_size {
            println!("sector-size: {sector_size}");
        }
        for (role, path) in &args.extras {
            println!("extra: {} ({role})", path.display());
        }
        return Ok(());
    }

    signal::run_until_ctrl_c(async {
        let preconditions = PlanRequest {
            source: Some(&source),
            extras: &args.extras,
            via: args.via,
            target: &args.target,
            sector_size: requested_sector_size,
        }
        .validate_preconditions()
        .map_err(plan_error)?;

        let prepared = if needs_image {
            args.prepare_image(&downloaded, quiet).await?
        } else {
            Prepared::default()
        };
        let plan = preconditions.build(&prepared).map_err(plan_error)?;

        println!("via: {}", plan.via);
        if plan.via.supports_sector_size() {
            println!("sector-size: {}", plan.sector_size);
        }
        print_plan_extras(&plan);

        let mut bar = render::PhaseBar::new(quiet);
        let result = plan
            .execute(|progress| {
                bar.update_flash(&progress);
            })
            .await;
        bar.finish_and_clear();
        result.context("failed to write the image to the target device")?;

        log::info!("wrote {}", plan.target.display());

        Ok(())
    })
}

fn print_source(source: &Source, local_path: &Path) {
    match source {
        Source::Remote(remote) => {
            println!(
                "source: {} (built {}, {})",
                remote.image.variant,
                remote.image.date.formatted(),
                format_size(remote.image.size, BINARY.decimal_places(1))
            );
            println!("  link: {}", remote.image.link);
            println!("  file: {}", local_path.display());
        }
        Source::Local { path, size } => {
            println!(
                "source: {} ({}, local file)",
                path.display(),
                format_size(*size, BINARY.decimal_places(1))
            );
        }
    }
}

fn print_preparation(downloaded: &Path, needs_image: bool) {
    if !needs_image {
        println!("extract: none (not required by write method)");
        return;
    }

    match Archive::new(downloaded) {
        Some(archive) => println!("extract: {}", archive.extraction_dir().display()),
        None => println!("extract: none (the image is not an archive)"),
    }
}

fn print_prepared(prepared: &Prepared) {
    let checksum = if prepared.verified {
        "verified sha256"
    } else {
        "unverified"
    };

    for artifact in &prepared.artifacts {
        println!(
            "artifact: {} ({}, {}, {checksum})",
            artifact.path.display(),
            artifact.role,
            format_size(artifact.size, BINARY.decimal_places(1))
        );
    }
}

fn print_plan_extras(plan: &FlashPlan) {
    for artifact in &plan.artifacts {
        if artifact.role.is_extra() {
            println!(
                "extra: {} ({}, {})",
                artifact.path.display(),
                artifact.role,
                format_size(artifact.size, BINARY.decimal_places(1))
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_extra_role_and_path_pairs() {
        assert_eq!(
            parse_extra("uboot=/tmp/u-boot.bin").unwrap(),
            (Role::Uboot, PathBuf::from("/tmp/u-boot.bin"))
        );
        assert_eq!(
            parse_extra(" LOADER = /tmp/spl.bin ").unwrap(),
            (Role::Loader, PathBuf::from(" /tmp/spl.bin "))
        );
    }

    #[test]
    fn rejects_malformed_or_non_extra_specs() {
        assert!(parse_extra("uboot").is_err());
        assert!(parse_extra("uboot=").is_err());
        assert!(parse_extra("unknown=/tmp/x").is_err());
        assert!(parse_extra("root=/tmp/root.ext4").is_err());
        assert!(parse_extra("disk=/tmp/disk.img").is_err());
    }
}

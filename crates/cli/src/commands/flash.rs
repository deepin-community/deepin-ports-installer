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
    /// Device model (e.g. visionfive-2) or a local image package (.tar.* or .iso)
    ///
    /// A value containing a path separator, or naming an existing file, is
    /// treated as a local package; anything else is resolved as a device model.
    /// Omit when providing explicit image files or running bootloader-only
    /// methods via `--file ROLE=PATH`.
    #[arg(value_name = "SOURCE")]
    pub source: Option<String>,

    /// Target device to write to (e.g. /dev/sdX, /dev/mmcblk0, or /dev/bus/usb/001/004)
    #[arg(short = 't', long = "target", value_name = "TARGET")]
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

    /// Artifact file for a specific role (repeatable, e.g. --file boot=b.ext4 --file root=r.ext4 --file uboot=u-boot.bin)
    #[arg(long = "file", alias = "extra", value_name = "ROLE=PATH", value_parser = parse_role_file)]
    pub files: Vec<(Role, PathBuf)>,

    /// Unpack the archive again even when an extraction is cached
    #[arg(short, long)]
    pub force: bool,

    /// Skip checksum verification and take the image as it is (e.g. an ISO)
    #[arg(long)]
    pub skip_verify: bool,

    /// Refresh the cached remote image manifest before resolving a device model
    #[arg(long)]
    pub refresh: bool,

    /// Validate inputs and print the resolved source, target and preparation plan without writing anything
    #[arg(short = 'n', long)]
    pub dry_run: bool,
}

fn plan_error(error: flash::Error) -> anyhow::Error {
    match error {
        flash::Error::MissingFlashVia => {
            anyhow::anyhow!("cannot infer write method from the inputs; specify `--via`")
        }
        flash::Error::MissingFile { via, role } => {
            anyhow::anyhow!("`{via}` requires `{role}` file; pass `--file {role}=<PATH>`")
        }
        flash::Error::ConflictingImageSource => anyhow::anyhow!(
            "cannot combine SOURCE with explicit image files (`--file boot=...`, `root=...`, etc.)"
        ),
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
        if let Some(source) = &self.source {
            ensure!(
                downloaded.is_file(),
                "{} has not been downloaded yet; run `deepin-ports-installer-cli download {source}` first",
                downloaded.display()
            );
        }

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

fn parse_role_file(spec: &str) -> std::result::Result<(Role, PathBuf), String> {
    let (role, path) = spec
        .split_once('=')
        .ok_or_else(|| format!("invalid `--file` value `{spec}`; expected `ROLE=PATH`"))?;

    if path.is_empty() {
        return Err(format!(
            "invalid `--file` value `{spec}`; missing file path after `=`"
        ));
    }

    let role = Role::from_str(role.trim()).map_err(|err| err.to_string())?;
    Ok((role, PathBuf::from(path)))
}

pub fn run(args: FlashArgs, quiet: bool) -> Result<()> {
    let filter = ImageFilter::from(&args.filters);
    let source = match &args.source {
        Some(raw) if Source::is_local_path(raw) => {
            if args.refresh {
                bail!("`--refresh` only applies when the source is a device model");
            }
            Some(
                Source::resolve_local(PathBuf::from(raw), args.via, &filter)
                    .context("failed to resolve the flash source")?,
            )
        }
        Some(raw) => {
            let index = manifest::load(args.refresh)?;
            Some(
                Source::resolve(&index, raw, args.via, &filter)
                    .context("failed to resolve the flash source")?,
            )
        }
        None => {
            if args.refresh {
                bail!("`--refresh` only applies when the source is a device model");
            }
            if !filter.is_empty() {
                bail!(
                    "architecture, variant and date filters only apply when the source is a device model"
                );
            }
            None
        }
    };

    let requested_sector_size = args.requested_sector_size();
    let preconditions = PlanRequest {
        source: source.as_ref(),
        files: &args.files,
        via: args.via,
        target: &args.target,
        sector_size: requested_sector_size,
    }
    .validate_preconditions()
    .map_err(plan_error)?;

    let needs_prepare = preconditions.needs_prepare();
    let downloaded = if let Some(source) = &source {
        Some(
            source
                .cache_path()
                .context("failed to resolve the download destination")?,
        )
    } else {
        None
    };

    let has_custom_image_files = preconditions.has_custom_image_files();
    print_source(source.as_ref(), downloaded.as_deref(), has_custom_image_files);
    println!("target: {}", args.target.display());

    if args.dry_run {
        if let Some(via) = preconditions.via() {
            println!("via: {via}");
        }
        print_preparation(downloaded.as_deref(), needs_prepare);
        if let Some(sector_size) = requested_sector_size {
            println!("sector-size: {sector_size}");
        }
        for (role, path) in &args.files {
            println!("file: {} ({role})", path.display());
        }
        return Ok(());
    }

    signal::run_until_ctrl_c(async {
        let prepared = if needs_prepare {
            let path = downloaded
                .as_deref()
                .expect("needs_prepare implies a resolved source path");
            args.prepare_image(path, quiet).await?
        } else {
            Prepared::default()
        };
        let plan = preconditions.build(&prepared).map_err(plan_error)?;

        println!("via: {}", plan.via);
        if plan.via.supports_sector_size() {
            println!("sector-size: {}", plan.sector_size);
        }
        print_plan_files(&plan, !has_custom_image_files);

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

fn print_source(source: Option<&Source>, local_path: Option<&Path>, has_custom_image_files: bool) {
    match source {
        Some(Source::Remote(remote)) => {
            println!(
                "source: {} (built {}, {})",
                remote.image.variant,
                remote.image.date.formatted(),
                format_size(remote.image.size, BINARY.decimal_places(1))
            );
            println!("  link: {}", remote.image.link);
            if let Some(local_path) = local_path {
                println!("  file: {}", local_path.display());
            }
        }
        Some(Source::Local { path, size }) => {
            println!(
                "source: {} ({}, local package)",
                path.display(),
                format_size(*size, BINARY.decimal_places(1))
            );
        }
        None if has_custom_image_files => println!("source: custom files"),
        None => println!("source: none"),
    }
}

fn print_preparation(downloaded: Option<&Path>, needs_prepare: bool) {
    if !needs_prepare {
        println!("extract: none (not required by write method or custom files)");
        return;
    }

    match downloaded.and_then(Archive::new) {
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

fn print_plan_files(plan: &FlashPlan, extras_only: bool) {
    for artifact in &plan.artifacts {
        if !extras_only || artifact.role.is_extra() {
            println!(
                "file: {} ({}, {})",
                artifact.path.display(),
                artifact.role,
                format_size(artifact.size, BINARY.decimal_places(1))
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use clap::Parser;

    use super::*;
    use crate::cli::{Cli, Command};

    #[test]
    fn parses_role_file_pairs() {
        assert_eq!(
            parse_role_file("uboot=/tmp/u-boot.bin").unwrap(),
            (Role::Uboot, PathBuf::from("/tmp/u-boot.bin"))
        );
        assert_eq!(
            parse_role_file(" LOADER = /tmp/spl.bin ").unwrap(),
            (Role::Loader, PathBuf::from(" /tmp/spl.bin "))
        );
        assert_eq!(
            parse_role_file("boot=/tmp/boot.ext4").unwrap(),
            (Role::Boot, PathBuf::from("/tmp/boot.ext4"))
        );
        assert_eq!(
            parse_role_file("root=/tmp/root.ext4").unwrap(),
            (Role::Root, PathBuf::from("/tmp/root.ext4"))
        );
        assert_eq!(
            parse_role_file("disk=/tmp/disk.img").unwrap(),
            (Role::Disk, PathBuf::from("/tmp/disk.img"))
        );
        assert_eq!(
            parse_role_file("efi=/tmp/efi.fat32").unwrap(),
            (Role::Efi, PathBuf::from("/tmp/efi.fat32"))
        );
        assert_eq!(
            parse_role_file("iso=/tmp/image.iso").unwrap(),
            (Role::Iso, PathBuf::from("/tmp/image.iso"))
        );
    }

    #[test]
    fn rejects_malformed_or_unknown_role_specs() {
        assert!(parse_role_file("uboot").is_err());
        assert!(parse_role_file("uboot=").is_err());
        assert!(parse_role_file("unknown=/tmp/x").is_err());
    }

    #[test]
    fn parses_refactored_flash_cli_forms() {
        let Cli {
            command: Command::Flash(device),
            ..
        } = Cli::try_parse_from(["cli", "flash", "visionfive-2", "-t", "/dev/sdb"]).unwrap()
        else {
            panic!("expected flash command");
        };
        assert_eq!(device.source.as_deref(), Some("visionfive-2"));
        assert_eq!(device.target, PathBuf::from("/dev/sdb"));

        let Cli {
            command: Command::Flash(local),
            ..
        } = Cli::try_parse_from(["cli", "flash", "/tmp/image.tar.xz", "--target", "/dev/sdb"])
            .unwrap()
        else {
            panic!("expected flash command");
        };
        assert_eq!(local.source.as_deref(), Some("/tmp/image.tar.xz"));
        assert_eq!(local.target, PathBuf::from("/dev/sdb"));

        let Cli {
            command: Command::Flash(split),
            ..
        } = Cli::try_parse_from([
            "cli",
            "flash",
            "-t",
            "/dev/sdb",
            "--via",
            "dd-boot-root",
            "--file",
            "boot=/tmp/b.ext4",
            "--file",
            "root=/tmp/r.ext4",
        ])
        .unwrap()
        else {
            panic!("expected flash command");
        };
        assert!(split.source.is_none());
        assert_eq!(split.via, Some(FlashVia::DdBootRoot));
        assert_eq!(
            split.files,
            [
                (Role::Boot, PathBuf::from("/tmp/b.ext4")),
                (Role::Root, PathBuf::from("/tmp/r.ext4")),
            ]
        );

        let Cli {
            command: Command::Flash(loader),
            ..
        } = Cli::try_parse_from([
            "cli",
            "flash",
            "-t",
            "/dev/bus/usb/001/005",
            "--via",
            "rk-loader",
            "--file",
            "loader=/tmp/spl.bin",
        ])
        .unwrap()
        else {
            panic!("expected flash command");
        };
        assert!(loader.source.is_none());
        assert_eq!(loader.via, Some(FlashVia::RkLoader));
        assert_eq!(
            loader.files,
            [(Role::Loader, PathBuf::from("/tmp/spl.bin"))]
        );

        let Cli {
            command: Command::Flash(alias),
            ..
        } = Cli::try_parse_from([
            "cli",
            "flash",
            "licheepi-4a",
            "-t",
            "/dev/bus/usb/001/004",
            "--extra",
            "uboot=/tmp/u-boot.bin",
        ])
        .unwrap()
        else {
            panic!("expected flash command");
        };
        assert_eq!(
            alias.files,
            [(Role::Uboot, PathBuf::from("/tmp/u-boot.bin"))]
        );
    }
}

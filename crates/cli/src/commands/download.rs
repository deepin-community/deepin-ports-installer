use std::path::PathBuf;

use anyhow::{Context, Result, bail};
use clap::Args;
use humansize::{BINARY, format_size};
use shared::catalog::ImageFilter;
use shared::fetch::{self, DownloadOptions};
use shared::flash::RemoteSource;

use crate::cli::ImageFilterArgs;
use crate::commands::manifest;
use crate::{render, signal};

#[derive(Debug, Args)]
pub struct DownloadArgs {
    /// Device model to resolve an image for
    #[arg(value_name = "DEVICE")]
    pub device: String,

    #[command(flatten)]
    pub filters: ImageFilterArgs,

    /// Destination file or directory [default: the cache directory]
    #[arg(short, long, value_name = "PATH")]
    pub output: Option<PathBuf>,

    /// Overwrite an existing file
    #[arg(long)]
    pub force: bool,

    /// Refresh the cached remote image manifest before resolving the image
    #[arg(long)]
    pub refresh: bool,
}

pub fn run(args: DownloadArgs, quiet: bool) -> Result<()> {
    let filter = ImageFilter::from(&args.filters);
    let mut bar = render::PhaseBar::new(quiet);

    let outcome = signal::run_until_ctrl_c(async {
        let index = manifest::load_async(args.refresh).await?;
        let remote = RemoteSource::resolve(&index, &args.device, &filter)
            .context("failed to resolve a downloadable image")?;
        let image = remote.image;
        let dest = fetch::destination(args.output.as_deref(), &image.link)?;

        log::info!(
            "downloading {} for {} (built {}, {}) to {}",
            image.variant,
            args.device,
            image.date.formatted(),
            format_size(image.size, BINARY.decimal_places(1)),
            dest.display()
        );

        let options = DownloadOptions {
            expected_size: (image.size > 0).then_some(image.size),
            force: args.force,
        };

        match fetch::download(&image.link, &dest, options, |amount| {
            bar.update("downloading", amount);
        })
        .await
        {
            Ok(()) => Ok(dest),
            Err(fetch::Error::AlreadyExists { path }) => {
                bail!(
                    "`{}` already exists (use `--force` to overwrite)",
                    path.display()
                )
            }
            Err(err) => Err(err).context("failed to download image"),
        }
    });
    bar.finish_and_clear();

    if let Err(ref err) = outcome
        && err.chain().any(|cause| cause.is::<signal::Cancelled>())
    {
        log::info!("download cancelled; partial file kept for resume");
    }
    let dest = outcome?;

    log::info!("wrote {}", dest.display());

    Ok(())
}

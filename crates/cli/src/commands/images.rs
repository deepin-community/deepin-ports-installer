use anyhow::Result;
use clap::Args;

use shared::catalog::{ImageIndex, ImageQuery};

use crate::cli::{FormatArg, ImageFilterArgs};
use crate::render;

#[derive(Debug, Args)]
pub struct ImagesArgs {
    /// Only show images for this device model
    #[arg(value_name = "DEVICE")]
    pub device: Option<String>,

    #[command(flatten)]
    pub filters: ImageFilterArgs,

    /// Only show the newest image of each group
    #[arg(long)]
    pub latest: bool,

    #[command(flatten)]
    pub output: FormatArg,
}

pub fn run(args: ImagesArgs) -> Result<()> {
    let index = ImageIndex::embedded();
    let matched = index.filter(&ImageQuery {
        device: args.device.as_deref(),
        filter: (&args.filters).into(),
        latest: args.latest,
    });

    log::debug!(
        "matched {} of {} image(s)",
        matched.len(),
        index.images().len()
    );

    render::images(&matched, args.output.format)
}

use anyhow::{Context, Result};
use clap::Args;

use shared::targets::Target;

use crate::cli::FormatArg;
use crate::render;

#[derive(Debug, Args)]
pub struct TargetsArgs {
    /// Include system disks, read-only and non-removable devices
    #[arg(long)]
    pub all: bool,

    #[command(flatten)]
    pub output: FormatArg,
}

pub fn run(args: TargetsArgs) -> Result<()> {
    let mut targets = shared::targets::scan().context("failed to list local block devices")?;

    log::debug!("found {} local target(s)", targets.len());

    if !args.all {
        targets.retain(Target::is_flashable);
    }

    if targets.is_empty() {
        if args.all {
            log::info!("no local block devices found");
        } else {
            log::info!(
                "no flashable targets found; use `--all` to include system, read-only and non-removable devices"
            );
        }
    }

    render::targets(&targets, args.output.format)
}

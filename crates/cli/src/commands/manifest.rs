use anyhow::{Context, Result};
use clap::{Args, Subcommand};

use shared::catalog::ImageIndex;

use crate::cli::FormatArg;
use crate::{render, signal};

#[derive(Debug, Args)]
pub struct ManifestArgs {
    #[command(subcommand)]
    pub action: ManifestCommand,
}

#[derive(Debug, Subcommand)]
pub enum ManifestCommand {
    /// Show the remote manifest URL, cache file path, and cached image count
    Info {
        #[command(flatten)]
        output: FormatArg,
    },

    /// Fetch the latest remote image manifest into the cache
    Update,
}

pub fn run(args: ManifestArgs) -> Result<()> {
    match args.action {
        ManifestCommand::Info { output } => {
            let info = shared::manifest::inspect().context("failed to inspect image manifest")?;
            render::manifest_info(&info, output.format)
        }
        ManifestCommand::Update => {
            let loaded = signal::run_until_ctrl_c(async {
                log::info!("updating image manifest from {}", shared::manifest::URL);
                shared::manifest::refresh()
                    .await
                    .context("failed to update image manifest")
            })?;
            log::info!(
                "cached {} image(s) to {}",
                loaded.index.images().len(),
                loaded.path.display()
            );
            Ok(())
        }
    }
}

pub async fn load_async(refresh: bool) -> Result<ImageIndex> {
    let loaded = if refresh {
        log::info!("updating image manifest from {}", shared::manifest::URL);
        shared::manifest::refresh()
            .await
            .context("failed to refresh image manifest")?
    } else {
        shared::manifest::ensure()
            .await
            .context("failed to load image manifest")?
    };

    if !loaded.from_cache {
        log::info!(
            "cached {} image(s) to {}",
            loaded.index.images().len(),
            loaded.path.display()
        );
    }

    Ok(loaded.index)
}

pub fn load(refresh: bool) -> Result<ImageIndex> {
    if !refresh && let Ok(Some(index)) = shared::manifest::load_cached() {
        return Ok(index);
    }

    signal::run_until_ctrl_c(load_async(refresh))
}

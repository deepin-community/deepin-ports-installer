use std::path::PathBuf;

use anyhow::{Context, Result};
use clap::{Args, Subcommand};
use humansize::{BINARY, format_size};

use crate::cli::FormatArg;
use crate::render;

#[derive(Debug, Args)]
pub struct CacheArgs {
    #[command(subcommand)]
    pub action: CacheCommand,
}

#[derive(Debug, Subcommand)]
pub enum CacheCommand {
    /// Show the active cache directory, config path, and disk usage
    Info {
        #[command(flatten)]
        output: FormatArg,
    },

    /// Set a custom cache directory in the TOML configuration file
    Set {
        /// Directory path to use for caching downloaded images
        #[arg(value_name = "DIR")]
        dir: PathBuf,
    },

    /// Reset the cache directory to the platform default
    Reset,

    /// Remove cached downloads and extracted image directories
    Clear {
        /// Show what would be removed without deleting anything
        #[arg(short = 'n', long)]
        dry_run: bool,
    },
}

pub fn run(args: CacheArgs) -> Result<()> {
    match args.action {
        CacheCommand::Info { output } => {
            let info = shared::cache::inspect().context("failed to inspect cache")?;
            render::cache_info(&info, output.format)
        }
        CacheCommand::Set { dir } => {
            let info = shared::cache::set_dir(&dir).context("failed to set cache directory")?;
            log::info!(
                "cache directory set to {} (saved to {})",
                info.cache_dir.display(),
                info.config_path.display()
            );
            Ok(())
        }
        CacheCommand::Reset => {
            let info = shared::cache::reset_dir().context("failed to reset cache directory")?;
            log::info!(
                "cache directory reset to default {} (saved to {})",
                info.cache_dir.display(),
                info.config_path.display()
            );
            Ok(())
        }
        CacheCommand::Clear { dry_run } => run_clear(dry_run),
    }
}

fn run_clear(dry_run: bool) -> Result<()> {
    if dry_run {
        let info = shared::cache::inspect().context("failed to inspect cache")?;
        if info.images_dir.exists() {
            log::info!(
                "would clear {} ({} file(s), {})",
                info.images_dir.display(),
                info.file_count,
                format_size(info.size_bytes, BINARY.decimal_places(1))
            );
        } else {
            log::info!("cache is already empty ({})", info.images_dir.display());
        }
        return Ok(());
    }

    let report = shared::cache::clear().context("failed to clear cache")?;
    if report.removed_files == 0 && report.freed_bytes == 0 {
        log::info!("cache is already empty ({})", report.images_dir.display());
    } else {
        log::info!(
            "cleared {} file(s), freed {} in {}",
            report.removed_files,
            format_size(report.freed_bytes, BINARY.decimal_places(1)),
            report.images_dir.display()
        );
    }

    Ok(())
}

#[cfg(test)]
mod tests {
    use clap::Parser;

    use crate::cli::{Cli, Command};
    use crate::render::OutputFormat;

    use super::*;

    fn parse(args: &[&str]) -> CacheCommand {
        let mut argv = vec!["deepin-ports-installer-cli", "cache"];
        argv.extend_from_slice(args);
        match Cli::try_parse_from(argv).unwrap().command {
            Command::Cache(CacheArgs { action }) => action,
            other => panic!("unexpected command: {other:?}"),
        }
    }

    #[test]
    fn parses_cache_subcommands() {
        assert!(matches!(
            parse(&["info"]),
            CacheCommand::Info { output } if output.format == OutputFormat::Table
        ));
        assert!(matches!(
            parse(&["info", "-f", "json"]),
            CacheCommand::Info { output } if output.format == OutputFormat::Json
        ));
        assert!(matches!(
            parse(&["info", "-f", "toml"]),
            CacheCommand::Info { output } if output.format == OutputFormat::Toml
        ));
        assert!(matches!(
            parse(&["set", "/tmp/custom-cache"]),
            CacheCommand::Set { dir } if dir == std::path::Path::new("/tmp/custom-cache")
        ));
        assert!(matches!(parse(&["reset"]), CacheCommand::Reset));
        assert!(matches!(
            parse(&["clear"]),
            CacheCommand::Clear { dry_run: false }
        ));
        assert!(matches!(
            parse(&["clear", "-n"]),
            CacheCommand::Clear { dry_run: true }
        ));
    }
}

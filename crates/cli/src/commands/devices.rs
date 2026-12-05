use anyhow::Result;
use clap::Args;

use shared::catalog::{Arch, DeviceGroup, DeviceIndex, DeviceQuery};

use crate::cli::FormatArg;
use crate::render;

#[derive(Debug, Args)]
pub struct DevicesArgs {
    /// Only show devices matching this model
    #[arg(value_name = "DEVICE")]
    pub device: Option<String>,

    /// Only match this architecture
    #[arg(short, long, value_enum)]
    pub arch: Option<Arch>,

    /// Only show devices with this SoC
    #[arg(short, long, value_name = "SOC")]
    pub soc: Option<String>,

    #[command(flatten)]
    pub output: FormatArg,
}

pub fn run(args: DevicesArgs) -> Result<()> {
    let index = DeviceIndex::embedded();
    let query = DeviceQuery {
        arch: args.arch,
        soc: args.soc.as_deref(),
        device: args.device.as_deref(),
    };
    let matched: Vec<&DeviceGroup> = index.filter(&query).collect();

    log::debug!(
        "matched {} of {} device group(s)",
        matched.len(),
        index.groups().len()
    );

    render::devices(&matched, args.output.format)
}

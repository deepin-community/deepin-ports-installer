use std::fmt;

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Deserialize, Serialize)]
#[cfg_attr(feature = "cli", derive(clap::ValueEnum))]
#[serde(rename_all = "lowercase")]
pub enum Arch {
    #[serde(alias = "riscv64")]
    #[cfg_attr(feature = "cli", value(alias = "riscv64"))]
    Riscv,
    Arm64,
}

impl Arch {
    #[cfg(test)]
    pub const ALL: &'static [Self] = &[Self::Riscv, Self::Arm64];

    pub const fn as_str(self) -> &'static str {
        match self {
            Arch::Riscv => "riscv",
            Arch::Arm64 => "arm64",
        }
    }

    pub fn parse(value: &str) -> Option<Self> {
        match value.trim().to_ascii_lowercase().as_str() {
            "riscv" | "riscv64" => Some(Self::Riscv),
            "arm64" => Some(Self::Arm64),
            _ => None,
        }
    }
}

impl fmt::Display for Arch {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

use std::fmt;
use std::str::FromStr;

use serde::{Deserialize, Serialize};

use crate::catalog::Error;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Deserialize, Serialize)]
#[cfg_attr(feature = "cli", derive(clap::ValueEnum))]
#[serde(rename_all = "lowercase")]
pub enum Arch {
    Riscv,
    Arm64,
}

impl Arch {
    pub const ALL: &'static [Self] = &[Self::Riscv, Self::Arm64];

    pub const fn as_str(self) -> &'static str {
        match self {
            Arch::Riscv => "riscv",
            Arch::Arm64 => "arm64",
        }
    }
}

impl fmt::Display for Arch {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.as_str())
    }
}

impl FromStr for Arch {
    type Err = Error;

    fn from_str(slug: &str) -> Result<Self, Self::Err> {
        Self::ALL
            .iter()
            .copied()
            .find(|arch| arch.as_str() == slug)
            .ok_or_else(|| Error::UnknownArch(slug.to_owned()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slug_round_trips() {
        for &arch in Arch::ALL {
            assert_eq!(Arch::from_str(arch.as_str()).unwrap(), arch);
        }
    }

    #[test]
    fn rejects_unknown_slug() {
        assert!(matches!(
            Arch::from_str("mips"),
            Err(Error::UnknownArch(slug)) if slug == "mips"
        ));
    }
}

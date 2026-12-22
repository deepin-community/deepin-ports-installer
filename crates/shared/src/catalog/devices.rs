use std::sync::LazyLock;

use serde::{Deserialize, Serialize};

use crate::catalog::contains_ignore_case;
use crate::catalog::{Arch, Error, FlashVia};

/// One `[[devices]]` entry from `devices.toml`: a set of device models that
/// share the same architecture, platform and SoC.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct DeviceGroup {
    pub arch: Arch,
    pub platform: String,
    pub soc: String,
    pub devices: Vec<String>,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub links: Vec<String>,
    /// Write methods these devices accept, in preference order.
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub flash_via: Vec<FlashVia>,
}

impl DeviceGroup {
    pub fn covers(&self, model: &str) -> bool {
        self.devices
            .iter()
            .any(|device| device.eq_ignore_ascii_case(model))
    }
}

/// Criteria used to pick device groups out of a [`DeviceIndex`].
///
/// Every field is optional; text fields are matched case-insensitively as
/// substrings, so `vision` matches `visionfive-2`.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct DeviceQuery<'a> {
    pub arch: Option<Arch>,

    pub soc: Option<&'a str>,

    pub device: Option<&'a str>,
}

impl DeviceQuery<'_> {
    pub fn matches(&self, group: &DeviceGroup) -> bool {
        self.arch.is_none_or(|arch| group.arch == arch)
            && self
                .soc
                .is_none_or(|soc| contains_ignore_case(&group.soc, soc))
            && self.device.is_none_or(|device| {
                group
                    .devices
                    .iter()
                    .any(|model| contains_ignore_case(model, device))
            })
    }
}

#[derive(Debug, Deserialize)]
struct DevicesFile {
    #[serde(default)]
    devices: Vec<DeviceGroup>,
}

const EMBEDDED_DEVICES: &str = include_str!("../../assets/devices.toml");

static EMBEDDED: LazyLock<DeviceIndex> = LazyLock::new(|| {
    DeviceIndex::parse(EMBEDDED_DEVICES).expect("bundled assets/devices.toml must be valid")
});

#[derive(Debug, Clone, PartialEq, Eq)]
#[cfg_attr(test, derive(Default))]
pub struct DeviceIndex {
    groups: Vec<DeviceGroup>,
}

impl DeviceIndex {
    pub fn parse(document: &str) -> Result<Self, Error> {
        let file: DevicesFile = toml::from_str(document).map_err(Box::new)?;
        Ok(Self {
            groups: file.devices,
        })
    }

    pub fn embedded() -> &'static Self {
        &EMBEDDED
    }

    pub fn groups(&self) -> &[DeviceGroup] {
        &self.groups
    }

    pub fn find_by_soc(&self, arch: Arch, soc: &str) -> Option<&DeviceGroup> {
        self.groups
            .iter()
            .find(|group| group.arch == arch && group.soc.eq_ignore_ascii_case(soc))
    }

    /// Whether `model` is a documented device of the `soc` on `arch`.
    ///
    /// This bridges a user-facing device model (e.g. `visionfive-2`) to an
    /// image-group slug (e.g. `jh7110`) published as the SoC.
    pub fn maps_to(&self, model: &str, arch: Arch, soc: &str) -> bool {
        self.find_by_soc(arch, soc)
            .is_some_and(|group| group.covers(model))
    }

    pub fn filter<'a, 'q>(
        &'a self,
        query: &'q DeviceQuery<'q>,
    ) -> impl Iterator<Item = &'a DeviceGroup> + use<'a, 'q> {
        self.groups.iter().filter(move |group| query.matches(group))
    }
}

#[cfg(test)]
impl From<Vec<DeviceGroup>> for DeviceIndex {
    fn from(groups: Vec<DeviceGroup>) -> Self {
        Self { groups }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = r#"
        [[devices]]
        arch = "riscv"
        platform = "sifive-u74"
        soc = "jh7110"
        devices = [
            "visionfive-2",
            "milkv-mars",
        ]
        links = [
            "https://example.com/jh7110",
        ]
        flash_via = [
            "dd-whole",
            "fastboot",
        ]

        [[devices]]
        arch = "arm64"
        platform = "phytium"
        soc = "phytiumpi"
        devices = ["phytium-pi"]
    "#;

    #[test]
    fn embedded_loads_and_is_non_empty() {
        assert!(!DeviceIndex::embedded().groups().is_empty());
    }

    #[test]
    fn parses_groups_in_file_order() {
        let index = DeviceIndex::parse(SAMPLE).unwrap();
        assert_eq!(index.groups().len(), 2);

        let first = &index.groups()[0];
        assert_eq!(first.arch, Arch::Riscv);
        assert_eq!(first.platform, "sifive-u74");
        assert_eq!(first.soc, "jh7110");
        assert_eq!(first.devices, ["visionfive-2", "milkv-mars"]);
        assert_eq!(first.links, ["https://example.com/jh7110"]);
        assert_eq!(first.flash_via, [FlashVia::DdWhole, FlashVia::Fastboot]);

        let second = &index.groups()[1];
        assert_eq!(second.arch, Arch::Arm64);
        assert_eq!(second.devices, ["phytium-pi"]);
        assert!(second.links.is_empty());
        assert!(second.flash_via.is_empty());
    }

    #[test]
    fn groups_cover_models_case_insensitively() {
        let index = DeviceIndex::parse(SAMPLE).unwrap();
        let group = &index.groups()[0];

        assert!(group.covers("VisionFive-2"));
        assert!(!group.covers("phytium-pi"));
    }

    #[test]
    fn maps_models_through_arch_and_soc() {
        let index = DeviceIndex::parse(SAMPLE).unwrap();

        assert!(index.maps_to("MILKV-MARS", Arch::Riscv, "JH7110"));
        assert!(!index.maps_to("milkv-mars", Arch::Arm64, "jh7110"));
        assert!(!index.maps_to("milkv-mars", Arch::Riscv, "phytiumpi"));
        assert!(!index.maps_to("unknown", Arch::Riscv, "jh7110"));
    }

    fn filtered(index: &DeviceIndex, query: &DeviceQuery<'_>) -> Vec<String> {
        index.filter(query).map(|group| group.soc.clone()).collect()
    }

    #[test]
    fn filters_groups_by_arch_soc_and_model() {
        let index = DeviceIndex::parse(SAMPLE).unwrap();

        assert_eq!(
            filtered(&index, &DeviceQuery::default()),
            ["jh7110", "phytiumpi"]
        );
        assert_eq!(
            filtered(
                &index,
                &DeviceQuery {
                    arch: Some(Arch::Arm64),
                    ..DeviceQuery::default()
                }
            ),
            ["phytiumpi"]
        );
        assert_eq!(
            filtered(
                &index,
                &DeviceQuery {
                    soc: Some("JH71"),
                    ..DeviceQuery::default()
                }
            ),
            ["jh7110"]
        );
        assert_eq!(
            filtered(
                &index,
                &DeviceQuery {
                    device: Some("mars"),
                    ..DeviceQuery::default()
                }
            ),
            ["jh7110"]
        );
        assert!(
            filtered(
                &index,
                &DeviceQuery {
                    arch: Some(Arch::Arm64),
                    device: Some("mars"),
                    ..DeviceQuery::default()
                }
            )
            .is_empty()
        );
    }
}

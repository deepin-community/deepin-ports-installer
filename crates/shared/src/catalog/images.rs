use std::fmt;

use serde::de::{self, Visitor};
use serde::{Deserialize, Deserializer, Serialize};

use crate::catalog::contains_ignore_case;
use crate::catalog::{Arch, BuildDate, DeviceIndex, Error};

/// An image group that matched a resolve query but needs disambiguation.
#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct Candidate {
    pub arch: Arch,

    pub device: String,
}

impl fmt::Display for Candidate {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}/{}", self.arch, self.device)
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct ImageFilter<'a> {
    pub arch: Option<Arch>,

    /// Variant substring filter, e.g. `25-crimson`.
    pub variant: Option<&'a str>,

    /// Publication date (`YYYYMMDD` or `YYYY-MM-DD`) to select.
    pub date: Option<&'a str>,
}

impl ImageFilter<'_> {
    pub const fn is_empty(&self) -> bool {
        self.arch.is_none() && self.variant.is_none() && self.date.is_none()
    }

    pub fn matches(&self, image: &Image) -> bool {
        self.arch.is_none_or(|arch| image.arch == arch)
            && self
                .variant
                .is_none_or(|variant| contains_ignore_case(&image.variant, variant))
            && self.date.is_none_or(|day| image.date.matches_day(day))
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct Image {
    pub arch: Arch,

    pub device: String,

    /// Release variant, e.g. `25-crimson-preview`.
    pub variant: String,

    pub size: u64,

    /// Build timestamp, e.g. `20250625-030117`.
    pub date: BuildDate,

    pub link: String,
}

/// Criteria used to pick images out of an [`ImageIndex`].
///
/// Every field is optional; text fields are matched case-insensitively as
/// substrings.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct ImageQuery<'a> {
    pub device: Option<&'a str>,

    pub filter: ImageFilter<'a>,

    /// Keep only the newest matching image of each device.
    pub latest: bool,
}

impl ImageQuery<'_> {
    fn matches(&self, image: &Image) -> bool {
        self.filter.matches(image)
            && self
                .device
                .is_none_or(|device| contains_ignore_case(&image.device, device))
    }
}

#[derive(Debug, Deserialize)]
struct RawImage {
    #[serde(rename = "type")]
    variant: String,
    #[serde(deserialize_with = "deserialize_size")]
    size: u64,
    device: String,
    arch: String,
    date: BuildDate,
    link: String,
}

fn deserialize_size<'de, D>(deserializer: D) -> Result<u64, D::Error>
where
    D: Deserializer<'de>,
{
    struct SizeVisitor;

    impl Visitor<'_> for SizeVisitor {
        type Value = u64;

        fn expecting(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
            formatter.write_str("a non-negative integer or numeric string")
        }

        fn visit_u64<E>(self, value: u64) -> Result<Self::Value, E> {
            Ok(value)
        }

        fn visit_str<E>(self, value: &str) -> Result<Self::Value, E>
        where
            E: de::Error,
        {
            value
                .trim()
                .parse::<u64>()
                .map_err(|_| E::invalid_value(de::Unexpected::Str(value), &self))
        }
    }

    deserializer.deserialize_any(SizeVisitor)
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ImageIndex {
    images: Vec<Image>,
}

impl ImageIndex {
    /// Parse a remote `images.json` document, skipping unsupported architectures.
    pub fn parse(document: &str) -> Result<Self, Error> {
        let raw: Vec<RawImage> = serde_json::from_str(document)?;
        let images: Vec<Image> = raw
            .into_iter()
            .filter_map(|entry| {
                let arch = Arch::parse(&entry.arch)?;
                Some(Image {
                    arch,
                    device: entry.device,
                    variant: entry.variant,
                    size: entry.size,
                    date: entry.date,
                    link: entry.link,
                })
            })
            .collect();
        Ok(Self::from(images))
    }

    pub fn images(&self) -> &[Image] {
        &self.images
    }

    /// Images matching `(arch, soc)`, ordered newest-first.
    pub fn images_for<'a, 's>(
        &'a self,
        arch: Arch,
        soc: &'s str,
    ) -> impl Iterator<Item = &'a Image> + use<'a, 's> {
        self.images
            .iter()
            .rev()
            .filter(move |image| image.arch == arch && image.device.eq_ignore_ascii_case(soc))
    }

    /// Resolve the newest image matching `device` and `filter`.
    ///
    /// The device must match an image's device slug, or be a known device model
    /// that maps to it; more than one matching `(arch, device)` group is an error.
    pub fn resolve(
        &self,
        devices: &DeviceIndex,
        device: &str,
        filter: &ImageFilter<'_>,
    ) -> Result<&Image, Error> {
        let mut matched: Option<&Image> = None;
        let mut candidates: Vec<Candidate> = Vec::new();

        for image in &self.images {
            if !filter.matches(image) {
                continue;
            }

            let device_matches = image.device.eq_ignore_ascii_case(device)
                || devices.maps_to(device, image.arch, &image.device);
            if !device_matches {
                continue;
            }

            if candidates
                .last()
                .is_none_or(|c| c.arch != image.arch || c.device != image.device)
            {
                candidates.push(Candidate {
                    arch: image.arch,
                    device: image.device.clone(),
                });
            }
            matched = Some(image);
        }

        match candidates.len() {
            0 => Err(Error::NoImage {
                device: device.to_owned(),
            }),
            1 => Ok(matched.expect("matched image must exist when candidates is non-empty")),
            _ => Err(Error::Ambiguous {
                device: device.to_owned(),
                candidates,
            }),
        }
    }

    /// The images matching `query`, newest last, with `query.latest` applied.
    pub fn filter(&self, query: &ImageQuery<'_>) -> Vec<&Image> {
        let mut results: Vec<&Image> = Vec::new();
        for image in self.images.iter().filter(|image| query.matches(image)) {
            if query.latest
                && let Some(prev) = results.last_mut()
                && prev.arch == image.arch
                && prev.device == image.device
            {
                *prev = image;
            } else {
                results.push(image);
            }
        }
        results
    }
}

impl From<Vec<Image>> for ImageIndex {
    /// Sorted by architecture, device and date, so the newest image of a device is
    /// always last.
    fn from(mut images: Vec<Image>) -> Self {
        images.sort_by(|a, b| (&a.arch, &a.device, &a.date).cmp(&(&b.arch, &b.device, &b.date)));
        Self { images }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::catalog::DeviceGroup;

    const SAMPLE: &str = r#"[
        {
            "type": "25-crimson-preview",
            "size": "3908305680",
            "device": "dp1000",
            "arch": "riscv64",
            "date": "20250625-030117",
            "link": "https://example.com/dp1000.tar.xz"
        },
        {
            "type": "23-beige-preview",
            "size": 3010718680,
            "device": "jh7110",
            "arch": "riscv64",
            "date": "20240805-110418",
            "link": "https://example.com/jh7110-1.tar.xz"
        },
        {
            "type": "25-crimson-preview",
            "size": "3652822392",
            "device": "jh7110",
            "arch": "riscv64",
            "date": "20250603-113217",
            "link": "https://example.com/jh7110-2.tar.xz"
        },
        {
            "type": "25-crimson-immutable",
            "size": "5521922048",
            "device": "generic",
            "arch": "arm64",
            "date": "20260805-185035",
            "link": "https://example.com/arm64.iso"
        },
        {
            "type": "23-beige-beta3",
            "size": "4631502848",
            "device": "generic",
            "arch": "amd64",
            "date": "20240326-111813",
            "link": "https://example.com/amd64.iso"
        },
        {
            "type": "23-beige-preview",
            "size": "4005111808",
            "device": "generic",
            "arch": "loong64",
            "date": "20240529-095702",
            "link": "https://example.com/loong64.iso"
        }
    ]"#;

    #[test]
    fn parses_images_in_sorted_order_and_skips_unsupported_arches() {
        let index = ImageIndex::parse(SAMPLE).unwrap();
        assert_eq!(index.images().len(), 4);

        let devices: Vec<(Arch, &str)> = index
            .images()
            .iter()
            .map(|image| (image.arch, image.device.as_str()))
            .collect();
        assert_eq!(
            devices,
            [
                (Arch::Riscv, "dp1000"),
                (Arch::Riscv, "jh7110"),
                (Arch::Riscv, "jh7110"),
                (Arch::Arm64, "generic"),
            ]
        );

        let jh7110 = &index.images()[1];
        assert_eq!(jh7110.variant, "23-beige-preview");
        assert_eq!(jh7110.size, 3010718680);
        assert_eq!(jh7110.date.as_str(), "20240805-110418");
        assert_eq!(index.images()[2].variant, "25-crimson-preview");
        assert_eq!(index.images()[2].size, 3652822392);
    }

    #[test]
    fn rejects_invalid_json_or_non_numeric_size() {
        assert!(matches!(
            ImageIndex::parse("not json"),
            Err(Error::ParseJson(_))
        ));
        assert!(matches!(
            ImageIndex::parse(
                r#"[{"type":"t","size":"abc","device":"k1","arch":"riscv64","date":"20250101-000000","link":"https://e/a"}]"#
            ),
            Err(Error::ParseJson(_))
        ));
    }

    #[test]
    fn sorts_images_by_device_then_date() {
        let index = ImageIndex::from(vec![
            image(
                Arch::Riscv,
                "k1",
                "25-crimson-preview",
                "20250101-000000",
                "https://e/new",
            ),
            image(
                Arch::Arm64,
                "k1",
                "25-crimson-preview",
                "20240101-000000",
                "https://e/arm",
            ),
            image(
                Arch::Riscv,
                "k1",
                "23-beige-preview",
                "20240101-000000",
                "https://e/old",
            ),
        ]);

        let links: Vec<&str> = index
            .images()
            .iter()
            .map(|image| image.link.as_str())
            .collect();
        assert_eq!(links, ["https://e/old", "https://e/new", "https://e/arm"]);
    }

    fn image(arch: Arch, device: &str, variant: &str, date: &str, link: &str) -> Image {
        Image {
            arch,
            device: device.to_owned(),
            variant: variant.to_owned(),
            size: 1,
            date: BuildDate::new(date),
            link: link.to_owned(),
        }
    }

    fn model(arch: Arch, soc: &str, devices: &[&str]) -> DeviceIndex {
        DeviceIndex::from(vec![DeviceGroup {
            arch,
            platform: "generic".to_owned(),
            soc: soc.to_owned(),
            devices: devices.iter().map(|device| (*device).to_owned()).collect(),
            links: Vec::new(),
            flash_via: Vec::new(),
        }])
    }

    #[test]
    fn resolves_device_model_through_soc() {
        let index = ImageIndex::from(vec![
            image(
                Arch::Riscv,
                "k1",
                "23-beige-preview",
                "20240101-000000",
                "https://e/old.tar.xz",
            ),
            image(
                Arch::Riscv,
                "k1",
                "25-crimson-preview",
                "20250101-000000",
                "https://e/new.tar.xz",
            ),
        ]);
        let devices = model(Arch::Riscv, "k1", &["muse-pi"]);

        let resolved = index
            .resolve(&devices, "muse-pi", &ImageFilter::default())
            .unwrap();
        assert_eq!(resolved.date.as_str(), "20250101-000000");
    }

    #[test]
    fn maps_model_across_architectures() {
        let index = ImageIndex::from(vec![
            image(
                Arch::Riscv,
                "generic",
                "v",
                "20240101-000000",
                "https://e/rv",
            ),
            image(
                Arch::Arm64,
                "generic",
                "v",
                "20250101-000000",
                "https://e/arm",
            ),
        ]);
        let devices = model(Arch::Arm64, "generic", &["qemu-arm"]);

        let resolved = index
            .resolve(&devices, "qemu-arm", &ImageFilter::default())
            .unwrap();
        assert_eq!(resolved.link, "https://e/arm");
    }

    #[test]
    fn matches_device_slug_exactly() {
        let index = ImageIndex::from(vec![image(
            Arch::Riscv,
            "visionfive2",
            "v",
            "20240101-000000",
            "https://e/vf2",
        )]);

        let resolved = index
            .resolve(
                &DeviceIndex::default(),
                "VISIONFIVE2",
                &ImageFilter::default(),
            )
            .unwrap();
        assert_eq!(resolved.link, "https://e/vf2");

        assert!(matches!(
            index.resolve(
                &DeviceIndex::default(),
                "visionfive-2",
                &ImageFilter::default()
            ),
            Err(Error::NoImage { .. })
        ));
    }

    #[test]
    fn narrows_ambiguous_match_with_arch_or_variant() {
        let index = ImageIndex::from(vec![
            image(
                Arch::Riscv,
                "generic",
                "23-beige-preview",
                "20240101-000000",
                "https://e/rv",
            ),
            image(
                Arch::Arm64,
                "generic",
                "25-crimson-immutable",
                "20250101-000000",
                "https://e/arm",
            ),
        ]);
        let devices = DeviceIndex::default();

        assert!(matches!(
            index.resolve(&devices, "generic", &ImageFilter::default()),
            Err(Error::Ambiguous { candidates, .. }) if candidates.len() == 2
        ));

        let by_arch = ImageFilter {
            arch: Some(Arch::Arm64),
            ..ImageFilter::default()
        };
        assert_eq!(
            index.resolve(&devices, "generic", &by_arch).unwrap().link,
            "https://e/arm"
        );

        let by_variant = ImageFilter {
            variant: Some("beige"),
            ..ImageFilter::default()
        };
        assert_eq!(
            index
                .resolve(&devices, "generic", &by_variant)
                .unwrap()
                .link,
            "https://e/rv"
        );
    }

    #[test]
    fn filters_by_variant_and_date() {
        let index = ImageIndex::from(vec![
            image(
                Arch::Riscv,
                "k1",
                "23-beige-preview",
                "20240101-000000",
                "https://e/beige",
            ),
            image(
                Arch::Riscv,
                "k1",
                "25-crimson-preview",
                "20250101-000000",
                "https://e/crimson",
            ),
        ]);

        let variant = ImageFilter {
            variant: Some("beige"),
            ..ImageFilter::default()
        };
        assert_eq!(
            index
                .resolve(&DeviceIndex::default(), "k1", &variant)
                .unwrap()
                .link,
            "https://e/beige"
        );

        let dated = ImageFilter {
            date: Some("2024-01-01"),
            ..ImageFilter::default()
        };
        assert_eq!(
            index
                .resolve(&DeviceIndex::default(), "k1", &dated)
                .unwrap()
                .link,
            "https://e/beige"
        );
    }

    #[test]
    fn filters_images_by_arch_device_and_latest() {
        let index = ImageIndex::parse(SAMPLE).unwrap();

        let all = index.filter(&ImageQuery::default());
        assert_eq!(all.len(), 4);

        let jh7110 = index.filter(&ImageQuery {
            device: Some("JH"),
            filter: ImageFilter {
                arch: Some(Arch::Riscv),
                ..ImageFilter::default()
            },
            latest: false,
        });
        assert_eq!(jh7110.len(), 2);

        let latest = index.filter(&ImageQuery {
            device: Some("JH"),
            filter: ImageFilter {
                arch: Some(Arch::Riscv),
                ..ImageFilter::default()
            },
            latest: true,
        });
        assert_eq!(latest.len(), 1);
        assert_eq!(latest[0].device, "jh7110");
        assert_eq!(latest[0].variant, "25-crimson-preview");

        let beige = index.filter(&ImageQuery {
            filter: ImageFilter {
                variant: Some("BEIGE"),
                ..ImageFilter::default()
            },
            ..ImageQuery::default()
        });
        assert_eq!(beige.len(), 1);
        assert_eq!(beige[0].device, "jh7110");

        assert!(
            index
                .filter(&ImageQuery {
                    filter: ImageFilter {
                        variant: Some("nonexistent"),
                        ..ImageFilter::default()
                    },
                    ..ImageQuery::default()
                })
                .is_empty()
        );
    }

    #[test]
    fn reports_missing_images() {
        let index = ImageIndex::from(vec![image(
            Arch::Riscv,
            "k1",
            "v",
            "20240101-000000",
            "https://e/a",
        )]);

        assert!(matches!(
            index.resolve(&DeviceIndex::default(), "nope", &ImageFilter::default()),
            Err(Error::NoImage { .. })
        ));

        let missing_variant = ImageFilter {
            variant: Some("nonexistent"),
            ..ImageFilter::default()
        };
        assert!(matches!(
            index.resolve(&DeviceIndex::default(), "k1", &missing_variant),
            Err(Error::NoImage { .. })
        ));
    }
}

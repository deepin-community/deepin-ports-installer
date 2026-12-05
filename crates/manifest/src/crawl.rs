//! Regenerate the bundled `images.toml` manifest by crawling the Deepin Ports
//! image repository.
//!
//! The repository serves an Apache "fancy" directory index. The crawler walks
//! `<base>/<date>/<arch>/` and turns every `deepin-*.{iso,tar.xz,tar.gz}` file
//! into an [`Image`] record.

use std::path::Path;

use astral_html::Document;
use futures_util::stream::{self, StreamExt, TryStreamExt};

use shared::catalog::date;
use shared::catalog::{Arch, Image, ImageIndex};

/// Errors produced while crawling the image repository.
#[derive(Debug, thiserror::Error)]
pub enum Error {
    /// Fetching a listing failed.
    #[error(transparent)]
    Fetch(#[from] shared::fetch::Error),

    /// A directory listing is not valid HTML.
    #[error("invalid HTML listing: {0}")]
    Html(#[from] astral_html::Error),

    /// The index could not be serialized.
    #[error(transparent)]
    Index(#[from] shared::catalog::Error),

    /// The manifest could not be written to disk.
    #[error(transparent)]
    Io(#[from] shared::fsx::Error),
}

/// Repository that hosts the Deepin Ports images.
const BASE: &str = "https://ci.deepin.com/repo/deepin/deepin-ports/cdimage";

/// Default number of concurrent listing requests.
pub const DEFAULT_CONCURRENCY: usize = 4;

/// Crawl the image repository and build an image index.
pub async fn image_index(concurrency: usize) -> Result<ImageIndex, Error> {
    let base = BASE.trim_end_matches('/');
    let concurrency = concurrency.max(1);

    let dates: Vec<String> = parse_index(&shared::fetch::get(&format!("{base}/")).await?)?
        .into_iter()
        .filter(Entry::is_date_dir)
        .map(|entry| entry.name)
        .collect();

    let arch_lists: Vec<(String, Vec<(Arch, String)>)> = stream::iter(dates)
        .map(|date| async move {
            let entries = parse_index(&shared::fetch::get(&format!("{base}/{date}")).await?)?;
            let archs = entries
                .into_iter()
                .filter(|entry| entry.dir && entry.name != "../")
                .filter_map(|entry| {
                    let dir = entry.name.trim_end_matches('/').to_owned();
                    arch_from_dir(&dir).map(|arch| (arch, dir))
                })
                .collect();
            Ok::<_, Error>((date, archs))
        })
        .buffer_unordered(concurrency)
        .try_collect()
        .await?;

    let jobs: Vec<(String, Arch, String)> = arch_lists
        .into_iter()
        .flat_map(|(date, archs)| {
            archs
                .into_iter()
                .map(move |(arch, dir)| (date.clone(), arch, dir))
        })
        .collect();

    let images: Vec<Image> = stream::iter(jobs)
        .map(|(date, arch, dir)| async move {
            let entries = parse_index(&shared::fetch::get(&format!("{base}/{date}{dir}/")).await?)?;
            Ok::<_, Error>(
                entries
                    .iter()
                    .filter_map(|entry| entry.to_image(base, arch, &date, &dir))
                    .collect::<Vec<_>>(),
            )
        })
        .buffer_unordered(concurrency)
        .try_collect::<Vec<Vec<Image>>>()
        .await?
        .into_iter()
        .flatten()
        .collect();

    Ok(ImageIndex::from(images))
}

pub fn write_file(index: &ImageIndex, path: impl AsRef<Path>) -> Result<(), Error> {
    let document = index.to_toml()?;
    shared::fsx::write(path.as_ref(), document)?;
    Ok(())
}

/// A single file matched while crawling.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Entry {
    /// Link target as written in the index (a file name or `dir/`).
    name: String,

    dir: bool,

    /// File size in bytes; `0` for directories.
    size: u64,
}

/// Parse an Apache fancy-index page into its entries.
///
/// Every listing line is `<a href="name">…</a> … <date> <time> <size>`: the
/// anchor `href` carries the full name (the link text is truncated) and the
/// trailing token of the same line carries the size. Both are in source order
/// within the `<pre>` listing, so its anchors can be zipped with its text lines.
fn parse_index(html: &str) -> Result<Vec<Entry>, Error> {
    let document = Document::parse(html)?;

    let Some(pre) = document.elements().find(|element| element.is("pre")) else {
        return Ok(Vec::new());
    };

    let names = pre
        .descendants()
        .filter(|element| element.is("a"))
        .filter_map(|element| element.attribute("href"))
        .map(|href| href.value());

    let listing = pre.text();

    Ok(names
        .zip(listing.lines())
        .filter(|(name, _)| *name != "../")
        .map(|(name, line)| Entry {
            dir: name.ends_with('/'),
            size: line
                .split_whitespace()
                .last()
                .and_then(|token| token.parse().ok())
                .unwrap_or(0),
            name: name.to_owned(),
        })
        .collect())
}

impl Entry {
    /// Whether a listing entry is a `YYYYMMDD/` build directory.
    fn is_date_dir(&self) -> bool {
        self.dir && self.name.strip_suffix('/').is_some_and(date::is_day)
    }

    fn to_image(&self, base: &str, arch: Arch, date: &str, arch_dir: &str) -> Option<Image> {
        let stem =
            shared::archive::stem(&self.name).or_else(|| self.name.strip_suffix(".iso"))?;
        let parts: Vec<&str> = stem.split('-').collect();

        // A deepin image is `deepin-<variant>-<arch>-…`, where the variant is at
        // least three segments; the architecture may be preceded by extras such as
        // the `treeland` suffix.
        let arch_index = (parts.first() == Some(&"deepin"))
            .then(|| parts.iter().position(|part| *part == arch_dir))
            .flatten()
            .filter(|&index| index >= 4)?;

        let device = if shared::archive::is_archive(&self.name) {
            device_from(arch_index, &parts)
        } else {
            "generic".to_owned()
        };

        Some(Image {
            arch,
            device,
            variant: parts[1..4].join("-"),
            size: self.size,
            date: date::from_stem(stem).unwrap_or_default(),
            link: format!("{base}/{date}{arch_dir}/{}", self.name),
        })
    }
}

/// Map a repository architecture directory to a supported [`Arch`].
///
/// Only `riscv64` differs from the [`Arch`] slug; every other directory is
/// ignored, so images of unsupported architectures are never recorded.
fn arch_from_dir(dir: &str) -> Option<Arch> {
    match dir {
        "riscv64" => Some(Arch::Riscv),
        "arm64" => Some(Arch::Arm64),
        _ => None,
    }
}

/// Derive the device slug from a file name split on `-`.
///
/// Everything between the architecture segment and the trailing date/time pair
/// is the device slug, e.g. `k1-cloud`; an archive without one is `generic`.
fn device_from(arch_index: usize, parts: &[&str]) -> String {
    parts
        .get(arch_index + 1..parts.len().saturating_sub(2))
        .map(|parts| parts.join("-"))
        .filter(|device| !device.is_empty())
        .unwrap_or_else(|| "generic".to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    const SAMPLE: &str = r#"<html>
<head><title>Index of /x/</title></head>
<body bgcolor="white"><pre><a href="../">../</a>
<a href="deepin-25-crimson-immutable-riscv64-20250625-171832.iso">deepin-25-crimson-immutable-riscv64-20250625-17..&gt;</a> 25-Jun-2025 17:24          4893435904
<a href="deepin-25-crimson-preview-riscv64-dp1000-20250625-030117.tar.xz">deepin-25-crimson-preview-riscv64-dp1000-202506..&gt;</a> 25-Jun-2025 13:35          3908305680
<a href="report/">report/</a>                                            25-Jun-2025 17:24                   -
</pre></body></html>"#;

    fn entry(name: &str, size: u64) -> Entry {
        Entry {
            dir: name.ends_with('/'),
            name: name.to_owned(),
            size,
        }
    }

    #[test]
    fn parses_entries_with_sizes_and_directories() {
        let entries = parse_index(SAMPLE).unwrap();
        assert_eq!(entries.len(), 3);

        assert_eq!(
            entries[0].name,
            "deepin-25-crimson-immutable-riscv64-20250625-171832.iso"
        );
        assert_eq!(entries[0].size, 4893435904);
        assert_eq!(entries[1].size, 3908305680);
        assert!(entries[2].dir);
        assert_eq!(entries[2].name, "report/");
    }

    #[test]
    fn date_directories_are_recognized() {
        assert!(entry("20250625/", 0).is_date_dir());
        assert!(!entry("treeland/", 0).is_date_dir());
        assert!(!entry("20250625", 0).is_date_dir());
    }

    #[test]
    fn maps_supported_architectures_only() {
        assert_eq!(arch_from_dir("riscv64"), Some(Arch::Riscv));
        assert_eq!(arch_from_dir("arm64"), Some(Arch::Arm64));
        assert_eq!(arch_from_dir("amd64"), None);
        assert_eq!(arch_from_dir("loong64"), None);
        assert_eq!(arch_from_dir("mips64el"), None);
    }

    #[test]
    fn builds_device_records() {
        let entry = entry(
            "deepin-25-crimson-preview-riscv64-k1-cloud-20250806-180508.tar.xz",
            4097381076,
        );
        let image = entry
            .to_image("https://example.com", Arch::Riscv, "20250806/", "riscv64")
            .unwrap();

        assert_eq!(image.arch, Arch::Riscv);
        assert_eq!(image.device, "k1-cloud");
        assert_eq!(image.variant, "25-crimson-preview");
        assert_eq!(image.date, "20250806-180508");
        assert_eq!(image.size, 4097381076);
        assert_eq!(
            image.link,
            "https://example.com/20250806/riscv64/deepin-25-crimson-preview-riscv64-k1-cloud-20250806-180508.tar.xz"
        );
    }

    #[test]
    fn isos_are_generic() {
        let entry = entry(
            "deepin-23-beige-preview-riscv64-20250107-145422.iso",
            3621724160,
        );
        let image = entry
            .to_image("https://example.com", Arch::Riscv, "20250107/", "riscv64")
            .unwrap();

        assert_eq!(image.device, "generic");
        assert_eq!(image.variant, "23-beige-preview");
    }

    #[test]
    fn ignores_other_architectures_and_non_images() {
        let arch = "riscv64";
        assert!(
            entry("deepin-23-beige-preview-arm64-20240613-112412.iso", 1)
                .to_image("https://example.com", Arch::Riscv, "20240613/", arch)
                .is_none()
        );
        assert!(
            entry("md5sum_riscv64.txt", 36)
                .to_image("https://example.com", Arch::Riscv, "20250625/", arch)
                .is_none()
        );
        assert!(
            entry("report/", 0)
                .to_image("https://example.com", Arch::Riscv, "20250625/", arch)
                .is_none()
        );
    }

    #[test]
    fn extracts_timestamp_before_trailing_suffixes() {
        let image = entry(
            "deepin-23-beige-beta3-arm64-20240111-115726_kernel-6.7.iso",
            4572413952,
        )
        .to_image("https://example.com", Arch::Arm64, "20240111/", "arm64")
        .unwrap();

        assert_eq!(image.date, "20240111-115726");
        assert_eq!(image.variant, "23-beige-beta3");
    }

    #[test]
    fn accepts_variants_with_extra_segments_on_isos_and_archives() {
        let iso = entry(
            "deepin-23-beige-preview-treeland-arm64-20240705-135729.iso",
            3676411904,
        )
        .to_image("https://example.com", Arch::Arm64, "20240705/", "arm64")
        .unwrap();

        assert_eq!(iso.variant, "23-beige-preview");
        assert_eq!(iso.device, "generic");
        assert_eq!(iso.date, "20240705-135729");

        let archive = entry(
            "deepin-23-beige-preview-treeland-riscv64-k1-20240705-135729.tar.xz",
            1234,
        )
        .to_image("https://example.com", Arch::Riscv, "20240705/", "riscv64")
        .unwrap();

        assert_eq!(archive.variant, "23-beige-preview");
        assert_eq!(archive.device, "k1");
        assert_eq!(archive.date, "20240705-135729");
    }
}

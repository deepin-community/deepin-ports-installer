use std::io::IsTerminal;
use std::time::Duration;

use anyhow::Result;
use comfy_table::{Cell, ContentArrangement, Table, presets};
use humansize::{BINARY, format_size};
use indicatif::{ProgressBar, ProgressStyle};
use serde::ser::{SerializeMap, Serializer};
use serde::{Serialize, ser};
use shared::Amount;
use shared::cache::CacheInfo;
use shared::catalog::{DeviceGroup, Image};
use shared::manifest::ManifestInfo;
use shared::targets::Target;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, clap::ValueEnum)]
pub enum OutputFormat {
    #[default]
    Table,
    Json,
    Toml,
}

struct TomlList<'a, T> {
    key: &'a str,
    items: &'a [T],
}

impl<T: Serialize> Serialize for TomlList<'_, T> {
    fn serialize<S: Serializer>(&self, serializer: S) -> std::result::Result<S::Ok, S::Error> {
        let mut map = serializer.serialize_map(Some(1))?;
        map.serialize_entry(self.key, self.items)?;
        ser::SerializeMap::end(map)
    }
}

pub fn list<T: Serialize>(
    items: &[T],
    toml_key: &str,
    format: OutputFormat,
    headers: &[&str],
    row: impl Fn(&T) -> Vec<String>,
) -> Result<()> {
    match format {
        OutputFormat::Json => print_document(&serde_json::to_string_pretty(items)?),
        OutputFormat::Toml => {
            let document = toml::to_string_pretty(&TomlList {
                key: toml_key,
                items,
            })?;
            print_document(&document)
        }
        OutputFormat::Table => {
            let rows = items.iter().map(row).collect::<Vec<_>>();
            print_table(headers, &rows);
            Ok(())
        }
    }
}

pub fn devices(groups: &[&DeviceGroup], format: OutputFormat) -> Result<()> {
    list(
        groups,
        "devices",
        format,
        &["Arch", "SOC", "Platform", "Devices", "Flash"],
        |group| device_row(group),
    )
}

pub fn images(images: &[&Image], format: OutputFormat) -> Result<()> {
    list(
        images,
        "images",
        format,
        &["Arch", "Device", "Variant", "Date", "Size"],
        |image| image_row(image),
    )
}

pub fn targets(targets: &[Target], format: OutputFormat) -> Result<()> {
    list(
        targets,
        "targets",
        format,
        &[
            "Device",
            "Size",
            "Bus",
            "Table",
            "Removable",
            "System",
            "Read-only",
            "Description",
            "Mountpoints",
        ],
        target_row,
    )
}

pub fn cache_info(info: &CacheInfo, format: OutputFormat) -> Result<()> {
    match format {
        OutputFormat::Json => print_document(&serde_json::to_string_pretty(info)?),
        OutputFormat::Toml => print_document(&toml::to_string_pretty(info)?),
        OutputFormat::Table => {
            let rows = vec![
                vec![
                    "Cache directory".to_owned(),
                    info.cache_dir.display().to_string(),
                ],
                vec![
                    "Default directory".to_owned(),
                    info.default_cache_dir.display().to_string(),
                ],
                vec![
                    "Images directory".to_owned(),
                    info.images_dir.display().to_string(),
                ],
                vec![
                    "Config file".to_owned(),
                    info.config_path.display().to_string(),
                ],
                vec!["Custom directory".to_owned(), yes_no(info.is_custom)],
                vec![
                    "Cache size".to_owned(),
                    format_size(info.size_bytes, BINARY.decimal_places(1)),
                ],
                vec!["Cached files".to_owned(), info.file_count.to_string()],
            ];
            print_table(&["Field", "Value"], &rows);
            Ok(())
        }
    }
}

pub fn manifest_info(info: &ManifestInfo, format: OutputFormat) -> Result<()> {
    match format {
        OutputFormat::Json => print_document(&serde_json::to_string_pretty(info)?),
        OutputFormat::Toml => print_document(&toml::to_string_pretty(info)?),
        OutputFormat::Table => {
            let rows = vec![
                vec!["Source URL".to_owned(), info.url.clone()],
                vec!["Cache file".to_owned(), info.path.display().to_string()],
                vec!["Cached".to_owned(), yes_no(info.cached)],
                vec!["Images".to_owned(), info.image_count.to_string()],
                vec![
                    "Size".to_owned(),
                    format_size(info.size_bytes, BINARY.decimal_places(1)),
                ],
            ];
            print_table(&["Field", "Value"], &rows);
            Ok(())
        }
    }
}

fn device_row(group: &DeviceGroup) -> Vec<String> {
    let flash = if group.flash_via.is_empty() {
        "-".to_owned()
    } else {
        group
            .flash_via
            .iter()
            .map(ToString::to_string)
            .collect::<Vec<_>>()
            .join(", ")
    };

    vec![
        group.arch.to_string(),
        group.soc.clone(),
        group.platform.clone(),
        group.devices.join(", "),
        flash,
    ]
}

fn image_row(image: &Image) -> Vec<String> {
    vec![
        image.arch.to_string(),
        image.device.clone(),
        image.variant.clone(),
        image.date.to_string(),
        format_size(image.size, BINARY.decimal_places(1)),
    ]
}

fn target_row(target: &Target) -> Vec<String> {
    vec![
        target.device.display().to_string(),
        target
            .size
            .map(|size| format_size(size, BINARY.decimal_places(1)))
            .unwrap_or_else(|| "-".to_owned()),
        target.bus_type.to_string(),
        target
            .partition_table
            .map(|table| table.to_string())
            .unwrap_or_else(|| "-".to_owned()),
        yes_no(target.is_removable),
        yes_no(target.is_system),
        yes_no(target.is_read_only),
        target.description.clone(),
        if target.mountpoints.is_empty() {
            "-".to_owned()
        } else {
            target
                .mountpoints
                .iter()
                .map(|mountpoint| mountpoint.path.display().to_string())
                .collect::<Vec<_>>()
                .join(", ")
        },
    ]
}

fn yes_no(value: bool) -> String {
    if value { "yes" } else { "no" }.to_owned()
}

fn print_document(document: &str) -> Result<()> {
    print!("{document}");
    if !document.ends_with('\n') {
        println!();
    }
    Ok(())
}

// Piped output must stay machine readable: no borders, no terminal-width
// wrapping, one record per line.
fn print_table(headers: &[&str], rows: &[Vec<String>]) {
    if std::io::stdout().is_terminal() {
        print_fancy_table(headers, rows);
    } else {
        print_plain_table(headers, rows);
    }
}

fn print_fancy_table(headers: &[&str], rows: &[Vec<String>]) {
    let mut table = Table::new();
    table.load_style(presets::ASCII_MARKDOWN);
    table.set_content_arrangement(ContentArrangement::Dynamic);

    table.set_header(headers.iter().map(Cell::new));
    for row in rows {
        table.add_row(row.iter().map(Cell::new));
    }

    println!("{}", table.trim_fmt());
}

fn print_plain_table(headers: &[&str], rows: &[Vec<String>]) {
    println!("{}", headers.join("\t"));
    for row in rows {
        println!("{}", row.join("\t"));
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum BarMode {
    Determinate,
    Indeterminate,
}

pub struct PhaseBar {
    bar: ProgressBar,
    mode: BarMode,
    last_logged_percent: Option<u64>,
}

impl PhaseBar {
    pub fn new(quiet: bool) -> Self {
        let bar = if quiet {
            ProgressBar::hidden()
        } else {
            let bar = ProgressBar::new(0);
            bar.set_style(determinate_style());
            bar
        };

        Self {
            bar,
            mode: BarMode::Determinate,
            last_logged_percent: None,
        }
    }

    pub fn update(&mut self, label: &str, amount: Amount) {
        self.bar.set_message(label.to_owned());

        if let Some(total) = amount.total {
            if self.mode != BarMode::Determinate {
                self.bar.disable_steady_tick();
                self.bar.set_style(determinate_style());
                self.bar.reset_elapsed();
                self.mode = BarMode::Determinate;
            }
            self.bar.set_length(total);
            self.bar.set_position(amount.done);

            if self.bar.is_hidden()
                && let Some(percent) = amount.percent()
                && self
                    .last_logged_percent
                    .is_none_or(|last| percent >= last + 10)
            {
                self.last_logged_percent = Some(percent);
                log::info!("{label}: {percent}%");
            }
        } else if self.mode != BarMode::Indeterminate {
            self.bar.set_style(indeterminate_style());
            self.bar.set_length(0);
            self.bar.set_position(0);
            self.bar.reset_elapsed();
            if !self.bar.is_hidden() {
                self.bar.enable_steady_tick(Duration::from_millis(100));
            }
            self.mode = BarMode::Indeterminate;
        }
    }

    pub fn update_flash(&mut self, progress: &shared::flash::Progress) {
        self.update(progress.phase.as_str(), progress.amount);
    }

    pub fn finish_and_clear(self) {
        self.bar.finish_and_clear();
    }
}

impl Drop for PhaseBar {
    fn drop(&mut self) {
        self.bar.finish_and_clear();
    }
}

fn determinate_style() -> ProgressStyle {
    ProgressStyle::with_template(
        "{msg:>10} [{bar:40}] {bytes}/{total_bytes} ({percent}%) {bytes_per_sec} ETA {eta}",
    )
    .expect("progress template is valid")
    .progress_chars("#>-")
}

fn indeterminate_style() -> ProgressStyle {
    ProgressStyle::with_template("{msg:>10} {spinner} {elapsed_precise}")
        .expect("spinner template is valid")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[derive(Serialize)]
    struct Item {
        name: &'static str,
    }

    #[test]
    fn toml_list_serializes_array_of_tables_and_empty_lists() {
        let filled = toml::to_string_pretty(&TomlList {
            key: "items",
            items: &[Item { name: "alpha" }, Item { name: "beta" }],
        })
        .unwrap();
        assert!(filled.contains("[[items]]"));
        assert!(filled.contains("name = \"alpha\""));

        let empty = toml::to_string_pretty(&TomlList::<Item> {
            key: "items",
            items: &[],
        })
        .unwrap();
        assert_eq!(empty.trim(), "items = []");
    }
}

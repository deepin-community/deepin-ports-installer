//! Remote image label metadata fetching and caching (`<config_dir>/image-labels.json`).

use std::collections::BTreeMap;
use std::io::ErrorKind;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

pub const URL: &str = "https://github.com/deepin-community/sig-deepin-ports/raw/refs/heads/master/assets/image-labels.json";
pub const FILE_NAME: &str = "image-labels.json";

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error(transparent)]
    Config(#[from] crate::config::Error),

    #[error(transparent)]
    Io(#[from] crate::fsx::Error),

    #[error(transparent)]
    Fetch(#[from] crate::fetch::Error),

    #[error("failed to parse cached image labels `{path}`")]
    Parse {
        path: PathBuf,
        #[source]
        source: serde_json::Error,
    },

    #[error("failed to parse remote image labels from `{url}`")]
    ParseRemote {
        url: String,
        #[source]
        source: serde_json::Error,
    },
}

#[derive(Debug, Clone, PartialEq, Eq, Deserialize, Serialize)]
pub struct ImageLabel {
    pub title: String,
    pub color: String,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Deserialize, Serialize)]
pub struct ImageLabels {
    #[serde(default)]
    pub types: BTreeMap<String, ImageLabel>,
}

impl ImageLabels {
    pub fn parse(raw: &str) -> Result<Self, serde_json::Error> {
        serde_json::from_str(raw)
    }

    pub fn type_label(&self, variant: &str) -> Option<&ImageLabel> {
        self.types.get(variant)
    }
}

fn path() -> Result<PathBuf, Error> {
    Ok(crate::config::config_dir()?.join(FILE_NAME))
}

pub fn load_cached() -> Result<Option<ImageLabels>, Error> {
    load_cached_from(&path()?)
}

fn load_cached_from(path: &Path) -> Result<Option<ImageLabels>, Error> {
    let raw = match std::fs::read_to_string(path) {
        Ok(raw) => raw,
        Err(err) if err.kind() == ErrorKind::NotFound => return Ok(None),
        Err(err) => return Err(crate::fsx::Error::read(path, err).into()),
    };

    ImageLabels::parse(&raw)
        .map(Some)
        .map_err(|source| Error::Parse {
            path: path.to_path_buf(),
            source,
        })
}

fn write_atomic(path: &Path, raw_json: &str) -> Result<(), Error> {
    crate::fsx::create_parents(path)?;
    let temp = crate::fsx::Sibling::new(path, crate::fsx::Mode::Discard);
    crate::fsx::write(temp.path(), raw_json)?;
    temp.commit_file()?;
    Ok(())
}

pub async fn refresh() -> Result<ImageLabels, Error> {
    let path = path()?;
    let raw_json = crate::fetch::get(URL).await?;
    let labels = ImageLabels::parse(&raw_json).map_err(|source| Error::ParseRemote {
        url: URL.to_owned(),
        source,
    })?;
    write_atomic(&path, &raw_json)?;
    Ok(labels)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutils::Workspace;

    const SAMPLE_JSON: &str = r#"{
        "tags": {
            "latest": { "title": "最新版本", "color": "success" }
        },
        "types": {
            "25-crimson-preview": { "title": "25 预览版", "color": "success" },
            "next-crimson-preview": { "title": "Next 预览版 (不稳定)", "color": "warning" }
        }
    }"#;

    #[test]
    fn parses_and_caches_image_labels() {
        let root = Workspace::new("deepin-ports-labels", "cache");
        let path = root.join("config/image-labels.json");

        assert_eq!(load_cached_from(&path).unwrap(), None);

        let parsed = ImageLabels::parse(SAMPLE_JSON).unwrap();
        assert_eq!(parsed.types.len(), 2);
        assert_eq!(
            parsed.type_label("next-crimson-preview"),
            Some(&ImageLabel {
                title: "Next 预览版 (不稳定)".to_owned(),
                color: "warning".to_owned(),
            })
        );
        assert!(parsed.type_label("unknown").is_none());

        write_atomic(&path, SAMPLE_JSON).unwrap();
        let loaded = load_cached_from(&path).unwrap().unwrap();
        assert_eq!(loaded, parsed);

        write_atomic(&path, "{not valid json").unwrap();
        assert!(matches!(load_cached_from(&path), Err(Error::Parse { .. })));
    }
}

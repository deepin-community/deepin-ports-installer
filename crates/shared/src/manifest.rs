//! Remote image manifest fetching and config-directory caching (`<config_dir>/images.json`).

use std::io::ErrorKind;
use std::path::{Path, PathBuf};

use serde::Serialize;

use crate::catalog::ImageIndex;

pub const URL: &str = "https://ci.deepin.com/repo/deepin/deepin-ports/cdimage/images.json";
pub const FILE_NAME: &str = "images.json";

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error(transparent)]
    Config(#[from] crate::config::Error),

    #[error(transparent)]
    Io(#[from] crate::fsx::Error),

    #[error(transparent)]
    Fetch(#[from] crate::fetch::Error),

    #[error("cached image manifest `{path}` is missing")]
    Missing { path: PathBuf },

    #[error("failed to parse cached image manifest `{path}`")]
    Parse {
        path: PathBuf,
        #[source]
        source: crate::catalog::Error,
    },

    #[error("failed to parse remote image manifest from `{url}`")]
    ParseRemote {
        url: String,
        #[source]
        source: crate::catalog::Error,
    },

    #[error(transparent)]
    Labels(#[from] crate::labels::Error),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LoadedManifest {
    pub index: ImageIndex,
    pub from_cache: bool,
    pub path: PathBuf,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ManifestInfo {
    pub url: String,
    pub path: PathBuf,
    pub cached: bool,
    pub image_count: usize,
    pub size_bytes: u64,
}

pub fn path() -> Result<PathBuf, Error> {
    Ok(crate::config::config_dir()?.join(FILE_NAME))
}

pub fn load_cached() -> Result<Option<ImageIndex>, Error> {
    load_cached_from(&path()?)
}

fn load_cached_from(path: &Path) -> Result<Option<ImageIndex>, Error> {
    let raw = match std::fs::read_to_string(path) {
        Ok(raw) => raw,
        Err(err) if err.kind() == ErrorKind::NotFound => return Ok(None),
        Err(err) => return Err(crate::fsx::Error::read(path, err).into()),
    };

    ImageIndex::parse(&raw)
        .map(Some)
        .map_err(|source| Error::Parse {
            path: path.to_path_buf(),
            source,
        })
}

pub fn load_required() -> Result<ImageIndex, Error> {
    let manifest_path = path()?;
    load_cached_from(&manifest_path)?.ok_or(Error::Missing {
        path: manifest_path,
    })
}

fn write_atomic(path: &Path, raw_json: &str) -> Result<(), Error> {
    crate::fsx::create_parents(path)?;
    let temp = crate::fsx::Sibling::new(path, crate::fsx::Mode::Discard);
    crate::fsx::write(temp.path(), raw_json)?;
    temp.commit_file()?;
    Ok(())
}

pub async fn refresh() -> Result<LoadedManifest, Error> {
    let path = path()?;
    let (raw_json, _) = tokio::try_join!(
        async { crate::fetch::get(URL).await.map_err(Error::from) },
        async { crate::labels::refresh().await.map_err(Error::from) },
    )?;
    let index = ImageIndex::parse(&raw_json).map_err(|source| Error::ParseRemote {
        url: URL.to_owned(),
        source,
    })?;
    write_atomic(&path, &raw_json)?;

    Ok(LoadedManifest {
        index,
        from_cache: false,
        path,
    })
}

pub async fn ensure() -> Result<LoadedManifest, Error> {
    let path = path()?;
    let cached_index = load_cached_from(&path);
    let cached_labels = crate::labels::load_cached();

    match (cached_index, cached_labels) {
        (Ok(Some(index)), Ok(Some(_))) => Ok(LoadedManifest {
            index,
            from_cache: true,
            path,
        }),
        (Err(err), _) if !matches!(err, Error::Parse { .. }) => Err(err),
        (_, Err(err)) if !matches!(err, crate::labels::Error::Parse { .. }) => {
            Err(Error::Labels(err))
        }
        _ => refresh().await,
    }
}

pub fn inspect() -> Result<ManifestInfo, Error> {
    inspect_at(&path()?)
}

fn inspect_at(path: &Path) -> Result<ManifestInfo, Error> {
    let meta = match std::fs::metadata(path) {
        Ok(meta) => meta,
        Err(err) if err.kind() == ErrorKind::NotFound => {
            return Ok(ManifestInfo {
                url: URL.to_owned(),
                path: path.to_path_buf(),
                cached: false,
                image_count: 0,
                size_bytes: 0,
            });
        }
        Err(err) => return Err(crate::fsx::Error::read(path, err).into()),
    };

    let image_count = load_cached_from(path)?
        .map(|index| index.images().len())
        .unwrap_or(0);

    Ok(ManifestInfo {
        url: URL.to_owned(),
        path: path.to_path_buf(),
        cached: true,
        image_count,
        size_bytes: meta.len(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutils::Workspace;

    const SAMPLE_JSON: &str = r#"[
        {
            "type": "25-crimson-preview",
            "size": "3652822392",
            "device": "jh7110",
            "arch": "riscv64",
            "date": "20250603-113217",
            "link": "https://example.com/jh7110.tar.xz"
        }
    ]"#;

    #[test]
    fn caches_loads_and_inspects_manifest_file() {
        let root = Workspace::new("deepin-ports-manifest", "cache");
        let path = root.join("config/images.json");

        assert_eq!(load_cached_from(&path).unwrap(), None);
        assert!(!inspect_at(&path).unwrap().cached);

        write_atomic(&path, SAMPLE_JSON).unwrap();
        let loaded = load_cached_from(&path).unwrap().unwrap();
        assert_eq!(loaded.images().len(), 1);

        let info = inspect_at(&path).unwrap();
        assert!(info.cached);
        assert_eq!(info.image_count, 1);
        assert_eq!(info.size_bytes, SAMPLE_JSON.len() as u64);

        write_atomic(&path, "{not valid json").unwrap();
        assert!(matches!(load_cached_from(&path), Err(Error::Parse { .. })));
    }
}

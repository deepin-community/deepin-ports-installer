//! Cache inspection, directory configuration, and cleanup under `<cache_dir>/images`.

use std::io::ErrorKind;
use std::path::{Path, PathBuf};

use serde::Serialize;

use crate::config::{self, Config};

pub const IMAGES_SUBDIR: &str = "images";

pub fn images_dir(cache_root: &Path) -> PathBuf {
    cache_root.join(IMAGES_SUBDIR)
}

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error(transparent)]
    Config(#[from] config::Error),

    #[error(transparent)]
    Io(#[from] crate::fsx::Error),
}

#[derive(Debug, Default, PartialEq, Eq)]
struct CacheUsage {
    size_bytes: u64,
    file_count: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct CacheInfo {
    pub cache_dir: PathBuf,
    pub default_cache_dir: PathBuf,
    pub images_dir: PathBuf,
    pub config_path: PathBuf,
    pub is_custom: bool,
    pub size_bytes: u64,
    pub file_count: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct ClearReport {
    pub images_dir: PathBuf,
    pub freed_bytes: u64,
    pub removed_files: u64,
}

fn images_metadata(cache_root: &Path) -> Result<Option<(PathBuf, std::fs::Metadata)>, Error> {
    let root = images_dir(cache_root);
    match std::fs::symlink_metadata(&root) {
        Ok(meta) => Ok(Some((root, meta))),
        Err(err) if err.kind() == ErrorKind::NotFound => Ok(None),
        Err(err) => Err(crate::fsx::Error::read(&root, err).into()),
    }
}

fn usage_in(cache_root: &Path) -> Result<CacheUsage, Error> {
    let Some((root, meta)) = images_metadata(cache_root)? else {
        return Ok(CacheUsage::default());
    };
    if !meta.is_dir() {
        return Ok(CacheUsage::default());
    }

    let mut usage = CacheUsage::default();
    let mut pending = vec![root];

    while let Some(directory) = pending.pop() {
        let entries = std::fs::read_dir(&directory)
            .map_err(|source| crate::fsx::Error::read(&directory, source))?;

        for entry in entries {
            let entry = entry.map_err(|source| crate::fsx::Error::read(&directory, source))?;
            let path = entry.path();
            let file_type = entry
                .file_type()
                .map_err(|source| crate::fsx::Error::read(&path, source))?;

            if file_type.is_symlink() {
                continue;
            } else if file_type.is_dir() {
                pending.push(path);
            } else if file_type.is_file() {
                let meta = std::fs::symlink_metadata(&path)
                    .map_err(|source| crate::fsx::Error::read(&path, source))?;
                usage.size_bytes = usage.size_bytes.saturating_add(meta.len());
                usage.file_count = usage.file_count.saturating_add(1);
            }
        }
    }

    Ok(usage)
}

/// Remove `<cache_root>/images` without following symlinks or touching sibling files.
pub fn clear_in(cache_root: &Path) -> Result<ClearReport, Error> {
    let Some((root, meta)) = images_metadata(cache_root)? else {
        return Ok(ClearReport {
            images_dir: images_dir(cache_root),
            freed_bytes: 0,
            removed_files: 0,
        });
    };
    if !meta.is_dir() {
        return Err(Error::Config(config::Error::NotADirectory { path: root }));
    }

    let mut report = ClearReport {
        images_dir: root.clone(),
        freed_bytes: 0,
        removed_files: 0,
    };
    clear_dir_contents(&root, &mut report)?;
    std::fs::remove_dir(&root).map_err(|source| crate::fsx::Error::write(&root, source))?;
    Ok(report)
}

fn clear_dir_contents(directory: &Path, report: &mut ClearReport) -> Result<(), Error> {
    let entries = std::fs::read_dir(directory)
        .map_err(|source| crate::fsx::Error::read(directory, source))?;

    for entry in entries {
        let entry = entry.map_err(|source| crate::fsx::Error::read(directory, source))?;
        let path = entry.path();
        let file_type = entry
            .file_type()
            .map_err(|source| crate::fsx::Error::read(&path, source))?;

        if file_type.is_symlink() {
            std::fs::remove_file(&path)
                .map_err(|source| crate::fsx::Error::write(&path, source))?;
        } else if file_type.is_dir() {
            clear_dir_contents(&path, report)?;
            std::fs::remove_dir(&path)
                .map_err(|source| crate::fsx::Error::write(&path, source))?;
        } else {
            let meta = std::fs::symlink_metadata(&path)
                .map_err(|source| crate::fsx::Error::read(&path, source))?;
            std::fs::remove_file(&path)
                .map_err(|source| crate::fsx::Error::write(&path, source))?;
            report.freed_bytes = report.freed_bytes.saturating_add(meta.len());
            report.removed_files = report.removed_files.saturating_add(1);
        }
    }

    Ok(())
}

struct Store {
    config_path: PathBuf,
    default_cache_dir: PathBuf,
}

impl Store {
    fn open() -> Result<Self, Error> {
        Ok(Self {
            config_path: config::config_path()?,
            default_cache_dir: config::default_cache_dir()?,
        })
    }

    fn inspect(&self) -> Result<CacheInfo, Error> {
        let config = Config::load_from(&self.config_path)?;
        self.build_info(&config)
    }

    fn set_dir(&self, path: &Path) -> Result<CacheInfo, Error> {
        let mut config = Config::load_from(&self.config_path)?;
        config.set_cache_dir(path, &self.default_cache_dir)?;
        config.save_to(&self.config_path)?;
        self.build_info(&config)
    }

    fn reset_dir(&self) -> Result<CacheInfo, Error> {
        let mut config = Config::load_from(&self.config_path)?;
        config.reset_cache_dir();
        config.save_to(&self.config_path)?;
        self.build_info(&config)
    }

    fn clear(&self) -> Result<ClearReport, Error> {
        let config = Config::load_from(&self.config_path)?;
        clear_in(&config.resolved_cache_dir(&self.default_cache_dir))
    }

    fn build_info(&self, config: &Config) -> Result<CacheInfo, Error> {
        let normalized_default = config::normalize_path(&self.default_cache_dir);
        let cache_dir = config.resolved_cache_dir(&normalized_default);
        let usage = usage_in(&cache_dir)?;

        Ok(CacheInfo {
            images_dir: images_dir(&cache_dir),
            is_custom: config.cache.dir().is_some() && cache_dir != normalized_default,
            cache_dir,
            default_cache_dir: normalized_default,
            config_path: self.config_path.clone(),
            size_bytes: usage.size_bytes,
            file_count: usage.file_count,
        })
    }
}

pub fn inspect() -> Result<CacheInfo, Error> {
    Store::open()?.inspect()
}

pub fn set_dir(path: &Path) -> Result<CacheInfo, Error> {
    Store::open()?.set_dir(path)
}

pub fn reset_dir() -> Result<CacheInfo, Error> {
    Store::open()?.reset_dir()
}

pub fn clear() -> Result<ClearReport, Error> {
    Store::open()?.clear()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutils::Workspace;

    #[test]
    fn empty_or_missing_images_dir_reports_zero_usage_and_clears_cleanly() {
        let root = Workspace::new("deepin-ports-cache", "empty");
        assert_eq!(usage_in(&root).unwrap(), CacheUsage::default());
        assert_eq!(
            clear_in(&root).unwrap(),
            ClearReport {
                images_dir: images_dir(&root),
                freed_bytes: 0,
                removed_files: 0,
            }
        );
    }

    #[test]
    fn measures_and_clears_only_managed_images_subdirectory() {
        let root = Workspace::new("deepin-ports-cache", "clear");
        let keep_file = root.join("user-note.txt");
        std::fs::write(&keep_file, b"keep me").unwrap();

        let images = images_dir(&root);
        let unpacked = images.join("deepin-k1/sub");
        std::fs::create_dir_all(&unpacked).unwrap();
        std::fs::write(images.join("archive.tar.xz"), [1u8; 10]).unwrap();
        std::fs::write(images.join(".archive.tar.xz.part"), [2u8; 4]).unwrap();
        std::fs::write(unpacked.join("disk.img"), [3u8; 20]).unwrap();

        assert_eq!(
            usage_in(&root).unwrap(),
            CacheUsage {
                size_bytes: 34,
                file_count: 3,
            }
        );

        let report = clear_in(&root).unwrap();
        assert_eq!(report.freed_bytes, 34);
        assert_eq!(report.removed_files, 3);
        assert!(!images.exists());
        assert!(root.is_dir());
        assert_eq!(std::fs::read(&keep_file).unwrap(), b"keep me");
    }

    #[cfg(unix)]
    #[test]
    fn does_not_follow_symlinks_when_measuring_or_clearing() {
        use std::os::unix::fs::symlink;

        let root = Workspace::new("deepin-ports-cache", "symlinks");
        let outside_dir = root.join("outside");
        std::fs::create_dir_all(&outside_dir).unwrap();
        let outside_file = outside_dir.join("secret.img");
        std::fs::write(&outside_file, b"untouched").unwrap();

        let images = images_dir(&root);
        std::fs::create_dir_all(&images).unwrap();
        std::fs::write(images.join("real.img"), b"12345").unwrap();
        symlink(&outside_dir, images.join("link-to-outside")).unwrap();

        assert_eq!(
            usage_in(&root).unwrap(),
            CacheUsage {
                size_bytes: 5,
                file_count: 1,
            }
        );

        let report = clear_in(&root).unwrap();
        assert_eq!(report.freed_bytes, 5);
        assert_eq!(report.removed_files, 1);
        assert!(!images.exists());
        assert_eq!(std::fs::read(&outside_file).unwrap(), b"untouched");
    }

    #[test]
    fn set_inspect_clear_and_reset_end_to_end() {
        let root = Workspace::new("deepin-ports-cache", "e2e");
        let default_dir = root.join("default-cache");
        let custom_dir = root.join("custom-cache");
        let store = Store {
            config_path: root.join("config/config.toml"),
            default_cache_dir: default_dir.clone(),
        };

        let initial = store.inspect().unwrap();
        assert!(!initial.is_custom);
        assert_eq!(initial.cache_dir, default_dir);

        let updated = store.set_dir(&custom_dir).unwrap();
        assert!(updated.is_custom);
        assert_eq!(updated.cache_dir, custom_dir);

        std::fs::create_dir_all(&updated.images_dir).unwrap();
        std::fs::write(updated.images_dir.join("test.tar.xz"), [9u8; 16]).unwrap();

        let populated = store.inspect().unwrap();
        assert_eq!(populated.size_bytes, 16);
        assert_eq!(populated.file_count, 1);

        let cleared = store.clear().unwrap();
        assert_eq!(cleared.freed_bytes, 16);
        assert_eq!(cleared.removed_files, 1);

        let after_clear = store.inspect().unwrap();
        assert!(after_clear.is_custom);
        assert_eq!(after_clear.size_bytes, 0);

        let reset = store.reset_dir().unwrap();
        assert!(!reset.is_custom);
        assert_eq!(reset.cache_dir, default_dir);
    }
}

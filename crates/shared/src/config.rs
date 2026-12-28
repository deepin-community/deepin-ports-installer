//! Persistent TOML configuration for user preferences.

use std::io::ErrorKind;
use std::path::{Component, Path, PathBuf};

use directories::ProjectDirs;
use serde::{Deserialize, Serialize};

const QUALIFIER: &str = "";
const ORGANIZATION: &str = "deepin-community";
const APPLICATION: &str = "deepin-ports-installer";
const CONFIG_FILE_NAME: &str = "config.toml";

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error(transparent)]
    Io(#[from] crate::fsx::Error),

    #[error("failed to determine the platform application directories")]
    ProjectDirs,

    #[error("failed to parse configuration `{path}`")]
    Parse {
        path: PathBuf,
        #[source]
        source: Box<toml::de::Error>,
    },

    #[error("failed to serialize configuration")]
    Serialize(#[source] Box<toml::ser::Error>),

    #[error("cache directory path must not be empty")]
    EmptyCacheDir,

    #[error("`{path}` is not a directory")]
    NotADirectory { path: PathBuf },
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Config {
    #[serde(default, skip_serializing_if = "ThemeMode::is_default")]
    pub theme: ThemeMode,

    #[serde(default, skip_serializing_if = "CacheConfig::is_empty")]
    pub cache: CacheConfig,
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum ThemeMode {
    #[default]
    System,
    Light,
    Dark,
}

impl ThemeMode {
    pub fn is_default(&self) -> bool {
        *self == Self::System
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct CacheConfig {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub dir: Option<PathBuf>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ResolvedConfig {
    pub theme: ThemeMode,
    pub cache_dir: PathBuf,
    pub default_cache_dir: PathBuf,
    pub config_path: PathBuf,
    pub is_custom_cache_dir: bool,
}

impl CacheConfig {
    pub fn is_empty(&self) -> bool {
        self.dir().is_none()
    }

    pub fn dir(&self) -> Option<&Path> {
        self.dir
            .as_deref()
            .filter(|path| !path.to_string_lossy().trim().is_empty())
    }
}

fn project_dirs() -> Result<ProjectDirs, Error> {
    ProjectDirs::from(QUALIFIER, ORGANIZATION, APPLICATION).ok_or(Error::ProjectDirs)
}

pub fn config_dir() -> Result<PathBuf, Error> {
    Ok(project_dirs()?.config_dir().to_path_buf())
}

pub fn config_path() -> Result<PathBuf, Error> {
    Ok(config_dir()?.join(CONFIG_FILE_NAME))
}

pub fn default_cache_dir() -> Result<PathBuf, Error> {
    Ok(project_dirs()?.cache_dir().to_path_buf())
}

pub fn effective_cache_dir() -> Result<PathBuf, Error> {
    let default_dir = default_cache_dir()?;
    Ok(Config::load()?.resolved_cache_dir(&default_dir))
}

pub fn load_resolved() -> Result<ResolvedConfig, Error> {
    let path = config_path()?;
    let default_dir = default_cache_dir()?;
    Ok(Config::load_from(&path)?.resolve(path, default_dir))
}

fn update_resolved(
    mutate: impl FnOnce(&mut Config, &Path) -> Result<(), Error>,
) -> Result<ResolvedConfig, Error> {
    let path = config_path()?;
    let default_dir = default_cache_dir()?;
    let mut config = Config::load_from(&path)?;
    mutate(&mut config, &default_dir)?;
    config.save_to(&path)?;
    Ok(config.resolve(path, default_dir))
}

pub fn set_theme(theme: ThemeMode) -> Result<ResolvedConfig, Error> {
    update_resolved(|config, _| {
        config.theme = theme;
        Ok(())
    })
}

pub fn set_cache_dir(dir: &Path) -> Result<ResolvedConfig, Error> {
    update_resolved(|config, default_dir| {
        config.set_cache_dir(dir, default_dir)?;
        Ok(())
    })
}

pub fn reset_cache_dir() -> Result<ResolvedConfig, Error> {
    update_resolved(|config, _| {
        config.reset_cache_dir();
        Ok(())
    })
}

/// Lexically normalize `path` without touching the filesystem or adding `\\?\` prefixes.
pub(crate) fn normalize_path(path: &Path) -> PathBuf {
    let mut parts: Vec<Component<'_>> = Vec::new();

    for component in path.components() {
        match component {
            Component::CurDir => {}
            Component::ParentDir => {
                if matches!(parts.last(), Some(Component::Normal(_))) {
                    parts.pop();
                } else if !matches!(parts.last(), Some(Component::RootDir)) {
                    parts.push(component);
                }
            }
            Component::Prefix(_) | Component::RootDir | Component::Normal(_) => {
                parts.push(component);
            }
        }
    }

    if parts.is_empty() {
        PathBuf::from(".")
    } else {
        parts.into_iter().collect()
    }
}

impl Config {
    pub fn load() -> Result<Self, Error> {
        Self::load_from(&config_path()?)
    }

    pub fn load_from(path: &Path) -> Result<Self, Error> {
        let content = match std::fs::read_to_string(path) {
            Ok(content) => content,
            Err(err) if err.kind() == ErrorKind::NotFound => return Ok(Self::default()),
            Err(err) => return Err(crate::fsx::Error::read(path, err).into()),
        };

        toml::from_str(&content).map_err(|source| Error::Parse {
            path: path.to_path_buf(),
            source: Box::new(source),
        })
    }

    pub fn save_to(&self, path: &Path) -> Result<(), Error> {
        crate::fsx::create_parents(path)?;
        let content =
            toml::to_string_pretty(self).map_err(|source| Error::Serialize(Box::new(source)))?;
        let temp = crate::fsx::Sibling::new(path, crate::fsx::Mode::Discard);
        crate::fsx::write(temp.path(), content)?;
        temp.commit_file()?;
        Ok(())
    }

    pub fn resolved_cache_dir(&self, default_dir: &Path) -> PathBuf {
        normalize_path(self.cache.dir().unwrap_or(default_dir))
    }

    pub fn resolve(&self, config_path: PathBuf, default_cache_dir: PathBuf) -> ResolvedConfig {
        let normalized_default = normalize_path(&default_cache_dir);
        let cache_dir = self.resolved_cache_dir(&normalized_default);
        ResolvedConfig {
            theme: self.theme,
            is_custom_cache_dir: self.cache.dir().is_some() && cache_dir != normalized_default,
            cache_dir,
            default_cache_dir: normalized_default,
            config_path,
        }
    }

    pub fn set_cache_dir(&mut self, dir: &Path, default_dir: &Path) -> Result<PathBuf, Error> {
        if dir.as_os_str().is_empty() || dir.to_string_lossy().trim().is_empty() {
            return Err(Error::EmptyCacheDir);
        }

        let absolute = if dir.is_relative() {
            std::env::current_dir()
                .map_err(|source| crate::fsx::Error::read(dir, source))?
                .join(dir)
        } else {
            dir.to_path_buf()
        };
        let normalized = normalize_path(&absolute);

        match std::fs::metadata(&normalized) {
            Ok(meta) if !meta.is_dir() => return Err(Error::NotADirectory { path: normalized }),
            Ok(_) => {}
            Err(err) if err.kind() == ErrorKind::NotFound => {
                std::fs::create_dir_all(&normalized)
                    .map_err(|source| crate::fsx::Error::write(&normalized, source))?;
            }
            Err(err) => return Err(crate::fsx::Error::read(&normalized, err).into()),
        }

        self.cache.dir = (normalized != normalize_path(default_dir)).then(|| normalized.clone());
        Ok(normalized)
    }

    pub fn reset_cache_dir(&mut self) {
        self.cache.dir = None;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::testutils::Workspace;

    #[test]
    fn loads_default_when_file_is_missing() {
        let root = Workspace::new("deepin-ports-config", "missing");
        let config = Config::load_from(&root.join("config.toml")).unwrap();
        assert_eq!(config, Config::default());
        assert!(config.cache.dir().is_none());
    }

    #[test]
    fn saves_and_loads_toml_round_trip() {
        let root = Workspace::new("deepin-ports-config", "round-trip");
        let config_file = root.join("nested/config.toml");
        let default_dir = root.join("default-cache");
        let custom_dir = root.join("custom-cache");

        let mut config = Config::default();
        let resolved = config.set_cache_dir(&custom_dir, &default_dir).unwrap();
        assert_eq!(resolved, normalize_path(&custom_dir));
        assert!(custom_dir.is_dir());

        config.save_to(&config_file).unwrap();
        let raw = std::fs::read_to_string(&config_file).unwrap();
        assert!(raw.contains("[cache]") && raw.contains("dir = "), "{raw}");

        let reloaded = Config::load_from(&config_file).unwrap();
        assert_eq!(reloaded, config);
        assert_eq!(reloaded.resolved_cache_dir(&default_dir), resolved);
    }

    #[test]
    fn rejects_empty_and_non_directory_paths() {
        let root = Workspace::new("deepin-ports-config", "invalid");
        let default_dir = root.join("default-cache");
        let file_path = root.join("not-a-dir");
        std::fs::write(&file_path, b"hello").unwrap();

        let mut config = Config::default();
        assert!(matches!(
            config.set_cache_dir(Path::new(""), &default_dir),
            Err(Error::EmptyCacheDir)
        ));
        assert!(matches!(
            config.set_cache_dir(Path::new("   "), &default_dir),
            Err(Error::EmptyCacheDir)
        ));
        assert!(matches!(
            config.set_cache_dir(&file_path, &default_dir),
            Err(Error::NotADirectory { .. })
        ));
    }

    #[test]
    fn setting_default_dir_or_resetting_clears_custom_override() {
        let root = Workspace::new("deepin-ports-config", "reset");
        let config_file = root.join("config.toml");
        let default_dir = root.join("default-cache");
        let custom_dir = root.join("custom-cache");

        let mut config = Config::default();
        config.set_cache_dir(&custom_dir, &default_dir).unwrap();
        assert!(config.cache.dir().is_some());

        let resolved = config
            .set_cache_dir(&default_dir.join("."), &default_dir)
            .unwrap();
        assert_eq!(resolved, normalize_path(&default_dir));
        assert!(config.cache.dir().is_none());

        config.set_cache_dir(&custom_dir, &default_dir).unwrap();
        config.reset_cache_dir();
        assert!(config.cache.dir().is_none());

        config.save_to(&config_file).unwrap();
        let raw = std::fs::read_to_string(&config_file).unwrap();
        assert!(!raw.contains("[cache]"), "{raw}");
    }

    #[test]
    fn resolves_relative_cache_dir_against_cwd() {
        let root = Workspace::new("deepin-ports-config", "relative");
        let default_dir = root.join("default-cache");
        let expected = normalize_path(&std::env::current_dir().unwrap());

        let mut config = Config::default();
        let resolved = config.set_cache_dir(Path::new("."), &default_dir).unwrap();
        assert_eq!(resolved, expected);
    }

    #[test]
    fn reports_invalid_toml_with_path() {
        let root = Workspace::new("deepin-ports-config", "bad-toml");
        let config_file = root.join("config.toml");
        std::fs::write(&config_file, "cache = [invalid").unwrap();

        assert!(matches!(
            Config::load_from(&config_file),
            Err(Error::Parse { path, .. }) if path == config_file
        ));
    }

    #[test]
    fn normalizes_paths_lexically() {
        assert_eq!(
            normalize_path(Path::new("/a/b/../c/./")),
            PathBuf::from("/a/c")
        );
        assert_eq!(normalize_path(Path::new("/../../a")), PathBuf::from("/a"));
        assert_eq!(normalize_path(Path::new("a/b/..")), PathBuf::from("a"));
        assert_eq!(normalize_path(Path::new(".")), PathBuf::from("."));
    }

    #[test]
    fn theme_defaults_to_system_and_round_trips_with_cache() {
        let root = Workspace::new("deepin-ports-config", "theme");
        let config_file = root.join("config.toml");
        let default_dir = root.join("default-cache");
        let custom_dir = root.join("custom-cache");

        assert_eq!(Config::default().theme, ThemeMode::System);

        let mut config = Config::default();
        config.set_cache_dir(&custom_dir, &default_dir).unwrap();
        config.theme = ThemeMode::Dark;
        config.save_to(&config_file).unwrap();
        let raw_dark = std::fs::read_to_string(&config_file).unwrap();
        assert!(raw_dark.contains("theme = \"dark\""), "{raw_dark}");
        assert!(raw_dark.contains("[cache]"), "{raw_dark}");
        assert_eq!(Config::load_from(&config_file).unwrap().theme, ThemeMode::Dark);

        config.theme = ThemeMode::Light;
        config.save_to(&config_file).unwrap();
        let raw_light = std::fs::read_to_string(&config_file).unwrap();
        assert!(raw_light.contains("theme = \"light\""), "{raw_light}");
        assert!(raw_light.contains("[cache]"), "{raw_light}");
        assert_eq!(Config::load_from(&config_file).unwrap().theme, ThemeMode::Light);

        config.theme = ThemeMode::System;
        config.save_to(&config_file).unwrap();
        let raw_system = std::fs::read_to_string(&config_file).unwrap();
        assert!(!raw_system.contains("theme = "), "{raw_system}");
        assert!(raw_system.contains("[cache]"), "{raw_system}");
        assert_eq!(Config::load_from(&config_file).unwrap().theme, ThemeMode::System);
    }
}

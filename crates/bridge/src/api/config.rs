use std::path::Path;

use shared::config::{ResolvedConfig, ThemeMode};

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ThemeModeDto {
    System,
    Light,
    Dark,
}

bidir_enum!(ThemeModeDto <-> ThemeMode { System, Light, Dark });

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ConfigDto {
    pub theme: ThemeModeDto,
    pub cache_dir: String,
    pub default_cache_dir: String,
    pub config_path: String,
    pub is_custom_cache_dir: bool,
}

impl From<ResolvedConfig> for ConfigDto {
    fn from(config: ResolvedConfig) -> Self {
        Self {
            theme: ThemeModeDto::from(config.theme),
            cache_dir: config.cache_dir.display().to_string(),
            default_cache_dir: config.default_cache_dir.display().to_string(),
            config_path: config.config_path.display().to_string(),
            is_custom_cache_dir: config.is_custom_cache_dir,
        }
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn get_config() -> Result<ConfigDto, String> {
    super::map_bridge_err("load config", shared::config::load_resolved()).map(ConfigDto::from)
}

pub fn set_theme_mode(mode: ThemeModeDto) -> Result<ConfigDto, String> {
    super::map_bridge_err(
        "save theme mode",
        shared::config::set_theme(ThemeMode::from(mode)),
    )
    .map(ConfigDto::from)
}

pub fn set_cache_dir(path: String) -> Result<ConfigDto, String> {
    super::require_not_flashing("change cache directory")?;
    super::map_bridge_err(
        "set cache directory",
        shared::config::set_cache_dir(Path::new(&path)),
    )
    .map(ConfigDto::from)
}

pub fn reset_cache_dir() -> Result<ConfigDto, String> {
    super::require_not_flashing("reset cache directory")?;
    super::map_bridge_err("reset cache directory", shared::config::reset_cache_dir())
        .map(ConfigDto::from)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_config_without_mutating_state() {
        let config = get_config().expect("config should load");
        assert!(!config.cache_dir.is_empty());
        assert!(!config.default_cache_dir.is_empty());
        assert!(config.config_path.ends_with("config.toml"));
    }
}

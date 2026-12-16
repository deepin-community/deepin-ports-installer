use std::path::Path;

use shared::cache::{CacheInfo, ClearReport};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CacheInfoDto {
    pub cache_dir: String,
    pub default_cache_dir: String,
    pub config_path: String,
    pub is_custom: bool,
    pub size_bytes: u64,
    pub file_count: u64,
}

impl From<CacheInfo> for CacheInfoDto {
    fn from(info: CacheInfo) -> Self {
        Self {
            cache_dir: info.cache_dir.display().to_string(),
            default_cache_dir: info.default_cache_dir.display().to_string(),
            config_path: info.config_path.display().to_string(),
            is_custom: info.is_custom,
            size_bytes: info.size_bytes,
            file_count: info.file_count,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CacheClearResultDto {
    pub freed_bytes: u64,
    pub removed_files: u64,
}

impl From<ClearReport> for CacheClearResultDto {
    fn from(report: ClearReport) -> Self {
        Self {
            freed_bytes: report.freed_bytes,
            removed_files: report.removed_files,
        }
    }
}

fn map_cache_err<T>(action: &str, result: Result<T, shared::cache::Error>) -> Result<T, String> {
    result.map_err(|err| {
        let msg = shared::format_error_chain(&err);
        log::error!("failed to {action}: {msg}");
        msg
    })
}

fn require_not_flashing(action: &str) -> Result<(), String> {
    if crate::flash::is_active() {
        return Err(format!("cannot {action} while flashing is in progress"));
    }
    Ok(())
}

pub fn get_cache_info() -> Result<CacheInfoDto, String> {
    map_cache_err("inspect cache", shared::cache::inspect()).map(CacheInfoDto::from)
}

pub fn set_cache_dir(path: String) -> Result<CacheInfoDto, String> {
    require_not_flashing("change cache directory")?;
    map_cache_err(
        "set cache directory",
        shared::cache::set_dir(Path::new(&path)),
    )
    .map(CacheInfoDto::from)
}

pub fn reset_cache_dir() -> Result<CacheInfoDto, String> {
    require_not_flashing("reset cache directory")?;
    map_cache_err("reset cache directory", shared::cache::reset_dir()).map(CacheInfoDto::from)
}

pub fn clear_cache() -> Result<CacheClearResultDto, String> {
    require_not_flashing("clear cache")?;
    map_cache_err("clear cache", shared::cache::clear()).map(CacheClearResultDto::from)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn inspects_cache_info_without_mutating_state() {
        let info = get_cache_info().expect("cache info should load");
        assert!(!info.cache_dir.is_empty());
        assert!(!info.default_cache_dir.is_empty());
        assert!(info.config_path.ends_with("config.toml"));
    }
}

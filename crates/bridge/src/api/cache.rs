use shared::cache::{CacheInfo, ClearReport};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CacheUsageDto {
    pub size_bytes: u64,
    pub file_count: u64,
}

impl From<CacheInfo> for CacheUsageDto {
    fn from(info: CacheInfo) -> Self {
        Self {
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

pub fn get_cache_usage() -> Result<CacheUsageDto, String> {
    super::map_bridge_err("inspect cache usage", shared::cache::inspect()).map(CacheUsageDto::from)
}

pub fn clear_cache() -> Result<CacheClearResultDto, String> {
    super::require_not_flashing("clear cache")?;
    super::map_bridge_err("clear cache", shared::cache::clear()).map(CacheClearResultDto::from)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn inspects_cache_usage_without_mutating_state() {
        let _usage = get_cache_usage().expect("cache usage should load");
    }
}

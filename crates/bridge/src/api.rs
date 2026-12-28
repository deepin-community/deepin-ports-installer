macro_rules! bidir_enum {
    ($dto:ident <-> $domain:ident { $($variant:ident),+ $(,)? }) => {
        impl From<$domain> for $dto {
            fn from(value: $domain) -> Self {
                match value {
                    $($domain::$variant => Self::$variant,)+
                }
            }
        }

        impl From<$dto> for $domain {
            fn from(value: $dto) -> Self {
                match value {
                    $($dto::$variant => Self::$variant,)+
                }
            }
        }
    };
}

pub(crate) fn map_bridge_err<T, E: std::error::Error>(
    action: &str,
    result: Result<T, E>,
) -> Result<T, String> {
    result.map_err(|err| {
        let msg = shared::format_error_chain(&err);
        log::error!("failed to {action}: {msg}");
        msg
    })
}

pub(crate) fn require_not_flashing(action: &str) -> Result<(), String> {
    if crate::flash::is_active() {
        return Err(format!("cannot {action} while flashing is in progress"));
    }
    Ok(())
}

pub mod cache;
pub mod catalog;
pub mod config;
pub mod flash;
pub mod targets;
pub mod validation;

flutter_rust_bridge::enable_frb_rust_to_dart_logging!(
    max_level = log::LevelFilter::Warn,
    setup_dart_logging_output = false
);

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_backtrace();
}

#[flutter_rust_bridge::frb(sync)]
pub fn app_version() -> String {
    shared::VERSION.to_string()
}

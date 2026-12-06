use std::fmt;
use std::future::Future;
use std::process::ExitCode;

const CTRL_C_EXIT_CODE: u8 = 130;

/// Marker error indicating that the operation was interrupted by `Ctrl+C`.
#[derive(Debug)]
pub struct Cancelled;

impl fmt::Display for Cancelled {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str("operation cancelled")
    }
}

impl std::error::Error for Cancelled {}

pub fn exit_code() -> ExitCode {
    ExitCode::from(CTRL_C_EXIT_CODE)
}

pub fn run_until_ctrl_c<T>(fut: impl Future<Output = anyhow::Result<T>>) -> anyhow::Result<T> {
    let runtime = tokio::runtime::Builder::new_current_thread()
        .enable_all()
        .build()
        .map_err(|err| anyhow::anyhow!("failed to start async runtime: {err}"))?;

    runtime.block_on(async move {
        tokio::select! {
            biased;
            res = tokio::signal::ctrl_c() => {
                if let Err(err) = res {
                    return Err(anyhow::anyhow!("failed to listen for Ctrl+C: {err}"));
                }
                Err(Cancelled.into())
            }
            result = fut => result,
        }
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn runs_async_task_to_completion_when_not_interrupted() {
        let value = run_until_ctrl_c(async { Ok(42) }).unwrap();
        assert_eq!(value, 42);
        assert_eq!(exit_code(), ExitCode::from(CTRL_C_EXIT_CODE));
    }
}

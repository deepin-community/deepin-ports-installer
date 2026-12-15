# Flash Error Handling & Resilience Audit

Date: 2026-12-15  
Scope: `app/` (Flutter UI & state), `crates/bridge/`, `crates/shared/`, `crates/sidecar/`

## Overview

Across all inspected failure paths, the application avoids unhandled crashes: Rust errors flow cleanly through `Result` chains (`shared::format_error_chain`) and `flutter_rust_bridge` (`StreamSink::add_error`), are wrapped into typed `AppError` / `FlashError` instances in `app/lib/core/repository/rust_installer_core.dart`, and transition `FlashNotifier` (`app/lib/core/state/flash_provider.dart`) to `FlashPhase.failed` with UI controls re-enabled and error details accessible from the bottom progress bar.

However, the audit identifies **four hang or recovery gaps** across USB/block I/O waits, download retries, and sidecar startup.

---

## Scenario Matrix

| Scenario | Crashes? | Can Hang / Lock UI? | Current Behavior |
| --- | --- | --- | --- |
| Checksum / verification failure | No | No | Fails immediately and unlocks UI; corrupted extracted directories and remote cached archives/images are evicted on failure (`is_corrupted`), while local user files and `Unverified` cache entries are preserved. |
| Network outage / stream drop | No | **Long silent wait** (up to ~3 min) | 30s connect/read timeouts and resumable `.part` downloads work; 5 stalled retries with backoff may appear frozen without retry feedback. |
| Block device disconnected before/during flash | No | Possible if kernel I/O blocks | Missing devices fail immediately (`create(true)` omitted). Mid-flash removal usually returns `EIO`/`ENODEV`, though `write_all`/`sync_all` have no timeout. |
| Fastboot / RockUSB disconnect or device hang | No | **Possible on firmware stall** | Reconnect waits up to 30s (`RECONNECT_TIMEOUT`), but individual USB transfers/commands have no timeout if the board stops responding without disconnecting. |
| Sidecar / `pkexec` elevation failure | No | Possible if `pkexec` agent hangs | Prompt cancellation or sidecar crash reports `NoHandshake` or WebSocket close; `read_handshake` itself has no timeout. |
| Backend stalls past `cancelFlash()` timeout | No | No (recovers after 60s timeout) | After a 60s `TimeoutException`, `_active` is detached, the stream subscription is cancelled, and `FlashNotifier` transitions to `FlashPhase.failed` with a timeout error so UI controls re-enable cleanly. |

---

## Detailed Findings

### 1. [Medium] Fastboot and RockUSB transfers lack per-operation USB timeouts

- **Affected locations**:
  - `crates/sidecar/src/driver/fastboot.rs:201-373`
  - `crates/sidecar/src/driver/rk.rs:250-323`
  - Compare with `crates/sidecar/src/driver/usb.rs:12-14`, `46-74`
- **Cause**:
  - `usb::reconnect` enforces `RECONNECT_TIMEOUT = 30s`, but individual USB control/bulk operations (`get_var`, `download`, `get_mut_data`, `finish`, `flash`, `continue_boot`, `reboot`, `write_maskrom_area`, `write_lba`, `reset_device`) are awaited directly without `tokio::time::timeout`.
- **Impact**:
  - Physical cable unplugging usually surfaces as an immediate USB error, but if target board firmware/BootROM freezes while keeping the USB link enumerated, the flash task waits indefinitely until the user clicks Cancel (or hits the 60s `cancelFlash()` recovery timeout).
- **Recommendation**:
  - Wrap individual Fastboot/RockUSB protocol commands and chunk transfers in bounded `tokio::time::timeout` calls (with generous limits for erase/flash steps) and return an explicit timeout error.

---

### 2. [Medium] Block device `write_all` / `sync_all` have no application-level timeout

- **Affected locations**:
  - `crates/sidecar/src/driver/block.rs:13-63`
  - `crates/sidecar/src/driver/whole.rs:24-28`
  - `crates/sidecar/src/driver/partitions.rs:47-51`
- **Cause**:
  - `whole.rs` and `partitions.rs` safely omit `create(true)` when opening `plan.target`, so disconnected targets fail immediately instead of creating regular files. However, `block::copy` (`dst.write_all(...)`) and `block::sync` (`target.sync_all()`) rely entirely on the OS kernel returning `EIO`/`ENODEV`.
- **Impact**:
  - Faulty SD card readers or USB bridges that hold dirty buffers in kernel space without failing the device promptly can stall the `Writing` or `Syncing` phase until the kernel driver times out.
- **Recommendation**:
  - Consider adding a stall-detection watchdog on `write_all` / `sync_all` (with a conservative timeout) or surfacing a clear message if sync remains blocked.

---

### 3. [Low] Long silent wait on total network outage during download retries

- **Affected locations**:
  - `crates/shared/src/fetch.rs:24-25`, `121-126`
  - `crates/shared/src/fetch/download.rs:30-39`, `122-189`
- **Cause**:
  - `fetch.rs` configures `CONNECT_TIMEOUT = 30s` and `READ_TIMEOUT = 30s`. `RetryPolicy::default()` allows `stalled_retries = 5` with exponential backoff (`0.5s`, `1s`, `2s`, `4s`, `8s`) whenever a retryable `Request` error occurs without forward progress.
- **Impact**:
  - Under complete network loss or dropped packets where every attempt hits the 30s timeout, the download can take roughly 3 minutes (`6 * 30s + 15.5s` backoff) before surfacing `Error::Request`. No retry status is shown in the UI during backoff, which can look like a freeze unless the user cancels manually.
- **Recommendation**:
  - Either reduce `stalled_retries` / connect timeout for non-progressing attempts, or emit a retry/reconnecting indicator so users know recovery is in progress.

---

### 4. [Low] No timeout on sidecar `pkexec` stdout handshake

- **Affected locations**:
  - `crates/shared/src/sidecar_client/platform/linux.rs:109-122`
  - `crates/shared/src/sidecar_client.rs:165-179`
- **Cause**:
  - `read_handshake` waits indefinitely for a valid JSON `{ "address", "token" }` line on the spawned child's stdout until EOF.
- **Impact**:
  - Normal `pkexec` prompt cancellation or immediate helper crash exits with EOF -> `Error::NoHandshake`, and WebSocket closure returns `Error::Protocol`. However, in headless/broken polkit environments where `pkexec` stalls waiting for an authentication agent, the flash stays in `Preparing` until cancelled by the user.
- **Recommendation**:
  - Bound `read_handshake` with a timeout (or rely on explicit user cancellation; note that users may legitimately take time to enter a `pkexec` password, so any timeout must be generous, e.g., 120s matching `ACCEPT_TIMEOUT` in `crates/sidecar/src/server.rs:28`).

---

## Existing Safeguards Working Well

- **Crash-free Dart error boundary**: `rust_installer_core.dart` (`guardSync`, `toResultStream`) and `flash_provider.dart` (`guardResultStream`, `onFailure(logAppError)`) convert synchronous throws, stream errors, and premature stream closes into `FlashPhase.failed`.
- **Clickable error inspection**: Failed flashes preserve `FlashStatus.message` on the bottom progress bar, allowing users to open a dialog with the full error chain and copy it even after the `SnackBar` disappears.
- **Atomic archive extraction**: `Archive::extract` stages into a sibling temp directory (`Mode::Discard`) and cleans up automatically on error or cancellation.
- **Corrupted cache eviction**: On preparation failures caused by corrupted artifacts (`flash::Error::is_corrupted`), `crates/shared/src/flash/prepare.rs` removes the corrupted extracted directory and `crates/bridge/src/flash.rs` evicts corrupted remote cached files (`evict_remote_cache`) while preserving local user files and `Unverified` entries.
- **Resumable downloads**: `Downloader` writes to a `.part` sibling file, uses HTTP `Range` to resume partial transfers, resets stale/mismatched partials, and fails immediately on non-retryable HTTP statuses (e.g., `404`).
- **Clean mid-task cancellation & bounded UI recovery**: `crates/bridge/src/flash.rs` races `job.execute(...)` against `cancel_rx` in a biased `tokio::select!`, dropping active HTTP/prepare/sidecar futures and emitting `FlashPhaseDto::Cancelled`. If backend teardown stalls past `cancelFlash()`'s 60s timeout, `FlashNotifier` detaches `_active`, cancels the stream subscription, and transitions to `FlashPhase.failed` so controls re-enable cleanly.

---

## Prioritized Action Plan

1. **Add per-operation timeouts to Fastboot and RockUSB drivers** (`crates/sidecar/src/driver/fastboot.rs`, `crates/sidecar/src/driver/rk.rs`) to guard against unresponsive target firmware.
2. **Optionally tighten or surface download retry feedback** (`crates/shared/src/fetch/download.rs`) and align `read_handshake` timeout handling (`crates/shared/src/sidecar_client/platform/linux.rs`).

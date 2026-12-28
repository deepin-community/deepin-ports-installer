# Development

## Environment

### Linux

```bash
nix develop          # Rust + Flutter
nix develop .#rust   # Rust & codegen
nix develop .#app    # Flutter desktop
```

### Windows

- Rust (`x86_64-pc-windows-msvc`)
- Visual Studio 2022 (Desktop development with C++)
- Flutter SDK (Windows desktop enabled)
- `flutter_rust_bridge`

Rockchip boards work with either the vendor **Rockusb** driver or **WinUSB**;
no libusb or driver replacement is required.

### macOS

- macOS 26.0+ with Xcode
- Rust (`aarch64-apple-darwin`, `x86_64-apple-darwin`)
- Flutter SDK (macOS desktop enabled)
- `flutter_rust_bridge`

## Generation

Run before building or testing:

```bash
# Rust <-> Dart FFI bridge -> app/lib/rust & crates/bridge/src/frb_generated.rs
cd app && flutter_rust_bridge_codegen generate

# Flutter l10n -> app/lib/l10n/app_localizations*.dart
cd app && flutter gen-l10n

# Riverpod providers -> app/lib/**/*.g.dart
cd app && flutter pub run build_runner build
```

## Build & Test

### Rust

```bash
cargo build                  # All crates
cargo build -p bridge        # Shared library for Flutter FFI tests
cargo build -p cli           # deepin-ports-installer-cli
cargo build -p sidecar       # deepin-ports-installer-helper
cargo test
cargo clippy
```

### Flutter App

```bash
cd app
flutter pub get
flutter analyze
flutter test                 # Requires built bridge library in target/{debug,release}
```

#### Linux

```bash
flutter run -d linux
flutter build linux
```

#### Windows

```powershell
flutter run -d windows
flutter build windows
```

#### macOS

```bash
flutter run -d macos
flutter build macos
```

## Releases

Unified version lives in `Cargo.toml` (`[workspace.package].version`) and `app/pubspec.yaml`.

```bash
dart scripts/version.dart bump 0.1.0
git commit -am "chore(release): v0.1.0"
git tag -a v0.1.0 -m "v0.1.0" && git push origin main v0.1.0
```

Pushing a `v*` tag triggers `.github/workflows/release.yml` to verify versions, build packages, and publish the release.

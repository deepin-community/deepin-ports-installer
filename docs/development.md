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

## Generation

Run before building or testing:

```bash
# Rust <-> Dart FFI bridge -> app/lib/rust & crates/bridge/src/frb_generated.rs
cd app && flutter_rust_bridge_codegen generate

# Flutter l10n -> app/lib/l10n/app_localizations*.dart
cd app && flutter gen-l10n

# Riverpod providers -> app/lib/**/*.g.dart
cd app && flutter pub run build_runner build

# Online image manifest -> crates/shared/assets/images.toml
cargo run -p manifest -- -o crates/shared/assets/images.toml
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

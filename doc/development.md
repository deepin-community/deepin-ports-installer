# Development

## Environment

```bash
nix develop          # Rust + Flutter
nix develop .#rust   # Rust & codegen
nix develop .#app    # Flutter desktop
```

## Generation

```bash
# Rust <-> Dart FFI bridge -> app/lib/core/rust/gen & crates/bridge/src/frb_generated.rs
cd app && flutter_rust_bridge_codegen generate

# Flutter l10n -> app/lib/l10n/app_localizations*.dart
cd app && flutter gen-l10n

# Online image manifest -> crates/shared/assets/images.toml
cargo run -p manifest -- -o crates/shared/assets/images.toml
```

## Build & Test

### Rust

```bash
cargo build                  # All crates
cargo build -p bridge        # libbridge.so for Flutter FFI tests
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
flutter test                 # Requires target/debug/libbridge.so or target/release/libbridge.so
flutter run -d linux
flutter build linux
```

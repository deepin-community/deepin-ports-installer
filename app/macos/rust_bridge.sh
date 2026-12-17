#!/bin/bash
set -euo pipefail

WORKSPACE_DIR="$(cd "$PROJECT_DIR/../.." && pwd)"
TARGET_DIR="${CARGO_TARGET_DIR:-$WORKSPACE_DIR/target}"

case "${CONFIGURATION:-Debug}" in
  Debug)
    PROFILE="debug"
    CARGO_PROFILE_ARGS=()
    ;;
  Profile|Release)
    PROFILE="release"
    CARGO_PROFILE_ARGS=(--release)
    ;;
  *)
    echo "error: unsupported Xcode CONFIGURATION '${CONFIGURATION:-}'" >&2
    exit 1
    ;;
esac

export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

REQUESTED_ARCHS="${ARCHS:-$(uname -m)}"
TRIPLES=()
for arch in $REQUESTED_ARCHS; do
  case "$arch" in
    arm64|aarch64)
      triple="aarch64-apple-darwin"
      ;;
    x86_64)
      triple="x86_64-apple-darwin"
      ;;
    *)
      echo "error: unsupported macOS architecture '$arch'" >&2
      exit 1
      ;;
  esac
  seen=0
  for existing in "${TRIPLES[@]+"${TRIPLES[@]}"}"; do
    if [ "$existing" = "$triple" ]; then
      seen=1
      break
    fi
  done
  if [ "$seen" -eq 0 ]; then
    TRIPLES+=("$triple")
  fi
done

if [ "${SKIP_RUST_BUILD:-0}" != "1" ]; then
  if ! command -v cargo >/dev/null 2>&1; then
    echo "error: cargo not found in PATH ($PATH)" >&2
    exit 1
  fi
  for triple in "${TRIPLES[@]}"; do
    echo "Building Rust bridge and sidecar for $triple ($PROFILE)..."
    cargo build \
      --manifest-path "$WORKSPACE_DIR/Cargo.toml" \
      -p bridge \
      -p sidecar \
      --target "$triple" \
      "${CARGO_PROFILE_ARGS[@]+"${CARGO_PROFILE_ARGS[@]}"}"
  done
fi

LIBS=()
HELPERS=()
for triple in "${TRIPLES[@]}"; do
  lib="$TARGET_DIR/$triple/$PROFILE/libbridge.dylib"
  helper="$TARGET_DIR/$triple/$PROFILE/deepin-ports-installer-helper"

  if [ ! -f "$lib" ] && [ "${SKIP_RUST_BUILD:-0}" = "1" ] && [ "${#TRIPLES[@]}" -eq 1 ]; then
    fallback_lib="$TARGET_DIR/$PROFILE/libbridge.dylib"
    if [ -f "$fallback_lib" ]; then
      lib="$fallback_lib"
    fi
  fi
  if [ ! -f "$helper" ] && [ "${SKIP_RUST_BUILD:-0}" = "1" ] && [ "${#TRIPLES[@]}" -eq 1 ]; then
    fallback_helper="$TARGET_DIR/$PROFILE/deepin-ports-installer-helper"
    if [ -f "$fallback_helper" ]; then
      helper="$fallback_helper"
    fi
  fi

  if [ ! -f "$lib" ]; then
    echo "error: missing Rust bridge library at $lib" >&2
    exit 1
  fi
  if [ ! -f "$helper" ]; then
    echo "error: missing Rust sidecar helper at $helper" >&2
    exit 1
  fi

  LIBS+=("$lib")
  HELPERS+=("$helper")
done

DEST_FRAMEWORKS="${BUILT_PRODUCTS_DIR}/${FRAMEWORKS_FOLDER_PATH}"
DEST_MACOS="${BUILT_PRODUCTS_DIR}/${EXECUTABLE_FOLDER_PATH}"
DEST_LIB="${DEST_FRAMEWORKS}/libbridge.dylib"
DEST_HELPER="${DEST_MACOS}/deepin-ports-installer-helper"

mkdir -p "$DEST_FRAMEWORKS" "$DEST_MACOS"

if [ "${#TRIPLES[@]}" -eq 1 ]; then
  cp -f "${LIBS[0]}" "$DEST_LIB"
  cp -f "${HELPERS[0]}" "$DEST_HELPER"
else
  lipo -create "${LIBS[@]}" -output "$DEST_LIB"
  lipo -create "${HELPERS[@]}" -output "$DEST_HELPER"
fi

chmod +x "$DEST_HELPER"
install_name_tool -id "@rpath/libbridge.dylib" "$DEST_LIB"

SIGN_IDENTITY="${EXPANDED_CODE_SIGN_IDENTITY:-}"
if [ -z "$SIGN_IDENTITY" ]; then
  SIGN_IDENTITY="-"
fi

codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$DEST_LIB"
codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$DEST_HELPER"

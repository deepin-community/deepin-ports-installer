#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"

APP_PATH=""
OUTPUT=""
VOLUME_NAME="deepin Ports Installer"
ENTITLEMENTS="${REPO_ROOT}/app/macos/Runner/Release.entitlements"
SKIP_UNIVERSAL_CHECK=0

usage() {
  cat <<'EOF'
Usage: build-dmg.sh --app <path/to/App.app> --output <file.dmg> [--volume-name <name>] [--entitlements <path>] [--skip-universal-check]
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app)
      APP_PATH="$2"
      shift 2
      ;;
    --output)
      OUTPUT="$2"
      shift 2
      ;;
    --volume-name)
      VOLUME_NAME="$2"
      shift 2
      ;;
    --entitlements)
      ENTITLEMENTS="$2"
      shift 2
      ;;
    --skip-universal-check)
      SKIP_UNIVERSAL_CHECK=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ -z "$APP_PATH" || -z "$OUTPUT" ]]; then
  echo "Missing required arguments." >&2
  usage >&2
  exit 1
fi

if [[ ! -d "$APP_PATH" ]]; then
  echo "Missing .app bundle directory: $APP_PATH" >&2
  exit 1
fi

if [[ ! -f "$ENTITLEMENTS" ]]; then
  echo "Missing entitlements plist: $ENTITLEMENTS" >&2
  exit 1
fi

for required in \
  "Contents/MacOS/deepin Ports Installer" \
  "Contents/MacOS/deepin-ports-installer-helper" \
  "Contents/Frameworks/libbridge.dylib" \
  "Contents/Frameworks/App.framework/App" \
  "Contents/Frameworks/FlutterMacOS.framework/FlutterMacOS" \
  "Contents/Info.plist"; do
  if [[ ! -e "${APP_PATH}/${required}" ]]; then
    echo "Missing required macOS bundle entry: ${APP_PATH}/${required}" >&2
    exit 1
  fi
done

check_universal() {
  local bin="$1"
  local archs
  archs="$(lipo -archs "$bin")"
  if [[ " $archs " != *" arm64 "* || " $archs " != *" x86_64 "* ]]; then
    echo "Expected universal (arm64 x86_64) Mach-O binary, found '$archs' at $bin" >&2
    exit 1
  fi
}

if [[ "$SKIP_UNIVERSAL_CHECK" -eq 0 ]]; then
  for bin in \
    "${APP_PATH}/Contents/MacOS/deepin Ports Installer" \
    "${APP_PATH}/Contents/MacOS/deepin-ports-installer-helper" \
    "${APP_PATH}/Contents/Frameworks/libbridge.dylib" \
    "${APP_PATH}/Contents/Frameworks/App.framework/App" \
    "${APP_PATH}/Contents/Frameworks/FlutterMacOS.framework/FlutterMacOS"; do
    check_universal "$bin"
  done
  if [[ -e "${APP_PATH}/Contents/Frameworks/cnativeapi.framework/cnativeapi" ]]; then
    check_universal "${APP_PATH}/Contents/Frameworks/cnativeapi.framework/cnativeapi"
  fi
fi

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

APP_NAME="$(basename -- "$APP_PATH")"
STAGED_APP="${STAGE_DIR}/${APP_NAME}"

ditto "$APP_PATH" "$STAGED_APP"
ln -s /Applications "${STAGE_DIR}/Applications"

# Sign nested binaries bottom-up before sealing the outer .app with Release entitlements.
codesign --force --sign "-" --timestamp=none \
  "${STAGED_APP}/Contents/Frameworks/libbridge.dylib"

for fw in "${STAGED_APP}/Contents/Frameworks"/*.framework; do
  if [[ -e "$fw" ]]; then
    codesign --force --sign "-" --timestamp=none "$fw"
  fi
done

codesign --force --sign "-" --timestamp=none \
  "${STAGED_APP}/Contents/MacOS/deepin-ports-installer-helper"

codesign --force --sign "-" --timestamp=none --entitlements "$ENTITLEMENTS" \
  "$STAGED_APP"

codesign --verify --deep --strict --verbose=2 "$STAGED_APP"

mkdir -p "$(dirname -- "$OUTPUT")"
rm -f "$OUTPUT"
hdiutil create \
  -volname "$VOLUME_NAME" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$OUTPUT"

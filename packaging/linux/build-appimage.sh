#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"

BUNDLE_DIR=""
ARCH="x86_64"
OUTPUT=""
APPIMAGETOOL_BIN="${APPIMAGETOOL:-}"

usage() {
  cat <<'EOF'
Usage: build-appimage.sh --bundle-dir <dir> --output <file.AppImage> [--arch x86_64] [--appimagetool <path>]
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bundle-dir)
      BUNDLE_DIR="$2"
      shift 2
      ;;
    --arch)
      ARCH="$2"
      shift 2
      ;;
    --output)
      OUTPUT="$2"
      shift 2
      ;;
    --appimagetool)
      APPIMAGETOOL_BIN="$2"
      shift 2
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

if [[ -z "$BUNDLE_DIR" || -z "$OUTPUT" ]]; then
  echo "Missing required arguments." >&2
  usage >&2
  exit 1
fi

if [[ -z "$APPIMAGETOOL_BIN" ]]; then
  APPIMAGETOOL_BIN="$(command -v appimagetool || true)"
fi

if [[ -z "$APPIMAGETOOL_BIN" || ! -x "$APPIMAGETOOL_BIN" ]]; then
  echo "Missing executable appimagetool binary (pass --appimagetool or set APPIMAGETOOL)." >&2
  exit 1
fi

for required in \
  "${BUNDLE_DIR}/deepin_ports_installer" \
  "${BUNDLE_DIR}/deepin-ports-installer-helper" \
  "${BUNDLE_DIR}/lib" \
  "${BUNDLE_DIR}/data"; do
  if [[ ! -e "$required" ]]; then
    echo "Missing required Flutter bundle entry: $required" >&2
    exit 1
  fi
done

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

APPDIR_ROOT="${STAGE_DIR}/deepin-ports-installer.AppDir"
APP_DEST="${APPDIR_ROOT}/usr/lib/deepin-ports-installer"

mkdir -p \
  "${APP_DEST}" \
  "${APPDIR_ROOT}/usr/bin" \
  "${APPDIR_ROOT}/usr/share/applications" \
  "${APPDIR_ROOT}/usr/share/icons/hicolor/256x256/apps" \
  "${APPDIR_ROOT}/usr/share/icons/hicolor/scalable/apps"

cp -a "${BUNDLE_DIR}/." "${APP_DEST}/"
chmod 0755 \
  "${APP_DEST}/deepin_ports_installer" \
  "${APP_DEST}/deepin-ports-installer-helper"

ln -s ../lib/deepin-ports-installer/deepin_ports_installer \
  "${APPDIR_ROOT}/usr/bin/deepin-ports-installer"

DESKTOP_FILE="${APPDIR_ROOT}/org.deepin.ports.deepin_ports_installer.desktop"
sed 's|^Exec=/usr/bin/deepin-ports-installer|Exec=deepin-ports-installer|' \
  "${SCRIPT_DIR}/org.deepin.ports.deepin_ports_installer.desktop" > "$DESKTOP_FILE"
chmod 0644 "$DESKTOP_FILE"
install -m 0644 \
  "$DESKTOP_FILE" \
  "${APPDIR_ROOT}/usr/share/applications/org.deepin.ports.deepin_ports_installer.desktop"

install -m 0644 \
  "${REPO_ROOT}/app/linux/runner/resources/app_icon.png" \
  "${APPDIR_ROOT}/org.deepin.ports.deepin_ports_installer.png"
install -m 0644 \
  "${REPO_ROOT}/app/linux/runner/resources/app_icon.png" \
  "${APPDIR_ROOT}/usr/share/icons/hicolor/256x256/apps/org.deepin.ports.deepin_ports_installer.png"
install -m 0644 \
  "${REPO_ROOT}/app/assets/logo.svg" \
  "${APPDIR_ROOT}/usr/share/icons/hicolor/scalable/apps/org.deepin.ports.deepin_ports_installer.svg"
ln -s org.deepin.ports.deepin_ports_installer.png "${APPDIR_ROOT}/.DirIcon"

cat > "${APPDIR_ROOT}/AppRun" <<'EOF'
#!/bin/sh
set -eu

HERE="$(dirname "$(readlink -f "$0")")"
export APPDIR="${APPDIR:-$HERE}"

if [ -z "${DEEPIN_PORTS_INSTALLER_HELPER:-}" ]; then
  STAGE_BASE="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}"
  if [ ! -d "$STAGE_BASE" ] || [ ! -w "$STAGE_BASE" ]; then
    STAGE_BASE="/tmp"
  fi
  STAGED_HELPER="$(mktemp "${STAGE_BASE}/deepin-ports-installer-sidecar-XXXXXX")"
  cleanup() {
    rm -f "$STAGED_HELPER"
  }
  trap cleanup EXIT HUP INT TERM
  install -m 0755 \
    "${HERE}/usr/lib/deepin-ports-installer/deepin-ports-installer-helper" \
    "$STAGED_HELPER"
  export DEEPIN_PORTS_INSTALLER_HELPER="$STAGED_HELPER"
  "${HERE}/usr/lib/deepin-ports-installer/deepin_ports_installer" "$@"
  exit $?
fi

exec "${HERE}/usr/lib/deepin-ports-installer/deepin_ports_installer" "$@"
EOF
chmod 0755 "${APPDIR_ROOT}/AppRun"

if command -v desktop-file-validate >/dev/null 2>&1; then
  desktop-file-validate "$DESKTOP_FILE"
fi

mkdir -p "$(dirname -- "$OUTPUT")"
ARCH="$ARCH" APPIMAGE_EXTRACT_AND_RUN=1 \
  "$APPIMAGETOOL_BIN" --no-appstream "$APPDIR_ROOT" "$OUTPUT"
chmod 0755 "$OUTPUT"

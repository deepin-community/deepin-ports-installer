#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "${SCRIPT_DIR}/../.." && pwd)"

BUNDLE_DIR=""
CLI_BIN=""
VERSION=""
ARCH="amd64"
OUTPUT=""

usage() {
  cat <<'EOF'
Usage: build-deb.sh --bundle-dir <dir> --cli-bin <path> --version <ver> --output <file.deb> [--arch amd64]
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bundle-dir)
      BUNDLE_DIR="$2"
      shift 2
      ;;
    --cli-bin)
      CLI_BIN="$2"
      shift 2
      ;;
    --version)
      VERSION="$2"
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

if [[ -z "$BUNDLE_DIR" || -z "$CLI_BIN" || -z "$VERSION" || -z "$OUTPUT" ]]; then
  echo "Missing required arguments." >&2
  usage >&2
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

if [[ ! -f "$CLI_BIN" ]]; then
  echo "Missing CLI binary: $CLI_BIN" >&2
  exit 1
fi

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

APP_DEST="${STAGE_DIR}/usr/lib/deepin-ports-installer"
mkdir -p \
  "${APP_DEST}" \
  "${STAGE_DIR}/usr/bin" \
  "${STAGE_DIR}/usr/share/applications" \
  "${STAGE_DIR}/usr/share/icons/hicolor/256x256/apps" \
  "${STAGE_DIR}/usr/share/icons/hicolor/scalable/apps" \
  "${STAGE_DIR}/usr/share/polkit-1/actions" \
  "${STAGE_DIR}/usr/lib/udev/rules.d" \
  "${STAGE_DIR}/DEBIAN"

cp -a "${BUNDLE_DIR}/." "${APP_DEST}/"
chmod 0755 \
  "${APP_DEST}/deepin_ports_installer" \
  "${APP_DEST}/deepin-ports-installer-helper"

ln -s ../lib/deepin-ports-installer/deepin_ports_installer \
  "${STAGE_DIR}/usr/bin/deepin-ports-installer"
install -m 0755 "$CLI_BIN" "${STAGE_DIR}/usr/bin/deepin-ports-installer-cli"

install -m 0644 \
  "${SCRIPT_DIR}/org.deepin.ports.deepin_ports_installer.desktop" \
  "${STAGE_DIR}/usr/share/applications/org.deepin.ports.deepin_ports_installer.desktop"
install -m 0644 \
  "${REPO_ROOT}/app/linux/runner/resources/app_icon.png" \
  "${STAGE_DIR}/usr/share/icons/hicolor/256x256/apps/org.deepin.ports.deepin_ports_installer.png"
install -m 0644 \
  "${REPO_ROOT}/app/assets/logo.svg" \
  "${STAGE_DIR}/usr/share/icons/hicolor/scalable/apps/org.deepin.ports.deepin_ports_installer.svg"
install -m 0644 \
  "${SCRIPT_DIR}/org.deepin.ports.installer.policy" \
  "${STAGE_DIR}/usr/share/polkit-1/actions/org.deepin.ports.installer.policy"
install -m 0644 \
  "${SCRIPT_DIR}/70-deepin-ports-installer.rules" \
  "${STAGE_DIR}/usr/lib/udev/rules.d/70-deepin-ports-installer.rules"

install -m 0755 "${SCRIPT_DIR}/postinst" "${STAGE_DIR}/DEBIAN/postinst"
install -m 0755 "${SCRIPT_DIR}/postrm" "${STAGE_DIR}/DEBIAN/postrm"

INSTALLED_SIZE="$(du -sk "${STAGE_DIR}/usr" | cut -f1)"

cat > "${STAGE_DIR}/DEBIAN/control" <<EOF
Package: deepin-ports-installer
Version: ${VERSION}
Section: utils
Priority: optional
Architecture: ${ARCH}
Installed-Size: ${INSTALLED_SIZE}
Depends: libc6 (>= 2.35), libgcc-s1, libstdc++6, libgtk-3-0t64 | libgtk-3-0, libx11-6, libxi6, polkitd | policykit-1, util-linux
Recommends: zenity | kdialog | xdg-desktop-portal
Maintainer: deepin Community <https://github.com/deepin-community/deepin-ports-installer>
Homepage: https://github.com/deepin-community/deepin-ports-installer
Description: Graphical and CLI OS image flasher for deepin Ports devices
 deepin Ports Installer downloads, verifies, and flashes deepin operating
 system images to supported RISC-V and ARM64 boards and removable storage
 media. Includes both the desktop GUI and deepin-ports-installer-cli.
EOF

mkdir -p "$(dirname -- "$OUTPUT")"
dpkg-deb --root-owner-group --build "$STAGE_DIR" "$OUTPUT"

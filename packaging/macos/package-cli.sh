#!/usr/bin/env bash
set -euo pipefail

ARM64_DIR=""
X86_64_DIR=""
OUTPUT=""
FOLDER_NAME=""

usage() {
  cat <<'EOF'
Usage: package-cli.sh --arm64-dir <dir> --x86_64-dir <dir> --output <file.tar.gz> [--folder-name <name>]
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --arm64-dir)
      ARM64_DIR="$2"
      shift 2
      ;;
    --x86_64-dir)
      X86_64_DIR="$2"
      shift 2
      ;;
    --output)
      OUTPUT="$2"
      shift 2
      ;;
    --folder-name)
      FOLDER_NAME="$2"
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

if [[ -z "$ARM64_DIR" || -z "$X86_64_DIR" || -z "$OUTPUT" ]]; then
  echo "Missing required arguments." >&2
  usage >&2
  exit 1
fi

if [[ -z "$FOLDER_NAME" ]]; then
  base_name="$(basename -- "$OUTPUT")"
  FOLDER_NAME="${base_name%.tar.gz}"
fi

BINARIES=(
  "deepin-ports-installer-cli"
  "deepin-ports-installer-helper"
)

for bin in "${BINARIES[@]}"; do
  if [[ ! -f "${ARM64_DIR}/${bin}" ]]; then
    echo "Missing arm64 binary: ${ARM64_DIR}/${bin}" >&2
    exit 1
  fi
  if [[ ! -f "${X86_64_DIR}/${bin}" ]]; then
    echo "Missing x86_64 binary: ${X86_64_DIR}/${bin}" >&2
    exit 1
  fi
done

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

PKG_DIR="${STAGE_DIR}/${FOLDER_NAME}"
mkdir -p "$PKG_DIR"

for bin in "${BINARIES[@]}"; do
  out_bin="${PKG_DIR}/${bin}"
  lipo -create "${ARM64_DIR}/${bin}" "${X86_64_DIR}/${bin}" -output "$out_bin"
  chmod 0755 "$out_bin"
  codesign --force --sign "-" --timestamp=none "$out_bin"

  archs="$(lipo -archs "$out_bin")"
  if [[ " $archs " != *" arm64 "* || " $archs " != *" x86_64 "* ]]; then
    echo "Expected universal (arm64 x86_64) CLI binary, found '$archs' at $out_bin" >&2
    exit 1
  fi
  codesign --verify --strict --verbose=2 "$out_bin"
done

mkdir -p "$(dirname -- "$OUTPUT")"
rm -f "$OUTPUT"
tar -C "$STAGE_DIR" -czf "$OUTPUT" "$FOLDER_NAME"

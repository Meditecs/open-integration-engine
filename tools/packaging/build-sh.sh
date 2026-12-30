#!/usr/bin/env bash
# Builds a self-extracting universal Linux .sh installer.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"
parse_packaging_args "$@"

HEADER_FILE="$SCRIPT_DIR/linux/sh/installer.sh"
OUT_SH="$OUTPUT_DIR/oie-installer.sh"

WORK_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

STAGING_DIR="$WORK_DIR/staging"
PAYLOAD_TAR="$WORK_DIR/payload.tar.gz"

mkdir -p "$STAGING_DIR"
tar -C "$SETUP_DIR" \
  --exclude='distribution' \
  --exclude='*.exe' \
  --exclude='*.bat' \
  --exclude='*.ps1' \
  --exclude='oieservice*' \
  -cf - . | tar -C "$STAGING_DIR" -xf -

chmod 755 "$STAGING_DIR/oieserver"
tar -czf "$PAYLOAD_TAR" -C "$STAGING_DIR" .

cat "$HEADER_FILE" > "$OUT_SH"
cat "$PAYLOAD_TAR" >> "$OUT_SH"
chmod 755 "$OUT_SH"

echo "Generated self-extracting installer: $OUT_SH"

#!/usr/bin/env bash
# Builds a standalone .tar.gz Linux distribution using jpackage app-image.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"
parse_packaging_args "$@"

HOST_ARCH="$(uname -m)"
case "$HOST_ARCH" in
  aarch64|arm64) ARCH="arm64" ;;
  x86_64|amd64)  ARCH="x64" ;;
  *)             ARCH="$HOST_ARCH" ;;
esac

APP_VERSION="${VERSION%%-*}"
OUT_TAR_GZ="$OUTPUT_DIR/openintegrationengine-${VERSION}-linux-${ARCH}.tar.gz"

WORK_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

STAGING_INPUT="$WORK_DIR/input"
DIST_DIR="$WORK_DIR/dist"
APP_DIR="$DIST_DIR/openintegrationengine"

mkdir -p "$STAGING_INPUT" "$DIST_DIR"
tar -C "$SETUP_DIR" \
  --exclude='distribution' \
  --exclude='*.exe' \
  --exclude='*.bat' \
  --exclude='*.ps1' \
  --exclude='oieservice*' \
  -cf - . | tar -C "$STAGING_INPUT" -xf -

jpackage \
  --type app-image \
  --name "openintegrationengine" \
  --app-version "$APP_VERSION" \
  --input "$STAGING_INPUT" \
  --main-jar "mirth-server-launcher.jar" \
  --main-class "com.mirth.connect.server.launcher.MirthLauncher" \
  --java-options "-server -Xmx256m -Djava.awt.headless=true -Ddir.base=\$APPDIR --add-opens=java.base/java.util=ALL-UNNAMED --add-opens=java.base/java.lang=ALL-UNNAMED --add-opens=java.base/java.text=ALL-UNNAMED --add-opens=java.desktop/java.awt.font=ALL-UNNAMED" \
  --dest "$DIST_DIR"

cp "$SCRIPT_DIR/tar/start.sh" "$SCRIPT_DIR/tar/service.sh" "$APP_DIR/"
cp "$SCRIPT_DIR/templates/oiecommand" "$APP_DIR/oiecommand"
chmod +x "$APP_DIR/start.sh" "$APP_DIR/service.sh" "$APP_DIR/oiecommand"

rm -f "$OUT_TAR_GZ"
tar -czf "$OUT_TAR_GZ" -C "$DIST_DIR" openintegrationengine
echo "Generated tar package: $OUT_TAR_GZ"

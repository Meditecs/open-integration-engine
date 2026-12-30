#!/usr/bin/env bash
# Builds a Debian/Ubuntu .deb package using jpackage with systemd support.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"
parse_packaging_args "$@"

DEB_VERSION="$(echo "${VERSION%%-*}" | sed -E 's/[^0-9.].*$//')"
if [[ -z "$DEB_VERSION" ]]; then
  DEB_VERSION="4.7.0"
fi

RESOURCES_DIR="$SCRIPT_DIR/linux/deb"
WORK_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

STAGING_INPUT="$WORK_DIR/input"
mkdir -p "$STAGING_INPUT"

tar -C "$SETUP_DIR" \
  --exclude='distribution' \
  --exclude='*.exe' \
  --exclude='*.bat' \
  --exclude='*.ps1' \
  --exclude='oieservice*' \
  -cf - . | tar -C "$STAGING_INPUT" -xf -

cp "$RESOURCES_DIR/oieservice.service" "$STAGING_INPUT/conf/oieservice.service"

jpackage \
  --type deb \
  --name "openintegrationengine" \
  --app-version "$DEB_VERSION" \
  --description "Open Integration Engine Server" \
  --vendor "OpenIntegrationEngine" \
  --input "$STAGING_INPUT" \
  --main-jar "mirth-server-launcher.jar" \
  --main-class "com.mirth.connect.server.launcher.MirthLauncher" \
  --dest "$OUTPUT_DIR" \
  --install-dir "/opt" \
  --resource-dir "$RESOURCES_DIR" \
  --linux-package-name "openintegrationengine" \
  --linux-deb-maintainer "info@openintegrationengine.org" \
  --linux-app-category "misc" \
  --java-options "-server -Xmx256m -Djava.awt.headless=true -Ddir.base=/opt/openintegrationengine/lib/app --add-opens=java.base/java.lang=ALL-UNNAMED --add-opens=java.base/java.util=ALL-UNNAMED"

echo "Generated .deb package in: $OUTPUT_DIR"

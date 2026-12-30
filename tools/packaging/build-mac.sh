#!/usr/bin/env bash
# Builds the 4 macOS .dmg images (aarch64/x64, with/without bundled JRE).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"
parse_packaging_args "$@"

WORK_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

download_mac_jre() {
  local api_arch="$1"
  local target_dir="$2"
  local tgz="$WORK_DIR/jre-mac-${api_arch}.tar.gz"
  local url="https://api.adoptium.net/v3/binary/latest/17/ga/mac/${api_arch}/jre/hotspot/normal/eclipse?project=jdk"

  download_file "$url" "$tgz"
  mkdir -p "$WORK_DIR/mac-extract-${api_arch}" "$target_dir"
  tar -xzf "$tgz" -C "$WORK_DIR/mac-extract-${api_arch}"
  local contents_home
  contents_home="$(find "$WORK_DIR/mac-extract-${api_arch}" -maxdepth 3 -type d -name Home | head -n 1)"
  cp -a "$contents_home"/. "$target_dir/"
  rm -rf "$WORK_DIR/mac-extract-${api_arch}" "$tgz"
}

JRE_ARM64="$WORK_DIR/jre-mac-aarch64"
JRE_X64="$WORK_DIR/jre-mac-x64"
download_mac_jre "aarch64" "$JRE_ARM64"
download_mac_jre "x64" "$JRE_X64"

build_mac_variant() {
  local jre_dir="$1"
  local suffix="$2"
  local staging_root="$WORK_DIR/mac-staging-${suffix}"
  local install_dir="$staging_root/OpenIntegrationEngine"
  local out_dmg="$OUTPUT_DIR/oie_macos_${VERSION}-${suffix}.dmg"

  rm -rf "$staging_root" "$out_dmg"
  mkdir -p "$install_dir"

  tar -C "$SETUP_DIR" \
    --exclude='distribution' \
    --exclude='*.exe' \
    --exclude='*.bat' \
    --exclude='*.ps1' \
    --exclude='oieservice*' \
    -cf - . | tar -C "$install_dir" -xf -

  if [[ -n "$jre_dir" ]]; then
    mkdir -p "$install_dir/jre"
    cp -a "$jre_dir"/. "$install_dir/jre/"
    chmod +x "$install_dir/jre/bin/"*
    if [[ -f "$install_dir/oieserver.vmoptions" ]]; then
      printf '\n-java-cmd jre/bin/java\n' >> "$install_dir/oieserver.vmoptions"
    fi
  fi

  cp "$SCRIPT_DIR/templates/oiecommand" "$install_dir/oiecommand"
  chmod +x "$install_dir/oieserver" "$install_dir/oiecommand"
  find "$install_dir" -maxdepth 1 -name '*.sh' -exec chmod +x {} +

  if command -v hdiutil >/dev/null 2>&1; then
    hdiutil create -volname "OpenIntegrationEngine" -srcfolder "$staging_root" -ov -format UDZO "$out_dmg"
  else
    genisoimage \
      -V "OpenIntegrationEngine" \
      -D -R -apple -no-pad \
      -o "$out_dmg" \
      "$staging_root"
  fi

  rm -rf "$staging_root"
  echo "Generated macOS installer: $out_dmg"
}

build_mac_variant ""           "aarch"
build_mac_variant "$JRE_ARM64" "aarch-with-JRE"
build_mac_variant ""           "x86"
build_mac_variant "$JRE_X64"   "x86-with-JRE"

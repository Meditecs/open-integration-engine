#!/usr/bin/env bash
# Builds the 4 Windows .exe installers (via Docker amake/innosetup + WinSW)
# and 2 Windows .zip archives matching install4j targets.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "$SCRIPT_DIR/common.sh"
parse_packaging_args "$@"

WINSW_VERSION="2.15.0"
WINSW_X64_SHA256="224bc2a25e9a7897cd465fa77e1e042d8fe317e48ab45c6f8ae1f15452f8f99a"
WINSW_ARM64_SHA256="3e8c02dade7bdc4d03eae5d67424a13ec81b4d4cd15d8824f7fa96caf8014a5d"

WORK_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$WORK_DIR"
}
trap cleanup EXIT

download_windows_jre() {
  local arch="$1"
  local target_dir="$2"
  local zip_file="$WORK_DIR/jre-win-${arch}.zip"
  local url

  if [[ "$arch" == "aarch64" ]]; then
    url="https://download.bell-sw.com/java/17.0.13+12/bellsoft-jre17.0.13+12-windows-aarch64.zip"
  else
    url="https://api.adoptium.net/v3/binary/latest/17/ga/windows/x64/jre/hotspot/normal/eclipse?project=jdk"
  fi

  download_file "$url" "$zip_file"
  mkdir -p "$WORK_DIR/jre-extract-$arch" "$target_dir"
  unzip -q "$zip_file" -d "$WORK_DIR/jre-extract-$arch"
  local root_subdir
  root_subdir="$(find "$WORK_DIR/jre-extract-$arch" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
  cp -a "$root_subdir"/. "$target_dir/"
  rm -rf "$WORK_DIR/jre-extract-$arch" "$zip_file"
}

JRE_X64="$WORK_DIR/jre-win-x64"
JRE_ARM64="$WORK_DIR/jre-win-arm64"
download_windows_jre "x64" "$JRE_X64"
download_windows_jre "aarch64" "$JRE_ARM64"

WINSW_X64="$WORK_DIR/WinSW-x64.exe"
WINSW_ARM64="$WORK_DIR/WinSW-arm64.exe"
download_file "https://github.com/winsw/winsw/releases/download/v${WINSW_VERSION}/WinSW-x64.exe" "$WINSW_X64" "$WINSW_X64_SHA256"
download_file "https://github.com/winsw/winsw/releases/download/v${WINSW_VERSION}/WinSW-arm64.exe" "$WINSW_ARM64" "$WINSW_ARM64_SHA256"

build_exe_variant() {
  local name="$1"
  local platform="$2"
  local jre_dir="$3"
  local winsw_bin="$4"
  local suffix="$5"
  local arch_mode="$6"

  local base_name="oie_${platform}_${VERSION}${suffix}"
  local staging="$WORK_DIR/win-staging-${name}"
  local include_jre="false"

  rm -rf "$staging"
  mkdir -p "$staging/installer"
  cp -a "$SETUP_DIR"/. "$staging/"
  cp "$SCRIPT_DIR/windows/oieservice.xml" "$staging/oieservice.xml"
  cp "$SCRIPT_DIR/windows/installer.iss" "$staging/installer.iss"
  cp "$SCRIPT_DIR/templates/oiecommand.bat" "$staging/oiecommand.bat"
  cp "$winsw_bin" "$staging/oieservice.exe"

  if [[ -n "$jre_dir" ]]; then
    include_jre="true"
    mkdir -p "$staging/jre"
    cp -a "$jre_dir"/. "$staging/jre/"
    sed -i 's|<executable>java</executable>|<executable>%BASE%\\jre\\bin\\java.exe</executable>|' "$staging/oieservice.xml"
  fi

  chmod -R a+rX "$staging"
  chmod u+w,a+rwx "$staging/installer"

  docker run --rm \
    --user "$(id -u):$(id -g)" \
    --security-opt seccomp=unconfined \
    -v "${staging}:/work" \
    amake/innosetup \
    "/DMyAppVersion=${VERSION}" \
    "/DOutputBaseFilename=${base_name}" \
    "/DIncludeJre=${include_jre}" \
    "/DArchMode=${arch_mode}" \
    installer.iss

  cp "$staging/installer/${base_name}.exe" "$OUTPUT_DIR/"
  rm -rf "$staging"
  echo "Generated Windows installer: $OUTPUT_DIR/${base_name}.exe"
}

build_zip_archive() {
  local platform="$1"
  local out_zip="$OUTPUT_DIR/oie_${platform}_${VERSION}.zip"
  local zip_root="$WORK_DIR/zip-${platform}/OpenIntegrationEngine"

  rm -rf "$WORK_DIR/zip-${platform}" "$out_zip"
  mkdir -p "$zip_root"
  cp -a "$SETUP_DIR"/. "$zip_root/"
  (cd "$WORK_DIR/zip-${platform}" && zip -qr "$out_zip" OpenIntegrationEngine)
  rm -rf "$WORK_DIR/zip-${platform}"
  echo "Generated Windows archive: $out_zip"
}

build_exe_variant "X64NoJre"     "windows-x64"   ""           "$WINSW_X64"   ""         "x64compatible"
build_exe_variant "X64WithJre"   "windows-x64"   "$JRE_X64"   "$WINSW_X64"   "-with-JRE" "x64compatible"
build_exe_variant "Arm64NoJre"   "windows-arm64" ""           "$WINSW_ARM64" ""         "arm64"
build_exe_variant "Arm64WithJre" "windows-arm64" "$JRE_ARM64" "$WINSW_ARM64" "-with-JRE" "arm64"

build_zip_archive "windows-x64"
build_zip_archive "windows-arm64"

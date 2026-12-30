#!/usr/bin/env bash
# Shared helpers for OIE packaging scripts.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SETUP_DIR="${SETUP_DIR:-$REPO_ROOT/server/setup}"
OUTPUT_DIR="${OUTPUT_DIR:-$REPO_ROOT/build/distributions}"
VERSION="${VERSION:-}"

read_default_version() {
  local props="$REPO_ROOT/gradle.properties"
  if [[ -f "$props" ]]; then
    local v
    v="$(awk -F= '/^version=/{print $2; exit}' "$props" | tr -d '[:space:]')"
    if [[ -n "$v" ]]; then
      echo "$v"
      return
    fi
  fi
  echo "4.7.0"
}

parse_packaging_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --setup-dir)
        SETUP_DIR="$2"
        shift 2
        ;;
      --version)
        VERSION="$2"
        shift 2
        ;;
      --output-dir)
        OUTPUT_DIR="$2"
        shift 2
        ;;
      -h|--help)
        echo "Usage: $0 [--setup-dir <dir>] [--version <ver>] [--output-dir <dir>]"
        exit 0
        ;;
      *)
        echo "Error: Unknown option: $1" >&2
        exit 1
        ;;
    esac
  done

  if [[ -z "$VERSION" ]]; then
    VERSION="$(read_default_version)"
  fi
  VERSION="${VERSION#v}"

  if [[ ! -d "$SETUP_DIR" ]]; then
    echo "Error: Setup directory not found: $SETUP_DIR" >&2
    exit 1
  fi

  SETUP_DIR="$(cd "$SETUP_DIR" && pwd)"
  mkdir -p "$OUTPUT_DIR"
  OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"
}

download_file() {
  local url="$1"
  local dest="$2"
  local expected_sha256="${3:-}"

  mkdir -p "$(dirname "$dest")"
  curl -fsSL -A "OIE-Packager" "$url" -o "$dest"
  if [[ -n "$expected_sha256" ]]; then
    echo "${expected_sha256}  ${dest}" | sha256sum -c -
  fi
}

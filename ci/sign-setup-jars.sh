#!/usr/bin/env bash
# Signs JAR files in server/setup outside of Gradle.
#
# Applies JWS manifest attributes (server/custom_manifest.mf) when present,
# then signs client-lib and extensions JARs (or all JARs with --scope all)
# using jarsigner with Jsign's JCA provider (net.jsign.jca.JsignJcaProvider),
# a local keystore, or an ephemeral self-signed PKCS#12 certificate.
set -euo pipefail

SETUP_DIR="${SETUP_DIR:-server/setup}"
SIGNING_MODE="${SIGNING_MODE:-auto}"
SIGNING_SCOPE="${SIGNING_SCOPE:-client}"
SIGNING_MANIFEST="${SIGNING_MANIFEST-server/custom_manifest.mf}"
JSIGN_JAR="${JSIGN_JAR:-}"
SIGNING_STORETYPE="${SIGNING_STORETYPE:-}"
SIGNING_KEYSTORE="${SIGNING_KEYSTORE:-}"
SIGNING_PROVIDER_ARG="${SIGNING_PROVIDER_ARG:-}"
SIGNING_ALIAS="${SIGNING_ALIAS:-}"
SIGNING_STOREPASS="${SIGNING_STOREPASS:-}"
SIGNING_KEYPASS="${SIGNING_KEYPASS:-}"
SIGNING_CERTCHAIN="${SIGNING_CERTCHAIN:-}"
SIGNING_TSA_URL="${SIGNING_TSA_URL:-}"
NO_TSA="false"
VERIFY_SIGNED_JARS="${VERIFY_SIGNED_JARS:-true}"
MAX_TSA_RETRIES="${MAX_TSA_RETRIES:-5}"

usage() {
  cat <<'EOF'
Usage: ci/sign-setup-jars.sh [options]

Options:
  --setup-dir <dir>   Path to server/setup directory (default: server/setup)
  --mode <mode>       auto | jsign | keystore | ephemeral | skip (default: auto)
  --scope <scope>     client (client-lib + extensions) | all (default: client)
  --manifest <file>   Manifest attributes file for JWS (default: server/custom_manifest.mf)
  --no-manifest       Skip updating JAR manifests before signing
  --jsign-jar <path>  Path to jsign-<version>.jar for JsignJcaProvider
  --no-tsa            Disable RFC 3161 timestamping (same as SIGNING_TSA_URL=none)
  --no-verify         Skip jarsigner -verify after signing
  -h, --help          Show this help message

Environment variables:
  SIGNING_MODE          auto | jsign | keystore | ephemeral | skip
  SIGNING_SCOPE         client | all (default: client)
  SIGNING_MANIFEST      Manifest file path (empty to disable)
  JSIGN_JAR             Path to jsign jar (required for jsign mode)
  SIGNING_STORETYPE     Jsign store type (e.g. AZUREKEYVAULT, TRUSTEDSIGNING,
                        AWS, GOOGLECLOUD, DIGICERTONE, ESIGNER, HASHICORPVAULT,
                        PKCS11) or local keystore type (PKCS12, JKS)
  SIGNING_KEYSTORE      Keystore path/URL or "NONE" (for Jsign cloud/HSM)
  SIGNING_PROVIDER_ARG  Optional -providerArg value for JsignJcaProvider
  SIGNING_ALIAS         Certificate/key alias
  SIGNING_STOREPASS     Keystore password or cloud/token credential
  SIGNING_KEYPASS       Optional key password
  SIGNING_CERTCHAIN     Optional certificate chain file (.pem/.p7b) or inline PEM
  SIGNING_TSA_URL       Timestamp authority URL (default for jsign/keystore:
                        http://timestamp.digicert.com; set to "none" to disable)
  VERIFY_SIGNED_JARS    true | false (default: true)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --setup-dir)
      SETUP_DIR="$2"
      shift 2
      ;;
    --mode)
      SIGNING_MODE="$2"
      shift 2
      ;;
    --scope)
      SIGNING_SCOPE="$2"
      shift 2
      ;;
    --manifest)
      SIGNING_MANIFEST="$2"
      shift 2
      ;;
    --no-manifest)
      SIGNING_MANIFEST=""
      shift
      ;;
    --jsign-jar)
      JSIGN_JAR="$2"
      shift 2
      ;;
    --no-tsa)
      NO_TSA="true"
      shift
      ;;
    --no-verify)
      VERIFY_SIGNED_JARS="false"
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Error: Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

if [[ ! -d "$SETUP_DIR" ]]; then
  echo "Error: Setup directory not found: $SETUP_DIR" >&2
  exit 1
fi

if [[ "$SIGNING_SCOPE" != "client" && "$SIGNING_SCOPE" != "all" ]]; then
  echo "Error: Unsupported SIGNING_SCOPE '$SIGNING_SCOPE'. Expected client or all." >&2
  exit 1
fi

resolve_mode() {
  if [[ "$SIGNING_MODE" != "auto" ]]; then
    echo "$SIGNING_MODE"
    return
  fi

  if [[ -n "$SIGNING_STORETYPE" && "$SIGNING_STORETYPE" != "PKCS12" && "$SIGNING_STORETYPE" != "JKS" ]]; then
    echo "jsign"
  elif [[ -n "$SIGNING_KEYSTORE" && -f "$SIGNING_KEYSTORE" ]]; then
    echo "keystore"
  else
    echo "ephemeral"
  fi
}

MODE="$(resolve_mode)"

if [[ "$MODE" == "skip" ]]; then
  echo "SIGNING_MODE=skip; skipping JAR signing in $SETUP_DIR."
  exit 0
fi

for cmd in jarsigner find; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: Required command '$cmd' not found in PATH." >&2
    exit 1
  fi
done

if [[ "$SIGNING_TSA_URL" == "none" || "$SIGNING_TSA_URL" == "NONE" ]]; then
  NO_TSA="true"
fi
if [[ "$NO_TSA" == "true" ]]; then
  SIGNING_TSA_URL=""
fi

TMP_DIR="$(mktemp -d)"
cleanup() {
  if [[ -n "$TMP_DIR" && -d "$TMP_DIR" ]]; then
    rm -rf "$TMP_DIR"
  fi
}
trap cleanup EXIT

# Allow SIGNING_CERTCHAIN to be either a file path or inline PEM content.
if [[ -n "$SIGNING_CERTCHAIN" && ! -f "$SIGNING_CERTCHAIN" ]]; then
  if [[ "$SIGNING_CERTCHAIN" == *"-----BEGIN"* ]]; then
    printf '%s\n' "$SIGNING_CERTCHAIN" > "$TMP_DIR/certchain.pem"
    SIGNING_CERTCHAIN="$TMP_DIR/certchain.pem"
  else
    echo "Error: Certificate chain file not found: $SIGNING_CERTCHAIN" >&2
    exit 1
  fi
fi

case "$MODE" in
  jsign)
    if [[ -z "$JSIGN_JAR" || ! -f "$JSIGN_JAR" ]]; then
      echo "Error: jsign JAR not found (JSIGN_JAR='$JSIGN_JAR')." >&2
      exit 1
    fi
    for required in SIGNING_STORETYPE SIGNING_ALIAS SIGNING_STOREPASS; do
      if [[ -z "${!required:-}" ]]; then
        echo "Error: $required must be set for jsign mode." >&2
        exit 1
      fi
    done
    if [[ "$NO_TSA" != "true" && -z "$SIGNING_TSA_URL" ]]; then
      SIGNING_TSA_URL="http://timestamp.digicert.com"
    fi
    echo "Signing JARs in $SETUP_DIR using Jsign JCA provider ($SIGNING_STORETYPE, scope: $SIGNING_SCOPE)."
    ;;
  keystore)
    if [[ -z "$SIGNING_KEYSTORE" || ! -f "$SIGNING_KEYSTORE" ]]; then
      echo "Error: Keystore file not found (SIGNING_KEYSTORE='$SIGNING_KEYSTORE')." >&2
      exit 1
    fi
    for required in SIGNING_ALIAS SIGNING_STOREPASS; do
      if [[ -z "${!required:-}" ]]; then
        echo "Error: $required must be set for keystore mode." >&2
        exit 1
      fi
    done
    SIGNING_STORETYPE="${SIGNING_STORETYPE:-PKCS12}"
    if [[ "$NO_TSA" != "true" && -z "$SIGNING_TSA_URL" ]]; then
      SIGNING_TSA_URL="http://timestamp.digicert.com"
    fi
    echo "Signing JARs in $SETUP_DIR using local $SIGNING_STORETYPE keystore (scope: $SIGNING_SCOPE)."
    ;;
  ephemeral)
    if ! command -v keytool >/dev/null 2>&1; then
      echo "Error: Required command 'keytool' not found in PATH." >&2
      exit 1
    fi
    SIGNING_KEYSTORE="$TMP_DIR/ephemeral-signing.p12"
    SIGNING_STORETYPE="PKCS12"
    SIGNING_ALIAS="oie-ephemeral"
    SIGNING_STOREPASS="ephemeral-changeit"
    SIGNING_KEYPASS="$SIGNING_STOREPASS"
    SIGNING_TSA_URL=""
    keytool -genkeypair \
      -alias "$SIGNING_ALIAS" \
      -keyalg RSA \
      -keysize 2048 \
      -sigalg SHA256withRSA \
      -validity 365 \
      -storetype PKCS12 \
      -keystore "$SIGNING_KEYSTORE" \
      -storepass "$SIGNING_STOREPASS" \
      -keypass "$SIGNING_KEYPASS" \
      -dname "CN=Open Integration Engine (Unsigned CA Placeholder), O=Open Integration Engine" \
      >/dev/null 2>&1
    echo "WARNING: No CA configured. Signing JARs in $SETUP_DIR with an ephemeral self-signed certificate (scope: $SIGNING_SCOPE)."
    ;;
  *)
    echo "Error: Unsupported SIGNING_MODE '$MODE'. Expected auto, jsign, keystore, ephemeral, or skip." >&2
    exit 1
    ;;
esac

# Inject JWS manifest attributes (matching server/build.gradle signSetupJars)
# into client-lib and extensions JARs before signing, excluding BouncyCastle.
if [[ -n "$SIGNING_MANIFEST" ]]; then
  if [[ ! -f "$SIGNING_MANIFEST" ]]; then
    echo "Error: Manifest file not found: $SIGNING_MANIFEST" >&2
    exit 1
  fi
  if ! command -v jar >/dev/null 2>&1; then
    echo "Error: Required command 'jar' not found in PATH." >&2
    exit 1
  fi

  MANIFEST_TARGETS=()
  [[ -d "$SETUP_DIR/client-lib" ]] && MANIFEST_TARGETS+=("$SETUP_DIR/client-lib")
  [[ -d "$SETUP_DIR/extensions" ]] && MANIFEST_TARGETS+=("$SETUP_DIR/extensions")

  if [[ ${#MANIFEST_TARGETS[@]} -gt 0 ]]; then
    mapfile -d '' -t MANIFEST_JARS < <(
      find "${MANIFEST_TARGETS[@]}" -type f -name '*.jar' \
        ! -name 'bcp*.jar' \
        ! -name 'bcutil*.jar' \
        -print0 | LC_ALL=C sort -z
    )
    for jar_file in "${MANIFEST_JARS[@]}"; do
      jar umf "$SIGNING_MANIFEST" "$jar_file"
    done
    echo "Updated JWS manifest attributes on ${#MANIFEST_JARS[@]} JAR(s) using $SIGNING_MANIFEST."
  fi
fi

# Collect JARs to sign, preserving BouncyCastle Oracle JCE provider signatures.
if [[ "$SIGNING_SCOPE" == "client" ]]; then
  SEARCH_DIRS=()
  [[ -d "$SETUP_DIR/client-lib" ]] && SEARCH_DIRS+=("$SETUP_DIR/client-lib")
  [[ -d "$SETUP_DIR/extensions" ]] && SEARCH_DIRS+=("$SETUP_DIR/extensions")
  if [[ ${#SEARCH_DIRS[@]} -eq 0 ]]; then
    echo "Error: Neither client-lib nor extensions found under $SETUP_DIR." >&2
    exit 1
  fi
else
  SEARCH_DIRS=("$SETUP_DIR")
fi

mapfile -d '' -t JARS < <(
  find "${SEARCH_DIRS[@]}" -type f -name '*.jar' \
    ! -name 'bcp*.jar' \
    ! -name 'bcutil*.jar' \
    -print0 | LC_ALL=C sort -z
)

if [[ ${#JARS[@]} -eq 0 ]]; then
  echo "Error: No JAR files found to sign under $SETUP_DIR (scope: $SIGNING_SCOPE)." >&2
  exit 1
fi

sign_jar() {
  local jar_file="$1"
  local args=()

  if [[ "$MODE" == "jsign" ]]; then
    local provider_arg="$SIGNING_PROVIDER_ARG"
    if [[ -z "$provider_arg" && -n "$SIGNING_KEYSTORE" && "$SIGNING_KEYSTORE" != "NONE" ]]; then
      provider_arg="$SIGNING_KEYSTORE"
    fi

    args+=(
      -J-cp -J"$JSIGN_JAR"
      -J--add-modules -Jjava.sql
      -providerClass net.jsign.jca.JsignJcaProvider
    )
    if [[ -n "$provider_arg" ]]; then
      args+=(-providerArg "$provider_arg")
    fi
    args+=(
      -providerName Jsign
      -keystore NONE
    )
  else
    args+=(-keystore "$SIGNING_KEYSTORE")
  fi

  args+=(
    -storetype "$SIGNING_STORETYPE"
    -storepass "$SIGNING_STOREPASS"
    -digestalg SHA-256
  )

  if [[ -n "$SIGNING_KEYPASS" ]]; then
    args+=(-keypass "$SIGNING_KEYPASS")
  fi
  if [[ -n "$SIGNING_CERTCHAIN" ]]; then
    args+=(-certchain "$SIGNING_CERTCHAIN")
  fi
  if [[ -n "$SIGNING_TSA_URL" ]]; then
    args+=(-tsa "$SIGNING_TSA_URL")
  fi

  jarsigner "${args[@]}" "$jar_file" "$SIGNING_ALIAS" >/dev/null
}

config_proven=false
signed_count=0

for jar_file in "${JARS[@]}"; do
  attempt=0
  while true; do
    if sign_jar "$jar_file"; then
      config_proven=true
      signed_count=$((signed_count + 1))
      break
    fi

    attempt=$((attempt + 1))
    if [[ "$config_proven" != "true" || "$attempt" -gt "$MAX_TSA_RETRIES" ]]; then
      echo "Error: Failed to sign $jar_file (attempt $attempt)." >&2
      exit 1
    fi
    echo "Warning: Signing $jar_file failed (attempt $attempt/$MAX_TSA_RETRIES), retrying in 2s..." >&2
    sleep 2
  done

  if [[ "$VERIFY_SIGNED_JARS" == "true" ]]; then
    if ! jarsigner -verify "$jar_file" >/dev/null 2>&1; then
      echo "Error: Signature verification failed for $jar_file." >&2
      exit 1
    fi
  fi
done

echo "Successfully signed $signed_count JAR(s) in $SETUP_DIR (mode: $MODE, scope: $SIGNING_SCOPE)."

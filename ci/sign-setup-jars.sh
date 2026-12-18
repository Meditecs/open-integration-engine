#!/usr/bin/env bash
# Signs .jar files in server/setup outside of Gradle.
#
# Uses jarsigner with Jsign's JCA provider (net.jsign.jca.JsignJcaProvider)
# when a CA / Cloud KMS / HSM store type is configured, a local keystore
# when SIGNING_KEYSTORE is provided, or an ephemeral self-signed PKCS#12
# certificate when no CA has been configured yet.
set -euo pipefail

SETUP_DIR="${SETUP_DIR:-server/setup}"
SIGNING_MODE="${SIGNING_MODE:-auto}"
JSIGN_JAR="${JSIGN_JAR:-}"
SIGNING_STORETYPE="${SIGNING_STORETYPE:-}"
SIGNING_KEYSTORE="${SIGNING_KEYSTORE:-}"
SIGNING_PROVIDER_ARG="${SIGNING_PROVIDER_ARG:-}"
SIGNING_ALIAS="${SIGNING_ALIAS:-}"
SIGNING_STOREPASS="${SIGNING_STOREPASS:-}"
SIGNING_KEYPASS="${SIGNING_KEYPASS:-}"
SIGNING_CERTCHAIN="${SIGNING_CERTCHAIN:-}"
SIGNING_TSA_URL="${SIGNING_TSA_URL:-}"
VERIFY_SIGNED_JARS="${VERIFY_SIGNED_JARS:-true}"
MAX_TSA_RETRIES="${MAX_TSA_RETRIES:-5}"

usage() {
  cat <<'EOF'
Usage: ci/sign-setup-jars.sh [options]

Options:
  --setup-dir <dir>   Path to server/setup directory (default: server/setup)
  --mode <mode>       auto | jsign | keystore | ephemeral | skip (default: auto)
  --jsign-jar <path>  Path to jsign-<version>.jar for JsignJcaProvider
  --no-verify         Skip jarsigner -verify after signing
  -h, --help          Show this help message

Environment variables:
  SIGNING_MODE          auto | jsign | keystore | ephemeral | skip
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
                        http://timestamp.digicert.com; unset for ephemeral)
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
    --jsign-jar)
      JSIGN_JAR="$2"
      shift 2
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
    SIGNING_TSA_URL="${SIGNING_TSA_URL:-http://timestamp.digicert.com}"
    echo "Signing JARs in $SETUP_DIR using Jsign JCA provider ($SIGNING_STORETYPE)."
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
    SIGNING_TSA_URL="${SIGNING_TSA_URL:-http://timestamp.digicert.com}"
    echo "Signing JARs in $SETUP_DIR using local $SIGNING_STORETYPE keystore."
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
    echo "WARNING: No CA configured. Signing JARs in $SETUP_DIR with an ephemeral self-signed certificate."
    ;;
  *)
    echo "Error: Unsupported SIGNING_MODE '$MODE'. Expected auto, jsign, keystore, ephemeral, or skip." >&2
    exit 1
    ;;
esac

# Collect JARs in server/setup, preserving BouncyCastle JCE provider signatures.
mapfile -d '' -t JARS < <(
  find "$SETUP_DIR" -type f -name '*.jar' \
    ! -name 'bcp*.jar' \
    ! -name 'bcutil*.jar' \
    -print0 | LC_ALL=C sort -z
)

if [[ ${#JARS[@]} -eq 0 ]]; then
  echo "Error: No JAR files found under $SETUP_DIR." >&2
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
      -keystore NONE
    )
    if [[ -n "$provider_arg" ]]; then
      args+=(-providerArg "$provider_arg")
    fi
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

# Signature process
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
  # Checks if a file is already signed
  if [[ "$VERIFY_SIGNED_JARS" == "true" ]]; then
    if ! jarsigner -verify "$jar_file" >/dev/null 2>&1; then
      echo "Error: Signature verification failed for $jar_file." >&2
      exit 1
    fi
  fi
done

echo "Successfully signed $signed_count JAR(s) in $SETUP_DIR (mode: $MODE)."
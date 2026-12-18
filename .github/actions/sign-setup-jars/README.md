# Sign Setup JARs (`sign-setup-jars`)

Composite GitHub Action that signs all JARs recursively inside `server/setup` so OIE Launcher clients can verify code integrity and authenticity.

## How It Works

1. Gradle builds the server bundle with `-PdisableSigning=true`, bypassing Gradle's built-in signing task so that OIE JARs in `server/setup` are produced unsigned.
2. This action runs as a dedicated CI/CD step and signs all JARs discovered recursively inside `server/setup` (except the excluded BouncyCastle JARs) using the configured `signing-mode`, generating `.SF` and `.RSA` entries inside `META-INF/`.
3. **Preserving BouncyCastle JCE Signatures**:
   - The script explicitly excludes BouncyCastle JARs by filename (`bcp*.jar` and `bcutil*.jar`) before signing so their original Oracle `JCE Code Signing CA` signatures remain untouched.
   - All other discovered JARs are signed directly without checking for pre-existing upstream signatures.
4. **Automated Verification Pass (`VERIFY_SIGNED_JARS` in `sign-setup-jars.sh`)**: If enabled (`"true"`), the script runs `jarsigner -verify "$jar_file"` on each **newly signed** JAR right after signing it (excluding the skipped BouncyCastle files), and exits with code `1` if verification fails.

## Signing Modes (`signing-mode`)

| Mode | Tool / Backend | Description | Typical Usage |
| :-- | :-- | :-- | :-- |
| `jsign` | Jsign + Google Cloud KMS | Signs using a hardware-backed private key in GCP KMS via OIDC (Workload Identity Federation) and an official CA certificate chain (e.g., GlobalSign). | Production releases (`v*` tags) and protected `main` builds. |
| `keystore` | `jarsigner` | Signs using a local PKCS#12 (`.p12`/`.pfx`) or JKS keystore file. | Self-hosted or local keystore signing. |
| `ephemeral` | `keytool` + `jarsigner` | Generates a temporary self-signed RSA 2048-bit key pair (`CN=Open Integration Engine (Unsigned CA Placeholder)`) on the fly, signs the JARs, and discards the private key. | Pull Requests and CI verification without secrets. |
| `auto` | Automatic | Resolves to `jsign` if GCP KMS secrets are configured, `keystore` if keystore variables are present, or falls back to `ephemeral` (or `skip` if disabled). | Default for `main` and forks without production secrets. |
| `skip` | None | Skips JAR signing completely. | Fast **local** builds (`-PdisableSigning=true`). |

## CI/CD Workflow Integration

- **`build.yaml` (`Build Open Integration Engine`):**
  - Invokes `sign-setup-jars.sh` through `action.yaml`.
  - Runs on `pull_request` (uses `ephemeral`), `push` to `main`, and `push` tags matching `v*` (uses `auto`).
  - Exports the signed `server/setup` directory as the `oie-build` artifact.
- **`installers.yaml` (`Build and Release Open Integration Engine Installers`):**
  - **Automated (`workflow_run` on `v*` tags):** Downloads the pre-signed `oie-build` artifact directly from `build.yaml` so JARs are signed only once, then packages `.tar.gz`, `.deb`, `.sh`, `.exe`, and `.dmg` via `jpackage`.
  - **Manual (`workflow_dispatch`):** Compiles `prepareServerBundle` and signs `server/setup` from scratch before packaging the installers.

To enable `jsign` mode in production, configure the following in **Settings → Secrets and variables → Actions**:

### Repository Secrets

- `SIGNING_CERT_CHAIN`: `.pem` encoded public certificate chain issued by the CA (GlobalSign).
- `SIGNING_STOREPASS` / `SIGNING_KEYPASS`: Required only if using `keystore` mode.
- `GCP_WIF_PROVIDER`: Google Cloud Workload Identity Federation provider resource name.
- `GCP_SA_EMAIL`: Service account email authorized to use the KMS key (`roles/cloudkms.signerVerifier`).

### Repository Variables

- `SIGNING_STORETYPE`: `GOOGLECLOUD` (for GCP KMS) or `PKCS12` (for local keystore).
- `SIGNING_KEYSTORE`: GCP KMS key ring path (`projects/<id>/locations/<loc>/keyRings/<ring>`).
- `SIGNING_PROVIDER_ARG`: Additional arguments for the cryptographic provider.
- `SIGNING_ALIAS`: Key name/version inside the KMS key ring.
- `SIGNING_TSA_URL`: RFC 3161 Timestamping Authority URL (e.g., `http://timestamp.globalsign.com/tsa/r6advanced1`).

## Verifying Signed JARs Locally

```bash
jarsigner -verify -verbose -certs server/setup/[file].jar | head -n 25
```

## Inspect the unique signer certificate for every JAR in a directory

```bash
find server/setup -name "*.jar" -exec sh -c 'echo "=== \$1 ==="; jarsigner -verify -verbose -certs "\$1" 2>&1 | grep -E "X.509|Unsigned|jar verified" | sort -u' _ {} \;
```

## Workflow

```mermaid
flowchart LR
    A(build.yaml<br/>Gradle -PdisableSigning=true) --> B(sign-setup-jars<br/>action.yml + .sh)
    B --> C[/oie-build artifact/]
    C --> D(installers.yaml<br/>workflow_run on v* tags)
    D --> E[/Installers<br/>.tar.gz / .deb / .exe / .dmg/]
```

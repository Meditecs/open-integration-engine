# Sign Setup JARs (`sign-setup-jars`)

Cloud-agnostic composite GitHub Action and standalone script ([ci/sign-setup-jars.sh](../../../ci/sign-setup-jars.sh)) that injects Java Web Start manifest attributes and signs JARs in `server/setup` outside of Gradle.

## How It Works

1. Gradle builds the server bundle with `-PdisableSigning=true`, skipping Gradle's `signSetupJars` task.
2. `ci/sign-setup-jars.sh` applies JWS manifest attributes from `server/custom_manifest.mf` (`Permissions: all-permissions`, `Codebase: *`, `Application-Name: Mirth Connect`) via `jar umf` to `client-lib` and `extensions` JARs (excluding BouncyCastle). Disable with `--no-manifest` or `SIGNING_MANIFEST=""`.
3. It signs JARs using the configured `signing-mode` and `scope`:
   - `client` (default, matching `server/build.gradle`): signs `server/setup/client-lib/**/*.jar` and `server/setup/extensions/**/*.jar`.
   - `all` (`--scope all`): signs all `*.jar` files recursively under `server/setup`.
4. **Preserving BouncyCastle JCE Signatures:** `bcp*.jar` and `bcutil*.jar` are always excluded from both manifest modification and signing so their Oracle `JCE Code Signing CA` signatures remain untouched.
5. **Verification:** When `VERIFY_SIGNED_JARS=true` (default), runs `jarsigner -verify` on each signed JAR.
6. **TSA Control:** Defaults to `http://timestamp.digicert.com` for `jsign` and `keystore` modes. Pass `--no-tsa` or `SIGNING_TSA_URL=none` to disable timestamping (e.g., offline testing).

## Signing Modes (`signing-mode`)

| Mode | Tool / Backend | Description | Typical Usage |
| :-- | :-- | :-- | :-- |
| `jsign` | `jarsigner` + `JsignJcaProvider` | Signs using a cloud KMS, signing service, or PKCS#11 HSM via `net.jsign.jca.JsignJcaProvider` (`-providerName Jsign`). | Production releases (`v*` tags) and protected `main` builds. |
| `keystore` | `jarsigner` | Signs using a local `PKCS12` (`.p12`/`.pfx`) or `JKS` keystore file. | Self-hosted or local keystore signing. |
| `ephemeral` | `keytool` + `jarsigner` | Generates a temporary self-signed RSA 2048-bit key pair (`CN=Open Integration Engine (Unsigned CA Placeholder)`), signs the JARs without TSA, and discards the key. | Pull Requests and CI verification without secrets. |
| `auto` | Automatic | Selects `jsign` if `SIGNING_STORETYPE` is set (and not `PKCS12`/`JKS`), `keystore` if `SIGNING_KEYSTORE` exists on disk, or falls back to `ephemeral`. | Default for `main` and forks without secrets. |
| `skip` | None | Skips manifest updates and JAR signing completely. | Local dry runs. |

## Supported `jsign` (7.6) Store Types & Credentials

The composite action does not bundle cloud-specific OIDC login steps; authenticate in the caller workflow (e.g., `google-github-actions/auth` for GCP, `azure/login` for Azure, `aws-actions/configure-aws-credentials` for AWS) and pass the token or credentials via `storepass`.

| `SIGNING_STORETYPE` | `SIGNING_KEYSTORE` / `SIGNING_PROVIDER_ARG` | `SIGNING_STOREPASS` | `SIGNING_ALIAS` | `SIGNING_CERTCHAIN` |
| :-- | :-- | :-- | :-- | :-- |
| `GOOGLECLOUD` | `projects/<id>/locations/<loc>/keyRings/<ring>` | GCP OAuth2 access token | Key name (or `<key>/cryptoKeyVersions/<v>`) | Required (`.pem`/`.p7b` or inline PEM) |
| `AZUREKEYVAULT` | Vault name or URL | Azure token or `<tenantId>\|<clientId>\|<clientSecret>` | Certificate/key name | Optional |
| `TRUSTEDSIGNING` | Endpoint (e.g. `<region>.codesigning.azure.net`) | Azure token or `<tenantId>\|<clientId>\|<clientSecret>` | `<account>/<profile>` | Optional |
| `AWS` | AWS region (e.g. `us-east-1`) | `<accessKey>\|<secretKey>[|<sessionToken>]` | KMS key ID / ARN / alias | Required |
| `HASHICORPVAULT` | Transit/secrets engine URL (e.g. `https://.../v1/transit`) | Vault token | `<keyName>:<version>` | Required |
| `DIGICERTONE` | Optional | `<apiKey>\|<clientCert.p12>\|<password>` | Keypair alias | Optional |
| `ESIGNER` | Optional (`https://cs.ssl.com`) | `<username>\|<password>` | Credential ID | Optional |
| `PKCS11` | SunPKCS11 `.cfg` file path or provider name | Token PIN | Key alias | Optional |

## CI/CD Workflow Integration

- **`build.yaml` (`Build Open Integration Engine`):**
  - Runs optional GCP OIDC auth on `main`/`v*` when `vars.SIGNING_STORETYPE == 'GOOGLECLOUD'`.
  - Invokes `./.github/actions/sign-setup-jars` (`ephemeral` on PRs, `auto` on `main`/`v*`) and exports `oie-build`.
- **`installers.yaml` (`Build and Release Open Integration Engine Installers`):**
  - **Automated (`workflow_run` on `v*` tags):** Downloads the pre-signed `oie-build` artifact from `build.yaml` and runs the standalone packaging scripts in `tools/packaging/`.
  - **Manual (`workflow_dispatch`):** Builds `server/setup`, signs it via `sign-setup-jars`, and packages installers.

### Repository Secrets & Variables (example: GCP KMS)

- **Secrets:** `SIGNING_CERT_CHAIN`, `GCP_WIF_PROVIDER`, `GCP_SA_EMAIL` (and `SIGNING_STOREPASS` / `SIGNING_KEYPASS` for token/keystore backends).
- **Variables:** `SIGNING_STORETYPE`, `SIGNING_KEYSTORE`, `SIGNING_PROVIDER_ARG`, `SIGNING_ALIAS`, `SIGNING_TSA_URL`.

## Verifying Signed JARs Locally

```bash
jarsigner -verify -verbose -certs server/setup/client-lib/mirth-client.jar | head -n 30
```

## Workflow

```mermaid
flowchart LR
    A(build.yaml<br/>Gradle -PdisableSigning=true) --> B(sign-setup-jars<br/>custom_manifest.mf + jarsigner)
    B --> C[/oie-build artifact/]
    C --> D(installers.yaml<br/>workflow_run on v* tags)
    D --> E[/Installers<br/>tools/packaging/build-*.sh/]
```

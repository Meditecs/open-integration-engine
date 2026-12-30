# Native Installers & Packaging

This directory contains standalone packaging scripts, templates, and service definitions used to build native Open Integration Engine (OIE) distributions across Linux, Windows, and macOS without modifying the Gradle build.

## Packaging Matrix

| Target | Script | Output Formats | Tooling | Variants |
| :-- | :-- | :-- | :-- | :-- |
| **Linux TAR** | `build-tar.sh` | `.tar.gz` | `jpackage` + `tar` | Standalone (bundled runtime) |
| **Linux DEB** | `build-deb.sh` | `.deb` | `jpackage` + `systemd` (`oieservice`) | Standalone (bundled runtime) |
| **Linux SH** | `build-sh.sh` | `.sh` | Self-extracting archive + `systemd` (`oieservice`) | System Java 17+ |
| **Windows** | `build-windows.sh` | `.exe` / `.zip` | Inno Setup (`docker amake/innosetup`) + WinSW `v2.15.0` | `x64` / `arm64`, with/without JRE, `.zip` |
| **macOS** | `build-mac.sh` | `.dmg` | `hdiutil` (macOS) or `genisoimage` (Linux) | `aarch` / `x86`, with/without JRE |

> **Note on JavaFX:** Server installers bundle or require a standard headless **Java 17+ JRE**. The **Administrator Launcher** (client GUI) runs separately and requires a Java 17+ runtime with **JavaFX** included.

## Prerequisites

- **All scripts:** Bash 4+, `tar`, `curl`, `sha256sum`.
- **`build-tar.sh` / `build-deb.sh`:** JDK 17+ with `jpackage` (`dpkg-deb` and `fakeroot` also required for `build-deb.sh`).
- **`build-windows.sh`:** Docker daemon (uses `amake/innosetup`), `unzip`, `zip`.
- **`build-mac.sh`:** `hdiutil` on macOS, or `genisoimage` on Linux. *(Note: `genisoimage` produces an ISO/HFS+ disk image renamed to `.dmg`; run on macOS with `hdiutil` for compressed UDIF `.dmg` images.)*

## Usage

First build and sign `server/setup`:

```bash
./gradlew build -PdisableTests=true -PdisableSigning=true
bash ci/sign-setup-jars.sh --setup-dir server/setup --mode auto
```

Then run any packaging script from the repository root:

```bash
bash tools/packaging/build-tar.sh
bash tools/packaging/build-deb.sh
bash tools/packaging/build-sh.sh
bash tools/packaging/build-windows.sh
bash tools/packaging/build-mac.sh
```

All scripts accept `--setup-dir <dir>`, `--version <ver>`, and `--output-dir <dir>` (defaulting to `server/setup`, `gradle.properties` `version`, and `build/distributions`).

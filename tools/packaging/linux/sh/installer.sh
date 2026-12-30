#!/usr/bin/env bash
# Open Integration Engine - Universal Linux Self-Extracting Installer

set -e

INSTALL_DIR="/opt/openintegrationengine"
SERVICE_NAME="oieservice"

if [ "$(id -u)" -ne 0 ]; then
    echo "ERROR: This installer requires superuser privileges." >&2
    echo "Execute: sudo $0" >&2
    exit 1
fi

echo "---- OIE INSTALLATION ----"

get_java_major() {
    local java_cmd="$1"
    local ver
    ver="$("$java_cmd" -version 2>&1 | awk -F '"' '/version/ {print $2; exit}')"
    if [ -z "$ver" ]; then
        return 1
    fi
    if [[ "$ver" == 1.* ]]; then
        echo "${ver#1.}" | cut -d. -f1
    else
        echo "$ver" | cut -d. -f1 | cut -d- -f1 | cut -d+ -f1
    fi
}

find_java17() {
    local candidates=()
    [ -n "${OIE_JAVA_PATH:-}" ] && candidates+=("$OIE_JAVA_PATH")
    [ -n "${JAVA_HOME:-}" ] && candidates+=("$JAVA_HOME/bin/java")
    local path_java
    path_java="$(command -v java || true)"
    [ -n "$path_java" ] && candidates+=("$path_java")

    for jvm_java in /usr/lib/jvm/*/bin/java /usr/java/*/bin/java; do
        [ -x "$jvm_java" ] && candidates+=("$jvm_java")
    done

    local cand major
    for cand in "${candidates[@]}"; do
        if [ -x "$cand" ]; then
            major="$(get_java_major "$cand" || echo 0)"
            if [ "${major:-0}" -ge 17 ] 2>/dev/null; then
                echo "$cand"
                return 0
            fi
        fi
    done
    return 1
}

JAVA_BIN="$(find_java17 || true)"
if [ -z "$JAVA_BIN" ]; then
    echo "ERROR: Java 17 or newer was not found (checked OIE_JAVA_PATH, JAVA_HOME, PATH, and /usr/lib/jvm)." >&2
    echo "Install OpenJDK 17+ to continue." >&2
    exit 1
fi
echo "Using Java runtime: $JAVA_BIN"

# Preserve existing configuration on upgrades
BACKUP_DIR=""
if [ -d "$INSTALL_DIR/conf" ]; then
    BACKUP_DIR=$(mktemp -d)
    cp -a "$INSTALL_DIR/conf" "$BACKUP_DIR/"
fi

echo "Extracting files to $INSTALL_DIR..."
mkdir -p "$INSTALL_DIR"

ARCHIVE_LINE=$(awk '/^__ARCHIVE_PAYLOAD_BELOW__/ {print NR + 1; exit 0; }' "$0")
tail -n +"$ARCHIVE_LINE" "$0" | tar -xz -C "$INSTALL_DIR"

if [ -n "$BACKUP_DIR" ]; then
    echo "Restoring previous configuration..."
    cp -a "$BACKUP_DIR/conf/." "$INSTALL_DIR/conf/"
    rm -rf "$BACKUP_DIR"
fi

mkdir -p "$INSTALL_DIR/appdata" "$INSTALL_DIR/logs"

chmod 755 "$INSTALL_DIR/oieserver"

cat << EOF > /usr/local/bin/oieserver
#!/bin/sh
cd "$INSTALL_DIR" || exit 1
if [ -z "\${OIE_JAVA_PATH:-}" ] && [ -x "$JAVA_BIN" ]; then
    export OIE_JAVA_PATH="$JAVA_BIN"
fi
exec "$INSTALL_DIR/oieserver" "\$@"
EOF
chmod 755 /usr/local/bin/oieserver

cat << EOF > /usr/local/bin/oiecommand
#!/bin/sh
cd "$INSTALL_DIR" || exit 1
JAVA_CMD="\${OIE_JAVA_PATH:-$JAVA_BIN}"
exec "\$JAVA_CMD" -jar "$INSTALL_DIR/mirth-cli-launcher.jar" "\$@"
EOF
chmod 755 /usr/local/bin/oiecommand

cat << EOF > "$INSTALL_DIR/uninstall.sh"
#!/usr/bin/env bash
set -e

INSTALL_DIR="$INSTALL_DIR"
SERVICE_NAME="$SERVICE_NAME"

if [ "\$(id -u)" -ne 0 ]; then
    echo "ERROR: Uninstalling requires superuser privileges." >&2
    exit 1
fi

echo "Stopping and removing systemd service (\$SERVICE_NAME)..."
if [ -d /run/systemd/system ]; then
    systemctl stop "\${SERVICE_NAME}.service" 2>/dev/null || true
    systemctl disable "\${SERVICE_NAME}.service" 2>/dev/null || true
fi
rm -f "/etc/systemd/system/\${SERVICE_NAME}.service"
if [ -d /run/systemd/system ]; then
    systemctl daemon-reload || true
fi

echo "Removing system commands..."
rm -f /usr/local/bin/oieserver /usr/local/bin/oiecommand

echo "Removing installation files..."
rm -rf "\$INSTALL_DIR"

echo "Uninstallation completed successfully."
EOF
chmod 755 "$INSTALL_DIR/uninstall.sh"

if [ -d /run/systemd/system ]; then
    echo "Registering systemd service (${SERVICE_NAME})..."
    cat << EOF > "/etc/systemd/system/${SERVICE_NAME}.service"
[Unit]
Description=Open Integration Engine Server
After=network.target

[Service]
Type=simple
User=root
Group=root
WorkingDirectory=$INSTALL_DIR
Environment=OIE_JAVA_PATH=$JAVA_BIN
ExecStart=$INSTALL_DIR/oieserver
Restart=always
RestartSec=10
LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
EOF

    systemctl daemon-reload || true
    systemctl enable "${SERVICE_NAME}.service" || true
    echo "Systemd service configured."
else
    echo "WARNING: No active systemd detected. Skipping systemd service registration."
fi

echo ""
echo "---- INSTALLATION SUCCESSFUL ----"
echo "Directory: $INSTALL_DIR"
echo "Commands available:"
echo "  - oieserver  (Starts the backend engine)"
echo "  - oiecommand (Connects to the CLI console)"
exit 0

__ARCHIVE_PAYLOAD_BELOW__

#!/bin/bash

set -e

VERSION="1.0.0"
INSTALL_DIR="/opt/geoip-firewall"
CONFIG_DIR="$INSTALL_DIR/config"
SCRIPTS_DIR="$INSTALL_DIR/scripts"

echo "GeoIP Firewall v${VERSION}"
echo "Installation Script"
echo ""

if [ "$EUID" -ne 0 ]; then 
    echo "ERROR: This script must be run as root"
    exit 1
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "[1/9] Checking prerequisites..."
if [ ! -f "$REPO_DIR/scripts/update-ipsets.sh" ]; then
    echo "ERROR: Installation files not found. Run from repository directory."
    exit 1
fi

echo "[2/9] Installing dependencies..."
apt-get update -qq
apt-get install -y ipset iptables-persistent curl jq

echo "[3/9] Creating directories..."
mkdir -p "$INSTALL_DIR"
mkdir -p "$CONFIG_DIR"
mkdir -p "$SCRIPTS_DIR"
mkdir -p /var/log
mkdir -p /var/cache/geoip

echo "[4/9] Copying files..."
cp -r "$REPO_DIR/scripts/"* "$SCRIPTS_DIR/"
cp "$REPO_DIR/config/settings.conf" "$CONFIG_DIR/"
cp "$REPO_DIR/config/custom-whitelist.txt" "$CONFIG_DIR/"
chmod +x "$SCRIPTS_DIR"/*.sh

echo "[5/9] Creating symlinks..."
ln -sf "$SCRIPTS_DIR/update-ipsets.sh" /usr/local/bin/geoip-update
ln -sf "$SCRIPTS_DIR/apply-firewall.sh" /usr/local/bin/geoip-apply
ln -sf "$SCRIPTS_DIR/enable.sh" /usr/local/bin/geoip-enable
ln -sf "$SCRIPTS_DIR/disable.sh" /usr/local/bin/geoip-disable
ln -sf "$SCRIPTS_DIR/status.sh" /usr/local/bin/geoip-status

echo "[6/9] Installing systemd services..."

# Load configuration
source "$REPO_DIR/config/settings.conf"
UPDATE_INTERVAL=${UPDATE_INTERVAL:-weekly}
CERTBOT_FIREWALL_TOGGLE=${CERTBOT_FIREWALL_TOGGLE:-true}

# Create geoip-restore.service
cat > /etc/systemd/system/geoip-restore.service << 'EOF'
[Unit]
Description=Restore GeoIP ipsets on boot
Before=netfilter-persistent.service
Before=iptables.service
DefaultDependencies=no

[Service]
Type=oneshot
ExecStart=/bin/bash -c 'test -f /etc/ipset.conf && ipset restore -f /etc/ipset.conf || true'
RemainAfterExit=yes
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

# Create geoip-update.service
cat > /etc/systemd/system/geoip-update.service << 'EOF'
[Unit]
Description=Update GeoIP IP databases
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/opt/geoip-firewall/scripts/update-ipsets.sh
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
EOF

# Create geoip-update.timer with configured interval
cat > /etc/systemd/system/geoip-update.timer << EOF
[Unit]
Description=GeoIP IP databases update timer
Requires=geoip-update.service

[Timer]
OnCalendar=$UPDATE_INTERVAL
OnBootSec=5min
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF

# Install certbot integration if enabled
if [ "$CERTBOT_FIREWALL_TOGGLE" = "true" ]; then
    echo "   Installing certbot integration..."
    mkdir -p /etc/systemd/system/certbot.service.d/
    cat > /etc/systemd/system/certbot.service.d/override.conf << 'EOF'
[Service]
ExecStartPre=/opt/geoip-firewall/scripts/certbot-open-port.sh
ExecStartPost=/opt/geoip-firewall/scripts/certbot-close-port.sh
ExecStopPost=/opt/geoip-firewall/scripts/certbot-close-port.sh
EOF
else
    echo "   Skipping certbot integration (disabled in config)"
fi

systemctl daemon-reload
systemctl enable geoip-restore.service
systemctl enable geoip-update.timer

echo "[7/9] Downloading IP databases..."
if ! "$SCRIPTS_DIR/update-ipsets.sh"; then
    echo "WARNING: Failed to download IP databases"
    echo "You can run 'sudo geoip-update' manually later"
fi

echo "[8/9] Applying firewall rules..."
if ! "$SCRIPTS_DIR/apply-firewall.sh"; then
    echo "ERROR: Failed to apply firewall rules"
    exit 1
fi

echo "[9/9] Starting services..."
systemctl start geoip-update.timer

echo ""
echo "=========================================="
echo "Installation completed successfully!"
echo "=========================================="
echo ""
echo "Commands:"
echo "  geoip-status   - Check firewall status"
echo "  geoip-update   - Update IP databases"
echo "  geoip-apply    - Reapply firewall rules"
echo "  geoip-enable   - Enable firewall"
echo "  geoip-disable  - Disable firewall"
echo ""
echo "Logs:"
echo "  sudo journalctl -u geoip-update.service"
echo "  sudo journalctl | grep -i geoip"
echo ""
echo "To reconfigure: sudo ./uninstall.sh, edit config, sudo ./install.sh"
echo "Check status:   sudo geoip-status"
echo ""

exit 0

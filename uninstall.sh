#!/bin/bash

set -e

INSTALL_DIR="/opt/geoip-firewall"
CHAIN_NAME="GEOBLOCK"

echo "=========================================="
echo "GeoIP Firewall Uninstallation"
echo "=========================================="
echo ""

if [ "$EUID" -ne 0 ]; then
    echo "ERROR: This script must be run as root"
    exit 1
fi

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

read -p "Are you sure you want to uninstall GeoIP Firewall? (yes/no): " confirm
if [ "$confirm" != "yes" ]; then
    echo "Uninstallation cancelled"
    exit 0
fi

echo "[1/8] Backing up configuration to repo..."
if [ -d "$REPO_DIR/config" ]; then
    cp "$INSTALL_DIR/config/settings.conf" "$REPO_DIR/config/settings.conf" 2>/dev/null && \
        echo "  Saved settings.conf" || \
        echo "  No settings.conf to backup"
    cp "$INSTALL_DIR/config/custom-whitelist.txt" "$REPO_DIR/config/custom-whitelist.txt" 2>/dev/null && \
        echo "  Saved custom-whitelist.txt" || \
        echo "  No custom-whitelist.txt to backup"
else
    echo "  Repo directory not found, skipping backup"
fi

echo "[2/8] Stopping services..."
systemctl stop geoip-update.timer 2>/dev/null || true
systemctl disable geoip-update.timer 2>/dev/null || true
systemctl disable geoip-restore.service 2>/dev/null || true
logger "GeoIP: Services stopped and disabled"

echo "[3/8] Removing iptables rules..."
if iptables -C INPUT -j "$CHAIN_NAME" 2>/dev/null; then
    iptables -D INPUT -j "$CHAIN_NAME"
fi
if iptables -L "$CHAIN_NAME" -n >/dev/null 2>&1; then
    iptables -F "$CHAIN_NAME"
    iptables -X "$CHAIN_NAME"
fi
if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save >/dev/null 2>&1
else
    iptables-save > /etc/iptables/rules.v4
fi
logger "GeoIP: Removed iptables rules"

echo "[4/8] Removing ipsets..."
for ipset_name in $(ipset list -n 2>/dev/null | grep -E "country_|github_whitelist|custom_whitelist" || true); do
    ipset destroy "$ipset_name" 2>/dev/null || true
    echo "  Removed ipset: $ipset_name"
done
logger "GeoIP: Removed ipsets"

echo "[5/8] Removing systemd services..."
rm -f /etc/systemd/system/geoip-restore.service
rm -f /etc/systemd/system/geoip-update.service
rm -f /etc/systemd/system/geoip-update.timer
rm -f /etc/systemd/system/certbot.service.d/override.conf
rmdir /etc/systemd/system/certbot.service.d/ 2>/dev/null || true
systemctl daemon-reload

echo "[6/8] Removing symlinks..."
rm -f /usr/local/bin/geoip-update
rm -f /usr/local/bin/geoip-apply
rm -f /usr/local/bin/geoip-enable
rm -f /usr/local/bin/geoip-disable
rm -f /usr/local/bin/geoip-status

echo "[7/8] Removing ipset configs and cache..."
rm -f /etc/ipset-*.conf
rm -f /etc/ipset.conf
rm -rf /var/cache/geoip

echo "[8/8] Removing installation directory..."
rm -rf "$INSTALL_DIR"

logger "GeoIP: Firewall completely uninstalled"

echo ""
echo "=========================================="
echo "GeoIP Firewall has been uninstalled"
echo "=========================================="
echo ""
echo "Configuration backed up to: $REPO_DIR/config/"
echo ""
echo "To reinstall:"
echo "  1. Edit config: nano $REPO_DIR/config/settings.conf"
echo "  2. Install: sudo ./install.sh"
echo ""

exit 0

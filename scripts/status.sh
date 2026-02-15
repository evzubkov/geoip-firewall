#!/bin/bash

if [ "$EUID" -ne 0 ]; then
    echo "ERROR: This script must be run as root"
    exit 1
fi

CHAIN_NAME="GEOBLOCK"
INSTALL_DIR="/opt/geoip-firewall"
CONFIG_FILE="$INSTALL_DIR/config/settings.conf"

echo "=========================================="
echo "GeoIP Firewall Status"
echo "=========================================="
echo ""

if [ -f "$CONFIG_FILE" ]; then
    source "$CONFIG_FILE"
    echo "Configuration:"
    echo "  Allowed countries: $ALLOWED_COUNTRIES"
    echo "  GitHub whitelist: $ENABLE_GITHUB_WHITELIST"
    echo ""
fi

if iptables -L "$CHAIN_NAME" -n >/dev/null 2>&1; then
    echo "Chain $CHAIN_NAME: EXISTS"
else
    echo "Chain $CHAIN_NAME: NOT FOUND"
    echo ""
    echo "Run 'sudo geoip-apply' to create firewall rules"
    exit 1
fi

echo ""

if iptables -C INPUT -j "$CHAIN_NAME" 2>/dev/null; then
    echo "Status: ✓ ENABLED (blocking active)"
else
    echo "Status: ✗ DISABLED (not blocking)"
fi

echo ""

if command -v ipset >/dev/null 2>&1; then
    echo "IPSets:"
    
    for country in ${ALLOWED_COUNTRIES:-RU}; do
        ipset_name="country_${country,,}"
        if ipset list "$ipset_name" >/dev/null 2>&1; then
            count=$(ipset list "$ipset_name" | grep -c "^[0-9]" || echo 0)
            echo "  $ipset_name: $count ranges"
        else
            echo "  $ipset_name: NOT FOUND"
        fi
    done
    
    if ipset list github_whitelist >/dev/null 2>&1; then
        count=$(ipset list github_whitelist | grep -c "^[0-9]" || echo 0)
        echo "  github_whitelist: $count ranges"
    fi
    
    if ipset list custom_whitelist >/dev/null 2>&1; then
        count=$(ipset list custom_whitelist | grep -c "^[0-9]" || echo 0)
        echo "  custom_whitelist: $count IPs"
    fi
fi

echo ""
echo "INPUT chain (first 10 rules):"
iptables -L INPUT -n -v --line-numbers | head -12

echo ""
echo "GEOBLOCK chain rules:"
iptables -L "$CHAIN_NAME" -n -v --line-numbers

echo ""
echo "=========================================="

exit 0

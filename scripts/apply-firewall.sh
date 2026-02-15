#!/bin/bash

set -e

if [ "$EUID" -ne 0 ]; then
    echo "ERROR: This script must be run as root"
    exit 1
fi

INSTALL_DIR="/opt/geoip-firewall"
CONFIG_FILE="$INSTALL_DIR/config/settings.conf"
CHAIN_NAME="GEOBLOCK"

if [ -f "$CONFIG_FILE" ]; then
    source "$CONFIG_FILE"
else
    echo "ERROR: Configuration file not found: $CONFIG_FILE"
    logger "GeoIP ERROR: Configuration file not found"
    exit 1
fi

ALLOWED_COUNTRIES=${ALLOWED_COUNTRIES:-"RU"}
ENABLE_GITHUB_WHITELIST=${ENABLE_GITHUB_WHITELIST:-true}
logger "GeoIP: Applying firewall rules"

for cmd in iptables ipset; do
    if ! command -v $cmd >/dev/null 2>&1; then
        logger "GeoIP: ERROR - $cmd not found. Run install.sh first."
        echo "ERROR: $cmd not found. Run install.sh first."
        exit 1
    fi
done

for country in $ALLOWED_COUNTRIES; do
    ipset_name="country_${country,,}"
    if ! ipset list "$ipset_name" >/dev/null 2>&1; then
        logger "GeoIP: ERROR - ipset '$ipset_name' not found. Run geoip-update first."
        exit 1
    fi
done

if iptables -L "$CHAIN_NAME" -n >/dev/null 2>&1; then
    logger "GeoIP: Removing old chain"
    
    iptables-save | grep "\-A.*$CHAIN_NAME" | sed 's/^-A/-D/' | while read -r rule; do
        iptables $rule 2>/dev/null || true
    done
    
    iptables -F "$CHAIN_NAME" 2>/dev/null || true
    iptables -X "$CHAIN_NAME" 2>/dev/null || true
fi

logger "GeoIP: Creating chain: $CHAIN_NAME"
iptables -N "$CHAIN_NAME"

logger "GeoIP: Adding rules"

iptables -A "$CHAIN_NAME" -i lo -j ACCEPT
logger "GeoIP:   [1] Allow localhost"

iptables -A "$CHAIN_NAME" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
logger "GeoIP:   [2] Allow ESTABLISHED,RELATED"

if ipset list custom_whitelist >/dev/null 2>&1; then
    iptables -A "$CHAIN_NAME" -m set --match-set custom_whitelist src -j ACCEPT
    custom_count=$(ipset list custom_whitelist | grep -c "^[0-9]" || echo 0)
    logger "GeoIP:   [3] Allow custom whitelist ($custom_count IPs)"
fi

if [ "$ENABLE_GITHUB_WHITELIST" = "true" ] && ipset list github_whitelist >/dev/null 2>&1; then
    iptables -A "$CHAIN_NAME" -m set --match-set github_whitelist src -j ACCEPT
    github_count=$(ipset list github_whitelist | grep -c "^[0-9]" || echo 0)
    logger "GeoIP:   [4] Allow GitHub whitelist ($github_count IPs)"
fi

for country in $ALLOWED_COUNTRIES; do
    ipset_name="country_${country,,}"
    country_count=$(ipset list "$ipset_name" | grep -c "^[0-9]" || echo 0)
    iptables -A "$CHAIN_NAME" -m set --match-set "$ipset_name" src -j ACCEPT
    logger "GeoIP:   [5] Allow $country ($country_count ranges)"
done

iptables -A "$CHAIN_NAME" -j DROP
logger "GeoIP:   [6] Drop all other"

logger "GeoIP: Applying chain to INPUT"
iptables -I INPUT 1 -j "$CHAIN_NAME"

logger "GeoIP: Saving iptables rules"
if command -v netfilter-persistent >/dev/null 2>&1; then
    netfilter-persistent save >/dev/null 2>&1
else
    iptables-save > /etc/iptables/rules.v4
fi

logger "GeoIP: Firewall rules applied successfully"

exit 0

#!/bin/bash

set -e

if [ "$EUID" -ne 0 ]; then
    echo "ERROR: This script must be run as root"
    exit 1
fi

INSTALL_DIR="/opt/geoip-firewall"
CONFIG_FILE="$INSTALL_DIR/config/settings.conf"
CUSTOM_WHITELIST="$INSTALL_DIR/config/custom-whitelist.txt"
CACHE_DIR="/var/cache/geoip"

if [ -f "$CONFIG_FILE" ]; then
    source "$CONFIG_FILE"
else
    echo "ERROR: Configuration file not found: $CONFIG_FILE"
    logger "GeoIP ERROR: Configuration file not found"
    exit 1
fi

ALLOWED_COUNTRIES=${ALLOWED_COUNTRIES:-"RU"}
ENABLE_GITHUB_WHITELIST=${ENABLE_GITHUB_WHITELIST:-true}
IPSET_HASHSIZE=${IPSET_HASHSIZE:-16384}
IPSET_MAXELEM=${IPSET_MAXELEM:-1000000}

mkdir -p "$CACHE_DIR"

logger "GeoIP: Starting IP databases update"

for cmd in ipset curl jq; do
    if ! command -v $cmd >/dev/null 2>&1; then
        logger "GeoIP: Installing $cmd"
        apt-get install -y $cmd >/dev/null 2>&1
    fi
done

update_country_ips() {
    local country=$1
    local ipset_name="country_${country,,}"
    local url="https://www.ipdeny.com/ipblocks/data/aggregated/${country,,}-aggregated.zone"
    local cache_file="$CACHE_DIR/${country,,}-ips.txt"
    
    logger "GeoIP: Updating $country IP ranges"
    
    local temp_file=$(mktemp)
    trap "rm -f $temp_file" RETURN
    
    if ! curl -f -s -m 30 "$url" -o "$temp_file"; then
        logger "GeoIP: Download failed for $country, trying cache"
        if [ -f "$cache_file" ]; then
            cp "$cache_file" "$temp_file"
        else
            logger "GeoIP: ERROR - No cache for $country"
            return 1
        fi
    fi
    
    local count=$(wc -l < "$temp_file")
    logger "GeoIP: Downloaded $count IP ranges for $country"
    
    if [ "$count" -lt 10 ]; then
        logger "GeoIP: ERROR - Too few ranges for $country ($count)"
        return 1
    fi
    
    local ipset_tmp="${ipset_name}_tmp"
    
    ipset destroy "$ipset_tmp" 2>/dev/null || true
    ipset create "$ipset_tmp" hash:net family inet hashsize $IPSET_HASHSIZE maxelem $IPSET_MAXELEM
    
    local added=0
    while IFS= read -r ip; do
        if [ -z "$ip" ] || [[ "$ip" =~ ^# ]]; then
            continue
        fi
        if ipset add "$ipset_tmp" "$ip" 2>/dev/null; then
            added=$((added + 1))
        fi
    done < "$temp_file"
    
    logger "GeoIP: Loaded $added IP ranges for $country"
    
    if ! ipset list "$ipset_name" >/dev/null 2>&1; then
        ipset create "$ipset_name" hash:net family inet hashsize $IPSET_HASHSIZE maxelem $IPSET_MAXELEM
    fi
    
    ipset swap "$ipset_tmp" "$ipset_name"
    ipset destroy "$ipset_tmp"
    
    cp "$temp_file" "$cache_file"
    ipset save "$ipset_name" > "/etc/ipset-${country,,}.conf"
    
    return 0
}

for country in $ALLOWED_COUNTRIES; do
    update_country_ips "$country" || logger "GeoIP: WARNING - Failed to update $country"
done

if [ "$ENABLE_GITHUB_WHITELIST" = "true" ]; then
    IPSET_NAME="github_whitelist"
    URL="https://api.github.com/meta"
    CACHE_FILE="$CACHE_DIR/github-ips.json"
    
    logger "GeoIP: Updating GitHub whitelist"
    
    TEMP_FILE=$(mktemp)
    trap "rm -f '$TEMP_FILE'" EXIT
    
    if ! curl -f -s -m 30 "$URL" -o "$TEMP_FILE"; then
        logger "GeoIP: GitHub download failed, using cache"
        if [ -f "$CACHE_FILE" ]; then
            cp "$CACHE_FILE" "$TEMP_FILE"
        else
            logger "GeoIP: WARNING - No GitHub cache"
            TEMP_FILE=""
        fi
    fi
    
    IPSET_TMP="${IPSET_NAME}_tmp"
    
    ipset destroy "$IPSET_TMP" 2>/dev/null || true
    ipset create "$IPSET_TMP" hash:net family inet
    
    added=0
    if [ -n "$TEMP_FILE" ] && [ -f "$TEMP_FILE" ]; then
        for ip in $(jq -r '.actions[]?, .hooks[]?' "$TEMP_FILE" 2>/dev/null); do
            if [ -n "$ip" ] && [ "$ip" != "null" ]; then
                if ipset add "$IPSET_TMP" "$ip" 2>/dev/null; then
                    added=$((added + 1))
                fi
            fi
        done
    fi
    
    logger "GeoIP: Loaded $added GitHub IP ranges"
    
    if ! ipset list "$IPSET_NAME" >/dev/null 2>&1; then
        ipset create "$IPSET_NAME" hash:net family inet
    fi
    
    ipset swap "$IPSET_TMP" "$IPSET_NAME"
    ipset destroy "$IPSET_TMP"
    
    if [ -n "$TEMP_FILE" ] && [ -f "$TEMP_FILE" ]; then
        cp "$TEMP_FILE" "$CACHE_FILE" 2>/dev/null || true
    fi
    
    ipset save "$IPSET_NAME" > /etc/ipset-github.conf
fi

IPSET_NAME="custom_whitelist"
IPSET_TMP="${IPSET_NAME}_tmp"

ipset destroy "$IPSET_TMP" 2>/dev/null || true
ipset create "$IPSET_TMP" hash:net family inet

added=0
if [ -f "$CUSTOM_WHITELIST" ]; then
    while IFS= read -r ip; do
        if [ -z "$ip" ] || [[ "$ip" =~ ^# ]]; then
            continue
        fi
        if ipset add "$IPSET_TMP" "$ip" 2>/dev/null; then
            added=$((added + 1))
        fi
    done < "$CUSTOM_WHITELIST"
fi

logger "GeoIP: Loaded $added custom whitelist IPs"

if ! ipset list "$IPSET_NAME" >/dev/null 2>&1; then
    ipset create "$IPSET_NAME" hash:net family inet
fi

ipset swap "$IPSET_TMP" "$IPSET_NAME"
ipset destroy "$IPSET_TMP"

ipset save "$IPSET_NAME" > /etc/ipset-custom.conf

cat /etc/ipset-*.conf 2>/dev/null > /etc/ipset.conf || true

logger "GeoIP: IP databases update completed successfully"

exit 0

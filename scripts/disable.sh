#!/bin/bash

if [ "$EUID" -ne 0 ]; then
    echo "ERROR: This script must be run as root"
    exit 1
fi

CHAIN_NAME="GEOBLOCK"

if ! iptables -C INPUT -j "$CHAIN_NAME" 2>/dev/null; then
    exit 0
fi

if iptables -D INPUT -j "$CHAIN_NAME"; then
    logger "GeoIP blocking disabled"
    if command -v netfilter-persistent >/dev/null 2>&1; then
        netfilter-persistent save >/dev/null 2>&1
    else
        iptables-save > /etc/iptables/rules.v4
    fi
else
    logger "GeoIP disable: failed to remove rule"
    exit 1
fi

exit 0

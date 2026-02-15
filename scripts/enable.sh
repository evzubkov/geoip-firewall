#!/bin/bash

if [ "$EUID" -ne 0 ]; then
    echo "ERROR: This script must be run as root"
    exit 1
fi

CHAIN_NAME="GEOBLOCK"

if ! iptables -L "$CHAIN_NAME" -n >/dev/null 2>&1; then
    logger "GeoIP enable: chain $CHAIN_NAME does not exist"
    exit 1
fi

if iptables -C INPUT -j "$CHAIN_NAME" 2>/dev/null; then
    exit 0
fi

if iptables -I INPUT 1 -j "$CHAIN_NAME"; then
    logger "GeoIP blocking enabled"
    if command -v netfilter-persistent >/dev/null 2>&1; then
        netfilter-persistent save >/dev/null 2>&1
    else
        iptables-save > /etc/iptables/rules.v4
    fi
else
    logger "GeoIP enable: failed to add rule"
    exit 1
fi

exit 0

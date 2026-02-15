#!/bin/bash

CHAIN_NAME="GEOBLOCK"
PORT=80

if ! iptables -L "$CHAIN_NAME" -n >/dev/null 2>&1; then
    exit 0
fi

# Insert after ESTABLISHED,RELATED rule (always rule #2)
# Using -A would put it before DROP, but after all whitelists — also safe
# We insert at position 3 to be right after localhost + ESTABLISHED
RULE_POS=3

if iptables -C "$CHAIN_NAME" -p tcp --dport "$PORT" -j ACCEPT 2>/dev/null; then
    logger "GeoIP: Port $PORT already open"
    exit 0
fi

if iptables -I "$CHAIN_NAME" "$RULE_POS" -p tcp --dport "$PORT" -j ACCEPT; then
    logger "GeoIP: Opened port $PORT for Let's Encrypt"
else
    logger "GeoIP: Failed to open port $PORT"
    exit 1
fi

exit 0

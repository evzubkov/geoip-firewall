#!/bin/bash

CHAIN_NAME="GEOBLOCK"
PORT=80

if ! iptables -L "$CHAIN_NAME" -n >/dev/null 2>&1; then
    exit 0
fi

if iptables -D "$CHAIN_NAME" -p tcp --dport "$PORT" -j ACCEPT 2>/dev/null; then
    logger "GeoIP: Closed port $PORT after Let's Encrypt"
fi

exit 0

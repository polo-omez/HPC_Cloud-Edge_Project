#!/usr/bin/env bash
set -euo pipefail

SAT_IP="10.10.0.20"
ORB_IFACE=$(ip -o -4 addr show | awk '/10\.10\.0\./ {print $2; exit}')

case "${1:-}" in
  cut)
    sudo iptables -C INPUT  -s "$SAT_IP" -j DROP 2>/dev/null || sudo iptables -I INPUT  -s "$SAT_IP" -j DROP
    sudo iptables -C OUTPUT -d "$SAT_IP" -j DROP 2>/dev/null || sudo iptables -I OUTPUT -d "$SAT_IP" -j DROP
    echo "[$(date +%s.%3N)] LINK_CUT"
    ;;
  restore)
    sudo iptables -D INPUT  -s "$SAT_IP" -j DROP 2>/dev/null || true
    sudo iptables -D OUTPUT -d "$SAT_IP" -j DROP 2>/dev/null || true
    echo "[$(date +%s.%3N)] LINK_RESTORED"
    ;;
  leo)
    RATE="${2:-2}" # Mbps (1, 2 o 5)
    sudo tc qdisc replace dev "$ORB_IFACE" root netem delay 40ms 10ms loss 2% rate "${RATE}mbit"
    echo "[$(date +%s.%3N)] LEO_PROFILE rate=${RATE}mbit delay=40ms+-10ms loss=2%"
    ;;
  clear)
    sudo iptables -D INPUT  -s "$SAT_IP" -j DROP 2>/dev/null || true
    sudo iptables -D OUTPUT -d "$SAT_IP" -j DROP 2>/dev/null || true
    sudo tc qdisc del dev "$ORB_IFACE" root 2>/dev/null || true
    echo "[$(date +%s.%3N)] LINK_CLEARED"
    ;;
  *)
    echo "Uso: $0 {cut|restore|leo <Mbps>|clear}" >&2
    exit 1
    ;;
esac

#!/usr/bin/env bash
set -euo pipefail

OUT_CSV="${1:-/tmp/agent_metrics.csv}"
DURATION="${2:-600}"
ORB_IFACE=$(ip -o -4 addr show | awk '/10\.10\.0\./ {print $2; exit}')

echo "ts,agent,pid,cpu_pct,rss_mb,rx_bytes,tx_bytes" > "$OUT_CSV"

END_TS=$(( $(date +%s) + DURATION ))
while [ "$(date +%s)" -lt "$END_TS" ]; do
    TS=$(date +%s.%3N)
    if PID=$(pgrep -x edgecore | head -n1) && [ -n "$PID" ]; then
        AGENT="edgecore"
    elif PID=$(pgrep -f "k3s agent" | head -n1) && [ -n "$PID" ]; then
        AGENT="k3s-agent"
    else
        AGENT="none"
        PID=""
    fi

    if [ -n "$PID" ]; then
        read -r CPU RSS_KB <<< "$(ps -p "$PID" -o %cpu=,rss= 2>/dev/null || echo '0 0')"
        RSS_MB=$(awk -v kb="${RSS_KB:-0}" 'BEGIN {printf "%.2f", kb/1024}')
    else
        CPU="0"
        RSS_MB="0"
    fi

    RX=$(cat "/sys/class/net/${ORB_IFACE}/statistics/rx_bytes")
    TX=$(cat "/sys/class/net/${ORB_IFACE}/statistics/tx_bytes")
    echo "${TS},${AGENT},${PID:-0},${CPU},${RSS_MB},${RX},${TX}" >> "$OUT_CSV"
    sleep 1
done

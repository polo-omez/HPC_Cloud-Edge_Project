#!/usr/bin/env bash
set -euo pipefail

OUT_CSV="${1:-/tmp/agent_metrics.csv}"
DURATION="${2:-600}"
ORB_IFACE=$(ip -o -4 addr show | awk '/10\.10\.0\./ {print $2; exit}')
CLK_TCK=$(getconf CLK_TCK)

detect_agent() {
    local pid
    if pid=$(pgrep -x edgecore | head -n1) && [ -n "$pid" ]; then
        echo "edgecore $pid"
    elif pid=$(pgrep -f "k3s agent" | head -n1) && [ -n "$pid" ]; then
        echo "k3s-agent $pid"
    else
        echo "none 0"
    fi
}

read_proc_ticks() {
    awk '{sub(/^.*\) /, ""); print $12 + $13}' "/proc/$1/stat" 2>/dev/null || echo ""
}

echo "ts,agent,pid,cpu_pct,rss_mb,rx_bytes,tx_bytes" > "$OUT_CSV"

read -r PREV_AGENT PREV_PID <<< "$(detect_agent)"
PREV_TS=$(date +%s.%3N)
PREV_TICKS=""
[ "$PREV_PID" -gt 0 ] && PREV_TICKS=$(read_proc_ticks "$PREV_PID")

END_TS=$(( $(date +%s) + DURATION ))
while [ "$(date +%s)" -lt "$END_TS" ]; do
    sleep 1
    TS=$(date +%s.%3N)
    read -r AGENT PID <<< "$(detect_agent)"

    CPU="0.00"
    RSS_MB="0.00"
    if [ "$PID" -gt 0 ]; then
        TICKS=$(read_proc_ticks "$PID")
        RSS_KB=$(awk '/^VmRSS:/ {print $2; exit}' "/proc/${PID}/status" 2>/dev/null || echo 0)
        RSS_MB=$(awk -v kb="${RSS_KB:-0}" 'BEGIN {printf "%.2f", kb/1024}')

        if [ "$PID" = "$PREV_PID" ] && [ -n "$TICKS" ] && [ -n "$PREV_TICKS" ]; then
            CPU=$(awk -v t1="$PREV_TICKS" -v t2="$TICKS" -v s1="$PREV_TS" -v s2="$TS" -v hz="$CLK_TCK" \
                'BEGIN { dt = s2 - s1; v = (dt > 0) ? ((t2 - t1) * 100.0 / (hz * dt)) : 0; if (v < 0) v = 0; printf "%.2f", v }')
        fi
        PREV_TICKS="$TICKS"
    else
        PREV_TICKS=""
    fi

    PREV_PID="$PID"
    PREV_TS="$TS"

    RX=$(cat "/sys/class/net/${ORB_IFACE}/statistics/rx_bytes")
    TX=$(cat "/sys/class/net/${ORB_IFACE}/statistics/tx_bytes")
    echo "${TS},${AGENT},${PID},${CPU},${RSS_MB},${RX},${TX}" >> "$OUT_CSV"
done

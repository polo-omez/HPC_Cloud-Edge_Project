#!/usr/bin/env bash
set -euo pipefail

K3S_TOKEN="${1:?Uso: install_k3s_agent.sh <K3S_TOKEN>}"
ORB_IFACE=$(ip -o -4 addr show | awk '/10\.10\.0\./ {print $2; exit}')

if [[ -z "$ORB_IFACE" ]]; then
    echo "Error: no se detectó interfaz en 10.10.0.0/24" >&2
    exit 1
fi

curl -sfL https://get.k3s.io | \
  K3S_URL="https://10.10.0.10:6443" \
  K3S_TOKEN="$K3S_TOKEN" \
  sh -s - agent \
  --node-name=leo-sat-01 \
  --node-ip=10.10.0.20 \
  --flannel-iface="$ORB_IFACE"

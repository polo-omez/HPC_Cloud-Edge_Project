#!/usr/bin/env bash
set -euo pipefail

K3S_CHANNEL="${1:-}"
ORB_IFACE=$(ip -o -4 addr show | awk '/10\.10\.0\./ {print $2; exit}')

if [[ -z "$ORB_IFACE" ]]; then
    echo "Error: no se detectó interfaz en 10.10.0.0/24" >&2
    exit 1
fi

curl -sfL https://get.k3s.io | INSTALL_K3S_CHANNEL="$K3S_CHANNEL" sh -s - server \
  --node-name=ground-station \
  --node-ip=10.10.0.10 \
  --advertise-address=10.10.0.10 \
  --flannel-iface="$ORB_IFACE" \
  --disable=traefik \
  --write-kubeconfig-mode=644

mkdir -p ~/.kube
sudo cp /etc/rancher/k3s/k3s.yaml ~/.kube/config
sudo chown "$USER:$USER" ~/.kube/config

#!/usr/bin/env bash
set -euo pipefail

INFRA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${INFRA_DIR}/lib/common.sh"

SNAP="base-ready"
[[ "${1:-}" == "--no-revert" ]] && SNAP=""
prepare_vms "$SNAP"

for HOST_IP in "$GROUND_IP" "$SAT_IP"; do
    ssh_push_sudo "$HOST_IP" "${INFRA_DIR}/configs/netplan-orbital-no-dns.yaml" "/etc/netplan/99-orbital-no-dns.yaml"
    ssh_run "$HOST_IP" "sudo chmod 600 /etc/netplan/99-orbital-no-dns.yaml && sudo netplan apply"
done

echo "==> 1. Copiando k3s-registries.yaml en ambas VMs..."
for HOST_IP in "$GROUND_IP" "$SAT_IP"; do
    ssh_push_sudo "$HOST_IP" "${INFRA_DIR}/configs/k3s-registries.yaml" "/etc/rancher/k3s/registries.yaml"
done

echo "==> 2. Instalando K3s server en ground-station (10.10.0.10)..."
ssh_script "$GROUND_IP" "${INFRA_DIR}/remote/install_k3s_server.sh"

echo "==> 3. Extrayendo node-token de ground-station..."
K3S_TOKEN=$(ssh_run "$GROUND_IP" "sudo cat /var/lib/rancher/k3s/server/node-token")

echo "==> 4. Instalando K3s agent en leo-sat-01 (10.10.0.20)..."
ssh_script "$SAT_IP" "${INFRA_DIR}/remote/install_k3s_agent.sh" "$K3S_TOKEN"

echo "==> 5. Esperando a que leo-sat-01 esté Ready y aplicando etiqueta..."
wait_and_label_node "$GROUND_IP" "leo-sat-01"

echo "==> K3s desplegado correctamente sobre la red orbital."

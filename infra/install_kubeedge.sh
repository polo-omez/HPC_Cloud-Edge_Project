#!/usr/bin/env bash
set -euo pipefail

INFRA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${INFRA_DIR}/lib/common.sh"

KE_VER="v1.23.1"
K3S_CHANNEL="v1.32"
CRICTL_VER="v1.32.0"

SNAP="base-ready"
[[ "${1:-}" == "--no-revert" ]] && SNAP=""
prepare_vms "$SNAP"

for HOST_IP in "$GROUND_IP" "$SAT_IP"; do
    ssh_push_sudo "$HOST_IP" "${INFRA_DIR}/configs/netplan-orbital-no-dns.yaml" "/etc/netplan/99-orbital-no-dns.yaml"
    ssh_run "$HOST_IP" "sudo chmod 600 /etc/netplan/99-orbital-no-dns.yaml && sudo netplan apply"
done

echo "==> 1. Instalando K3s (${K3S_CHANNEL}) en ground-station..."
ssh_push_sudo "$GROUND_IP" "${INFRA_DIR}/configs/k3s-registries.yaml" "/etc/rancher/k3s/registries.yaml"
ssh_script    "$GROUND_IP" "${INFRA_DIR}/remote/install_k3s_server.sh" "$K3S_CHANNEL"

echo "==> 2. Instalando CloudCore (${KE_VER}) en ground-station..."
ssh_script "$GROUND_IP" "${INFRA_DIR}/remote/install_cloudcore.sh" "$KE_VER"

echo "==> 3. Extrayendo token de unión de CloudCore..."
KE_TOKEN=$(ssh_run "$GROUND_IP" "sudo keadm gettoken --kube-config=/etc/rancher/k3s/k3s.yaml")

echo "==> 4. Copiando configuraciones de CNI, containerd y crictl a leo-sat-01..."
ssh_push_sudo "$SAT_IP" "${INFRA_DIR}/configs/cni-bridge.conflist"   "/etc/cni/net.d/10-bridge.conflist"
ssh_push_sudo "$SAT_IP" "${INFRA_DIR}/configs/containerd-hosts.toml" "/etc/containerd/certs.d/10.10.0.10:5000/hosts.toml"
ssh_push_sudo "$SAT_IP" "${INFRA_DIR}/configs/crictl.yaml"           "/etc/crictl.yaml"

echo "==> 5. Instalando containerd, crictl y EdgeCore (${KE_VER}) en leo-sat-01..."
ssh_script "$SAT_IP" "${INFRA_DIR}/remote/install_edgecore.sh" "$KE_VER" "$KE_TOKEN" "$CRICTL_VER" "10.10.0.20"

echo "==> 6. Esperando a que leo-sat-01 esté Ready y aplicando etiqueta..."
wait_and_label_node "$GROUND_IP" "leo-sat-01"
ssh_run "$GROUND_IP" "kubectl -n kubeedge get pods -o wide"

echo "==> KubeEdge ${KE_VER} desplegado correctamente sobre la red orbital."

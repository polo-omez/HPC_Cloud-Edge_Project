#!/usr/bin/env bash
set -euo pipefail

KE_VER="${1:?Uso: install_edgecore.sh <KE_VER> <KE_TOKEN> [CRICTL_VER] [NODE_IP]}"
KE_TOKEN="${2:?Falta KE_TOKEN}"
CRICTL_VER="${3:-v1.32.0}"
NODE_IP="${4:-10.10.0.20}"

export DEBIAN_FRONTEND=noninteractive

# Dependencias base, containerd y plugins CNI
sudo apt-get update -qq
sudo -E apt-get install -y -qq containerd containernetworking-plugins curl iptables

# Reenvío IP para salida de pods hacia 10.10.0.10:8080
echo "net.ipv4.ip_forward = 1" | sudo tee /etc/sysctl.d/99-kubeedge.conf >/dev/null
sudo sysctl --system >/dev/null

# Enlazar plugins CNI de Ubuntu a /opt/cni/bin
sudo mkdir -p /opt/cni
sudo ln -sfn /usr/lib/cni /opt/cni/bin

# Configurar containerd con SystemdCgroup y certs.d (compatible con containerd v1 y v2)
sudo mkdir -p /etc/containerd
containerd config default | sudo tee /etc/containerd/config.toml >/dev/null
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
sudo sed -i -E 's|^([[:space:]]*)config_path = .*|\1config_path = "/etc/containerd/certs.d"|' /etc/containerd/config.toml

sudo systemctl enable --now containerd
sudo systemctl restart containerd

# Instalar crictl
cd /tmp
curl -sLO "https://github.com/kubernetes-sigs/cri-tools/releases/download/${CRICTL_VER}/crictl-${CRICTL_VER}-linux-amd64.tar.gz"
sudo tar -xzf "crictl-${CRICTL_VER}-linux-amd64.tar.gz" -C /usr/local/bin

# Instalar keadm y unir leo-sat-01 a CloudCore (sin --set)
curl -sLO "https://github.com/kubeedge/kubeedge/releases/download/${KE_VER}/keadm-${KE_VER}-linux-amd64.tar.gz"
tar -xzf "keadm-${KE_VER}-linux-amd64.tar.gz"
sudo cp "keadm-${KE_VER}-linux-amd64/keadm/keadm" /usr/local/bin/keadm
sudo chmod +x /usr/local/bin/keadm

PAUSE_IMG=$(awk -F"['\"]" '/^[[:space:]]*sandbox(_image)?[[:space:]]*=/ {print $2; exit}' /etc/containerd/config.toml)
PAUSE_IMG="${PAUSE_IMG:-registry.k8s.io/pause:3.10.1}"

for IMG in "$PAUSE_IMG" "docker.io/kubeedge/installation-package:${KE_VER}"; do
    for i in 1 2 3; do
        if sudo ctr -n k8s.io image pull "$IMG"; then
            break
        fi
        echo "Reintentando pull de ${IMG} (${i}/3)..." >&2
        sleep 5
    done
done

sudo keadm join \
  --cloudcore-ipport="10.10.0.10:10000" \
  --token="${KE_TOKEN}" \
  --kubeedge-version="${KE_VER}" \
  --edgenode-name="leo-sat-01" \
  --cgroupdriver=systemd \
  --remote-runtime-endpoint="unix:///run/containerd/containerd.sock"

# Fijar explícitamente nodeIP bajo modules.edged en edgecore.yaml y reiniciar
sudo python3 -c '
import sys
ip = sys.argv[1]
path = "/etc/kubeedge/config/edgecore.yaml"
with open(path, "r") as f:
    lines = f.readlines()

out, in_edged, done = [], False, False
for line in lines:
    stripped = line.lstrip()
    indent = len(line) - len(stripped)
    if stripped.startswith("edged:"):
        in_edged = True
        out.append(line)
        continue
    if in_edged and stripped and not stripped.startswith("#") and indent <= 2:
        if not done:
            out.append(f"    nodeIP: {ip}\n")
            done = True
        in_edged = False
    if in_edged and stripped.startswith("nodeIP:"):
        out.append(" " * indent + f"nodeIP: {ip}\n")
        done = True
        continue
    out.append(line)

if in_edged and not done:
    out.append(f"    nodeIP: {ip}\n")

with open(path, "w") as f:
    f.writelines(out)
' "$NODE_IP"

sudo systemctl restart edgecore
sudo systemctl is-active edgecore

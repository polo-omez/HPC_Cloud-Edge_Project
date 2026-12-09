#!/usr/bin/env bash
set -euo pipefail

KE_VER="${1:-v1.23.1}"

cd /tmp
curl -sLO "https://github.com/kubeedge/kubeedge/releases/download/${KE_VER}/keadm-${KE_VER}-linux-amd64.tar.gz"
tar -xzf "keadm-${KE_VER}-linux-amd64.tar.gz"
sudo cp "keadm-${KE_VER}-linux-amd64/keadm/keadm" /usr/local/bin/keadm
sudo chmod +x /usr/local/bin/keadm

sudo keadm init \
  --advertise-address="10.10.0.10" \
  --kubeedge-version="${KE_VER}" \
  --kube-config=/etc/rancher/k3s/k3s.yaml

kubectl -n kubeedge rollout status deployment/cloudcore --timeout=180s

# Esperar a que CloudCore cree el Secret tokensecret antes de extraer el token
for _ in $(seq 1 30); do
    kubectl -n kubeedge get secret tokensecret >/dev/null 2>&1 && exit 0
    sleep 2
done

echo "Error: timeout esperando secret/tokensecret en namespace kubeedge" >&2
kubectl -n kubeedge logs deployment/cloudcore --tail=30 >&2 || true
exit 1

#!/usr/bin/env bash
set -euo pipefail

GROUND_IP=$(virsh domifaddr ground-station | awk '/ipv4/ {sub(/\/.*/, "", $4); print $4; exit}')
SAT_IP=$(virsh domifaddr leo-sat-01 | awk '/ipv4/ {sub(/\/.*/, "", $4); print $4; exit}')
SSH_OPTS="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=3 -q"

echo "=== [1/4] ENLACE NOMINAL: telemetria llegando a Tierra ==="
ssh $SSH_OPTS ubuntu@"$GROUND_IP" "tail -n 3 ~/space-app/ground/ground_received.csv"
sleep 4

echo "=== [2/4] CORTE ORBITAL (iptables DROP) + FALLO SEFI (virsh reset) ==="
ssh $SSH_OPTS ubuntu@"$GROUND_IP" "~/orbital_link.sh cut"
sleep 6
OLD_BOOT=$(ssh $SSH_OPTS ubuntu@"$SAT_IP" "cat /proc/sys/kernel/random/boot_id")
ssh $SSH_OPTS ubuntu@"$SAT_IP" "sync" || true
virsh reset leo-sat-01 >/dev/null
echo "   -> Satelite reiniciado en mitad del apagon. Esperando recuperacion autonoma..."

for _ in $(seq 1 25); do
    sleep 1.5
    NEW_BOOT=$(ssh $SSH_OPTS ubuntu@"$SAT_IP" "cat /proc/sys/kernel/random/boot_id" 2>/dev/null || true)
    if [[ -n "$NEW_BOOT" && "$NEW_BOOT" != "$OLD_BOOT" ]]; then
        if ssh $SSH_OPTS ubuntu@"$SAT_IP" "sudo crictl ps --name mission -q | grep -q ." 2>/dev/null; then
            echo "=== [3/4] RECUPERACION AUTONOMA OFFLINE EN KUBEEDGE ==="
            ssh $SSH_OPTS ubuntu@"$SAT_IP" "sudo crictl ps --name mission"
            echo "   -> Vista congelada en Tierra (kubectl get nodes):"
            ssh $SSH_OPTS ubuntu@"$GROUND_IP" "kubectl get nodes"
            break
        fi
    fi
done

sleep 6
echo "=== [4/4] RESTAURACION DE ENLACE: vaciado de bufer acumulado ==="
ssh $SSH_OPTS ubuntu@"$GROUND_IP" "~/orbital_link.sh restore"
sleep 3
echo "received_ts,seq,created_ts,delay_s,version,from_buffer"
ssh $SSH_OPTS ubuntu@"$GROUND_IP" "tail -n 8 ~/space-app/ground/ground_received.csv"

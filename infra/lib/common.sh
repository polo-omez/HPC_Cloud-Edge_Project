#!/usr/bin/env bash
# Librería común para los scripts de infra/

export LIBVIRT_DEFAULT_URI="qemu:///system"
SSH_OPTS=(-o StrictHostKeyChecking=accept-new -o ConnectTimeout=5 -o BatchMode=yes)

get_mgmt_ip() {
    virsh domifaddr "$1" 2>/dev/null | awk '/192\.168\.122\./ {split($4,a,"/"); print a[1]; exit}'
}

wait_for_ssh() {
    local vm="$1" ip=""
    for _ in $(seq 1 60); do
        ip=$(get_mgmt_ip "$vm")
        if [[ -n "$ip" ]] && ssh -n "${SSH_OPTS[@]}" "ubuntu@${ip}" "true" 2>/dev/null; then
            echo "$ip"
            return 0
        fi
        sleep 2
    done
    echo "Error: timeout esperando SSH en $vm" >&2
    return 1
}

# Si recibe un nombre de snapshot, revierte ambas VMs; si no, conecta a las encendidas
prepare_vms() {
    local snapshot="${1:-}"
    if [[ -n "$snapshot" ]]; then
        echo "==> Revirtiendo ambas VMs al snapshot '${snapshot}'..."
        virsh snapshot-revert ground-station "$snapshot" --running >/dev/null
        virsh snapshot-revert leo-sat-01     "$snapshot" --running >/dev/null
    fi

    GROUND_IP=$(wait_for_ssh ground-station)
    SAT_IP=$(wait_for_ssh leo-sat-01)
    echo "==> VMs listas: ground=${GROUND_IP} | sat=${SAT_IP}"
}

# Ejecuta un comando corto en una VM sin consumir stdin
ssh_run() {
    local ip="$1"; shift
    ssh -n "${SSH_OPTS[@]}" "ubuntu@${ip}" "$@"
}

# Ejecuta un script local directamente en la VM pasando argumentos escapados
ssh_script() {
    local ip="$1" local_script="$2"; shift 2
    local remote_cmd="bash -s --"
    local arg
    for arg in "$@"; do
        remote_cmd+=" $(printf '%q' "$arg")"
    done
    ssh "${SSH_OPTS[@]}" "ubuntu@${ip}" "$remote_cmd" < "$local_script"
}

# Copia un archivo local a una ruta de sistema remota (creando carpetas padre)
ssh_push_sudo() {
    local ip="$1" local_file="$2" remote_path="$3"
    local remote_dir
    remote_dir="$(dirname "$remote_path")"
    ssh "${SSH_OPTS[@]}" "ubuntu@${ip}" \
        "sudo mkdir -p $(printf '%q' "$remote_dir") && sudo tee $(printf '%q' "$remote_path") >/dev/null" < "$local_file"
}

# Espera a que un nodo pase a Ready en Kubernetes y le aplica role=satellite
wait_and_label_node() {
    local ground_ip="$1" node="$2"
    ssh_run "$ground_ip" "
        set -euo pipefail
        ready=0
        for i in \$(seq 1 45); do
            if kubectl get node '${node}' 2>/dev/null | grep -q ' Ready '; then
                ready=1
                break
            fi
            sleep 2
        done
        if [ \"\$ready\" -ne 1 ]; then
            echo 'Error: timeout esperando a que ${node} esté Ready' >&2
            kubectl get nodes -o wide >&2 || true
            exit 1
        fi
        kubectl label node '${node}' role=satellite --overwrite
        kubectl get nodes -o wide
    "
}

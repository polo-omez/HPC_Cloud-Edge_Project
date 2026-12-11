#!/usr/bin/env bash
# Utilidades compartidas para todos los casos de experiments/cases/

# Parámetros temporales por defecto (sobrescribibles por variables de entorno)
CUT_DURATION="${CUT_DURATION:-420}"           # 7 min de corte orbital
POST_RECONNECT_WAIT="${POST_RECONNECT_WAIT:-60}"
IDLE_DURATION="${IDLE_DURATION:-300}"         # 5 min de reposo en exp4
EXP2_TIMEOUT="${EXP2_TIMEOUT:-180}"           # Ventana máxima de despliegue en exp2

now_ts() {
    date +%s.%3N
}

init_timeline() {
    local timeline="$1"
    mkdir -p "$(dirname "$timeline")"
    echo "event,ts" > "$timeline"
}

log_event() {
    local timeline="$1" event="$2"
    echo "${event},$(now_ts)" >> "$timeline"
}

# Espera solo el tiempo restante desde start_ts hasta completar target_s segundos
sleep_remaining() {
    local start_ts="$1" target_s="$2" rem
    rem=$(awk -v s="$start_ts" -v t="$target_s" -v now="$(now_ts)" \
        'BEGIN { r = t - (now - s); if (r > 0) printf "%.1f", r; else print 0 }')
    if [[ "$rem" != "0" ]]; then
        sleep "$rem"
    fi
}

scp_to() {
    local ip="$1" local_path="$2" remote_path="$3"
    scp "${SSH_OPTS[@]}" "$local_path" "ubuntu@${ip}:${remote_path}" >/dev/null
}

scp_from() {
    local ip="$1" remote_path="$2" local_dir="$3"
    scp "${SSH_OPTS[@]}" "ubuntu@${ip}:${remote_path}" "${local_dir}/" >/dev/null 2>&1 || true
}

wait_node_ready() {
    local ground_ip="$1" node="$2" max_attempts="${3:-45}" interval="${4:-2}"
    local i
    for i in $(seq 1 "$max_attempts"); do
        if ssh_run "$ground_ip" "kubectl get node '${node}' 2>/dev/null | grep -q ' Ready '"; then
            return 0
        fi
        sleep "$interval"
    done
    return 1
}

orbital_link() {
    ssh_run "$GROUND_IP" "~/orbital_link.sh $*"
}

deploy_manifest() {
    local manifest="$1" wait_rollout="${2:-true}"
    if [[ "$wait_rollout" == "true" ]]; then
        ssh_run "$GROUND_IP" \
            "kubectl apply -f ~/manifests/${manifest} && kubectl rollout status deployment/sat-mission --timeout=120s"
    else
        ssh_run "$GROUND_IP" "kubectl apply -f ~/manifests/${manifest}"
    fi
}

reset_env() {
    local snap="$1"
    prepare_vms "$snap"

    scp_to "$GROUND_IP" "${EXP_DIR}/orbital_link.sh"    "~/orbital_link.sh"
    scp_to "$SAT_IP"    "${EXP_DIR}/collect_metrics.sh" "~/collect_metrics.sh"
    ssh_run "$GROUND_IP" "chmod +x ~/orbital_link.sh && ~/orbital_link.sh clear >/dev/null"
    ssh_run "$GROUND_IP" 'for f in /home/ubuntu/manifests/deployment-*.yaml; do grep -q "automountServiceAccountToken:" "$f" || sed -i -E "0,/^[[:space:]]*containers:/s/^([[:space:]]*)containers:/\1automountServiceAccountToken: false\n\1containers:/" "$f"; done'
      ssh_run "$SAT_IP"    "chmod +x ~/collect_metrics.sh && sudo rm -f /var/lib/sat-data/*"

    if ! wait_node_ready "$GROUND_IP" "leo-sat-01" 45 2; then
        echo "Error: leo-sat-01 no pasó a Ready tras revertir '${snap}'" >&2
        return 1
    fi
    ssh_run "$SAT_IP" '
    CRICTL=$(command -v k3s >/dev/null && echo "sudo k3s crictl" || echo "sudo crictl")
    for i in $(seq 1 45); do
        if $CRICTL info >/dev/null 2>&1; then
            exit 0
        fi
        sleep 2
    done
    echo "Error: timeout esperando al socket CRI ($CRICTL) en leo-sat-01" >&2
    exit 1
'
}

start_receiver() {
    ssh_run "$GROUND_IP" "
        sudo systemctl stop space-receiver 2>/dev/null || true
        sudo systemctl reset-failed space-receiver 2>/dev/null || true
        rm -f /home/ubuntu/space-app/ground/ground_received.csv
        sudo systemd-run --unit=space-receiver --uid=ubuntu --gid=ubuntu \
            --working-directory=/home/ubuntu/space-app/ground \
            --setenv=GROUND_CSV=/home/ubuntu/space-app/ground/ground_received.csv \
            /usr/bin/python3 /home/ubuntu/space-app/ground/receiver.py
        sleep 1
        if ! systemctl is-active --quiet space-receiver; then
            echo 'Error: space-receiver falló al arrancar:' >&2
            sudo journalctl -u space-receiver -n 20 --no-pager >&2 || true
            exit 1
        fi
    "
}

stop_receiver() {
    ssh_run "$GROUND_IP" "sudo systemctl stop space-receiver 2>/dev/null || true"
}

collect_files() {
    local out_dir="$1"
    mkdir -p "$out_dir"
    scp_from "$GROUND_IP" "/home/ubuntu/space-app/ground/ground_received.csv" "$out_dir"
    scp_from "$SAT_IP"    "/var/lib/sat-data/sat_log.csv"                     "$out_dir"
}

# Limpieza de seguridad si el usuario interrumpe con Ctrl+C
cleanup_on_abort() {
    if [[ -n "${GROUND_IP:-}" ]]; then
        orbital_link clear >/dev/null 2>&1 || true
        stop_receiver >/dev/null 2>&1 || true
    fi
    if [[ -n "${SAT_IP:-}" ]]; then
        ssh_run "$SAT_IP" "sudo systemctl stop sat-metrics 2>/dev/null || true" >/dev/null 2>&1 || true
    fi
}

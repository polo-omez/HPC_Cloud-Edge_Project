#!/usr/bin/env bash

run_exp4() {
    local out_dir="$1"
    local timeline="${out_dir}/timeline.csv"
    local active_duration=$((CUT_DURATION + POST_RECONNECT_WAIT + 120))

    init_timeline "$timeline"

    # Fase A: Reposo
    log_event "$timeline" "idle_start"
    ssh_run "$SAT_IP" "~/collect_metrics.sh /tmp/overhead_idle.csv ${IDLE_DURATION}"
    log_event "$timeline" "idle_end"

    # Fase B: Activo + corte orbital
    start_receiver
    deploy_manifest "deployment-v1-alpine.yaml" true

    ssh_run "$SAT_IP" "
        sudo systemctl stop sat-metrics 2>/dev/null || true
        sudo systemctl reset-failed sat-metrics 2>/dev/null || true
        sudo systemd-run --unit=sat-metrics --uid=ubuntu --gid=ubuntu \
            /home/ubuntu/collect_metrics.sh /tmp/overhead_active.csv ${active_duration}
        sleep 1
        systemctl is-active --quiet sat-metrics
    "

    orbital_link cut
    log_event "$timeline" "cut_start"
    sleep "$CUT_DURATION"

    # Fase C: Reconexión a 2 Mbps y tiempo de convergencia
    ssh_run "$GROUND_IP" "~/orbital_link.sh leo 2 && ~/orbital_link.sh restore"
    log_event "$timeline" "reconnect_start"

    if wait_node_ready "$GROUND_IP" "leo-sat-01" 180 1; then
        log_event "$timeline" "node_ready"
    fi

    sleep "$POST_RECONNECT_WAIT"
    ssh_run "$SAT_IP" "sudo systemctl stop sat-metrics 2>/dev/null || true"
    stop_receiver

    scp_from "$SAT_IP" "/tmp/overhead_idle.csv"   "$out_dir"
    scp_from "$SAT_IP" "/tmp/overhead_active.csv" "$out_dir"
    collect_files "$out_dir"
}

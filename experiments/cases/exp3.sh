#!/usr/bin/env bash

run_exp3() {
    local mode="$1" out_dir="$2"
    local timeline="${out_dir}/timeline.csv"

    init_timeline "$timeline"

    start_receiver
    deploy_manifest "deployment-v1-alpine.yaml" true
    sleep 15

    log_event "$timeline" "deploy_v2"
    deploy_manifest "deployment-v2-faulty.yaml" false

    if [[ "$mode" == "3a" ]]; then
        sleep 10 # corte antes de que falle la sonda de v2 (15 s)
    else
        sleep 25 # esperar fallo de sonda y lanzar rollback
        log_event "$timeline" "rollback_issued"
        ssh_run "$GROUND_IP" "
            kubectl rollout undo deployment/sat-mission
            kubectl rollout status deployment/sat-mission --timeout=45s || true
            for _ in \$(seq 1 40); do
                cnt=\$(kubectl get pods -l app=sat-mission --no-headers 2>/dev/null | wc -l)
                [ \"\$cnt\" -le 1 ] && break
                sleep 1
            done
        "
    fi

    ssh_run "$GROUND_IP" "kubectl get pods -o wide" > "${out_dir}/pods_pre_cut.txt"
    orbital_link cut
    log_event "$timeline" "link_cut"

    sleep "$CUT_DURATION"
    orbital_link restore
    log_event "$timeline" "link_restored"

    sleep "$POST_RECONNECT_WAIT"
    ssh_run "$GROUND_IP" "kubectl get pods -o wide" > "${out_dir}/pods_final.txt"
    stop_receiver
    collect_files "$out_dir"
}

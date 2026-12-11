#!/usr/bin/env bash

run_exp1() {
    local mode="$1" out_dir="$2"
    local timeline="${out_dir}/timeline.csv"
    local pre_cut_wait="${PRE_CUT_WAIT:-30}"
    local fault_delay="${FAULT_DELAY:-180}"
    local t_cut

    init_timeline "$timeline"

    start_receiver
    deploy_manifest "deployment-v1-alpine.yaml" true
    log_event "$timeline" "pod_ready"

    sleep "$pre_cut_wait"
    orbital_link cut
    t_cut=$(now_ts)
    echo "link_cut,${t_cut}" >> "$timeline"

    sleep "$fault_delay"
    log_event "$timeline" "fault_injected_${mode}"

    if [[ "$mode" == "1a" ]]; then
        ssh_run "$SAT_IP" '
            CRICTL=$(command -v k3s >/dev/null && echo "sudo k3s crictl" || echo "sudo crictl")
            CID=$($CRICTL ps --name mission -q | head -n1)
            [ -n "$CID" ] && $CRICTL stop "$CID" && $CRICTL rm "$CID" || true
        '
    else
        local old_boot_id new_ip new_boot_id=""
        old_boot_id=$(ssh_run "$SAT_IP" "cat /proc/sys/kernel/random/boot_id")
        ssh_run "$SAT_IP" "sync" || true
        virsh reset leo-sat-01 >/dev/null
        for _ in $(seq 1 60); do
            sleep 3
            new_ip=$(get_mgmt_ip leo-sat-01)
            if [[ -n "$new_ip" ]]; then
                new_boot_id=$(ssh_run "$new_ip" "cat /proc/sys/kernel/random/boot_id" 2>/dev/null || true)
                if [[ -n "$new_boot_id" && "$new_boot_id" != "$old_boot_id" ]]; then
                    SAT_IP="$new_ip"
                    break
                fi
            fi
        done
        if [[ -z "$new_boot_id" || "$new_boot_id" == "$old_boot_id" ]]; then
            echo "Error: timeout esperando el reinicio completo de leo-sat-01" >&2
            return 1
        fi
    fi

    sleep_remaining "$t_cut" "$CUT_DURATION"
    orbital_link restore
    log_event "$timeline" "link_restored"

    sleep "$POST_RECONNECT_WAIT"
    stop_receiver
    collect_files "$out_dir"
}

#!/usr/bin/env bash

run_exp2() {
    local out_dir="$1"
    local summary="${out_dir}/exp2_summary.csv"
    local images=(${EXP2_IMAGES:-v1-alpine v1-std})
    local rates=(${EXP2_RATES:-1 2 5})
    local img rate orb_iface rx_start rx_end t0 t1 status deploy_s rx_mb

    mkdir -p "$out_dir"
    echo "image,rate_mbps,status,deploy_s,rx_mb" > "$summary"

    orb_iface=$(ssh_run "$SAT_IP" "ip -o -4 addr show | awk '/10\.10\.0\./ {print \$2; exit}'")

    for img in "${images[@]}"; do
        for rate in "${rates[@]}"; do
            echo "   -> Probando ${img} a ${rate} Mbps..."
             
          ssh_run "$GROUND_IP" "
            kubectl delete deployment sat-mission --ignore-not-found --wait=true
            kubectl wait --for=delete pod -l app=sat-mission --timeout=60s 2>/dev/null || true
            ~/orbital_link.sh clear >/dev/null || true
            "
            sleep 2

          ssh_run "$SAT_IP" '
              CRICTL=$(command -v k3s >/dev/null && echo "sudo k3s crictl" || echo "sudo crictl")
              for cid in $($CRICTL ps -a --name mission -q 2>/dev/null || true); do
                  $CRICTL rm -f "$cid" >/dev/null 2>&1 || true
              done
              $CRICTL rmi --prune >/dev/null 2>&1 || true
          '


            rx_start=$(ssh_run "$SAT_IP" "cat /sys/class/net/${orb_iface}/statistics/rx_bytes")

            orbital_link leo "$rate"
            t0=$(now_ts)
            deploy_manifest "deployment-${img}.yaml" false

            if ssh_run "$GROUND_IP" "
                end=\$(( \$(date +%s) + ${EXP2_TIMEOUT} ))
                while [ \$(date +%s) -lt \$end ]; do
                    ready=\$(kubectl get pod -l app=sat-mission -o jsonpath='{.items[0].status.conditions[?(@.type==\"Ready\")].status}' 2>/dev/null || true)
                    [ \"\$ready\" = 'True' ] && exit 0
                    sleep 1
                done
                exit 1
            "; then
                status="SUCCESS"
            else
                status="TIMEOUT"
            fi

            t1=$(now_ts)
            orbital_link cut
            rx_end=$(ssh_run "$SAT_IP" "cat /sys/class/net/${orb_iface}/statistics/rx_bytes")

            deploy_s=$(awk -v a="$t0" -v b="$t1" 'BEGIN {printf "%.2f", b-a}')
            rx_mb=$(awk -v a="$rx_start" -v b="$rx_end" 'BEGIN {printf "%.2f", (b-a)/1048576}')
            echo "${img},${rate},${status},${deploy_s},${rx_mb}" >> "$summary"

            orbital_link clear >/dev/null
        done
    done
}

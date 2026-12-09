#!/usr/bin/env bash
set -euo pipefail

EXP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$EXP_DIR")"

source "${ROOT_DIR}/infra/lib/common.sh"
source "${EXP_DIR}/lib/exp_common.sh"
source "${EXP_DIR}/cases/exp1.sh"
source "${EXP_DIR}/cases/exp2.sh"
source "${EXP_DIR}/cases/exp3.sh"
source "${EXP_DIR}/cases/exp4.sh"

usage() {
    echo "Uso: $0 <k3s|kubeedge> <exp1a|exp1b|exp2|exp3a|exp3b|exp4|all> [repeticiones]" >&2
    exit 1
}

ORCH="${1:-}"
EXP_ARG="${2:-}"
RUNS="${3:-5}"

[[ "$ORCH" == "k3s" || "$ORCH" == "kubeedge" ]] || usage
[[ -n "$EXP_ARG" ]] || usage

if [[ "$EXP_ARG" == "all" ]]; then
    EXPS=(exp1a exp1b exp2 exp3a exp3b exp4)
else
    EXPS=("$EXP_ARG")
fi

SNAP="${ORCH}-ready"
trap cleanup_on_abort INT TERM

dispatch_exp() {
    local exp="$1" out_dir="$2"
    case "$exp" in
        exp1a) run_exp1 "1a" "$out_dir" ;;
        exp1b) run_exp1 "1b" "$out_dir" ;;
        exp2)  run_exp2 "$out_dir" ;;
        exp3a) run_exp3 "3a" "$out_dir" ;;
        exp3b) run_exp3 "3b" "$out_dir" ;;
        exp4)  run_exp4 "$out_dir" ;;
        *)     echo "Experimento desconocido: ${exp}" >&2; usage ;;
    esac
}

for EXP in "${EXPS[@]}"; do
    for RUN in $(seq 1 "$RUNS"); do
        OUT_DIR="${ROOT_DIR}/results/${ORCH}/${EXP}/run_${RUN}"
        rm -rf "$OUT_DIR" && mkdir -p "$OUT_DIR"
        echo "=========================================="
        echo " Ejecutando ${ORCH} | ${EXP} | Repetición ${RUN}/${RUNS}"
        echo "=========================================="
        reset_env "$SNAP"
        dispatch_exp "$EXP" "$OUT_DIR"
    done
    echo "==> Finalizado: resultados guardados en ${ROOT_DIR}/results/${ORCH}/${EXP}/"
done

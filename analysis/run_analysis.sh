#!/usr/bin/env bash
set -euo pipefail

ANALYSIS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$ANALYSIS_DIR")"

VENV_DIR="${VENV_DIR:-${ROOT_DIR}/.venv}"
REQ_FILE="${ANALYSIS_DIR}/requirements.txt"
RESULTS_DIR="${RESULTS_DIR:-${ROOT_DIR}/results}"
OUT_DIR="${OUT_DIR:-${ANALYSIS_DIR}/out}"
TEMPLATE_TEX="${TEMPLATE_TEX:-${ANALYSIS_DIR}/templates/plantilla.tex}"
PREAMBLE_TEX="${PREAMBLE_TEX:-${ANALYSIS_DIR}/templates/plot_preamble.tex}"
USE_TEX="${USE_TEX:-0}"

ensure_venv() {
    if [[ ! -x "${VENV_DIR}/bin/python" ]]; then
        echo "==> Creando entorno virtual en ${VENV_DIR}..."
        python3 -m venv "$VENV_DIR"
    fi

    local py="${VENV_DIR}/bin/python"
    local req_hash_file="${VENV_DIR}/.requirements.sha256"
    local curr_hash
    curr_hash=$(sha256sum "$REQ_FILE" | awk '{print $1}')

    local needs_install=0
    if [[ ! -f "$req_hash_file" ]] || [[ "$(cat "$req_hash_file")" != "$curr_hash" ]]; then
        needs_install=1
    elif ! "$py" - "$REQ_FILE" <<'PY'
import importlib.metadata, re, sys
from pathlib import Path

for raw in Path(sys.argv[1]).read_text().splitlines():
    line = raw.split("#", 1)[0].strip()
    if not line:
        continue
    pkg = re.split(r"[<>=!~;\s\[]", line, maxsplit=1)[0]
    try:
        importlib.metadata.version(pkg)
    except importlib.metadata.PackageNotFoundError:
        sys.exit(1)
PY
    then
        needs_install=1
    fi

    if [[ "$needs_install" -eq 1 ]]; then
        echo "==> Instalando dependencias desde ${REQ_FILE}..."
        "${VENV_DIR}/bin/pip" install --upgrade -q pip
        "${VENV_DIR}/bin/pip" install -q -r "$REQ_FILE"
        echo "$curr_hash" > "$req_hash_file"
    fi
}

ensure_venv
VENV_PY="${VENV_DIR}/bin/python"
mkdir -p "$OUT_DIR"

PLOT_ARGS=(--results "$RESULTS_DIR" --out "$OUT_DIR" --preamble "$PREAMBLE_TEX")
[[ "$USE_TEX" == "1" ]] && PLOT_ARGS+=(--use-tex)

TARGETS=("$@")
if [[ "${#TARGETS[@]}" -eq 0 || "${TARGETS[0]}" == "all" ]]; then
    TARGETS=(exp1 exp2 exp3 exp4 tex)
fi

for TARGET in "${TARGETS[@]}"; do
    case "$TARGET" in
        exp1|exp2|exp3|exp4)
            echo "==> Generando gráficas y resumen para ${TARGET}..."
            "$VENV_PY" "${ANALYSIS_DIR}/scripts/plot_${TARGET}.py" "${PLOT_ARGS[@]}"
            ;;
        tex)
            echo "==> Rellenando plantilla LaTeX (${TEMPLATE_TEX})..."
            "$VENV_PY" "${ANALYSIS_DIR}/scripts/build_tex.py" \
                --out "$OUT_DIR" --template "$TEMPLATE_TEX"
            ;;
        *)
            echo "Uso: $0 [all | exp1 exp2 exp3 exp4 tex]" >&2
            exit 1
            ;;
    esac
done

echo "==> Salida generada en ${OUT_DIR}:"
ls -lh "$OUT_DIR"

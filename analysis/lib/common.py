from __future__ import annotations

import argparse
import shutil
import sys
from pathlib import Path
from typing import Dict, Iterable, List, Optional

import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
import pandas as pd

ANALYSIS_DIR = Path(__file__).resolve().parents[1]
DEFAULT_PREAMBLE = ANALYSIS_DIR / "templates" / "plot_preamble.tex"

ORCHS = ["k3s", "kubeedge"]
ORCH_LABELS = {"k3s": "K3s (Baseline)", "kubeedge": "KubeEdge"}
ORCH_COLORS = {"k3s": "#1f4e79", "kubeedge": "#c55a11"}
ORCH_HATCH = {"k3s": "", "kubeedge": "//"}

IEEE_SINGLE_W = 3.5
IEEE_DOUBLE_W = 7.16


def setup_ieee_style(
    use_tex: bool = False, preamble_path: Path = DEFAULT_PREAMBLE
) -> None:
    rc = {
        "font.family": "serif",
        "font.serif": ["Times New Roman", "Nimbus Roman", "DejaVu Serif"],
        "font.size": 8,
        "axes.titlesize": 8.5,
        "axes.labelsize": 8,
        "xtick.labelsize": 7.5,
        "ytick.labelsize": 7.5,
        "legend.fontsize": 7.2,
        "axes.grid": True,
        "grid.alpha": 0.3,
        "grid.linestyle": "--",
        "axes.spines.top": False,
        "axes.spines.right": False,
        "figure.dpi": 300,
        "savefig.bbox": "tight",
        "savefig.pad_inches": 0.03,
    }

    if use_tex:
        if shutil.which("pdflatex") and preamble_path.exists():
            rc["text.usetex"] = True
            rc["text.latex.preamble"] = preamble_path.read_text(encoding="utf-8")
        else:
            print(
                "[Aviso] USE_TEX=1 solicitado pero falta pdflatex o plot_preamble.tex; "
                "usando fuentes serif locales.",
                file=sys.stderr,
            )

    plt.rcParams.update(rc)


def build_base_parser(description: str) -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=description)
    parser.add_argument(
        "--results", type=Path, default=Path("results"), help="Directorio de CSV"
    )
    parser.add_argument(
        "--out", type=Path, default=Path("analysis/out"), help="Directorio de salida"
    )
    parser.add_argument(
        "--use-tex",
        action="store_true",
        help="Renderizar texto con LaTeX usando plot_preamble.tex",
    )
    parser.add_argument(
        "--preamble",
        type=Path,
        default=DEFAULT_PREAMBLE,
        help="Ruta a plot_preamble.tex",
    )
    return parser


def iter_runs(results_dir: Path, orch: str, exp: str) -> List[Path]:
    base = results_dir / orch / exp
    if not base.exists():
        return []
    return sorted(p for p in base.glob("run_*") if p.is_dir())


def read_csv_safe(path: Path) -> pd.DataFrame:
    if not path.exists() or path.stat().st_size == 0:
        return pd.DataFrame()
    try:
        return pd.read_csv(path)
    except Exception:
        return pd.DataFrame()


def read_timeline(run_dir: Path) -> Dict[str, float]:
    df = read_csv_safe(run_dir / "timeline.csv")
    if df.empty or not {"event", "ts"}.issubset(df.columns):
        return {}
    return {str(r["event"]): float(r["ts"]) for _, r in df.dropna().iterrows()}


def find_col(df: pd.DataFrame, candidates: Iterable[str]) -> Optional[str]:
    lower_map = {c.lower().strip(): c for c in df.columns}
    for cand in candidates:
        if cand.lower() in lower_map:
            return lower_map[cand.lower()]
    for cand in candidates:
        for lc, orig in lower_map.items():
            if cand.lower() in lc:
                return orig
    return None


def fmt_mean_std(series: pd.Series, decimals: int = 1) -> str:
    clean = pd.to_numeric(series, errors="coerce").dropna()
    if clean.empty:
        return "--"
    if len(clean) == 1:
        return f"{clean.iloc[0]:.{decimals}f}"
    return f"{clean.mean():.{decimals}f} $\\pm$ {clean.std(ddof=1):.{decimals}f}"


def save_fig(fig: plt.Figure, out_dir: Path, name: str) -> None:
    out_dir.mkdir(parents=True, exist_ok=True)
    fig.savefig(out_dir / f"{name}.pdf")
    fig.savefig(out_dir / f"{name}.png", dpi=300)
    plt.close(fig)

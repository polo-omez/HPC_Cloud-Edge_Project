#!/usr/bin/env python3
from __future__ import annotations

import sys
from pathlib import Path
from typing import Tuple

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from lib.common import (
    IEEE_DOUBLE_W,
    ORCH_COLORS,
    ORCH_HATCH,
    ORCH_LABELS,
    ORCHS,
    build_base_parser,
    find_col,
    iter_runs,
    read_csv_safe,
    read_timeline,
    save_fig,
    setup_ieee_style,
)


def _extract_metrics_means(csv_path: Path) -> Tuple[float, float]:
    df = read_csv_safe(csv_path)
    if df.empty:
        return np.nan, np.nan

    cpu_col = find_col(df, ["cpu_pct", "cpu", "agent_cpu", "cpu_percent"])
    mem_col = find_col(df, ["mem_mb", "rss_mb", "ram_mb", "mem_kb", "rss_kb", "mem"])

    cpu_val, mem_val = np.nan, np.nan
    if cpu_col:
        cpu_val = float(pd.to_numeric(df[cpu_col], errors="coerce").dropna().mean())
    if mem_col:
        s = pd.to_numeric(df[mem_col], errors="coerce").dropna()
        if not s.empty:
            mem_val = float(s.mean())
            if "kb" in mem_col.lower() or mem_val > 2048:
                mem_val /= 1024.0
    return cpu_val, mem_val


def collect_exp4(results_dir: Path) -> pd.DataFrame:
    rows = []
    for orch in ORCHS:
        for run_dir in iter_runs(results_dir, orch, "exp4"):
            tl = read_timeline(run_dir)
            cpu_idle, mem_idle = _extract_metrics_means(run_dir / "overhead_idle.csv")
            cpu_act, mem_act = _extract_metrics_means(run_dir / "overhead_active.csv")

            rec_start = tl.get("reconnect_start")
            node_ready = tl.get("node_ready")
            resync_s = (
                (node_ready - rec_start) if (rec_start and node_ready) else np.nan
            )

            rows.append(
                {
                    "orch": orch,
                    "run": run_dir.name,
                    "cpu_idle_pct": cpu_idle,
                    "mem_idle_mb": mem_idle,
                    "cpu_active_pct": cpu_act,
                    "mem_active_mb": mem_act,
                    "resync_s": resync_s,
                }
            )
    return pd.DataFrame(rows)


def plot_exp4(df: pd.DataFrame, out_dir: Path) -> None:
    if df.empty:
        print("[exp4] Sin datos disponibles, se omite la gráfica.")
        return

    fig, (ax1, ax2, ax3) = plt.subplots(1, 3, figsize=(IEEE_DOUBLE_W, 2.25))
    phases = ["Idle", "Active"]
    x = np.arange(len(phases))
    width = 0.34

    for idx, orch in enumerate(ORCHS):
        s = df[df["orch"] == orch]
        offset = (idx - 0.5) * width

        mem_m = [s["mem_idle_mb"].mean(), s["mem_active_mb"].mean()]
        mem_s = [
            s["mem_idle_mb"].std(ddof=1) if s["mem_idle_mb"].count() > 1 else 0.0,
            s["mem_active_mb"].std(ddof=1) if s["mem_active_mb"].count() > 1 else 0.0,
        ]
        cpu_m = [s["cpu_idle_pct"].mean(), s["cpu_active_pct"].mean()]
        cpu_s = [
            s["cpu_idle_pct"].std(ddof=1) if s["cpu_idle_pct"].count() > 1 else 0.0,
            s["cpu_active_pct"].std(ddof=1) if s["cpu_active_pct"].count() > 1 else 0.0,
        ]

        mem_m = [0.0 if np.isnan(v) else v for v in mem_m]
        cpu_m = [0.0 if np.isnan(v) else v for v in cpu_m]

        ax1.bar(
            x + offset,
            mem_m,
            width,
            yerr=mem_s,
            capsize=3,
            label=ORCH_LABELS[orch],
            color=ORCH_COLORS[orch],
            hatch=ORCH_HATCH[orch],
            edgecolor="black",
            linewidth=0.6,
        )
        ax2.bar(
            x + offset,
            cpu_m,
            width,
            yerr=cpu_s,
            capsize=3,
            label=ORCH_LABELS[orch],
            color=ORCH_COLORS[orch],
            hatch=ORCH_HATCH[orch],
            edgecolor="black",
            linewidth=0.6,
        )

    res_x = np.arange(len(ORCHS))
    res_m, res_s = [], []
    for orch in ORCHS:
        vals = df[df["orch"] == orch]["resync_s"].dropna()
        res_m.append(vals.mean() if not vals.empty else 0.0)
        res_s.append(vals.std(ddof=1) if len(vals) > 1 else 0.0)

    bars3 = ax3.bar(
        res_x,
        res_m,
        0.52,
        yerr=res_s,
        capsize=3,
        color=[ORCH_COLORS[o] for o in ORCHS],
        hatch=[ORCH_HATCH[o] for o in ORCHS],
        edgecolor="black",
        linewidth=0.6,
    )
    for b, val in zip(bars3, res_m):
        if val > 0:
            ax3.text(
                b.get_x() + b.get_width() / 2,
                b.get_height() + 0.5,
                f"{val:.1f}s",
                ha="center",
                va="bottom",
                fontsize=7,
            )

    ax1.set_title("(a) On-Board Agent RAM")
    ax1.set_ylabel("Memory RSS (MB)")
    ax1.set_xticks(x)
    ax1.set_xticklabels(phases)
    ax1.margins(y=0.2)
    ax1.legend(frameon=False, loc="upper left")

    ax2.set_title("(b) On-Board Agent CPU")
    ax2.set_ylabel("CPU Usage (%)")
    ax2.set_xticks(x)
    ax2.set_xticklabels(phases)
    ax2.margins(y=0.2)

    ax3.set_title("(c) Post-Blackout Resync")
    ax3.set_ylabel("Node Ready Time (s)")
    ax3.set_xticks(res_x)
    ax3.set_xticklabels(["K3s", "KubeEdge"])
    ax3.margins(y=0.25)

    fig.tight_layout()
    save_fig(fig, out_dir, "fig4_overhead_resync")


def main() -> None:
    args = build_base_parser("Análisis y gráfica de Exp 4.").parse_args()
    setup_ieee_style(args.use_tex, args.preamble)
    args.out.mkdir(parents=True, exist_ok=True)

    df = collect_exp4(args.results)
    if not df.empty:
        df.to_csv(args.out / "summary_exp4.csv", index=False)
    plot_exp4(df, args.out)


if __name__ == "__main__":
    main()

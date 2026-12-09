#!/usr/bin/env python3
from __future__ import annotations

import sys
from pathlib import Path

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
    iter_runs,
    read_csv_safe,
    save_fig,
    setup_ieee_style,
)


def collect_exp2(results_dir: Path) -> pd.DataFrame:
    rows = []
    for orch in ORCHS:
        for run_dir in iter_runs(results_dir, orch, "exp2"):
            df = read_csv_safe(run_dir / "exp2_summary.csv")
            if df.empty:
                continue
            df = df.copy()
            df["orch"] = orch
            df["run"] = run_dir.name
            df["rate_mbps"] = pd.to_numeric(df["rate_mbps"], errors="coerce")
            df["deploy_s"] = pd.to_numeric(df["deploy_s"], errors="coerce")
            df["rx_mb"] = pd.to_numeric(df["rx_mb"], errors="coerce")
            df["success"] = df["status"].astype(str).str.upper() == "SUCCESS"
            rows.append(df)
    return pd.concat(rows, ignore_index=True) if rows else pd.DataFrame()


def plot_exp2(df: pd.DataFrame, out_dir: Path) -> None:
    if df.empty:
        print("[exp2] Sin datos disponibles, se omite la gráfica.")
        return

    images = sorted(df["image"].dropna().unique())
    rates = sorted(df["rate_mbps"].dropna().unique())
    if not images or not rates:
        return

    fig, axes = plt.subplots(1, len(images), figsize=(IEEE_DOUBLE_W, 2.35), sharey=True)
    if len(images) == 1:
        axes = [axes]

    x = np.arange(len(rates))
    width = 0.34

    for ax, img in zip(axes, images):
        sub_i = df[df["image"] == img]
        for idx, orch in enumerate(ORCHS):
            sub_o = sub_i[sub_i["orch"] == orch]
            means, stds, succs = [], [], []
            for r in rates:
                s = sub_o[sub_o["rate_mbps"] == r]
                vals = s["deploy_s"].dropna()
                means.append(vals.mean() if not vals.empty else 0.0)
                stds.append(vals.std(ddof=1) if len(vals) > 1 else 0.0)
                succs.append(100.0 * s["success"].mean() if not s.empty else np.nan)

            offset = (idx - 0.5) * width
            bars = ax.bar(
                x + offset,
                means,
                width,
                yerr=stds,
                capsize=3,
                label=ORCH_LABELS[orch],
                color=ORCH_COLORS[orch],
                hatch=ORCH_HATCH[orch],
                edgecolor="black",
                linewidth=0.6,
            )
            for b, val, sc in zip(bars, means, succs):
                if np.isnan(sc):
                    continue
                lbl = "TO" if sc == 0 else f"{val:.0f}s"
                ax.text(
                    b.get_x() + b.get_width() / 2,
                    b.get_height() + 2.5,
                    lbl,
                    ha="center",
                    va="bottom",
                    fontsize=6.5,
                )

        ax.axhline(
            180,
            color="crimson",
            linestyle=":",
            linewidth=1.0,
            label="Pass limit (180 s)",
        )
        ax.set_title(f"Image: {img}")
        ax.set_xlabel("Downlink Bandwidth (Mbps)")
        ax.set_xticks(x)
        ax.set_xticklabels([f"{int(r)}" for r in rates])
        ax.margins(y=0.18)

    axes[0].set_ylabel("Deployment Time (s)")
    axes[0].legend(frameon=False, loc="upper right")
    fig.tight_layout()
    save_fig(fig, out_dir, "fig2_bandwidth_deploy")


def main() -> None:
    args = build_base_parser("Análisis y gráfica de Exp 2.").parse_args()
    setup_ieee_style(args.use_tex, args.preamble)
    args.out.mkdir(parents=True, exist_ok=True)

    df = collect_exp2(args.results)
    if not df.empty:
        df.to_csv(args.out / "summary_exp2.csv", index=False)
    plot_exp2(df, args.out)


if __name__ == "__main__":
    main()

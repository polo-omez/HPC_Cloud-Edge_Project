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
    read_timeline,
    save_fig,
    setup_ieee_style,
)


def collect_exp3(results_dir: Path) -> pd.DataFrame:
    rows = []
    for orch in ORCHS:
        for exp in ["exp3a", "exp3b"]:
            for run_dir in iter_runs(results_dir, orch, exp):
                tl = read_timeline(run_dir)
                sat = read_csv_safe(run_dir / "sat_log.csv")
                gnd = read_csv_safe(run_dir / "ground_received.csv")

                cut_ts = tl.get("link_cut")
                restore_ts = tl.get("link_restored")
                cut_dur = (restore_ts - cut_ts) if (cut_ts and restore_ts) else np.nan

                v1_cut, v2_cut = 0, 0
                max_gap_s, avail_pct = np.nan, np.nan

                if not sat.empty and cut_ts is not None and restore_ts is not None:
                    sat["ts"] = pd.to_numeric(sat["ts"], errors="coerce")
                    sat = sat.dropna(subset=["ts"]).sort_values("ts")
                    in_cut = sat[(sat["ts"] >= cut_ts) & (sat["ts"] <= restore_ts)]

                    if "version" in in_cut.columns:
                        ver = in_cut["version"].astype(str).str.lower()
                        in_cut_v1 = in_cut[ver.str.contains("v1")]
                        in_cut_v2 = in_cut[ver.str.contains("v2")]
                        v1_cut = len(in_cut_v1)
                        v2_cut = len(in_cut_v2)
                    else:
                        in_cut_v1 = in_cut
                        v1_cut = len(in_cut_v1)

                    # Hueco máximo y disponibilidad medidos SOLO sobre servicio sano (v1)
                    pts = [cut_ts] + in_cut_v1["ts"].tolist() + [restore_ts]
                    gaps = np.diff(pts)
                    max_gap_s = float(np.max(gaps)) if len(gaps) else cut_dur

                    if cut_dur and cut_dur > 0:
                        expected = max(1.0, cut_dur / 7.0)
                        avail_pct = min(100.0, 100.0 * v1_cut / expected)

                rows.append(
                    {
                        "orch": orch,
                        "exp": exp,
                        "run": run_dir.name,
                        "cut_dur_s": cut_dur,
                        "v1_samples_cut": v1_cut,
                        "v2_samples_cut": v2_cut,
                        "total_samples_cut": v1_cut + v2_cut,
                        "max_outage_s": max_gap_s,
                        "avail_pct": avail_pct,
                        "recv_count": len(gnd),
                    }
                )
    return pd.DataFrame(rows)


def plot_exp3(df: pd.DataFrame, out_dir: Path) -> None:
    if df.empty:
        print("[exp3] Sin datos disponibles, se omite la gráfica.")
        return

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(IEEE_DOUBLE_W, 2.35))
    exps = ["exp3a", "exp3b"]
    exp_labels = ["Exp 3A\n(Faulty v2 in Cut)", "Exp 3B\n(Rollback to v1)"]
    x = np.arange(len(exps))
    width = 0.34

    for idx, orch in enumerate(ORCHS):
        sub_o = df[df["orch"] == orch]
        av_m, av_s, gap_m, gap_s = [], [], [], []
        for e in exps:
            s = sub_o[sub_o["exp"] == e]
            av = s["avail_pct"].dropna()
            gp = s["max_outage_s"].dropna()
            av_m.append(av.mean() if not av.empty else 0.0)
            av_s.append(av.std(ddof=1) if len(av) > 1 else 0.0)
            gap_m.append(gp.mean() if not gp.empty else 0.0)
            gap_s.append(gp.std(ddof=1) if len(gp) > 1 else 0.0)

        offset = (idx - 0.5) * width
        b1 = ax1.bar(
            x + offset,
            av_m,
            width,
            yerr=av_s,
            capsize=3,
            label=ORCH_LABELS[orch],
            color=ORCH_COLORS[orch],
            hatch=ORCH_HATCH[orch],
            edgecolor="black",
            linewidth=0.6,
        )
        for b, val in zip(b1, av_m):
            if val > 0:
                ax1.text(
                    b.get_x() + b.get_width() / 2,
                    min(val + 1.5, 103),
                    f"{val:.0f}%",
                    ha="center",
                    va="bottom",
                    fontsize=6.8,
                )

        b2 = ax2.bar(
            x + offset,
            gap_m,
            width,
            yerr=gap_s,
            capsize=3,
            label=ORCH_LABELS[orch],
            color=ORCH_COLORS[orch],
            hatch=ORCH_HATCH[orch],
            edgecolor="black",
            linewidth=0.6,
        )
        for b, val in zip(b2, gap_m):
            if val > 0:
                ax2.text(
                    b.get_x() + b.get_width() / 2,
                    b.get_height() + 2.0,
                    f"{val:.0f}s",
                    ha="center",
                    va="bottom",
                    fontsize=6.8,
                )

    ax1.set_title("(a) Mission Availability During Blackout")
    ax1.set_ylabel("Availability (%)")
    ax1.set_xticks(x)
    ax1.set_xticklabels(exp_labels)
    ax1.set_ylim(0, 114)
    ax1.legend(frameon=False, loc="upper left")

    ax2.set_title("(b) Maximum Telemetry Outage Gap")
    ax2.set_ylabel("Max Outage Gap (s)")
    ax2.set_xticks(x)
    ax2.set_xticklabels(exp_labels)
    ax2.margins(y=0.2)

    fig.tight_layout()
    save_fig(fig, out_dir, "fig3_update_resilience")


def main() -> None:
    args = build_base_parser("Análisis y gráfica de Exp 3A/3B.").parse_args()
    setup_ieee_style(args.use_tex, args.preamble)
    args.out.mkdir(parents=True, exist_ok=True)

    df = collect_exp3(args.results)
    if not df.empty:
        df.to_csv(args.out / "summary_exp3.csv", index=False)
    plot_exp3(df, args.out)


if __name__ == "__main__":
    main()

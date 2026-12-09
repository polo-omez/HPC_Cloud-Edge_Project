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


def collect_exp1(results_dir: Path) -> pd.DataFrame:
    rows = []
    for orch in ORCHS:
        for exp in ["exp1a", "exp1b"]:
            mode = exp[-2:]
            for run_dir in iter_runs(results_dir, orch, exp):
                tl = read_timeline(run_dir)
                sat = read_csv_safe(run_dir / "sat_log.csv")
                gnd = read_csv_safe(run_dir / "ground_received.csv")

                fault_ts = tl.get(f"fault_injected_{mode}")
                cut_ts = tl.get("link_cut")
                restore_ts = tl.get("link_restored")

                recovery_s = np.nan
                recovered_offline = False
                flush_s = np.nan
                gen_count = len(sat)
                recv_count = len(gnd)

                if not sat.empty and "ts" in sat.columns:
                    sat["ts"] = pd.to_numeric(sat["ts"], errors="coerce")
                    sat["seq"] = pd.to_numeric(sat.get("seq"), errors="coerce")
                    sat["buffer_len"] = pd.to_numeric(
                        sat.get("buffer_len"), errors="coerce"
                    )
                    sat = (
                        sat.dropna(subset=["ts"])
                        .sort_values("ts")
                        .reset_index(drop=True)
                    )

                    if fault_ts is not None:
                        after_fault = sat[sat["ts"] > fault_ts]
                        restarts = after_fault[after_fault["seq"] == 1]
                        if not restarts.empty:
                            rec_ts = float(restarts.iloc[0]["ts"])
                            recovery_s = max(0.0, rec_ts - fault_ts)
                            if restore_ts is not None:
                                recovered_offline = rec_ts < restore_ts
                        elif not after_fault.empty:
                            diffs = sat["ts"].diff()
                            post_diffs = diffs[sat["ts"] > fault_ts]
                            if not post_diffs.empty and post_diffs.max() > 12.0:
                                idx = post_diffs.idxmax()
                                rec_ts = float(sat.loc[idx, "ts"])
                                recovery_s = max(0.0, rec_ts - fault_ts)
                                if restore_ts is not None:
                                    recovered_offline = rec_ts < restore_ts

                    if restore_ts is not None and "buffer_len" in sat.columns:
                        post_res = sat[
                            (sat["ts"] >= restore_ts) & (sat["buffer_len"] == 0)
                        ]
                        if not post_res.empty:
                            flush_s = float(post_res.iloc[0]["ts"]) - restore_ts

                delivery_pct = (
                    min(100.0, 100.0 * recv_count / gen_count)
                    if gen_count > 0
                    else np.nan
                )

                rows.append(
                    {
                        "orch": orch,
                        "exp": exp,
                        "run": run_dir.name,
                        "recovery_s": recovery_s,
                        "recovered_offline": recovered_offline,
                        "flush_s": flush_s,
                        "gen_count": gen_count,
                        "recv_count": recv_count,
                        "delivery_pct": delivery_pct,
                        "cut_dur_s": (restore_ts - cut_ts)
                        if (cut_ts and restore_ts)
                        else np.nan,
                    }
                )
    return pd.DataFrame(rows)


def plot_exp1(df: pd.DataFrame, out_dir: Path) -> None:
    if df.empty:
        print("[exp1] Sin datos disponibles, se omite la gráfica.")
        return

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(IEEE_DOUBLE_W, 2.35))
    exps = ["exp1a", "exp1b"]
    exp_labels = ["Exp 1A\n(Container Kill)", "Exp 1B\n(Node Reboot / SEFI)"]
    x = np.arange(len(exps))
    width = 0.34

    for idx, orch in enumerate(ORCHS):
        sub_o = df[df["orch"] == orch]
        rec_m, rec_s, del_m, del_s, off_rates = [], [], [], [], []
        for e in exps:
            s = sub_o[sub_o["exp"] == e]
            rec = s["recovery_s"].dropna()
            dlv = s["delivery_pct"].dropna()
            rec_m.append(rec.mean() if not rec.empty else 0.0)
            rec_s.append(rec.std(ddof=1) if len(rec) > 1 else 0.0)
            del_m.append(dlv.mean() if not dlv.empty else 0.0)
            del_s.append(dlv.std(ddof=1) if len(dlv) > 1 else 0.0)
            off_rates.append(
                100.0 * s["recovered_offline"].mean() if not s.empty else np.nan
            )

        offset = (idx - 0.5) * width
        b1 = ax1.bar(
            x + offset,
            rec_m,
            width,
            yerr=rec_s,
            capsize=3,
            label=ORCH_LABELS[orch],
            color=ORCH_COLORS[orch],
            hatch=ORCH_HATCH[orch],
            edgecolor="black",
            linewidth=0.6,
        )
        for b, val, off in zip(b1, rec_m, off_rates):
            if np.isnan(off):
                continue
            tag = f"{val:.1f}s\n({off:.0f}% off.)" if val > 0 else "N/A"
            ax1.text(
                b.get_x() + b.get_width() / 2,
                b.get_height() + 1.5,
                tag,
                ha="center",
                va="bottom",
                fontsize=6.5,
            )

        b2 = ax2.bar(
            x + offset,
            del_m,
            width,
            yerr=del_s,
            capsize=3,
            label=ORCH_LABELS[orch],
            color=ORCH_COLORS[orch],
            hatch=ORCH_HATCH[orch],
            edgecolor="black",
            linewidth=0.6,
        )
        for b, val in zip(b2, del_m):
            if val > 0:
                ax2.text(
                    b.get_x() + b.get_width() / 2,
                    min(val + 1.5, 103),
                    f"{val:.1f}%",
                    ha="center",
                    va="bottom",
                    fontsize=6.8,
                )

    ax1.set_title("(a) Recovery Time After Offline Fault")
    ax1.set_ylabel("Recovery Time (s)")
    ax1.set_xticks(x)
    ax1.set_xticklabels(exp_labels)
    ax1.margins(y=0.22)
    ax1.legend(frameon=False, loc="upper left")

    ax2.set_title("(b) End-to-End Telemetry Delivery")
    ax2.set_ylabel("Delivered Packets (%)")
    ax2.set_xticks(x)
    ax2.set_xticklabels(exp_labels)
    ax2.set_ylim(0, 114)

    fig.tight_layout()
    save_fig(fig, out_dir, "fig1_autonomy_recovery")


def main() -> None:
    args = build_base_parser("Análisis y gráfica de Exp 1A/1B.").parse_args()
    setup_ieee_style(args.use_tex, args.preamble)
    args.out.mkdir(parents=True, exist_ok=True)

    df = collect_exp1(args.results)
    if not df.empty:
        df.to_csv(args.out / "summary_exp1.csv", index=False)
    plot_exp1(df, args.out)


if __name__ == "__main__":
    main()

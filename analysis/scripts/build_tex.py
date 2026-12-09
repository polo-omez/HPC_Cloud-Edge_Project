#!/usr/bin/env python3
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path
from typing import Dict, Optional, Tuple

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import pandas as pd
from lib.common import ANALYSIS_DIR, ORCHS, fmt_mean_std, read_csv_safe


def metric_val(
    df: pd.DataFrame,
    orch: str,
    col: str,
    cond: Optional[Tuple[str, str]] = None,
    dec: int = 1,
) -> str:
    if df.empty or col not in df.columns:
        return "--"
    sub = df[df["orch"] == orch]
    if cond is not None:
        sub = sub[sub[cond[0]] == cond[1]]
    return fmt_mean_std(sub[col], dec)


def build_exp2_rows(df2: pd.DataFrame) -> str:
    if df2.empty:
        return "\\multicolumn{6}{c}{No data available} \\\\"

    lines = []
    for img in sorted(df2["image"].dropna().unique()):
        for rate in sorted(df2["rate_mbps"].dropna().unique()):
            cells = []
            for orch in ORCHS:
                s = df2[
                    (df2["orch"] == orch)
                    & (df2["image"] == img)
                    & (df2["rate_mbps"] == rate)
                ]
                if s.empty:
                    cells.extend(["--", "--"])
                else:
                    succ_rate = s["success"].astype(bool).mean()
                    t_str = (
                        "Timeout" if succ_rate == 0 else fmt_mean_std(s["deploy_s"], 1)
                    )
                    rx_str = fmt_mean_std(s["rx_mb"], 1)
                    cells.extend([t_str, rx_str])
            img_tex = str(img).replace("_", "\\_")
            lines.append(
                f"{img_tex} & {int(rate)} & {cells[0]} & {cells[1]} & {cells[2]} & {cells[3]} \\\\"
            )
    return "\n".join(lines)


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Rellena plantilla.tex con los resúmenes CSV."
    )
    parser.add_argument("--out", type=Path, default=Path("analysis/out"))
    parser.add_argument(
        "--template",
        type=Path,
        default=ANALYSIS_DIR / "templates" / "plantilla.tex",
    )
    parser.add_argument(
        "--fig-dir", default="analysis/out", help="Ruta relativa para \\includegraphics"
    )
    args = parser.parse_args()

    df1 = read_csv_safe(args.out / "summary_exp1.csv")
    df2 = read_csv_safe(args.out / "summary_exp2.csv")
    df3 = read_csv_safe(args.out / "summary_exp3.csv")
    df4 = read_csv_safe(args.out / "summary_exp4.csv")

    ctx: Dict[str, str] = {"FIG_DIR": args.fig_dir}

    mapping = [
        ("EXP1A_REC", df1, "recovery_s", ("exp", "exp1a"), 1),
        ("EXP1A_DEL", df1, "delivery_pct", ("exp", "exp1a"), 1),
        ("EXP1B_REC", df1, "recovery_s", ("exp", "exp1b"), 1),
        ("EXP1B_DEL", df1, "delivery_pct", ("exp", "exp1b"), 1),
        ("EXP3A_AVAIL", df3, "avail_pct", ("exp", "exp3a"), 1),
        ("EXP3A_GAP", df3, "max_outage_s", ("exp", "exp3a"), 1),
        ("EXP3B_AVAIL", df3, "avail_pct", ("exp", "exp3b"), 1),
        ("EXP3B_GAP", df3, "max_outage_s", ("exp", "exp3b"), 1),
        ("EXP4_MEM_IDLE", df4, "mem_idle_mb", None, 1),
        ("EXP4_MEM_ACT", df4, "mem_active_mb", None, 1),
        ("EXP4_CPU_IDLE", df4, "cpu_idle_pct", None, 2),
        ("EXP4_CPU_ACT", df4, "cpu_active_pct", None, 2),
        ("EXP4_RESYNC", df4, "resync_s", None, 1),
    ]

    for prefix, df, col, cond, dec in mapping:
        for orch in ORCHS:
            ctx[f"{prefix}_{orch.upper()}"] = metric_val(df, orch, col, cond, dec)

    ctx["EXP2_ROWS"] = build_exp2_rows(df2)

    tpl = args.template.read_text(encoding="utf-8")
    rendered = re.sub(r"\{\{([A-Z0-9_]+)\}\}", lambda m: ctx.get(m.group(1), "--"), tpl)

    dest = args.out / "results.tex"
    dest.write_text(rendered, encoding="utf-8")
    print(f"==> LaTeX generado en: {dest}")


if __name__ == "__main__":
    main()

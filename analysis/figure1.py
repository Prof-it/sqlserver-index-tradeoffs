"""
Figure 1 of the paper: strategy profiles as radar charts.

Run from the repository root after analysis/analysis.py:

    python analysis/figure1.py

Reads the raw read results (results_v2/) and the tables written by
analysis.py (results_v2/analysis/), and writes results_v2/analysis/figure1_radar.png.
Every axis is log-scaled within its workload: 10 = best (lowest) value of the
four strategies, 0 = worst.
"""

from pathlib import Path

import matplotlib
import numpy as np
import pandas as pd

matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "results_v2"
OUT = RES / "analysis"

STRATS = ["heap", "ci", "nci", "cs"]
NAME = {"heap": "Heap", "ci": "Clustered", "nci": "Non-clustered", "cs": "Columnstore"}
COL = {"heap": "#2a78d6", "ci": "#eb6834", "nci": "#1baf7a", "cs": "#eda100"}
LS = {"heap": "-", "ci": "--", "nci": "-.", "cs": ":"}
MK = {"heap": "o", "ci": "s", "nci": "^", "cs": "D"}
INK, MUTED = "#2b2b2a", "#6b6a63"


def load(path):
    return pd.read_csv(path, encoding="utf-8-sig", na_values=["NULL"])


reads = pd.concat([load(RES / "tpcc_reads.csv"), load(RES / "tpch_reads.csv")])
lat = load(OUT / "latency_geomean_vs_heap.csv").set_index(["front", "strategy"])["gm_latency_median_ms"]
dml = load(OUT / "dml_summary.csv").set_index(["workload", "test", "strategy"])["median_ms_per_op"]
sto = load(OUT / "storage_summary.csv").set_index(["workload", "strategy"])["total_mb"]
mix = load(OUT / "mixed_summary_loops2_10.csv").set_index("strategy")


def io(workload, cache):
    d = reads[(reads.workload == workload) & (reads.cache == cache)]
    return d.groupby(["strategy", "round_no"])["logical_reads"].sum().groupby("strategy").median()


def isolated(workload):
    i = io(workload, "warm")
    return {st: [lat[(f"{workload}_warm", st)], dml[(workload, "dml_a", st)],
                 dml[(workload, "dml_b", st)], sto[(workload, st)], i[st]] for st in STRATS}


panels = [
    ("Orders table, warm cache", isolated("tpcc"),
     ["Query latency", "Insert-only\nDML cost", "Key-aligned\nDML cost", "Storage", "Logical reads"], 0.0),
    ("Lineitem, warm cache", isolated("tpch"),
     ["Query latency", "Insert-only\nDML cost", "Key-aligned\nDML cost", "Storage", "Logical reads"], 0.0),
    ("Mixed workload, five replicates",
     {st: [mix.loc[st, "gm_latency_ms"], mix.loc[st, "dml_ms_per_op"], sto[("tpch", st)],
           mix.loc[st, "logical_reads_q6_q1"]] for st in STRATS},
     ["Query latency", "Mixed DML\ncost", "Storage", "Logical reads"], -np.pi / 4),
]

plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 10})
fig, axs = plt.subplots(1, 3, figsize=(18, 6.6), dpi=200, subplot_kw=dict(polar=True))
for ax, (title, vals, labels, offset) in zip(axs, panels):
    n = len(labels)
    scores = {st: [] for st in STRATS}
    for i in range(n):
        col = np.log([vals[st][i] for st in STRATS])
        lo, hi = col.min(), col.max()
        for st in STRATS:
            scores[st].append(10.0 if hi == lo else 10 * (hi - np.log(vals[st][i])) / (hi - lo))
    ang = np.linspace(0, 2 * np.pi, n, endpoint=False).tolist()
    ang += ang[:1]
    ax.set_theta_offset(np.pi / 2 + offset)
    ax.set_theta_direction(-1)
    for st in STRATS:
        s = scores[st] + scores[st][:1]
        ax.plot(ang, s, color=COL[st], lw=2, ls=LS[st], marker=MK[st], ms=6, label=NAME[st], zorder=3)
        ax.fill(ang, s, color=COL[st], alpha=0.06)
    ax.set_xticks(ang[:-1])
    ax.set_xticklabels(labels, color=INK, fontsize=9.5)
    ax.tick_params(axis="x", pad=14)
    ax.set_ylim(0, 10.5)
    ax.set_yticks([2.5, 5, 7.5, 10])
    ax.set_yticklabels(["2.5", "5", "7.5", "10"], color=MUTED, fontsize=7.5)
    ax.grid(color="#d8d7d0", lw=0.6)
    ax.spines["polar"].set_color("#d8d7d0")
    ax.set_title(" ")  # titles are placed below, aligned across panels

plt.subplots_adjust(left=0.04, right=0.96, top=0.83, bottom=0.13, wspace=0.45)
for ax, (title, *_) in zip(axs, panels):
    b = ax.get_position()
    fig.text((b.x0 + b.x1) / 2, 0.95, title, ha="center", va="top", fontsize=12, color=INK)
handles, labs = axs[0].get_legend_handles_labels()
fig.legend(handles, labs, loc="lower center", ncol=4, frameon=False, fontsize=11, bbox_to_anchor=(0.5, 0.0))
plt.savefig(OUT / "figure1_radar.png", facecolor="white")
print(f"written {OUT / 'figure1_radar.png'}")

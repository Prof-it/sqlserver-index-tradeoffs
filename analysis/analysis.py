"""
Part B analysis: statistics and Pareto fronts for the index-strategy benchmark.

Reads the raw result files in results_v2/ and the follow-up results in
followup/results_followup/, and writes every table the paper needs to
results_v2/analysis/. Run from the repository root:

    python analysis/analysis.py [--margin 0.05]

Implements the decisions of Part B:
  B1  Two fronts per workload: "all metrics" and "without I/O" (all four
      strategies kept; only the I/O axis is dropped).
  B2  One practical-relevance margin for every metric (default 5%, --margin).
      Latency and DML: a strategy is better only if the difference is
      significant (Holm-corrected) AND the effect exceeds the margin
      (ratio < 1/(1+m) or > 1+m). Storage and reads (deterministic): better
      only if the difference exceeds the same margin. Otherwise tied.
  B3  Latency = geometric mean over query types, for every workload.
  B4  I/O = total logical reads per workload (sum over query types).
  B5  Paired t-test on log values, paired by round (A5 interleaving); Welch's
      t-test for the mixed workload, whose unit of analysis is the replicate
      (B6). Holm-Bonferroni correction over the 6 strategy pairs of one metric
      in one front. The effect estimate matches the test: geometric mean of
      the paired ratios with a t-based 95% CI on the log scale (mixed: ratio of
      geometric means with a Welch CI). The ratio of medians is kept as a
      descriptive column. Wilcoxon signed-rank / Mann-Whitney test as a
      robustness check.
  B6  Mixed workload: five independent replicates per strategy (review point
      2c; followup/results_followup/mixed_replicates.csv, test = 'mixed5' /
      'mixed5_dml', round_no = replicate). Loop 1 of every replicate is a
      declared warm-up and excluded; each replicate is summarised by its median
      over loops 2-10 (latency: per-loop geometric mean of Q6 and Q1; DML:
      ms per operation; I/O: per-loop logical reads of Q6 + Q1), and the five
      replicate values per strategy are compared. The original single run
      (results_v2/tpch_mixed.csv) is no longer used.
  B7  Counts the rows the mixed workload deletes and compares Q1 / storage.
  B8  Sensitivity: fronts recomputed for three tie rules (the original
      significance-only rule with 5% for storage/reads; 5% margin everywhere;
      10% margin everywhere), each with and without 1.5xIQR outlier removal.
  B9  Per-query tests: all 6 strategy pairs for every query, cache state and
      workload, Holm-corrected within each workload x cache block.
  B10 Follow-up measurements (followup/results_followup/x_results.csv):
      L6 plan variants in one session (review point 2a; replaces the earlier
      A9 table) and the cold/warm logical reads of the columnstore and the
      covering index (review point 2e). For the L6 variants the re-run
      (test a_l6_v2) is used when present: the first 10 rounds in which all
      five variants had zero physical reads; its buffer-pool log is
      summarised in a9_bufferpool.csv.
"""

import argparse
from itertools import combinations
from pathlib import Path

import numpy as np
import pandas as pd
from scipy import stats

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "results_v2"
FU = ROOT / "followup" / "results_followup"
OUT = RES / "analysis"
OUT.mkdir(parents=True, exist_ok=True)

STRATS = ["heap", "ci", "nci", "cs"]
NAMES = {"heap": "Heap", "ci": "Clustered", "nci": "Non-clustered", "cs": "Columnstore"}
_ap = argparse.ArgumentParser()
_ap.add_argument("--margin", type=float, default=0.05,
                 help="practical-relevance margin for every metric (B2), e.g. 0.05 = 5%%")
ARGS = _ap.parse_args()

ALPHA = 0.05
MARGIN = ARGS.margin    # B2: one margin for all metrics
OLD_REL_TOL = 0.05      # original rule: 5% for storage and reads only (B8 baseline)


def load(name, folder=RES):
    return pd.read_csv(folder / name, encoding="utf-8-sig", na_values=["NULL"])


# ---------------------------------------------------------------------------
# Data
# ---------------------------------------------------------------------------
reads = pd.concat([load("tpcc_reads.csv"), load("tpch_reads.csv")])
dml = pd.concat([load("tpcc_dml.csv"), load("tpch_dml.csv")])
mixed = load("mixed_replicates.csv", FU)          # B6: five replicates per strategy
mixed = mixed[mixed.test.isin(["mixed5", "mixed5_dml"])].rename(columns={"round_no": "rep"})
mixed["test"] = mixed["test"].map({"mixed5": "mixed", "mixed5_dml": "mixed_dml"})
storage = load("storage.csv")
followup = load("x_results.csv", FU)               # B10


def kb(x):
    return float(str(x).replace("KB", "").strip())


storage["workload"] = storage["db"].str[:4].str.lower()
storage["strategy"] = storage["db"].str.split("_").str[1]
storage["data_kb"] = storage["data"].map(kb)
storage["index_kb"] = storage["index_size"].map(kb)
storage["total_mb"] = (storage["data_kb"] + storage["index_kb"]) / 1024


def gmean(x):
    x = np.asarray(x, float)
    return float(np.exp(np.mean(np.log(x))))


def iqr_mask(x):
    q1, q3 = np.percentile(x, [25, 75])
    lo, hi = q1 - 1.5 * (q3 - q1), q3 + 1.5 * (q3 - q1)
    return (x >= lo) & (x <= hi)


# ---------------------------------------------------------------------------
# Per-unit series: one value per strategy per round (or loop)
# ---------------------------------------------------------------------------
def read_latency_series(workload, cache):
    """B3: geometric mean over query types, per round and strategy."""
    d = reads[(reads.workload == workload) & (reads.cache == cache)]
    s = d.groupby(["strategy", "round_no"])["elapsed_ms"].apply(gmean)
    return {st: s[st].sort_index() for st in STRATS}


def read_io(workload, cache):
    """B4: total logical reads per workload (sum over query types), median over rounds."""
    d = reads[(reads.workload == workload) & (reads.cache == cache)]
    s = d.groupby(["strategy", "round_no"])["logical_reads"].sum()
    return {st: float(s[st].median()) for st in STRATS}


def dml_series(workload, test):
    d = dml[(dml.workload == workload) & (dml.test == test)]
    return {st: d[d.strategy == st].set_index("round_no")["ms_per_op"].sort_index()
            for st in STRATS}


def mixed_replicates():
    """B6: one row per strategy and replicate, each the median over loops 2-10."""
    m = mixed[mixed.loop_no >= 2]
    q = m[m.test == "mixed"]
    loop_lat = q.groupby(["strategy", "rep", "loop_no"])["elapsed_ms"].apply(gmean)
    loop_io = q.groupby(["strategy", "rep", "loop_no"])["logical_reads"].sum()
    d = m[m.test == "mixed_dml"]
    return pd.DataFrame({
        "gm_latency_ms": loop_lat.groupby(["strategy", "rep"]).median(),
        "q6_ms": q[q.query_name == "Q6"].groupby(["strategy", "rep"])["elapsed_ms"].median(),
        "q1_ms": q[q.query_name == "Q1"].groupby(["strategy", "rep"])["elapsed_ms"].median(),
        "dml_ms_per_op": d.groupby(["strategy", "rep"])["ms_per_op"].median(),
        "logical_reads_q6_q1": loop_io.groupby(["strategy", "rep"]).median(),
    })


def mixed_series():
    """B6: replicate-level series (unpaired, n = 5 per strategy)."""
    r = mixed_replicates()
    return ({st: r.loc[st, "gm_latency_ms"] for st in STRATS},
            {st: r.loc[st, "dml_ms_per_op"] for st in STRATS},
            {st: float(r.loc[st, "logical_reads_q6_q1"].median()) for st in STRATS})


def storage_of(workload):
    s = storage[storage.workload == workload].set_index("strategy")["total_mb"]
    return {st: float(s[st]) for st in STRATS}


# ---------------------------------------------------------------------------
# Pairwise comparison of two series
# ---------------------------------------------------------------------------
def compare(a, b, paired, remove_outliers=False):
    """Effect of a relative to b on the log scale (B5).

    Returns ratio (geometric mean of paired ratios, or ratio of geometric
    means if unpaired), its 95% t-based CI, the descriptive ratio of medians,
    the t-test p-value (paired or Welch) and the Wilcoxon / Mann-Whitney p.
    """
    a, b = a.copy(), b.copy()
    if remove_outliers:
        if paired:
            idx = a.index.intersection(b.index)
            a, b = a[idx], b[idx]
            keep = iqr_mask(a.values) & iqr_mask(b.values)
            a, b = a[keep], b[keep]
        else:
            a, b = a[iqr_mask(a.values)], b[iqr_mask(b.values)]
    if paired:
        idx = a.index.intersection(b.index)
        av, bv = a[idx].values.astype(float), b[idx].values.astype(float)
        d = np.log(av) - np.log(bv)
        n = len(d)
        est = d.mean()
        se = d.std(ddof=1) / np.sqrt(n)
        df = n - 1
        p_t = stats.ttest_rel(np.log(av), np.log(bv)).pvalue if se > 0 else (0.0 if est != 0 else 1.0)
        try:
            p_w = stats.wilcoxon(d).pvalue
        except ValueError:
            p_w = 1.0
    else:
        av, bv = a.values.astype(float), b.values.astype(float)
        la, lb = np.log(av), np.log(bv)
        est = la.mean() - lb.mean()
        va, vb = la.var(ddof=1) / len(la), lb.var(ddof=1) / len(lb)
        se = np.sqrt(va + vb)
        df = (va + vb) ** 2 / (va ** 2 / (len(la) - 1) + vb ** 2 / (len(lb) - 1)) if se > 0 else 1
        p_t = stats.ttest_ind(la, lb, equal_var=False).pvalue if se > 0 else (0.0 if est != 0 else 1.0)
        p_w = stats.mannwhitneyu(av, bv).pvalue
        n = min(len(la), len(lb))
    tcrit = stats.t.ppf(0.975, df)
    return dict(ratio=float(np.exp(est)),
                ci_lo=float(np.exp(est - tcrit * se)), ci_hi=float(np.exp(est + tcrit * se)),
                median_ratio=float(np.median(av) / np.median(bv)),
                p_t=float(p_t), p_w=float(p_w), n=int(n))


def decide(ratio, p_adj, margin):
    """B2: +1 if a better (lower), -1 if b better, 0 tie."""
    if not (p_adj < ALPHA and abs(np.log(ratio)) > np.log1p(margin)):
        return 0
    return 1 if ratio < 1 else -1


def holm(pvals):
    p = np.asarray(pvals, float)
    order = np.argsort(p)
    m = len(p)
    adj = np.empty(m)
    running = 0.0
    for k, i in enumerate(order):
        running = max(running, (m - k) * p[i])
        adj[i] = min(1.0, running)
    return adj


# ---------------------------------------------------------------------------
# Pareto front with ties (B1, B2)
# ---------------------------------------------------------------------------
def outcome_tested(series, paired, remove_outliers, margin, rows, front, metric):
    """For each pair, +1 if first better (lower), -1 if second better, 0 tie."""
    pairs = list(combinations(STRATS, 2))
    res = [compare(series[a], series[b], paired, remove_outliers) for a, b in pairs]
    adj = holm([r["p_t"] for r in res])
    out = {}
    for (a, b), r, pa in zip(pairs, res, adj):
        o = decide(r["ratio"], pa, margin)
        out[(a, b)] = o
        rows.append(dict(front=front, metric=metric, a=a, b=b, ratio_a_over_b=r["ratio"],
                         ci_lo=r["ci_lo"], ci_hi=r["ci_hi"], median_ratio=r["median_ratio"],
                         n=r["n"], p_ttest=r["p_t"], p_holm=pa, p_wilcoxon=r["p_w"],
                         margin=margin, outcome=["tie", f"{a} better", f"{b} better"][o]))
    return out


def outcome_threshold(values, margin, rows, front, metric):
    out = {}
    for a, b in combinations(STRATS, 2):
        va, vb = values[a], values[b]
        rel = max(va, vb) / min(va, vb) - 1
        o = 0 if rel <= margin else (1 if va < vb else -1)
        out[(a, b)] = o
        rows.append(dict(front=front, metric=metric, a=a, b=b, ratio_a_over_b=va / vb,
                         ci_lo=np.nan, ci_hi=np.nan, median_ratio=np.nan, n=np.nan,
                         p_ttest=np.nan, p_holm=np.nan, p_wilcoxon=np.nan,
                         margin=margin, outcome=["tie", f"{a} better", f"{b} better"][o]))
    return out


def front_from(outcomes):
    """outcomes: list of dicts (one per metric) of pair -> +1/-1/0."""
    def better_or_equal(x, y, o):  # is x >= y on this metric
        key, sign = ((x, y), 1) if (x, y) in o else ((y, x), -1)
        return o[key] * sign >= 0

    def strictly(x, y, o):
        key, sign = ((x, y), 1) if (x, y) in o else ((y, x), -1)
        return o[key] * sign > 0

    dominated = {}
    for y in STRATS:
        for x in STRATS:
            if x == y:
                continue
            if all(better_or_equal(x, y, o) for o in outcomes) and any(strictly(x, y, o) for o in outcomes):
                dominated.setdefault(y, []).append(x)
    return [s for s in STRATS if s not in dominated], dominated


# ---------------------------------------------------------------------------
# Build fronts for one variant
# ---------------------------------------------------------------------------
def build_fronts(remove_outliers=False, margin_test=MARGIN, margin_det=MARGIN, rows=None):
    """margin_test: margin for tested metrics (latency, DML);
    margin_det: margin for deterministic metrics (storage, reads)."""
    rows = [] if rows is None else rows
    fronts = {}
    defs = []
    for wl in ["tpcc", "tpch"]:
        dml_a, dml_b = dml_series(wl, "dml_a"), dml_series(wl, "dml_b")
        for cache in ["cold", "warm"]:
            defs.append((f"{wl}_{cache}",
                         [("latency", "test", read_latency_series(wl, cache), True),
                          ("dml_insert", "test", dml_a, True),
                          ("dml_keyaligned", "test", dml_b, True),
                          ("storage", "thr", storage_of(wl), None),
                          ("io", "thr", read_io(wl, cache), None)]))
    lat, mdml, mio = mixed_series()
    defs.append(("tpch_mixed",
                 [("latency", "test", lat, False),
                  ("dml_mixed", "test", mdml, False),
                  ("storage", "thr", storage_of("tpch"), None),
                  ("io", "thr", mio, None)]))

    for name, metrics in defs:
        outs = {}
        for metric, kind, data, paired in metrics:
            if kind == "test":
                outs[metric] = outcome_tested(data, paired, remove_outliers, margin_test, rows, name, metric)
            else:
                outs[metric] = outcome_threshold(data, margin_det, rows, name, metric)
        all_f, all_dom = front_from(list(outs.values()))
        noio_f, noio_dom = front_from([o for m, o in outs.items() if m != "io"])
        fronts[name] = dict(all=all_f, all_dom=all_dom, noio=noio_f, noio_dom=noio_dom)
    return fronts, rows


# ---------------------------------------------------------------------------
# Descriptive tables
# ---------------------------------------------------------------------------
def q25(x): return np.percentile(x, 25)
def q75(x): return np.percentile(x, 75)


per_query = (reads.groupby(["workload", "cache", "query_name", "strategy"])
             .agg(n=("elapsed_ms", "size"), median_ms=("elapsed_ms", "median"),
                  q1_ms=("elapsed_ms", q25), q3_ms=("elapsed_ms", q75),
                  mean_ms=("elapsed_ms", "mean"), median_cpu_ms=("cpu_ms", "median"),
                  logical_reads=("logical_reads", "median"),
                  max_physical_reads=("physical_reads", "max"))
             .reset_index())
per_query["cpu_per_elapsed"] = per_query.median_cpu_ms / per_query.median_ms
per_query.to_csv(OUT / "per_query_summary.csv", index=False)

dml_summary = (dml.groupby(["workload", "test", "strategy"])
               .agg(n=("ms_per_op", "size"), median_ms_per_op=("ms_per_op", "median"),
                    q1=("ms_per_op", q25), q3=("ms_per_op", q75),
                    op_count_min=("op_count", "min"), op_count_max=("op_count", "max"))
               .reset_index())
dml_summary.to_csv(OUT / "dml_summary.csv", index=False)

m2 = mixed[mixed.loop_no >= 2]
mixed_rep = mixed_replicates()
mixed_rep.reset_index().to_csv(OUT / "mixed_replicates_loops2_10.csv", index=False)
mixed_summary = (mixed_rep.groupby("strategy")
                 .agg(n_replicates=("gm_latency_ms", "size"),
                      q6_ms=("q6_ms", "median"), q1_ms=("q1_ms", "median"),
                      gm_latency_ms=("gm_latency_ms", "median"),
                      gm_latency_min=("gm_latency_ms", "min"), gm_latency_max=("gm_latency_ms", "max"),
                      dml_ms_per_op=("dml_ms_per_op", "median"),
                      dml_min=("dml_ms_per_op", "min"), dml_max=("dml_ms_per_op", "max"),
                      logical_reads_q6_q1=("logical_reads_q6_q1", "median"))
                 .reindex(STRATS).reset_index())
mixed_loop1 = mixed[mixed.loop_no == 1][["test", "strategy", "rep", "query_name", "elapsed_ms", "physical_reads"]]
mixed_summary.to_csv(OUT / "mixed_summary_loops2_10.csv", index=False)
mixed_loop1.to_csv(OUT / "mixed_loop1_warmup.csv", index=False)

storage[["workload", "strategy", "data_kb", "index_kb", "total_mb"]].to_csv(OUT / "storage_summary.csv", index=False)

# Latency (geometric mean) per front, with ratios vs heap
lat_rows = []
for wl in ["tpcc", "tpch"]:
    for cache in ["cold", "warm"]:
        s = read_latency_series(wl, cache)
        for st in STRATS:
            r = compare(s[st], s["heap"], True) if st != "heap" else dict(ratio=1, ci_lo=1, ci_hi=1)
            lat_rows.append(dict(front=f"{wl}_{cache}", strategy=st,
                                 gm_latency_median_ms=float(s[st].median()),
                                 ratio_vs_heap=r["ratio"], ci_lo=r["ci_lo"], ci_hi=r["ci_hi"],
                                 median_ratio_vs_heap=r.get("median_ratio", 1)))
lat_m, _, _ = mixed_series()
for st in STRATS:
    r = compare(lat_m[st], lat_m["heap"], False) if st != "heap" else dict(ratio=1, ci_lo=1, ci_hi=1)
    lat_rows.append(dict(front="tpch_mixed", strategy=st, gm_latency_median_ms=float(lat_m[st].median()),
                         ratio_vs_heap=r["ratio"], ci_lo=r["ci_lo"], ci_hi=r["ci_hi"],
                         median_ratio_vs_heap=r.get("median_ratio", 1)))
pd.DataFrame(lat_rows).to_csv(OUT / "latency_geomean_vs_heap.csv", index=False)

# ---------------------------------------------------------------------------
# Main fronts + pairwise table
# ---------------------------------------------------------------------------
main_fronts, pair_rows = build_fronts(False, MARGIN, MARGIN)
pd.DataFrame(pair_rows).to_csv(OUT / "pairwise_comparisons.csv", index=False)

front_rows = []
for f, v in main_fronts.items():
    for kind in ["all", "noio"]:
        front_rows.append(dict(front=f, metrics="all metrics" if kind == "all" else "without I/O",
                               pareto_front=", ".join(NAMES[s] for s in v[kind]),
                               dominated=", ".join(f"{NAMES[y]} by {'+'.join(NAMES[x] for x in xs)}"
                                                   for y, xs in v[kind + "_dom"].items()) or "none"))
pd.DataFrame(front_rows).to_csv(OUT / "pareto_fronts.csv", index=False)

# ---------------------------------------------------------------------------
# B8 sensitivity
# ---------------------------------------------------------------------------
RULES = {"significance only (original)": (0.0, OLD_REL_TOL),
         "5% margin": (0.05, 0.05),
         "10% margin": (0.10, 0.10)}
sens = []
for rule, (m_test, m_det) in RULES.items():
    for rem in [False, True]:
        f, _ = build_fronts(rem, m_test, m_det)
        for name, v in f.items():
            for kind in ["all", "noio"]:
                sens.append(dict(front=name, metrics=kind, rule=rule, outliers_removed=rem,
                                 pareto_front=", ".join(v[kind])))
sens = pd.DataFrame(sens)
stab = (sens.groupby(["front", "metrics"])["pareto_front"].nunique()
        .reset_index(name="distinct_fronts_across_6_variants"))
sens_wide = sens.pivot_table(index=["front", "metrics"], columns=["rule", "outliers_removed"],
                             values="pareto_front", aggfunc="first")
sens.to_csv(OUT / "sensitivity_fronts.csv", index=False)
stab.to_csv(OUT / "sensitivity_stability.csv", index=False)

# ---------------------------------------------------------------------------
# B9: per-query tests, Holm within each workload x cache block
# ---------------------------------------------------------------------------
pq_rows = []
for (wl, cache), dwc in reads.groupby(["workload", "cache"]):
    block = []
    for q in sorted(dwc.query_name.unique()):
        dq = dwc[dwc.query_name == q]
        ser = {st: dq[dq.strategy == st].set_index("round_no")["elapsed_ms"].sort_index() for st in STRATS}
        for a, b in combinations(STRATS, 2):
            r = compare(ser[a], ser[b], True)
            block.append(dict(workload=wl, cache=cache, query_name=q, a=a, b=b,
                              ratio_a_over_b=r["ratio"], ci_lo=r["ci_lo"], ci_hi=r["ci_hi"],
                              median_ratio=r["median_ratio"], p_ttest=r["p_t"], p_wilcoxon=r["p_w"]))
    adj = holm([x["p_ttest"] for x in block])
    for x, pa in zip(block, adj):
        x["p_holm"] = pa
        x["sig_holm"] = pa < ALPHA
        o = decide(x["ratio_a_over_b"], pa, MARGIN)
        x["outcome_with_margin"] = ["tie", f"{x['a']} better", f"{x['b']} better"][o]
    pq_rows += block
per_query_tests = pd.DataFrame(pq_rows)
per_query_tests.to_csv(OUT / "per_query_tests.csv", index=False)

# Check of the paper's Section 4.1 claim: indexed strategy faster than heap for every query
vs_heap = per_query_tests[per_query_tests.a == "heap"].copy()
vs_heap["indexed_sig_faster"] = vs_heap.sig_holm & (vs_heap.ratio_a_over_b > 1)
claim_check = (vs_heap.groupby(["workload", "cache", "b"])["indexed_sig_faster"]
               .agg(n_queries="size", n_sig_faster="sum").reset_index()
               .rename(columns={"b": "strategy"}))
claim_check.to_csv(OUT / "per_query_vs_heap_check.csv", index=False)

# ---------------------------------------------------------------------------
# B7: deletes in the mixed workload, Q1 mixed vs isolated
# ---------------------------------------------------------------------------
dels_per_strategy = 10   # per replicate: one DELETE per loop, 10 loops (design of usp_run_mixed)
ins_per_strategy = 40
b7 = []
for st in STRATS:
    q1_iso = reads[(reads.workload == "tpch") & (reads.cache == "warm") &
                   (reads.query_name == "Q1") & (reads.strategy == st)]["elapsed_ms"]
    q1_mix = mixed_rep.loc[st, "q1_ms"]          # one value per replicate
    b7.append(dict(strategy=st, rows_deleted_per_replicate=dels_per_strategy,
                   rows_inserted_per_replicate=ins_per_strategy,
                   q1_isolated_warm_median_ms=q1_iso.median(), q1_mixed_median_ms=q1_mix.median(),
                   mixed_over_isolated=q1_mix.median() / q1_iso.median(),
                   mixed_over_isolated_min=q1_mix.min() / q1_iso.median(),
                   mixed_over_isolated_max=q1_mix.max() / q1_iso.median(),
                   welch_p=stats.ttest_ind(np.log(q1_mix), np.log(q1_iso), equal_var=False).pvalue))
pd.DataFrame(b7).to_csv(OUT / "b7_mixed_vs_isolated_q1.csv", index=False)

# ---------------------------------------------------------------------------
# B10a: L6 plan variants, one session, 10 interleaved rounds (review point 2a)
# ---------------------------------------------------------------------------
# The re-run (test a_l6_v2, 06_a_l6_rerun.sql) replaces the first session (a_l6), in which the
# clustered variants had physical reads in some rounds. Only rounds in which all five variants
# had zero physical reads are used, the first 10 of them.
if (followup.test == "a_l6_v2").any():
    a_all = followup[followup.test == "a_l6_v2"]
    a_run = sorted(a_all.run_id.unique())[-1]          # the latest re-run session
    a_all = a_all[a_all.run_id == a_run]
    round_reads = a_all.groupby("round_no")["physical_reads"].sum()
    accepted = sorted(round_reads[round_reads == 0].index)[:10]
    a = a_all[a_all.round_no.isin(accepted)]
    A_SOURCE = f"a_l6_v2 ({a_run}), {len(accepted)} accepted of {round_reads.size} rounds"
else:
    a = followup[followup.test == "a_l6"]
    A_SOURCE = "a_l6 (first session, rounds with physical reads included)"
lat6 = a.pivot(index="round_no", columns="variant", values="elapsed_ms")
cpu6 = a.pivot(index="round_no", columns="variant", values="cpu_ms")
VARIANTS = ["heap_chosen", "ci_chosen", "heap_maxdop1", "ci_hashgroup", "ci_parallelpref"]
a_rows = []
for v in VARIANTS:
    r = compare(lat6[v], lat6["heap_chosen"], True) if v != "heap_chosen" else \
        dict(ratio=1.0, ci_lo=1.0, ci_hi=1.0, p_t=np.nan)
    sub = a[a.variant == v]
    a_rows.append(dict(variant=v, n=len(sub), median_ms=lat6[v].median(),
                       ratio_vs_heap_chosen=r["ratio"], ci_lo=r["ci_lo"], ci_hi=r["ci_hi"], p_ttest=r["p_t"],
                       dop_min=sub.dop.min(), dop_max=sub.dop.max(),
                       median_cpu_over_elapsed=(cpu6[v] / lat6[v]).median(),
                       median_logical_reads=sub.logical_reads.median(),
                       max_physical_reads=sub.physical_reads.max()))
a9_tab = pd.DataFrame(a_rows)
a9_tab.insert(0, "source", A_SOURCE)
a9_tab.to_csv(OUT / "a9_q18.csv", index=False)

bufferlog_file = FU / "x_bufferlog.csv"
if bufferlog_file.exists():
    blog = load("x_bufferlog.csv", FU)
    blog = blog[(blog.round_no > 0) & (blog.run_id == blog.run_id.max())]
    pd.DataFrame([dict(
        n_measurements=len(blog),
        min_heap_pages_in_buffer=blog.heap_pages_in_buffer.min(), heap_lineitem_pages=blog.heap_lineitem_pages.max(),
        min_ci_pages_in_buffer=blog.ci_pages_in_buffer.min(), ci_lineitem_pages=blog.ci_lineitem_pages.max(),
        min_available_physical_mb=blog.available_physical_mb.min(), min_committed_mb=blog.committed_mb.min(),
        committed_target_mb=blog.committed_target_mb.max())]).to_csv(OUT / "a9_bufferpool.csv", index=False)

# ---------------------------------------------------------------------------
# B10b: cold vs warm logical reads, columnstore and covering index (review point 2e)
# ---------------------------------------------------------------------------
e = followup[followup.test == "e_reads"]
e_tab = (e.pivot_table(index=["db_name", "query_name", "round_no"], columns="cache", values="logical_reads")
          .assign(cold_over_warm=lambda x: x.cold / x.warm)
          .groupby(["db_name", "query_name"])
          .agg(cold=("cold", "median"), warm=("warm", "median"),
               ratio_min=("cold_over_warm", "min"), ratio_max=("cold_over_warm", "max"))
          .reset_index())
e_tab.to_csv(OUT / "e_columnstore_reads_cold_warm.csv", index=False)

# ---------------------------------------------------------------------------
# Console report
# ---------------------------------------------------------------------------
pd.set_option("display.width", 200)
print(f"=== Pareto fronts (margin {MARGIN:.0%} on every metric, no outlier removal) ===")
print(pd.DataFrame(front_rows).to_string(index=False))
print("\n=== Sensitivity: fronts per tie rule x outlier removal ===")
print(sens_wide.to_string())
print(stab.to_string(index=False))
print("\n=== Per-query check: indexed strategy significantly faster than heap (Holm) ===")
print(claim_check.to_string(index=False))
print("\n=== Geometric-mean latency vs heap ===")
print(pd.DataFrame(lat_rows).round(3).to_string(index=False))
print("\n=== Storage ===")
print(storage[["workload", "strategy", "data_kb", "index_kb", "total_mb"]].round(1).to_string(index=False))
print("\n=== DML ===")
print(dml_summary.round(4).to_string(index=False))
print("\n=== B7 ===")
print(pd.DataFrame(b7).round(3).to_string(index=False))
print("\n=== Mixed workload, per replicate (loops 2-10) ===")
print(mixed_rep.round(3).to_string())
print(f"\n=== L6 plan variants (B10a; source: {A_SOURCE}) ===")
print(a9_tab.round(3).to_string(index=False))
print("\n=== Cold vs warm logical reads (B10b) ===")
print(e_tab.round(2).to_string(index=False))

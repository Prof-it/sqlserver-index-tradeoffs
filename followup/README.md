# Follow-up measurements (review, November 2026)

Scripts and results of the additional measurements requested in the review. They
ran on 29 November 2026 on the same machine and with the same server settings as
the original experiment (`results_v2/`), and reuse the objects of
`Benchmark_Driver.sql`: the query texts in `dbo.queries`, the mixed-workload keys
in `dbo.mixed_keys`, and the procedures `usp_restore`, `usp_cold_reset`,
`usp_measure` and `usp_measure_dml`.

| Step | Script | Review point | Runtime |
|---|---|---|---|
| 00 | `00_setup.sql` | tables, helper procedures; checks the `<db>_clean.bak` backups and the driver objects | seconds |
| 01 | `01_restore_all.sql` | restores all eight strategy databases from their per-strategy backups | ~3 min |
| 02 | `02_e_columnstore_reads.sql` | (e) logical vs. LOB reads of the columnstore, cold and warm | ~12 min |
| 03 | `03_a_l6_controls.sql` | (a) L6: five plan variants, interleaved, 10 rounds, plus actual plans | ~2 min |
| 04 | `04_b_dml_plans.sql` | (b) actual plans of INSERT, UPDATE and DELETE of the key-aligned batch | ~2 min |
| 05 | `05_c_mixed_replicates.sql` | (c) mixed workload, 5 replicates per strategy from fresh restores, random order | ~28 min |
| 06 | `06_a_l6_rerun.sql` | (a) re-run of the L6 session with a buffer-pool log; only rounds with zero physical reads count (December 2026) | ~5-10 min |
| export | `export_results.ps1` | CSV files and `.sqlplan` files | seconds |

Review point (d), the log flush at commit, is not measured: Section 3.3 of the
paper states that DML cost excludes it.

## Running

Requirements: SQL Server with the `BenchResults` database and the objects of
`Benchmark_Driver.sql`, the eight `<db>_clean.bak` backups in the instance's
default backup folder, and `sqlcmd` / `bcp` (ODBC Driver 18). No file paths need
to be set.

```powershell
Set-ExecutionPolicy -Scope Process Bypass    # this window only
.\run_all.ps1 -Server "."                    # all steps
.\run_all.ps1 -Steps "05","export"           # selected steps
```

`-Server` is the SQL Server instance (`.` = default instance on this machine);
`-OutDir` sets the output folder (default `.\results_followup`). Every step writes
a log file there. `sqlcmd` is called with `-C` (trust the local server's
self-signed certificate, needed with ODBC Driver 18) and `-I` (QUOTED_IDENTIFIER
ON, as in SSMS).

## Where the results are

| File | Content |
|---|---|
| `results_followup/x_results.csv` | tests e (`e_reads`), a (`a_l6`, re-run `a_l6_v2`) and b (`b_dml`), one row per measurement; `*_compile`, `*_warmup` and `*_plan` rows are unrecorded preparation runs |
| `results_followup/x_order.csv` | the random orders of tests a, a re-run and c |
| `results_followup/x_bufferlog.csv` | re-run of test a: pages of each copy in the buffer pool and the memory state before every measurement |
| `results_followup/mixed_replicates.csv` | test c, rows of `dbo.results` with `test = 'mixed5'` (L4, L1) or `'mixed5_dml'`; `round_no` = replicate, `position` = place in the run order |
| `results_followup/mixed_keys.csv` | the 30 UPDATE keys of the mixed workload (unchanged from the original run) |
| `results_followup/x_plan_operators.csv` | one row per operator of the plans of tests a and b |
| `results_followup/plans/*.sqlplan` | the actual plans of tests a and b (open in SSMS) |
| `results_followup/02_e_columnstore_reads.log` | the `SET STATISTICS IO` output of test e, each execution marked `E|db|query|cache|round` and followed by `E|qs_logical_reads=…` |

## Method notes

Timing uses `sys.dm_exec_query_stats`, as in the original driver. In tests e, a
and b every measured batch carries a unique comment tag, and CPU time, elapsed
time and reads are the difference of the statement statistics before and after
the batch; the `executions` column (1 per query) serves as a check. Test c uses
the driver's own `usp_measure` and `usp_measure_dml`.

Actual plans are taken from `sys.dm_exec_query_plan_stats`. The database option
`LAST_QUERY_PLAN_STATS` is switched on only for the plan passes and off again
afterwards, so it does not affect any timing.

## Note on test c

The first two attempts of test c (rows with `test = 'mixed_rep'` /
`'mixed_rep_dml'` in `dbo.results`, not exported) gave invalid DML timings: the
DML batches run from `BenchResults`, so their cached plans survived each restore,
and in later replicates the statements recompiled against the restored copy and
reset the statistics that `usp_measure_dml` takes the difference of (zero or
negative values). The final script clears the plan cache once at the start of
every replicate, so each loop's batch starts fresh, as in the original single run.
Only the rows of that final run (`mixed5`, `mixed5_dml`) are used. In it, every
DML measurement executed exactly 8 statements.

## Note on test a

In the first L6 session (`a_l6`, 29 November) the three clustered variants had
physical reads in some warm rounds (up to 6,119 pages per run): the laptop left
SQL Server less memory than its 6 GB limit, so the clustered copy was partly
evicted. `06_a_l6_rerun.sql` repeats the session (test `a_l6_v2`), logs the pages
of each copy in the buffer pool and the free memory before every measurement
(`x_bufferlog.csv`), and runs rounds until 10 rounds have zero physical reads in
all five variants.

- 30 November: SQL Server's target memory stayed at 2.6-3.2 GB; 10 of 28 rounds
  met the rule, and all variants slowed down in several rounds. Not used.
- 1 December: two sessions, started at 22:48 and 23:03, after closing other
  programs and with a check that at least 2 GB of memory were free. In both,
  all 10 rounds met the rule and both copies stayed completely in the buffer
  pool. We no longer know why the session was started a second time; nothing
  in the first one was wrong.

| Session (1 December) | ci chosen | ci HASH GROUP | ci parallel preference | heap MAXDOP 1 |
|---|---|---|---|---|
| 22:48 | 1.45 | 0.90 | 0.94 | 2.13 |
| 23:03 (paper, Table 5) | 1.42 | 0.88 | 0.89 | 2.07 |

Ratios are GMs of the paired per-round ratios to the heap's chosen plan. Both
sessions lead to the same conclusion: with the serial plan the optimiser
chooses, the clustered index is 42-45% slower than the heap; with a parallel
plan it is 6-12% faster.

`analysis.py` uses the latest session (each has its own `run_id`). This rule was
written on 30 November, before either session of 1 December was run, so that the
re-run would replace the invalid session of that day. All sessions stay in
`x_results.csv`.

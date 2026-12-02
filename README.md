# Index Strategy Trade-offs in SQL Server

Benchmark scripts, raw measurements and analysis code for the manuscript

> A. Agyapong, T. Lu: *Index Strategy Trade-Offs in SQL Server: A Multi-Metric
> Pareto Comparison on Workloads Derived From TPC-C and TPC-H* (manuscript in
> preparation).

The study compares four index strategies on Microsoft SQL Server 2025: a heap,
a clustered B+ tree, a covering non-clustered B+ tree and a non-clustered
columnstore index. It measures them on query latency (cold and warm cache), DML
cost, storage and logical reads. It then computes Pareto fronts over these
metrics, with an explicit rule for when two strategies count as tied.

The work is based on Aaron Agyapong's bachelor thesis at IU International
University of Applied Sciences, supervised by Dr. Tianxiang Lu. The experiments
were re-run and the analysis revised for the article.

## Repository layout

| Path | Content |
|---|---|
| `Experiment_Queries.sql` | One-time setup and manual steps: server configuration, data preparation, one database copy per strategy, index builds, statistics, backups, query definitions, execution plans (A8) and the Q18 `MAXDOP 1` control (A9) |
| `Benchmark_Driver.sql` | Automated measurement: results database, randomised run order, query texts, measuring procedures and the drivers for reads, DML batches and the mixed workload |
| `followup/` | Follow-up measurements requested in the review (29 November 2026): L6 plan variants, actual plans of the key-aligned DML statements, columnstore read counts, and the mixed workload with five replicates. Scripts, a runner (`run_all.ps1`) and their results in `followup/results_followup/`; see `followup/README.md` |
| `analysis/analysis.py` | Statistics and Pareto analysis; reads `results_v2/*.csv` and `followup/results_followup/*.csv`, writes `results_v2/analysis/` |
| `analysis/figure1.py` | Figure 1 of the paper (radar charts), from the tables written by `analysis.py` |
| `results_v2/*.csv` | Raw results of the main runs, one row per measurement (see *Data*) |
| `results_v2/plans/` | Saved actual execution plans (`.sqlplan`, open in SSMS) |
| `results_v2/environment.md`, `environment.csv` | Test environment |
| `results_v2/analysis/` | Analysis outputs (generated) |
| `LICENSE`, `LICENSE-DATA` | Licences of the code and the data |

## Test environment

| Setting | Value |
|---|---|
| Machine | HP EliteBook 840 G3 laptop, Intel Core i5-6300U (2 cores / 4 threads), 8 GB RAM, SSD, Windows 10 Pro 22H2, High performance power plan |
| SQL Server | 2025 (17.0.1000.7) Standard Developer edition, compatibility level 170, FULL recovery |
| Server settings | max server memory 6,144 MB; MAXDOP 4; cost threshold for parallelism 5 |
| Data | HammerDB 5.0: TPROC-C with 10 warehouses (`orders`: 300,000 rows); TPROC-H at scale factor 1 (`lineitem`: 5,999,067 rows) |

Standard edition limits batch mode to columnstore indexes and to a degree of
parallelism of 2. Results on Enterprise edition, or on other hardware, can
differ.

## Reproducing the measurements

The scripts were written for a single SQL Server instance with the default
instance name. No file paths have to be edited:

- the strategy copies are restored into the instance's default data folder
  (`SERVERPROPERTY('InstanceDefaultDataPath')`);
- all backups are written to and read from the instance's default backup folder
  (file names without a path, e.g. `TPCH_ci_clean.bak`).

1. **Server configuration.** Set `max server memory` to 6,144 MB (block A4 at
   the top of `Experiment_Queries.sql`). MAXDOP 4 and cost threshold 5 were the
   existing values on the test machine.
2. **Data generation.** Create `ThesisDB_TPCC` and `ThesisDB_TPCH`. Load them
   with HammerDB 5.0: TPROC-C with 10 warehouses, TPROC-H at scale
   factor 1.
3. **Strategy copies (Part 1, TPC-C).** Run the one-time setup in
   `Experiment_Queries.sql` in order:
   - create `orders_test` and rebuild its heap;
   - take a clean backup and restore it to `TPCC_heap`, `TPCC_ci`, `TPCC_nci` and `TPCC_cs`;
   - build each copy's index;
   - back up each copy to `TPCC_<strategy>_clean.bak`.
4. **Strategy copies (Part 2, TPC-H).** Same as step 3 for `lineitem`, with two
   additions:
   - disable the foreign keys on `lineitem` before the clean backup;
   - run `UPDATE STATISTICS … WITH FULLSCAN` on every copy before the per-strategy backups (`TPCH_<strategy>_clean.bak`).

   Every timed DML run restores its copy from these backups.
5. **Driver objects.** Run Steps 1, 2, 2b and 4a of `Benchmark_Driver.sql`
   once. They are commented out to prevent accidental re-runs. They create the
   `BenchResults` database, the saved run order, the query texts, the DML
   batches and the measuring procedures.
6. **Measurements (main runs).**

   ```sql
   USE BenchResults;
   EXEC dbo.usp_run_reads @workload = 'tpcc', @warmups = 1;
   EXEC dbo.usp_run_reads @workload = 'tpch', @warmups = 3;
   EXEC dbo.usp_run_dml   @workload = 'tpcc';
   EXEC dbo.usp_run_dml   @workload = 'tpch';
   ```

   Then run the storage query at the end of `Benchmark_Driver.sql`. Run the
   manual steps A8 (actual plans of Q3 and Q18) and A10 (environment) from
   `Experiment_Queries.sql`.
7. **Follow-up measurements.** These replace the single mixed-workload run
   (`usp_run_mixed`) and the A9 control. In PowerShell, in `followup/`:

   ```powershell
   Set-ExecutionPolicy -Scope Process Bypass
   .\run_all.ps1 -Server "."
   ```

   This takes about 50 minutes. It writes CSV files, logs and plans to
   `followup/results_followup/`; see `followup/README.md`.
8. **Export of the main runs.** The CSV files in `results_v2/` were saved from
   SQL Server Management Studio. With *Tools → Options → Query Results → SQL
   Server → Results to Grid → Include column headers when copying or saving the
   results* switched on, run the query of each file, right-click the results
   grid and choose *Save Results As…* (CSV). SSMS writes UTF-8 with a byte order
   mark and missing values as `NULL`; `analysis.py` reads exactly this format.

   | File | Query |
   |---|---|
   | `tpcc_reads.csv`, `tpch_reads.csv` | `SELECT * FROM dbo.results WHERE workload = 'tpcc'` (or `'tpch'`) `AND test = 'read' ORDER BY id;` |
   | `tpcc_dml.csv`, `tpch_dml.csv` | `… WHERE workload = 'tpcc'` (or `'tpch'`) `AND test IN ('dml_a', 'dml_b') ORDER BY id;` |
   | `tpch_mixed.csv` | `… WHERE test IN ('mixed', 'mixed_dml') ORDER BY id;` (original single run, no longer analysed) |
   | `a9_q18_maxdop1.csv` | `… WHERE test = 'a9' ORDER BY id;` (no longer analysed) |
   | `run_order_tpcc.csv`, `run_order_tpch.csv` | `SELECT * FROM dbo.run_order WHERE workload = 'tpcc'` (or `'tpch'`) `ORDER BY round_no, position;` |
   | `storage.csv` | the storage query at the end of `Benchmark_Driver.sql` |
   | `environment.csv` | block A10 of `Experiment_Queries.sql` |

   The follow-up results are exported automatically by
   `followup/export_results.ps1`.
9. **Analysis.**

   ```bash
   pip install pandas numpy scipy matplotlib
   python analysis/analysis.py
   python analysis/figure1.py
   ```

   This was tested with Python 3.13, pandas 3.0, NumPy 2.4, SciPy 1.18 and
   matplotlib 3.11 (`analysis.py` also with pandas 2.3, NumPy 2.2 and SciPy
   1.15). The tables, Pareto fronts and Figure 1 are written to
   `results_v2/analysis/`.

## Measurement notes

- Elapsed time, CPU time and logical and physical reads come from
  `sys.dm_exec_query_stats` (microsecond resolution). `SYSDATETIME()` advanced
  only in steps of about 15.6 ms on the test machine.
- Every query is run once unrecorded before measurement, so compilation is
  excluded. Cold runs follow `CHECKPOINT`, `DBCC DROPCLEANBUFFERS` and a
  10-second wait. All warm runs of the main measurements had zero physical
  reads, except a tempdb sort spill in Q3.
- DML cost is the summed elapsed time of the INSERT/UPDATE/DELETE statements of
  a batch divided by their execution count (1,000 per batch). Each statement
  autocommits, and the statistics record the statement's execution only, so
  the log flush at commit is not included.
- Columnstore logical reads are LOB (segment) reads, which
  `sys.dm_exec_query_stats` includes in its logical reads. From a cold cache
  they are 2.3–3.3 times the warm counts and exceed the size of the index;
  rowstore counts are the same cold and warm (`followup/`, test e). They are
  not directly comparable with rowstore pages, so every Pareto front is also
  computed without the I/O axis.
- The mixed workload is analysed from five replicates per strategy, each from a
  freshly restored copy in random order; the replicate (median of loops 2–10)
  is the unit of analysis.

## Data

Each `*_reads.csv`, `*_dml.csv`, `tpch_mixed.csv` and
`followup/results_followup/mixed_replicates.csv` row is one measurement:

| Column | Meaning |
|---|---|
| `workload` | `tpcc` or `tpch` |
| `test` | `read`, `dml_a` (insert-only), `dml_b` (key-aligned), `mixed`, `mixed_dml`, `a9`; follow-up: `mixed5`, `mixed5_dml` |
| `round_no`, `position` | Round (1–10) and position in the randomised order (`run_order_*.csv`); follow-up mixed workload: replicate (1–5) and position in its random order |
| `strategy` | `heap`, `ci` (clustered), `nci` (covering non-clustered), `cs` (non-clustered columnstore) |
| `query_name`, `cache`, `loop_no` | Query, `cold`/`warm`, loop of the mixed workload |
| `cpu_ms`, `elapsed_ms` | CPU and elapsed time (ms) |
| `logical_reads`, `physical_reads`, `physical_reads_req` | Page reads from the query statistics; `physical_reads_req` is an independent count from `sys.dm_exec_requests` |
| `ms_per_op`, `op_count` | DML: elapsed time per statement and number of statements |

The other follow-up files are described in `followup/README.md`.

## TPC fair use

The workloads are derived from the TPC-C and TPC-H specifications. They are
not TPC benchmark runs, and the results are not comparable with published TPC
results. The paper names the six `lineitem` queries L1–L6; the scripts and
data keep the names of the TPC-H queries they are derived from:

| Paper | Scripts and data | Relation to TPC-H |
|---|---|---|
| L1 | `Q1` | follows the specification's query text |
| L2 | `Q3` | single-table query on `lineitem`, derived from Q3 |
| L3 | `Q5` | single-table query on `lineitem`, derived from Q5 |
| L4 | `Q6` | follows the specification's query text |
| L5 | `Q14` | single-table query on `lineitem`, derived from Q14 |
| L6 | `Q18` | single-table query on `lineitem`, derived from Q18 |

The orders-table query called `point_lookup` in the scripts returns 3,000 rows
and is called a key-prefix range query in the paper. TPC-C and TPC-H are
trademarks of the Transaction Processing Performance Council.

## Licence

- **Code** (the `*.sql` and `*.ps1` scripts, including `followup/`, and `analysis/`): MIT licence, see [`LICENSE`](LICENSE).
- **Data** (everything under `results_v2/` and `followup/results_followup/`): Creative Commons Attribution 4.0 International, see [`LICENSE-DATA`](LICENSE-DATA).

Copyright © 2026 Aaron Agyapong and Dr. Tianxiang Lu.

## Citation

If you use the code or data, please cite the article (reference to follow on
publication) and the archived release of this repository (Zenodo DOI to follow).

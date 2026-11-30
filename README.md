# Index Strategy Trade-offs in SQL Server

Benchmark scripts, raw measurements and analysis code for the manuscript

> A. Agyapong, T. Lu: *Index Strategy Trade-offs in SQL Server: A Multi-Metric
> Pareto Comparison on TPC-C and TPC-H Data* (manuscript in preparation).

The study compares four index strategies on Microsoft SQL Server 2025: a heap,
a clustered B+ tree, a covering non-clustered B+ tree and a non-clustered
columnstore index. It measures them on query latency (cold and warm cache), DML
cost, storage and logical reads. It then computes Pareto fronts over these
metrics, with an explicit rule for when two strategies count as tied.

The work is based on Aaron Agyapong's bachelor thesis at IU International
University of Applied Sciences, supervised by Tianxiang Lu. The experiments
were re-run and the analysis revised for the article.

## Repository layout

| Path | Content |
|---|---|
| `Experiment_Queries.sql` | One-time setup and manual steps: server configuration, data preparation, one database copy per strategy, index builds, statistics, backups, query definitions, execution plans (A8) and the Q18 `MAXDOP 1` control (A9) |
| `Benchmark_Driver.sql` | Automated measurement: results database, randomised run order, query texts, measuring procedures and the drivers for reads, DML batches and the mixed workload |
| `analysis/analysis.py` | Statistics and Pareto analysis; reads `results_v2/*.csv`, writes `results_v2/analysis/` |
| `results_v2/*.csv` | Raw results, one row per measurement (see *Data*) |
| `results_v2/plans/` | Saved actual execution plans (`.sqlplan`, open in SSMS) |
| `results_v2/environment.md`, `environment.csv` | Test environment |
| `results_v2/analysis/` | Analysis outputs (generated) |

## Test environment

| Setting | Value |
|---|---|
| Machine | HP EliteBook 840 G3 laptop, Intel Core i5-6300U (2 cores / 4 threads), 8 GB RAM, SSD, Windows 10 Pro 22H2, High performance power plan |
| SQL Server | 2025 (17.0.1000.7) Standard Developer edition, compatibility level 170, FULL recovery |
| Server settings | max server memory 6,144 MB; MAXDOP 4; cost threshold for parallelism 5 |
| Data | HammerDB: TPROC-C with 10 warehouses (`orders`: 300,000 rows); TPROC-H at scale factor 1 (`lineitem`: 5,999,067 rows) |

Standard edition limits batch mode to columnstore indexes and to a degree of
parallelism of 2. Results on Enterprise edition, or on other hardware, can
differ.

## Reproducing the measurements

The scripts were written for a single SQL Server instance with the default
instance name. Several paths are hard-coded:

- the `RESTORE … WITH MOVE` targets (`C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\`);
- the backup files, which are written to the instance's default backup directory.

Adjust these for your installation.

1. **Server configuration.** Set `max server memory` to 6,144 MB (block A4 at
   the top of `Experiment_Queries.sql`). MAXDOP 4 and cost threshold 5 were the
   existing values on the test machine.
2. **Data generation.** Create `ThesisDB_TPCC` and `ThesisDB_TPCH`. Load them
   with HammerDB: TPROC-C with 10 warehouses, TPROC-H at scale factor 1.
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
6. **Measurements.**

   ```sql
   USE BenchResults;
   EXEC dbo.usp_run_reads @workload = 'tpcc', @warmups = 1;
   EXEC dbo.usp_run_reads @workload = 'tpch', @warmups = 3;
   EXEC dbo.usp_run_dml   @workload = 'tpcc';
   EXEC dbo.usp_run_dml   @workload = 'tpch';
   EXEC dbo.usp_run_mixed @order_round = 1, @loops = 10;
   ```

   Then run the storage query at the end of `Benchmark_Driver.sql`. Run the
   manual steps A8 (actual plans of Q3 and Q18), A9 (Q18 with
   `OPTION (MAXDOP 1)`) and A10 (environment) from `Experiment_Queries.sql`.
7. **Export.** Save the rows of `BenchResults.dbo.results` to the CSV files in
   `results_v2/`, split by workload and test. Each file needs a header row, and
   missing values are written as `NULL`.
8. **Analysis.**

   ```bash
   pip install pandas numpy scipy
   python analysis/analysis.py
   ```

   This was tested with Python 3, pandas 2.3, NumPy 2.2 and SciPy 1.15. The
   tables and Pareto fronts are written to `results_v2/analysis/`.

## Measurement notes

- Elapsed time, CPU time and logical and physical reads come from
  `sys.dm_exec_query_stats` (microsecond resolution). `SYSDATETIME()` advanced
  only in steps of about 15.6 ms on the test machine.
- Every query is run once unrecorded before measurement, so compilation is
  excluded. Cold runs follow `CHECKPOINT`, `DBCC DROPCLEANBUFFERS` and a
  10-second wait. All warm runs had zero physical reads, except a tempdb sort
  spill in Q3.
- DML cost is the summed elapsed time of the INSERT/UPDATE/DELETE statements of
  a batch divided by their execution count (1,000 per batch). Each statement
  autocommits.
- Columnstore logical reads count compressed segment pages and are not directly
  comparable with rowstore pages.

## Data

Each `*_reads.csv`, `*_dml.csv` and `tpch_mixed.csv` row is one measurement:

| Column | Meaning |
|---|---|
| `workload` | `tpcc` or `tpch` |
| `test` | `read`, `dml_a` (insert-only), `dml_b` (key-aligned), `mixed`, `mixed_dml`, `a9` |
| `round_no`, `position` | Round (1–10) and position in the randomised order (`run_order_*.csv`) |
| `strategy` | `heap`, `ci` (clustered), `nci` (covering non-clustered), `cs` (non-clustered columnstore) |
| `query_name`, `cache`, `loop_no` | Query, `cold`/`warm`, loop of the mixed workload |
| `cpu_ms`, `elapsed_ms` | CPU and elapsed time (ms) |
| `logical_reads`, `physical_reads`, `physical_reads_req` | Page reads from the query statistics; `physical_reads_req` is an independent count from `sys.dm_exec_requests` |
| `ms_per_op`, `op_count` | DML: elapsed time per statement and number of statements |

## TPC fair use

The workloads are derived from the TPC-C and TPC-H specifications. They are
not TPC benchmark runs, and the results are not comparable with published TPC
results. Query names such as Q3 or Q18 identify single-table queries on
`lineitem` derived from the TPC-H queries of the same number. Only Q1 and Q6
follow the specification's query text. TPC-C and TPC-H are trademarks of the
Transaction Processing Performance Council.

## Licence

- **Code** (the `*.sql` scripts and `analysis/`): MIT licence, see [`LICENSE`](LICENSE).
- **Data** (everything under `results_v2/`): Creative Commons Attribution 4.0 International, see [`LICENSE-DATA`](LICENSE-DATA).

Copyright © 2026 Aaron Agyapong and Tianxiang Lu.

## Citation

If you use the code or data, please cite the article (reference to follow on
publication) and the archived release of this repository (Zenodo DOI to follow).

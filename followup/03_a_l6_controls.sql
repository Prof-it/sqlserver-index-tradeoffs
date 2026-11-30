/* =====================================================================
   03_a_l6_controls.sql  -  review point 2a
   ---------------------------------------------------------------------
   L6 (derived from TPC-H Q18), warm cache, all five variants in one
   session, interleaved in a random order per round, 10 rounds:

     v1 heap_chosen        heap, plan as chosen (parallel)
     v2 ci_chosen          clustered, plan as chosen (serial Stream Aggregate)
     v3 heap_maxdop1       heap, OPTION (MAXDOP 1)
     v4 ci_hashgroup       clustered, OPTION (HASH GROUP)
     v5 ci_parallelpref    clustered, OPTION (USE HINT('ENABLE_PARALLEL_PLAN_PREFERENCE'))

   The query text is L6 exactly as in dbo.queries (Benchmark_Driver.sql).
   The random order of every round is saved in dbo.x_order.
   Afterwards, a separate pass switches LAST_QUERY_PLAN_STATS on, runs each
   variant once more and stores its actual plan in dbo.x_plans (DOP,
   estimated available DOP, cost, NonParallelPlanReason, operators); the
   switch is off again before the script ends. The timed rounds run
   without it.
   Runtime: about 5 minutes.
   ===================================================================== */
USE BenchResults;
SET NOCOUNT ON;

DECLARE @run_id varchar(40) = 'a_' + CONVERT(varchar(19), SYSDATETIME(), 126);
DECLARE @rounds int = 10;

/* L6 = query 'Q18' in dbo.queries, unchanged; the hint goes before its final semicolon */
DECLARE @l6 nvarchar(max);
SELECT @l6 = sql_text FROM dbo.queries WHERE workload = 'tpch' AND query_name = 'Q18';
SET @l6 = RTRIM(REPLACE(REPLACE(@l6, NCHAR(13), N' '), NCHAR(10), N' '));
IF RIGHT(@l6, 1) = N';' SET @l6 = LEFT(@l6, LEN(@l6) - 1);
SET @l6 = N'/*#TAG#*/' + @l6;

DECLARE @v TABLE (v int PRIMARY KEY, db sysname, strategy varchar(10), variant varchar(40), hint nvarchar(200));
INSERT @v VALUES
    (1, 'TPCH_heap', 'heap', 'heap_chosen',     N''),
    (2, 'TPCH_ci',   'ci',   'ci_chosen',       N''),
    (3, 'TPCH_heap', 'heap', 'heap_maxdop1',    N' OPTION (MAXDOP 1)'),
    (4, 'TPCH_ci',   'ci',   'ci_hashgroup',    N' OPTION (HASH GROUP)'),
    (5, 'TPCH_ci',   'ci',   'ci_parallelpref', N' OPTION (USE HINT(''ENABLE_PARALLEL_PLAN_PREFERENCE''))');

DECLARE @i int, @r int, @pos int, @db sysname, @st varchar(10), @var varchar(40),
        @sql nvarchar(max), @tag nvarchar(200);

/* warm-up: compile every variant and load both tables into the buffer pool (2 runs each) */
SET @r = 1;
WHILE @r <= 2
BEGIN
    SET @i = 1;
    WHILE @i <= 5
    BEGIN
        SELECT @db = db, @st = strategy, @var = variant, @sql = @l6 + hint + N';' FROM @v WHERE v = @i;
        SET @tag = N'xA' + @var;
        EXEC dbo.x_measure @run_id, @db, @sql, @tag, 'a_warmup', @st, @variant = @var, @query = 'L6',
             @cache = 'warm', @round = @r;
        SET @i += 1;
    END;
    SET @r += 1;
END;

/* timed rounds */
SET @r = 1;
WHILE @r <= @rounds
BEGIN
    DECLARE @ord TABLE (position int, v int);
    DELETE @ord;
    INSERT @ord (position, v)
    SELECT ROW_NUMBER() OVER (ORDER BY NEWID()), v FROM @v;
    INSERT dbo.x_order (run_id, test, round_no, position, item)
    SELECT @run_id, 'a_l6', @r, o.position, x.variant FROM @ord AS o JOIN @v AS x ON x.v = o.v;

    SET @pos = 1;
    WHILE @pos <= 5
    BEGIN
        SELECT @db = x.db, @st = x.strategy, @var = x.variant, @sql = @l6 + x.hint + N';'
        FROM @ord AS o JOIN @v AS x ON x.v = o.v
        WHERE o.position = @pos;
        SET @tag = N'xA' + @var;
        EXEC dbo.x_measure @run_id, @db, @sql, @tag, 'a_l6', @st, @variant = @var, @query = 'L6',
             @cache = 'warm', @round = @r, @position = @pos;
        SET @pos += 1;
    END;
    SET @r += 1;
END;

/* plan pass: last actual plan of every variant */
EXEC dbo.x_plan_stats N'TPCH_heap', 1;
EXEC dbo.x_plan_stats N'TPCH_ci', 1;
SET @i = 1;
WHILE @i <= 5
BEGIN
    SELECT @db = db, @st = strategy, @var = variant, @sql = @l6 + hint + N';' FROM @v WHERE v = @i;
    SET @tag = N'xA' + @var + N'P';    -- separate tag so the timed statistics stay apart
    EXEC dbo.x_measure @run_id, @db, @sql, @tag, 'a_plan', @st, @variant = @var, @query = 'L6', @cache = 'warm';
    EXEC dbo.x_capture_plan @run_id, @tag, 'a_plan', @db, @st, @var, 'L6';
    SET @i += 1;
END;
EXEC dbo.x_plan_stats N'TPCH_heap', 0;
EXEC dbo.x_plan_stats N'TPCH_ci', 0;

/* summary of the timed rounds */
SELECT DISTINCT variant,
       COUNT(*) OVER (PARTITION BY variant)                                                    AS n,
       PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY elapsed_ms) OVER (PARTITION BY variant)     AS median_elapsed_ms,
       PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY cpu_ms / NULLIF(elapsed_ms, 0))
                                                         OVER (PARTITION BY variant)           AS median_cpu_over_elapsed,
       MIN(dop) OVER (PARTITION BY variant)                                                    AS min_dop,
       MAX(dop) OVER (PARTITION BY variant)                                                    AS max_dop,
       MAX(logical_reads) OVER (PARTITION BY variant)                                          AS logical_reads,
       MAX(executions) OVER (PARTITION BY variant)                                             AS executions_check
FROM dbo.x_results
WHERE run_id = @run_id AND test = 'a_l6'
ORDER BY median_elapsed_ms;

SELECT DISTINCT variant, stmt_cost, plan_dop, est_available_dop, non_parallel_reason, last_dop
FROM dbo.x_plan_operators
WHERE run_id = @run_id
ORDER BY variant;
GO

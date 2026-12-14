/* =====================================================================
   06_a_l6_rerun.sql  -  re-run of test a (L6 plan variants), December 2026
   ---------------------------------------------------------------------
   In the first L6 session (03_a_l6_controls.sql, test 'a_l6') the three
   clustered variants had physical reads in some warm rounds (up to 6,119
   pages), although both copies (about 1.8 GB) fit easily into the buffer
   pool (6 GB max server memory). This re-run repeats the session and
   logs, before every measurement, how many pages of each copy are in the
   buffer pool (sys.dm_os_buffer_descriptors) and the memory state of the
   server and of Windows.

   Acceptance rule: a round counts only if all five variants had zero
   physical reads. Rounds are run until 10 rounds are accepted or 30
   rounds have been run. All rounds are stored (test 'a_l6_v2'); the
   analysis uses the first 10 accepted rounds.

   Same five variants and the same L6 text (dbo.queries) as test a:
     heap_chosen, ci_chosen, heap_maxdop1, ci_hashgroup, ci_parallelpref

   Before running: restart the laptop, wait until Windows has finished its
   start-up work (Task Manager: CPU near 0% for a few minutes), close every
   other program and connect the charger. The script stops unless at least
   2 GB of memory are free. Runtime: about 5-10 minutes.
   Each run has its own run_id; analysis.py uses the latest run.
   Results: dbo.x_results (test 'a_l6_v2'), dbo.x_bufferlog, dbo.x_order.
   ===================================================================== */
USE BenchResults;
SET NOCOUNT ON;

IF OBJECT_ID(N'dbo.x_bufferlog') IS NULL
CREATE TABLE dbo.x_bufferlog (
    id                     int IDENTITY(1,1) PRIMARY KEY,
    run_id                 varchar(40)  NOT NULL,
    logged_at              datetime2(3) NOT NULL DEFAULT SYSDATETIME(),
    round_no               int          NOT NULL,   -- 0 = after the warm-up
    position               int          NOT NULL,
    variant                varchar(40)  NULL,       -- the variant measured next
    heap_pages_in_buffer   bigint       NULL,       -- all pages of TPCH_heap in the buffer pool
    ci_pages_in_buffer     bigint       NULL,       -- all pages of TPCH_ci in the buffer pool
    heap_lineitem_pages    bigint       NULL,       -- used pages of lineitem in TPCH_heap
    ci_lineitem_pages      bigint       NULL,       -- used pages of lineitem in TPCH_ci
    sql_physical_memory_mb bigint       NULL,       -- sys.dm_os_process_memory
    committed_mb           bigint       NULL,       -- sys.dm_os_sys_info
    committed_target_mb    bigint       NULL,
    available_physical_mb  bigint       NULL,       -- sys.dm_os_sys_memory (Windows)
    memory_state           nvarchar(256) NULL
);
GO

CREATE OR ALTER PROCEDURE dbo.x_log_buffer
    @run_id varchar(40), @round int, @position int, @variant varchar(40)
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @heap_lp bigint, @ci_lp bigint;
    SELECT @heap_lp = SUM(used_page_count) FROM TPCH_heap.sys.dm_db_partition_stats
        WHERE object_id = OBJECT_ID(N'TPCH_heap.dbo.lineitem');
    SELECT @ci_lp = SUM(used_page_count) FROM TPCH_ci.sys.dm_db_partition_stats
        WHERE object_id = OBJECT_ID(N'TPCH_ci.dbo.lineitem');

    INSERT dbo.x_bufferlog (run_id, round_no, position, variant, heap_pages_in_buffer, ci_pages_in_buffer,
                            heap_lineitem_pages, ci_lineitem_pages, sql_physical_memory_mb,
                            committed_mb, committed_target_mb, available_physical_mb, memory_state)
    SELECT @run_id, @round, @position, @variant,
           (SELECT COUNT_BIG(*) FROM sys.dm_os_buffer_descriptors WHERE database_id = DB_ID(N'TPCH_heap')),
           (SELECT COUNT_BIG(*) FROM sys.dm_os_buffer_descriptors WHERE database_id = DB_ID(N'TPCH_ci')),
           @heap_lp, @ci_lp,
           (SELECT physical_memory_in_use_kb / 1024 FROM sys.dm_os_process_memory),
           (SELECT committed_kb / 1024 FROM sys.dm_os_sys_info),
           (SELECT committed_target_kb / 1024 FROM sys.dm_os_sys_info),
           (SELECT available_physical_memory_kb / 1024 FROM sys.dm_os_sys_memory),
           (SELECT system_memory_state_desc FROM sys.dm_os_sys_memory);
END
GO

DECLARE @run_id varchar(40) = 'a2_' + CONVERT(varchar(19), SYSDATETIME(), 126);
DECLARE @needed int = 10, @max_rounds int = 30;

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

DECLARE @i int, @r int, @pos int, @accepted int = 0, @db sysname, @st varchar(10), @var varchar(40),
        @sql nvarchar(max), @tag nvarchar(200), @pr bigint, @msg nvarchar(300);

/* pre-flight: both copies (about 1.8 GB) plus the memory grants of the hash aggregates must fit
   into SQL Server's memory without Windows taking it back. In the first re-run (30 November)
   Windows had only 0.6-1.3 GB free and SQL Server's target memory stayed at 2.6-3.2 GB, so the
   clustered copy was repeatedly evicted. Stop unless at least 2 GB are free before the warm-up. */
DECLARE @avail_mb bigint, @total_mb bigint, @target_mb bigint;
SELECT @avail_mb = available_physical_memory_kb / 1024, @total_mb = total_physical_memory_kb / 1024
FROM sys.dm_os_sys_memory;
SELECT @target_mb = committed_target_kb / 1024 FROM sys.dm_os_sys_info;
RAISERROR('A2|memory before warm-up: %I64d MB free of %I64d MB; SQL Server target %I64d MB', 0, 1,
          @avail_mb, @total_mb, @target_mb) WITH NOWAIT;
IF @avail_mb < 2000
BEGIN
    RAISERROR('Only %I64d MB of memory are free. Close programs (Task Manager, Processes, sort by Memory) and start again.', 16, 1, @avail_mb);
    RETURN;
END;

/* warm-up: read both tables completely through every index (driver procedure),
   then compile every variant and run it twice */
EXEC dbo.usp_warm_table @db = N'TPCH_heap', @tbl = N'lineitem';
EXEC dbo.usp_warm_table @db = N'TPCH_ci',   @tbl = N'lineitem';
SET @r = 1;
WHILE @r <= 2
BEGIN
    SET @i = 1;
    WHILE @i <= 5
    BEGIN
        SELECT @db = db, @st = strategy, @var = variant, @sql = @l6 + hint + N';' FROM @v WHERE v = @i;
        SET @tag = N'xA2' + @var;
        EXEC dbo.x_measure @run_id, @db, @sql, @tag, 'a_l6_v2_warmup', @st, @variant = @var, @query = 'L6',
             @cache = 'warm', @round = @r;
        SET @i += 1;
    END;
    SET @r += 1;
END;
EXEC dbo.x_log_buffer @run_id, 0, 0, NULL;

/* timed rounds */
DECLARE @ord TABLE (position int, v int);
SET @r = 1;
WHILE @r <= @max_rounds AND @accepted < @needed
BEGIN
    DELETE @ord;
    INSERT @ord (position, v)
    SELECT ROW_NUMBER() OVER (ORDER BY NEWID()), v FROM @v;
    INSERT dbo.x_order (run_id, test, round_no, position, item)
    SELECT @run_id, 'a_l6_v2', @r, o.position, x.variant FROM @ord AS o JOIN @v AS x ON x.v = o.v;

    SET @pos = 1;
    WHILE @pos <= 5
    BEGIN
        SELECT @db = x.db, @st = x.strategy, @var = x.variant, @sql = @l6 + x.hint + N';'
        FROM @ord AS o JOIN @v AS x ON x.v = o.v
        WHERE o.position = @pos;
        SET @tag = N'xA2' + @var;
        EXEC dbo.x_log_buffer @run_id, @r, @pos, @var;
        EXEC dbo.x_measure @run_id, @db, @sql, @tag, 'a_l6_v2', @st, @variant = @var, @query = 'L6',
             @cache = 'warm', @round = @r, @position = @pos;
        SET @pos += 1;
    END;

    SELECT @pr = SUM(physical_reads) FROM dbo.x_results
    WHERE run_id = @run_id AND test = 'a_l6_v2' AND round_no = @r;
    IF @pr = 0 SET @accepted += 1;
    SET @msg = CONCAT('A2|round ', @r, ': physical reads ', @pr,
                      CASE WHEN @pr = 0 THEN ' -> accepted' ELSE ' -> rejected' END,
                      ' (', @accepted, ' of ', @needed, ' accepted)');
    RAISERROR(@msg, 0, 1) WITH NOWAIT;
    SET @r += 1;
END;

IF @accepted < @needed
    RAISERROR('Only %d of %d rounds had zero physical reads. Send the log and x_bufferlog.csv.', 0, 1, @accepted, @needed) WITH NOWAIT;

/* summary of the accepted rounds */
;WITH acc AS (
    SELECT round_no FROM dbo.x_results
    WHERE run_id = @run_id AND test = 'a_l6_v2'
    GROUP BY round_no HAVING SUM(physical_reads) = 0
)
SELECT DISTINCT variant,
       COUNT(*) OVER (PARTITION BY variant)                                                    AS n_accepted,
       PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY elapsed_ms) OVER (PARTITION BY variant)     AS median_elapsed_ms,
       MIN(dop) OVER (PARTITION BY variant)                                                    AS min_dop,
       MAX(dop) OVER (PARTITION BY variant)                                                    AS max_dop
FROM dbo.x_results
WHERE run_id = @run_id AND test = 'a_l6_v2' AND round_no IN (SELECT round_no FROM acc)
ORDER BY median_elapsed_ms;

/* buffer pool: did both copies stay fully cached? */
SELECT MIN(heap_pages_in_buffer) AS min_heap_pages_in_buffer, MAX(heap_lineitem_pages) AS heap_lineitem_pages,
       MIN(ci_pages_in_buffer)   AS min_ci_pages_in_buffer,   MAX(ci_lineitem_pages)   AS ci_lineitem_pages,
       MIN(available_physical_mb) AS min_available_physical_mb, MIN(committed_mb) AS min_committed_mb,
       MAX(committed_target_mb) AS committed_target_mb
FROM dbo.x_bufferlog WHERE run_id = @run_id;
GO

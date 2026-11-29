/* =====================================================================
   00_setup.sql  -  follow-up measurements requested in the review
   ---------------------------------------------------------------------
   Creates the result tables, helper procedures and one view in
   BenchResults. Tests e, a and b write to new tables whose names start
   with x_. Test c (mixed workload) uses the original driver procedures
   and writes to dbo.results with test = 'mixed_rep' / 'mixed_rep_dml',
   so the original rows are never changed.

   Safe to run more than once.

   It reuses the objects of Benchmark_Driver.sql (dbo.queries,
   dbo.mixed_keys, usp_restore, usp_cold_reset, usp_measure,
   usp_measure_dml) and checks at the end that they and the eight
   <db>_clean.bak backups exist.
   ===================================================================== */
USE BenchResults;
GO
SET NOCOUNT ON;
GO

/* ---------- result tables ---------- */
IF OBJECT_ID(N'dbo.x_results') IS NULL
CREATE TABLE dbo.x_results (
    id             int IDENTITY(1,1) PRIMARY KEY,
    run_id         varchar(40)   NOT NULL,   -- one value per script run
    measured_at    datetime2(3)  NOT NULL DEFAULT SYSDATETIME(),
    test           varchar(20)   NOT NULL,   -- e_reads, a_l6, b_dml, c_mixed (+ _compile / _warmup / _plan)
    db_name        sysname       NOT NULL,
    strategy       varchar(10)   NOT NULL,
    variant        varchar(40)   NULL,
    query_name     varchar(20)   NULL,
    cache          varchar(5)    NULL,
    rep            int           NULL,
    round_no       int           NULL,
    position       int           NULL,
    loop_no        int           NULL,
    executions     bigint        NULL,       -- statements executed (check: 1, or 8 for the mixed DML part)
    cpu_ms         decimal(18,3) NULL,
    elapsed_ms     decimal(18,3) NULL,
    logical_reads  bigint        NULL,
    physical_reads bigint        NULL,
    dop            int           NULL,       -- last_dop of the statement
    op_count       int           NULL,
    ms_per_op      decimal(18,4) NULL
);

IF OBJECT_ID(N'dbo.x_plans') IS NULL
CREATE TABLE dbo.x_plans (
    id                 int IDENTITY(1,1) PRIMARY KEY,
    run_id             varchar(40)  NOT NULL,
    captured_at        datetime2(3) NOT NULL DEFAULT SYSDATETIME(),
    test               varchar(20)  NOT NULL,
    db_name            sysname      NOT NULL,
    strategy           varchar(10)  NOT NULL,
    variant            varchar(40)  NULL,
    query_name         varchar(20)  NULL,
    last_logical_reads bigint       NULL,
    last_dop           int          NULL,
    plan_xml           xml          NULL       -- last actual plan (LAST_QUERY_PLAN_STATS)
);

IF OBJECT_ID(N'dbo.x_order') IS NULL
CREATE TABLE dbo.x_order (
    run_id     varchar(40)  NOT NULL,
    test       varchar(20)  NOT NULL,
    round_no   int          NOT NULL,
    position   int          NOT NULL,
    item       varchar(60)  NOT NULL,
    created_at datetime2(3) NOT NULL DEFAULT SYSDATETIME()
);

GO

/* ---------- x_snap: cumulative statistics of all statements carrying a tag ---------- */
CREATE OR ALTER PROCEDURE dbo.x_snap
    @tag   nvarchar(200),
    @execs bigint OUTPUT, @cpu_us bigint OUTPUT, @el_us bigint OUTPUT,
    @lr    bigint OUTPUT, @pr bigint OUTPUT, @dop int OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT @execs  = ISNULL(SUM(qs.execution_count), 0),
           @cpu_us = ISNULL(SUM(qs.total_worker_time), 0),
           @el_us  = ISNULL(SUM(qs.total_elapsed_time), 0),
           @lr     = ISNULL(SUM(qs.total_logical_reads), 0),
           @pr     = ISNULL(SUM(qs.total_physical_reads), 0),
           @dop    = MAX(qs.last_dop)
    FROM sys.dm_exec_query_stats AS qs
    CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) AS st
    WHERE st.text LIKE N'%/*' + @tag + N'*/%';
END
GO

/* ---------- x_measure: run one tagged batch in a strategy database and store the deltas ----------
   The batch text contains the placeholder #TAG#, which becomes a unique comment tag.
   Times and reads are the difference of sys.dm_exec_query_stats before and after the
   batch, so compilation time is excluded, as in the original driver.
   Four optional int parameters @p1..@p4 are passed to the batch. */
CREATE OR ALTER PROCEDURE dbo.x_measure
    @run_id varchar(40), @db sysname, @sql nvarchar(max), @tag nvarchar(200),
    @test varchar(20), @strategy varchar(10),
    @variant varchar(40) = NULL, @query varchar(20) = NULL, @cache varchar(5) = NULL,
    @rep int = NULL, @round int = NULL, @position int = NULL, @loop int = NULL,
    @op_count int = NULL,
    @p1 int = NULL, @p2 int = NULL, @p3 int = NULL, @p4 int = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @e0 bigint, @c0 bigint, @t0 bigint, @l0 bigint, @r0 bigint, @d0 int,
            @e1 bigint, @c1 bigint, @t1 bigint, @l1 bigint, @r1 bigint, @d1 int;
    DECLARE @run  nvarchar(max) = REPLACE(@sql, N'#TAG#', @tag);
    DECLARE @proc nvarchar(400) = QUOTENAME(@db) + N'.sys.sp_executesql';

    EXEC dbo.x_snap @tag, @e0 OUTPUT, @c0 OUTPUT, @t0 OUTPUT, @l0 OUTPUT, @r0 OUTPUT, @d0 OUTPUT;
    EXEC @proc @run, N'@p1 int, @p2 int, @p3 int, @p4 int', @p1, @p2, @p3, @p4;
    EXEC dbo.x_snap @tag, @e1 OUTPUT, @c1 OUTPUT, @t1 OUTPUT, @l1 OUTPUT, @r1 OUTPUT, @d1 OUTPUT;

    INSERT dbo.x_results (run_id, test, db_name, strategy, variant, query_name, cache, rep, round_no,
                          position, loop_no, executions, cpu_ms, elapsed_ms, logical_reads,
                          physical_reads, dop, op_count, ms_per_op)
    VALUES (@run_id, @test, @db, @strategy, @variant, @query, @cache, @rep, @round,
            @position, @loop, @e1 - @e0, (@c1 - @c0) / 1000.0, (@t1 - @t0) / 1000.0, @l1 - @l0,
            @r1 - @r0, @d1, @op_count,
            CASE WHEN @op_count > 0 THEN (@t1 - @t0) / 1000.0 / @op_count END);
END
GO

/* ---------- x_capture_plan: store the last actual plan of a tagged statement ---------- */
CREATE OR ALTER PROCEDURE dbo.x_capture_plan
    @run_id varchar(40), @tag nvarchar(200), @test varchar(20), @db sysname, @strategy varchar(10),
    @variant varchar(40) = NULL, @query varchar(20) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT dbo.x_plans (run_id, test, db_name, strategy, variant, query_name,
                        last_logical_reads, last_dop, plan_xml)
    SELECT TOP (1) @run_id, @test, @db, @strategy, @variant, @query,
           qs.last_logical_reads, qs.last_dop, ps.query_plan
    FROM sys.dm_exec_query_stats AS qs
    CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) AS st
    OUTER APPLY sys.dm_exec_query_plan_stats(qs.plan_handle) AS ps
    WHERE st.text LIKE N'%/*' + @tag + N'*/%'
    ORDER BY qs.last_execution_time DESC;
END
GO

/* ---------- x_plan_stats: switch LAST_QUERY_PLAN_STATS in a strategy database ----------
   Used only in the plan-capture passes, never while timings are taken. */
CREATE OR ALTER PROCEDURE dbo.x_plan_stats @db sysname, @on bit
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @proc nvarchar(400) = QUOTENAME(@db) + N'.sys.sp_executesql';
    DECLARE @sql nvarchar(200) = N'ALTER DATABASE SCOPED CONFIGURATION SET LAST_QUERY_PLAN_STATS = '
                                 + CASE WHEN @on = 1 THEN N'ON' ELSE N'OFF' END + N';';
    EXEC @proc @sql;
END
GO

/* ---------- x_cold: cold-cache reset, as in the original procedure ---------- */
CREATE OR ALTER PROCEDURE dbo.x_cold @db sysname
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @proc nvarchar(400) = QUOTENAME(@db) + N'.sys.sp_executesql';
    EXEC @proc N'CHECKPOINT;';
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    WAITFOR DELAY '00:00:10';
END
GO

/* ---------- view: one row per plan operator, for the plans of tests a and b ---------- */
CREATE OR ALTER VIEW dbo.x_plan_operators
AS
WITH XMLNAMESPACES (DEFAULT 'http://schemas.microsoft.com/sqlserver/2004/07/showplan')
SELECT p.id AS plan_id, p.run_id, p.test, p.db_name, p.strategy, p.variant, p.query_name,
       p.last_logical_reads, p.last_dop,
       s.value('@StatementSubTreeCost', 'float')                                                          AS stmt_cost,
       s.value('(QueryPlan/@DegreeOfParallelism)[1]', 'int')                                              AS plan_dop,
       s.value('(QueryPlan/OptimizerHardwareDependentProperties/@EstimatedAvailableDegreeOfParallelism)[1]', 'int') AS est_available_dop,
       s.value('(QueryPlan/@NonParallelPlanReason)[1]', 'varchar(100)')                                   AS non_parallel_reason,
       r.value('@NodeId', 'int')                                                                          AS node_id,
       r.value('@PhysicalOp', 'varchar(60)')                                                              AS physical_op,
       r.value('@LogicalOp', 'varchar(60)')                                                               AS logical_op,
       r.value('@EstimatedExecutionMode', 'varchar(10)')                                                  AS exec_mode,
       r.value('@EstimatedTotalSubtreeCost', 'float')                                                     AS subtree_cost,
       r.value('(*/Object/@Table)[1]', 'nvarchar(260)')                                                   AS object_table,
       r.value('(*/Object/@Index)[1]', 'nvarchar(260)')                                                   AS object_index,
       r.value('(*/Object/@IndexKind)[1]', 'varchar(40)')                                                 AS index_kind,
       r.value('(*/Object/@Storage)[1]', 'varchar(20)')                                                   AS storage,
       r.value('sum(RunTimeInformation/RunTimeCountersPerThread/@ActualRows)', 'float')                  AS actual_rows,
       r.value('sum(RunTimeInformation/RunTimeCountersPerThread/@ActualRowsRead)', 'float')              AS actual_rows_read
FROM dbo.x_plans AS p
CROSS APPLY p.plan_xml.nodes('//StmtSimple') AS st(s)
CROSS APPLY s.nodes('.//RelOp') AS ro(r);
GO

/* ---------- checks ----------
   1. The per-strategy backups that dbo.usp_restore (Benchmark_Driver.sql) restores:
      <db>_clean.bak in the instance's default backup folder.
   2. The driver objects the new scripts reuse. */
DECLARE @dir nvarchar(512) = CONVERT(nvarchar(512), SERVERPROPERTY('InstanceDefaultBackupPath'));
DECLARE @chk TABLE (db sysname, backup_file nvarchar(600), file_exists int);
DECLARE @f nvarchar(600), @e int, @d sysname;
DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT db FROM (VALUES ('TPCC_heap'),('TPCC_ci'),('TPCC_nci'),('TPCC_cs'),
                           ('TPCH_heap'),('TPCH_ci'),('TPCH_nci'),('TPCH_cs')) AS v(db);
OPEN c; FETCH NEXT FROM c INTO @d;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @f = @dir + N'\' + @d + N'_clean.bak';
    EXEC master.dbo.xp_fileexist @f, @e OUTPUT;
    INSERT @chk VALUES (@d, @f, @e);
    FETCH NEXT FROM c INTO @d;
END
CLOSE c; DEALLOCATE c;
SELECT * FROM @chk ORDER BY db;

SELECT o.name AS driver_object,
       CASE WHEN o.object_id IS NULL THEN 'MISSING' ELSE 'ok' END AS status
FROM (VALUES ('dbo.queries'), ('dbo.mixed_keys'), ('dbo.usp_restore'), ('dbo.usp_cold_reset'),
             ('dbo.usp_measure'), ('dbo.usp_measure_dml')) AS v(name)
LEFT JOIN sys.objects AS o ON o.object_id = OBJECT_ID(v.name);

SELECT 'usp_measure accepts @loop_no' AS check_item,
       CASE WHEN EXISTS (SELECT 1 FROM sys.parameters
                         WHERE object_id = OBJECT_ID('dbo.usp_measure') AND name = '@loop_no')
            THEN 'ok' ELSE 'MISSING' END AS status;

IF EXISTS (SELECT 1 FROM @chk WHERE file_exists = 0)
    RAISERROR('A backup file is missing; see the list above.', 16, 1);
GO

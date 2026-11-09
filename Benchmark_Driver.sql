-- =====================================================================
-- Benchmark driver: automates the measurements defined in
-- Experiment_Queries.sql and stores every result in BenchResults.
-- =====================================================================

-- Step 1: results database and run order. RUN ONCE ONLY.

/*
USE master;

CREATE DATABASE BenchResults;
ALTER DATABASE BenchResults SET RECOVERY SIMPLE;
GO

USE BenchResults;
GO

-- One row per measurement
CREATE TABLE dbo.results (
    id              INT IDENTITY(1,1) PRIMARY KEY,
    measured_at     DATETIME2(3)  NOT NULL DEFAULT SYSDATETIME(),
    workload        VARCHAR(10)   NOT NULL,   -- 'tpcc' or 'tpch'
    test            VARCHAR(20)   NOT NULL,   -- 'read', 'dml_a', 'dml_b', 'mixed'
    round_no        INT           NULL,
    position        INT           NULL,
    strategy        VARCHAR(10)   NOT NULL,   -- 'heap', 'ci', 'nci', 'cs'
    query_name      VARCHAR(20)   NULL,       -- 'point_lookup', 'Q6', ...
    cache           VARCHAR(10)   NULL,       -- 'cold' or 'warm'
    loop_no         INT           NULL,       -- mixed workload only
    cpu_ms          INT           NULL,
    elapsed_ms      DECIMAL(12,3) NULL,
    logical_reads   BIGINT        NULL,
    physical_reads  BIGINT        NULL,
    ms_per_op       DECIMAL(12,4) NULL        -- DML and mixed only
);

-- The randomized run orders from results_v2/run_order_*.csv
CREATE TABLE dbo.run_order (
    workload  VARCHAR(10) NOT NULL,
    round_no  INT         NOT NULL,
    position  INT         NOT NULL,
    strategy  VARCHAR(10) NOT NULL,
    PRIMARY KEY (workload, round_no, position)
);
GO

USE BenchResults;

INSERT INTO dbo.run_order (workload, round_no, position, strategy) VALUES
('tpcc',1,1,'ci'),('tpcc',1,2,'heap'),('tpcc',1,3,'nci'),('tpcc',1,4,'cs'),
('tpcc',2,1,'heap'),('tpcc',2,2,'nci'),('tpcc',2,3,'cs'),('tpcc',2,4,'ci'),
('tpcc',3,1,'heap'),('tpcc',3,2,'nci'),('tpcc',3,3,'ci'),('tpcc',3,4,'cs'),
('tpcc',4,1,'cs'),('tpcc',4,2,'nci'),('tpcc',4,3,'heap'),('tpcc',4,4,'ci'),
('tpcc',5,1,'heap'),('tpcc',5,2,'ci'),('tpcc',5,3,'nci'),('tpcc',5,4,'cs'),
('tpcc',6,1,'cs'),('tpcc',6,2,'nci'),('tpcc',6,3,'ci'),('tpcc',6,4,'heap'),
('tpcc',7,1,'heap'),('tpcc',7,2,'ci'),('tpcc',7,3,'nci'),('tpcc',7,4,'cs'),
('tpcc',8,1,'nci'),('tpcc',8,2,'cs'),('tpcc',8,3,'heap'),('tpcc',8,4,'ci'),
('tpcc',9,1,'ci'),('tpcc',9,2,'heap'),('tpcc',9,3,'cs'),('tpcc',9,4,'nci'),
('tpcc',10,1,'ci'),('tpcc',10,2,'heap'),('tpcc',10,3,'cs'),('tpcc',10,4,'nci'),

('tpch',1,1,'ci'),('tpch',1,2,'nci'),('tpch',1,3,'cs'),('tpch',1,4,'heap'),
('tpch',2,1,'ci'),('tpch',2,2,'nci'),('tpch',2,3,'cs'),('tpch',2,4,'heap'),
('tpch',3,1,'ci'),('tpch',3,2,'heap'),('tpch',3,3,'cs'),('tpch',3,4,'nci'),
('tpch',4,1,'cs'),('tpch',4,2,'heap'),('tpch',4,3,'nci'),('tpch',4,4,'ci'),
('tpch',5,1,'cs'),('tpch',5,2,'nci'),('tpch',5,3,'heap'),('tpch',5,4,'ci'),
('tpch',6,1,'cs'),('tpch',6,2,'heap'),('tpch',6,3,'nci'),('tpch',6,4,'ci'),
('tpch',7,1,'heap'),('tpch',7,2,'cs'),('tpch',7,3,'ci'),('tpch',7,4,'nci'),
('tpch',8,1,'heap'),('tpch',8,2,'nci'),('tpch',8,3,'cs'),('tpch',8,4,'ci'),
('tpch',9,1,'ci'),('tpch',9,2,'heap'),('tpch',9,3,'cs'),('tpch',9,4,'nci'),
('tpch',10,1,'ci'),('tpch',10,2,'heap'),('tpch',10,3,'cs'),('tpch',10,4,'nci');
*/

/*
-- =====================================================================
-- Step 2: query texts and measuring procedures. RUN ONCE ONLY.Already run; kept commented out.
-- =====================================================================
USE BenchResults;
GO

-- The read queries, exactly as in Experiment_Queries.sql
CREATE TABLE dbo.queries (
    workload    VARCHAR(10)   NOT NULL,
    run_seq     INT           NOT NULL,   -- order in which they run
    query_name  VARCHAR(20)   NOT NULL,
    sql_text    NVARCHAR(MAX) NOT NULL,
    PRIMARY KEY (workload, run_seq)
);
GO

INSERT INTO dbo.queries (workload, run_seq, query_name, sql_text) VALUES
('tpcc', 1, 'point_lookup', N'
DECLARE @o_id INT, @o_c_id INT, @o_entry_d DATETIME, @o_ol_cnt INT;
SELECT @o_id = o_id, @o_c_id = o_c_id, @o_entry_d = o_entry_d, @o_ol_cnt = o_ol_cnt
FROM orders_test
WHERE o_w_id = 5 AND o_d_id = 3;'),

('tpcc', 2, 'range_scan', N'
DECLARE @r_o_id INT, @r_o_c_id INT, @r_o_entry_d DATETIME, @r_o_ol_cnt INT;
SELECT @r_o_id = o_id, @r_o_c_id = o_c_id, @r_o_entry_d = o_entry_d, @r_o_ol_cnt = o_ol_cnt
FROM orders_test
WHERE o_w_id BETWEEN 3 AND 7;'),

('tpcc', 3, 'aggregation', N'
DECLARE @a_o_w_id INT, @a_o_d_id INT, @a_order_count INT, @a_total_items INT, @a_avg_items INT;
SELECT @a_o_w_id = o_w_id, @a_o_d_id = o_d_id,
       @a_order_count = COUNT(*), @a_total_items = SUM(o_ol_cnt), @a_avg_items = AVG(o_ol_cnt)
FROM orders_test
GROUP BY o_w_id, o_d_id
ORDER BY o_w_id, o_d_id;'),

('tpch', 1, 'Q6', N'
DECLARE @q6_revenue DECIMAL(38,6);
SELECT @q6_revenue = SUM(l_extendedprice * l_discount)
FROM dbo.lineitem
WHERE l_shipdate >= ''1994-01-01''
AND l_shipdate < ''1995-01-01''
AND l_discount BETWEEN 0.05 AND 0.07
AND l_quantity < 24;'),

('tpch', 2, 'Q14', N'
DECLARE @q14_promo_revenue DECIMAL(38,6);
SELECT @q14_promo_revenue = 100.00 * SUM(CASE
    WHEN l_linestatus = ''F''
    THEN l_extendedprice * (1 - l_discount)
    ELSE 0 END) / SUM(l_extendedprice * (1 - l_discount))
FROM dbo.lineitem
WHERE l_shipdate >= ''1995-09-01''
AND l_shipdate < ''1995-10-01'';'),

('tpch', 3, 'Q3', N'
DECLARE @q3_orderkey BIGINT, @q3_revenue DECIMAL(38,6), @q3_shipdate DATE;
SELECT @q3_orderkey = l_orderkey,
       @q3_revenue  = SUM(l_extendedprice * (1 - l_discount)),
       @q3_shipdate = l_shipdate
FROM dbo.lineitem
WHERE l_shipdate > ''1995-03-15''
GROUP BY l_orderkey, l_shipdate
ORDER BY SUM(l_extendedprice * (1 - l_discount)) DESC;'),

('tpch', 4, 'Q5', N'
DECLARE @q5_returnflag CHAR(1), @q5_revenue DECIMAL(38,6);
SELECT @q5_returnflag = l_returnflag,
       @q5_revenue    = SUM(l_extendedprice * (1 - l_discount))
FROM dbo.lineitem
WHERE l_discount BETWEEN 0.02 AND 0.09
GROUP BY l_returnflag
ORDER BY l_returnflag;'),

('tpch', 5, 'Q1', N'
DECLARE @q1_returnflag CHAR(1), @q1_linestatus CHAR(1),
        @q1_sum_qty BIGINT, @q1_sum_base_price DECIMAL(38,6),
        @q1_sum_disc_price DECIMAL(38,6), @q1_count_order INT;
SELECT @q1_returnflag     = l_returnflag,
       @q1_linestatus     = l_linestatus,
       @q1_sum_qty        = SUM(l_quantity),
       @q1_sum_base_price = SUM(l_extendedprice),
       @q1_sum_disc_price = SUM(l_extendedprice * (1 - l_discount)),
       @q1_count_order    = COUNT(*)
FROM dbo.lineitem
WHERE l_shipdate <= ''1998-09-02''
GROUP BY l_returnflag, l_linestatus
ORDER BY l_returnflag, l_linestatus;'),

('tpch', 6, 'Q18', N'
DECLARE @q18_orderkey BIGINT, @q18_sum_qty BIGINT;
SELECT @q18_orderkey = l_orderkey,
       @q18_sum_qty  = SUM(l_quantity)
FROM dbo.lineitem
GROUP BY l_orderkey
HAVING SUM(l_quantity) > 300
ORDER BY SUM(l_quantity) DESC;');
GO

-- Cold cache reset: same as the cold cache block in Experiment_Queries.sql
CREATE PROCEDURE dbo.usp_cold_reset
    @db SYSNAME
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @sql NVARCHAR(200) = N'USE ' + QUOTENAME(@db) + N'; CHECKPOINT;';
    EXEC sys.sp_executesql @sql;
    DBCC DROPCLEANBUFFERS WITH NO_INFOMSGS;
    WAITFOR DELAY '00:00:10';
END
GO

-- Runs one query in @db and records CPU time, elapsed time and reads.
-- @record = 0 runs the query without recording (used for warm-up runs).
CREATE PROCEDURE dbo.usp_measure
    @db          SYSNAME,
    @sql         NVARCHAR(MAX),
    @workload    VARCHAR(10),
    @test        VARCHAR(20),
    @round_no    INT          = NULL,
    @position    INT          = NULL,
    @strategy    VARCHAR(10),
    @query_name  VARCHAR(20)  = NULL,
    @cache       VARCHAR(10)  = NULL,
    @record      BIT          = 1
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @full NVARCHAR(MAX) = N'USE ' + QUOTENAME(@db) + N'; ' + @sql;
    DECLARE @cpu0 INT, @lr0 BIGINT, @pr0 BIGINT, @t0 DATETIME2(7),
            @cpu1 INT, @lr1 BIGINT, @pr1 BIGINT, @t1 DATETIME2(7);

    -- Counters before
    SELECT @cpu0 = cpu_time, @lr0 = logical_reads, @pr0 = reads
    FROM sys.dm_exec_requests WHERE session_id = @@SPID;
    SET @t0 = SYSDATETIME();

    EXEC sys.sp_executesql @full;

    -- Counters after
    SET @t1 = SYSDATETIME();
    SELECT @cpu1 = cpu_time, @lr1 = logical_reads, @pr1 = reads
    FROM sys.dm_exec_requests WHERE session_id = @@SPID;

    IF @record = 1
        INSERT INTO dbo.results
            (workload, test, round_no, position, strategy, query_name, cache,
             cpu_ms, elapsed_ms, logical_reads, physical_reads)
        VALUES
            (@workload, @test, @round_no, @position, @strategy, @query_name, @cache,
             @cpu1 - @cpu0,
             DATEDIFF(MICROSECOND, @t0, @t1) / 1000.0,
             @lr1 - @lr0,
             @pr1 - @pr0);
END
GO

-- =====================================================================
-- Step 2b: precise timing from SQL Server's per-query statistics.
-- SYSDATETIME() only advances in ~15.6 ms steps on this machine, too
-- coarse for millisecond queries. RUN ONCE ONLY.Already run; kept commented out.
-- =====================================================================
USE BenchResults;
GO

-- CPU time now has microsecond precision, so store it as a decimal
ALTER TABLE dbo.results ALTER COLUMN cpu_ms DECIMAL(12,3) NULL;

-- Second, independent count of physical reads (incl. read-ahead),
-- from the request counters; kept for the Step 5 cross-check
ALTER TABLE dbo.results ADD physical_reads_req BIGINT NULL;
GO

ALTER PROCEDURE dbo.usp_measure
    @db          SYSNAME,
    @sql         NVARCHAR(MAX),
    @workload    VARCHAR(10),
    @test        VARCHAR(20),
    @round_no    INT          = NULL,
    @position    INT          = NULL,
    @strategy    VARCHAR(10),
    @query_name  VARCHAR(20)  = NULL,
    @cache       VARCHAR(10)  = NULL,
    @record      BIT          = 1
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @full NVARCHAR(MAX) = N'USE ' + QUOTENAME(@db) + N'; ' + @sql;
    DECLARE @pr0 BIGINT, @pr1 BIGINT;

    SELECT @pr0 = reads FROM sys.dm_exec_requests WHERE session_id = @@SPID;

    EXEC sys.sp_executesql @full;

    SELECT @pr1 = reads FROM sys.dm_exec_requests WHERE session_id = @@SPID;

    IF @record = 1
        INSERT INTO dbo.results
            (workload, test, round_no, position, strategy, query_name, cache,
             cpu_ms, elapsed_ms, logical_reads, physical_reads, physical_reads_req)
        SELECT TOP (1)
             @workload, @test, @round_no, @position, @strategy, @query_name, @cache,
             qs.last_worker_time  / 1000.0,
             qs.last_elapsed_time / 1000.0,
             qs.last_logical_reads,
             qs.last_physical_reads,
             @pr1 - @pr0
        FROM sys.dm_exec_query_stats qs
        CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) st
        WHERE st.text = @full
        ORDER BY qs.last_execution_time DESC;
END
GO
*/

-- =====================================================================
-- Step 3: read driver. Runs the read procedure from Experiment_Queries.sql
-- for the given rounds, in the order stored in run_order.
-- Each cold measurement is preceded by its own cold reset, so every cold
-- run starts from an empty cache. CREATE OR ALTER: safe to re-run.
-- =====================================================================
USE BenchResults;
GO

CREATE OR ALTER PROCEDURE dbo.usp_run_reads
    @workload    VARCHAR(10),       -- 'tpcc' or 'tpch'
    @round_from  INT = 1,
    @round_to    INT = 10,
    @warmups     INT = 1            -- 1 for tpcc, 3 for tpch (A4)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @r INT = @round_from, @p INT, @strategy VARCHAR(10), @db SYSNAME,
            @seq INT, @maxseq INT, @w INT,
            @qname VARCHAR(20), @sql NVARCHAR(MAX), @msg NVARCHAR(200);

    SELECT @maxseq = MAX(run_seq) FROM dbo.queries WHERE workload = @workload;

    WHILE @r <= @round_to
    BEGIN
        SET @p = 1;
        WHILE @p <= 4
        BEGIN
            SELECT @strategy = strategy
            FROM dbo.run_order
            WHERE workload = @workload AND round_no = @r AND position = @p;

            SET @db = CASE @workload WHEN 'tpcc' THEN 'TPCC_' ELSE 'TPCH_' END + @strategy;

            SET @msg = CONCAT('Round ', @r, ', position ', @p, ': ', @db,
                              '   (', CONVERT(VARCHAR(8), SYSDATETIME(), 108), ')');
            RAISERROR(@msg, 0, 1) WITH NOWAIT;

            -- 1. Prime: compile and cache every plan (not recorded)
            SET @seq = 1;
            WHILE @seq <= @maxseq
            BEGIN
                SELECT @sql = sql_text FROM dbo.queries WHERE workload = @workload AND run_seq = @seq;
                EXEC dbo.usp_measure @db = @db, @sql = @sql, @workload = @workload, @test = 'read',
                     @strategy = @strategy, @record = 0;
                SET @seq = @seq + 1;
            END

            -- 2. Cold measurement: cold reset before EACH query
            SET @seq = 1;
            WHILE @seq <= @maxseq
            BEGIN
                SELECT @sql = sql_text, @qname = query_name
                FROM dbo.queries WHERE workload = @workload AND run_seq = @seq;

                EXEC dbo.usp_cold_reset @db = @db;

                EXEC dbo.usp_measure @db = @db, @sql = @sql, @workload = @workload, @test = 'read',
                     @round_no = @r, @position = @p, @strategy = @strategy,
                     @query_name = @qname, @cache = 'cold';
                SET @seq = @seq + 1;
            END

            -- 3. Warm-up (not recorded)
            SET @w = 1;
            WHILE @w <= @warmups
            BEGIN
                SET @seq = 1;
                WHILE @seq <= @maxseq
                BEGIN
                    SELECT @sql = sql_text FROM dbo.queries WHERE workload = @workload AND run_seq = @seq;
                    EXEC dbo.usp_measure @db = @db, @sql = @sql, @workload = @workload, @test = 'read',
                         @strategy = @strategy, @record = 0;
                    SET @seq = @seq + 1;
                END
                SET @w = @w + 1;
            END

            -- 4. Warm measurement
            SET @seq = 1;
            WHILE @seq <= @maxseq
            BEGIN
                SELECT @sql = sql_text, @qname = query_name
                FROM dbo.queries WHERE workload = @workload AND run_seq = @seq;
                EXEC dbo.usp_measure @db = @db, @sql = @sql, @workload = @workload, @test = 'read',
                     @round_no = @r, @position = @p, @strategy = @strategy,
                     @query_name = @qname, @cache = 'warm';
                SET @seq = @seq + 1;
            END

            SET @p = @p + 1;
        END
        SET @r = @r + 1;
    END

    RAISERROR('Done.', 0, 1) WITH NOWAIT;
END
GO
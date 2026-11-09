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

-- =====================================================================
-- Step 4a: DML driver (A6). RUN ONCE ONLY for the table, columns and
-- INSERT; the procedures use CREATE OR ALTER and are safe to re-run.
-- =====================================================================
USE BenchResults;
GO

ALTER TABLE dbo.results ADD op_count INT NULL;   -- statements executed (DML: should be 1000)
GO

CREATE TABLE dbo.dml_batches (
    workload    VARCHAR(10)   NOT NULL,
    test        VARCHAR(20)   NOT NULL,   -- 'dml_a' or 'dml_b'
    tbl         SYSNAME       NOT NULL,   -- table the batch modifies
    sql_text    NVARCHAR(MAX) NOT NULL,
    PRIMARY KEY (workload, test)
);
GO

INSERT INTO dbo.dml_batches (workload, test, tbl, sql_text) VALUES
('tpcc', 'dml_a', 'orders_test', N'
DECLARE @ins_i INT = 1;
WHILE @ins_i <= 1000
BEGIN
    INSERT INTO dbo.orders_test
        (o_id, o_d_id, o_w_id, o_c_id, o_carrier_id, o_ol_cnt, o_all_local, o_entry_d)
    VALUES
        (300000 + @ins_i, (@ins_i % 10) + 1, (@ins_i % 10) + 1, (@ins_i % 3000) + 1, 1, 5, 1, GETDATE());
    SET @ins_i = @ins_i + 1;
END'),

('tpcc', 'dml_b', 'orders_test', N'
DECLARE @mix_i INT = 1, @del_k INT;
WHILE @mix_i <= 1000
BEGIN
    IF @mix_i % 100 <= 44
    BEGIN
        INSERT INTO dbo.orders_test
            (o_id, o_d_id, o_w_id, o_c_id, o_carrier_id, o_ol_cnt, o_all_local, o_entry_d)
        VALUES
            (300000 + @mix_i, (@mix_i % 10) + 1, (@mix_i % 10) + 1, (@mix_i % 3000) + 1, 1, 5, 1, GETDATE());
    END
    ELSE IF @mix_i % 100 <= 88
    BEGIN
        UPDATE dbo.orders_test
        SET o_carrier_id = (@mix_i % 10) + 1
        WHERE o_id = (@mix_i % 300000) + 1
          AND o_w_id = (@mix_i % 10) + 1
          AND o_d_id = (@mix_i % 10) + 1;
    END
    ELSE
    BEGIN
        SET @del_k = (@mix_i / 100) * 100 + (@mix_i % 100) - 88;
        DELETE FROM dbo.orders_test
        WHERE o_id   = 300000 + @del_k
          AND o_w_id = (@del_k % 10) + 1
          AND o_d_id = (@del_k % 10) + 1;
    END
    SET @mix_i = @mix_i + 1;
END'),

('tpch', 'dml_a', 'lineitem', N'
DECLARE @lins_i INT = 1;
WHILE @lins_i <= 1000
BEGIN
    INSERT INTO dbo.lineitem
        (l_shipdate, l_orderkey, l_discount, l_extendedprice, l_suppkey,
         l_quantity, l_returnflag, l_partkey, l_linestatus, l_tax,
         l_commitdate, l_receiptdate, l_shipmode, l_linenumber,
         l_shipinstruct, l_comment)
    VALUES
        (DATEADD(day, @lins_i % 365, ''1996-01-01''), 6000000 + @lins_i,
         0.05 + (@lins_i % 5) * 0.01, 1000.00 + @lins_i, (@lins_i % 9999) + 1,
         (@lins_i % 50) + 1, ''N'', (@lins_i % 199999) + 1, ''O'', 0.08,
         DATEADD(day, (@lins_i % 365) + 30, ''1996-01-01''),
         DATEADD(day, (@lins_i % 365) + 60, ''1996-01-01''),
         ''SHIP'', 1, ''DELIVER IN PERSON'', ''test comment'');
    SET @lins_i = @lins_i + 1;
END'),

('tpch', 'dml_b', 'lineitem', N'
DECLARE @upd_keys TABLE (n INT PRIMARY KEY, orderkey BIGINT);
INSERT INTO @upd_keys (n, orderkey)
SELECT ROW_NUMBER() OVER (ORDER BY o_orderkey), o_orderkey
FROM (SELECT o_orderkey, ROW_NUMBER() OVER (ORDER BY o_orderkey) AS rn FROM dbo.orders) AS t
WHERE rn % 3400 = 0 AND rn <= 440 * 3400;

DECLARE @upd_n INT = 0, @upd_key BIGINT, @ldel_k INT, @lmix_i INT = 1;
WHILE @lmix_i <= 1000
BEGIN
    IF @lmix_i % 100 <= 44
    BEGIN
        INSERT INTO dbo.lineitem
            (l_shipdate, l_orderkey, l_discount, l_extendedprice, l_suppkey,
             l_quantity, l_returnflag, l_partkey, l_linestatus, l_tax,
             l_commitdate, l_receiptdate, l_shipmode, l_linenumber,
             l_shipinstruct, l_comment)
        VALUES
            (DATEADD(day, @lmix_i % 365, ''1996-01-01''), 6000000 + @lmix_i,
             0.05 + (@lmix_i % 5) * 0.01, 1000.00 + @lmix_i, (@lmix_i % 9999) + 1,
             (@lmix_i % 50) + 1, ''N'', (@lmix_i % 199999) + 1, ''O'', 0.08,
             DATEADD(day, (@lmix_i % 365) + 30, ''1996-01-01''),
             DATEADD(day, (@lmix_i % 365) + 60, ''1996-01-01''),
             ''SHIP'', 1, ''DELIVER IN PERSON'', ''test comment'');
    END
    ELSE IF @lmix_i % 100 <= 88
    BEGIN
        SET @upd_n = @upd_n + 1;
        SELECT @upd_key = orderkey FROM @upd_keys WHERE n = @upd_n;
        UPDATE dbo.lineitem
        SET l_discount = 0.05 + (@lmix_i % 5) * 0.01
        WHERE l_orderkey = @upd_key AND l_linenumber = 1;
    END
    ELSE
    BEGIN
        SET @ldel_k = (@lmix_i / 100) * 100 + (@lmix_i % 100) - 88;
        DELETE FROM dbo.lineitem
        WHERE l_orderkey = 6000000 + @ldel_k AND l_linenumber = 1;
    END
    SET @lmix_i = @lmix_i + 1;
END');
GO

-- Restore one strategy copy from its own clean backup (A6)
CREATE OR ALTER PROCEDURE dbo.usp_restore
    @db SYSNAME
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @sql NVARCHAR(MAX) =
        N'ALTER DATABASE ' + QUOTENAME(@db) + N' SET SINGLE_USER WITH ROLLBACK IMMEDIATE; ' +
        N'RESTORE DATABASE ' + QUOTENAME(@db) + N' FROM DISK = ''' + @db + N'_clean.bak'' ' +
        N'WITH FILE = 1, REPLACE; ' +
        N'ALTER DATABASE ' + QUOTENAME(@db) + N' SET MULTI_USER;';
    EXEC sys.sp_executesql @sql;
END
GO

-- Read a table once through every one of its indexes, so all its pages
-- are in memory before a timed DML batch
CREATE OR ALTER PROCEDURE dbo.usp_warm_table
    @db  SYSNAME,
    @tbl SYSNAME
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @sql NVARCHAR(MAX) = N'USE ' + QUOTENAME(@db) + N';
DECLARE @id INT, @n BIGINT, @s NVARCHAR(MAX);
DECLARE c CURSOR LOCAL FAST_FORWARD FOR
    SELECT index_id FROM sys.indexes WHERE object_id = OBJECT_ID(N''dbo.' + @tbl + N''');
OPEN c;
FETCH NEXT FROM c INTO @id;
WHILE @@FETCH_STATUS = 0
BEGIN
    SET @s = N''SELECT @n = COUNT_BIG(*) FROM dbo.' + @tbl + N' WITH (INDEX('' + CAST(@id AS NVARCHAR(10)) + N''));'';
    EXEC sys.sp_executesql @s, N''@n BIGINT OUTPUT'', @n OUTPUT;
    FETCH NEXT FROM c INTO @id;
END
CLOSE c; DEALLOCATE c;';
    EXEC sys.sp_executesql @sql;
END
GO

-- Run one DML batch and record the summed cost of its INSERT, UPDATE
-- and DELETE statements (microsecond precision, from query statistics)
CREATE OR ALTER PROCEDURE dbo.usp_measure_dml
    @db        SYSNAME,
    @sql       NVARCHAR(MAX),
    @workload  VARCHAR(10),
    @test      VARCHAR(20),
    @round_no  INT,
    @position  INT,
    @strategy  VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @full NVARCHAR(MAX) = N'USE ' + QUOTENAME(@db) + N'; ' + @sql;
    DECLARE @e0 BIGINT, @w0 BIGINT, @n0 BIGINT, @l0 BIGINT, @p0 BIGINT,
            @e1 BIGINT, @w1 BIGINT, @n1 BIGINT, @l1 BIGINT, @p1 BIGINT;

    -- Totals for this batch's DML statements, before
    SELECT @e0 = ISNULL(SUM(qs.total_elapsed_time), 0), @w0 = ISNULL(SUM(qs.total_worker_time), 0),
           @n0 = ISNULL(SUM(qs.execution_count), 0),   @l0 = ISNULL(SUM(qs.total_logical_reads), 0),
           @p0 = ISNULL(SUM(qs.total_physical_reads), 0)
    FROM sys.dm_exec_query_stats qs
    CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) st
    CROSS APPLY (SELECT LTRIM(REPLACE(REPLACE(REPLACE(
                     SUBSTRING(st.text, qs.statement_start_offset / 2 + 1,
                         (CASE qs.statement_end_offset WHEN -1 THEN DATALENGTH(st.text)
                          ELSE qs.statement_end_offset END - qs.statement_start_offset) / 2 + 1),
                 CHAR(13), ' '), CHAR(10), ' '), CHAR(9), ' '))) AS s(stmt)
    WHERE st.text = @full
      AND (s.stmt LIKE 'INSERT INTO dbo.%' OR s.stmt LIKE 'UPDATE dbo.%' OR s.stmt LIKE 'DELETE FROM dbo.%');

    EXEC sys.sp_executesql @full;

    -- Totals after
    SELECT @e1 = ISNULL(SUM(qs.total_elapsed_time), 0), @w1 = ISNULL(SUM(qs.total_worker_time), 0),
           @n1 = ISNULL(SUM(qs.execution_count), 0),   @l1 = ISNULL(SUM(qs.total_logical_reads), 0),
           @p1 = ISNULL(SUM(qs.total_physical_reads), 0)
    FROM sys.dm_exec_query_stats qs
    CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) st
    CROSS APPLY (SELECT LTRIM(REPLACE(REPLACE(REPLACE(
                     SUBSTRING(st.text, qs.statement_start_offset / 2 + 1,
                         (CASE qs.statement_end_offset WHEN -1 THEN DATALENGTH(st.text)
                          ELSE qs.statement_end_offset END - qs.statement_start_offset) / 2 + 1),
                 CHAR(13), ' '), CHAR(10), ' '), CHAR(9), ' '))) AS s(stmt)
    WHERE st.text = @full
      AND (s.stmt LIKE 'INSERT INTO dbo.%' OR s.stmt LIKE 'UPDATE dbo.%' OR s.stmt LIKE 'DELETE FROM dbo.%');

    INSERT INTO dbo.results
        (workload, test, round_no, position, strategy,
         cpu_ms, elapsed_ms, logical_reads, physical_reads, ms_per_op, op_count)
    VALUES
        (@workload, @test, @round_no, @position, @strategy,
         (@w1 - @w0) / 1000.0,
         (@e1 - @e0) / 1000.0,
         @l1 - @l0,
         @p1 - @p0,
         (@e1 - @e0) / 1000.0 / NULLIF(@n1 - @n0, 0),
         @n1 - @n0);
END
GO

-- DML driver: for each round and strategy, batch (a) and batch (b),
-- each preceded by a restore and a warm-up. Restores all four copies at the end.
CREATE OR ALTER PROCEDURE dbo.usp_run_dml
    @workload    VARCHAR(10),
    @round_from  INT = 1,
    @round_to    INT = 10
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @r INT = @round_from, @p INT, @strategy VARCHAR(10), @db SYSNAME,
            @test VARCHAR(20), @tbl SYSNAME, @sql NVARCHAR(MAX), @msg NVARCHAR(200),
            @prefix VARCHAR(5) = CASE @workload WHEN 'tpcc' THEN 'TPCC_' ELSE 'TPCH_' END;

    WHILE @r <= @round_to
    BEGIN
        SET @p = 1;
        WHILE @p <= 4
        BEGIN
            SELECT @strategy = strategy FROM dbo.run_order
            WHERE workload = @workload AND round_no = @r AND position = @p;
            SET @db = @prefix + @strategy;

            DECLARE b CURSOR LOCAL FAST_FORWARD FOR
                SELECT test, tbl, sql_text FROM dbo.dml_batches
                WHERE workload = @workload ORDER BY test;
            OPEN b;
            FETCH NEXT FROM b INTO @test, @tbl, @sql;
            WHILE @@FETCH_STATUS = 0
            BEGIN
                SET @msg = CONCAT('Round ', @r, ', position ', @p, ': ', @db, ' ', @test,
                                  '   (', CONVERT(VARCHAR(8), SYSDATETIME(), 108), ')');
                RAISERROR(@msg, 0, 1) WITH NOWAIT;

                EXEC dbo.usp_restore @db = @db;
                EXEC dbo.usp_warm_table @db = @db, @tbl = @tbl;
                EXEC dbo.usp_measure_dml @db = @db, @sql = @sql, @workload = @workload,
                     @test = @test, @round_no = @r, @position = @p, @strategy = @strategy;

                FETCH NEXT FROM b INTO @test, @tbl, @sql;
            END
            CLOSE b; DEALLOCATE b;

            SET @p = @p + 1;
        END
        SET @r = @r + 1;
    END

    -- Leave all four copies clean for any later read tests (A6)
    RAISERROR('Restoring all four copies...', 0, 1) WITH NOWAIT;
    SET @db = @prefix + 'heap'; EXEC dbo.usp_restore @db = @db;
    SET @db = @prefix + 'ci';   EXEC dbo.usp_restore @db = @db;
    SET @db = @prefix + 'nci';  EXEC dbo.usp_restore @db = @db;
    SET @db = @prefix + 'cs';   EXEC dbo.usp_restore @db = @db;

    RAISERROR('Done.', 0, 1) WITH NOWAIT;
END
GO

-- =====================================================================
-- Step 4b: mixed workload driver (A7).
-- Part 1: add @loop_no to the measuring procedures (safe to re-run).
-- =====================================================================
USE BenchResults;
GO

CREATE OR ALTER PROCEDURE dbo.usp_measure
    @db          SYSNAME,
    @sql         NVARCHAR(MAX),
    @workload    VARCHAR(10),
    @test        VARCHAR(20),
    @round_no    INT          = NULL,
    @position    INT          = NULL,
    @strategy    VARCHAR(10),
    @query_name  VARCHAR(20)  = NULL,
    @cache       VARCHAR(10)  = NULL,
    @record      BIT          = 1,
    @loop_no     INT          = NULL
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
            (workload, test, round_no, position, strategy, query_name, cache, loop_no,
             cpu_ms, elapsed_ms, logical_reads, physical_reads, physical_reads_req)
        SELECT TOP (1)
             @workload, @test, @round_no, @position, @strategy, @query_name, @cache, @loop_no,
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

CREATE OR ALTER PROCEDURE dbo.usp_measure_dml
    @db        SYSNAME,
    @sql       NVARCHAR(MAX),
    @workload  VARCHAR(10),
    @test      VARCHAR(20),
    @round_no  INT          = NULL,
    @position  INT          = NULL,
    @strategy  VARCHAR(10),
    @loop_no   INT          = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @full NVARCHAR(MAX) = N'USE ' + QUOTENAME(@db) + N'; ' + @sql;
    DECLARE @e0 BIGINT, @w0 BIGINT, @n0 BIGINT, @l0 BIGINT, @p0 BIGINT,
            @e1 BIGINT, @w1 BIGINT, @n1 BIGINT, @l1 BIGINT, @p1 BIGINT;

    SELECT @e0 = ISNULL(SUM(qs.total_elapsed_time), 0), @w0 = ISNULL(SUM(qs.total_worker_time), 0),
           @n0 = ISNULL(SUM(qs.execution_count), 0),   @l0 = ISNULL(SUM(qs.total_logical_reads), 0),
           @p0 = ISNULL(SUM(qs.total_physical_reads), 0)
    FROM sys.dm_exec_query_stats qs
    CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) st
    CROSS APPLY (SELECT LTRIM(REPLACE(REPLACE(REPLACE(
                     SUBSTRING(st.text, qs.statement_start_offset / 2 + 1,
                         (CASE qs.statement_end_offset WHEN -1 THEN DATALENGTH(st.text)
                          ELSE qs.statement_end_offset END - qs.statement_start_offset) / 2 + 1),
                 CHAR(13), ' '), CHAR(10), ' '), CHAR(9), ' '))) AS s(stmt)
    WHERE st.text = @full
      AND (s.stmt LIKE 'INSERT INTO dbo.%' OR s.stmt LIKE 'UPDATE dbo.%' OR s.stmt LIKE 'DELETE FROM dbo.%');

    EXEC sys.sp_executesql @full;

    SELECT @e1 = ISNULL(SUM(qs.total_elapsed_time), 0), @w1 = ISNULL(SUM(qs.total_worker_time), 0),
           @n1 = ISNULL(SUM(qs.execution_count), 0),   @l1 = ISNULL(SUM(qs.total_logical_reads), 0),
           @p1 = ISNULL(SUM(qs.total_physical_reads), 0)
    FROM sys.dm_exec_query_stats qs
    CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) st
    CROSS APPLY (SELECT LTRIM(REPLACE(REPLACE(REPLACE(
                     SUBSTRING(st.text, qs.statement_start_offset / 2 + 1,
                         (CASE qs.statement_end_offset WHEN -1 THEN DATALENGTH(st.text)
                          ELSE qs.statement_end_offset END - qs.statement_start_offset) / 2 + 1),
                 CHAR(13), ' '), CHAR(10), ' '), CHAR(9), ' '))) AS s(stmt)
    WHERE st.text = @full
      AND (s.stmt LIKE 'INSERT INTO dbo.%' OR s.stmt LIKE 'UPDATE dbo.%' OR s.stmt LIKE 'DELETE FROM dbo.%');

    INSERT INTO dbo.results
        (workload, test, round_no, position, strategy, loop_no,
         cpu_ms, elapsed_ms, logical_reads, physical_reads, ms_per_op, op_count)
    VALUES
        (@workload, @test, @round_no, @position, @strategy, @loop_no,
         (@w1 - @w0) / 1000.0,
         (@e1 - @e0) / 1000.0,
         @l1 - @l0,
         @p1 - @p0,
         (@e1 - @e0) / 1000.0 / NULLIF(@n1 - @n0, 0),
         @n1 - @n0);
END
GO

-- =====================================================================
-- Part 2: the 30 order keys for the mixed workload's UPDATEs (10 loops x 3),
-- spread evenly over all orders. orders is identical in every copy.
-- RUN ONCE ONLY.
-- =====================================================================
/*
CREATE TABLE dbo.mixed_keys (n INT PRIMARY KEY, orderkey BIGINT NOT NULL);

INSERT INTO dbo.mixed_keys (n, orderkey)
SELECT ROW_NUMBER() OVER (ORDER BY o_orderkey), o_orderkey
FROM (
    SELECT o_orderkey, ROW_NUMBER() OVER (ORDER BY o_orderkey) AS rn
    FROM TPCH_heap.dbo.orders
) AS t
WHERE rn % 50000 = 0
  AND rn <= 30 * 50000;
GO
*/

-- =====================================================================
-- Part 3: mixed workload driver (safe to re-run).
-- Runs the mixed workload once per strategy, in the order of the given
-- round of the TPC-H run order (A7 uses round 1).
-- =====================================================================
CREATE OR ALTER PROCEDURE dbo.usp_run_mixed
    @order_round  INT = 1,     -- which round of run_order sets the strategy order
    @loops        INT = 10
AS
BEGIN
    SET NOCOUNT ON;

    -- 8 DML operations for one loop; {loop} is replaced by the loop number
    DECLARE @template NVARCHAR(MAX) = N'
DECLARE @mx_dml INT = 1, @mx_upd_key BIGINT, @mx_del_key BIGINT;
WHILE @mx_dml <= 8
BEGIN
    IF @mx_dml <= 4
    BEGIN
        INSERT INTO dbo.lineitem
            (l_shipdate, l_orderkey, l_discount, l_extendedprice, l_suppkey,
             l_quantity, l_returnflag, l_partkey, l_linestatus, l_tax,
             l_commitdate, l_receiptdate, l_shipmode, l_linenumber,
             l_shipinstruct, l_comment)
        VALUES
            (DATEADD(day, ({loop} * @mx_dml) % 365, ''1996-01-01''),
             6000000 + ({loop} * 100) + @mx_dml,
             0.05 + (@mx_dml % 5) * 0.01, 1000.00 + @mx_dml, (@mx_dml % 9999) + 1,
             (@mx_dml % 50) + 1, ''N'', (@mx_dml % 199999) + 1, ''O'', 0.08,
             DATEADD(day, ({loop} * @mx_dml) % 365 + 30, ''1996-01-01''),
             DATEADD(day, ({loop} * @mx_dml) % 365 + 60, ''1996-01-01''),
             ''SHIP'', 1, ''DELIVER IN PERSON'', ''mixed_test'');
    END
    ELSE IF @mx_dml <= 7
    BEGIN
        SELECT @mx_upd_key = orderkey FROM BenchResults.dbo.mixed_keys
        WHERE n = ({loop} - 1) * 3 + (@mx_dml - 4);
        UPDATE dbo.lineitem
        SET l_discount = 0.05 + (@mx_dml % 5) * 0.01
        WHERE l_orderkey = @mx_upd_key AND l_linenumber = 1;
    END
        ELSE
    BEGIN
        SET @mx_del_key = 6000000 + ({loop} * 100) + 1;
        DELETE FROM dbo.lineitem
        WHERE l_orderkey = @mx_del_key AND l_linenumber = 1;
    END
    SET @mx_dml = @mx_dml + 1;
END';

    DECLARE @p INT = 1, @loop INT, @strategy VARCHAR(10), @db SYSNAME,
            @dml NVARCHAR(MAX), @q6 NVARCHAR(MAX), @q1 NVARCHAR(MAX), @msg NVARCHAR(200);

    SELECT @q6 = sql_text FROM dbo.queries WHERE workload = 'tpch' AND query_name = 'Q6';
    SELECT @q1 = sql_text FROM dbo.queries WHERE workload = 'tpch' AND query_name = 'Q1';

    WHILE @p <= 4
    BEGIN
        SELECT @strategy = strategy FROM dbo.run_order
        WHERE workload = 'tpch' AND round_no = @order_round AND position = @p;
        SET @db = 'TPCH_' + @strategy;

        SET @msg = CONCAT('Mixed workload, position ', @p, ': ', @db,
                          '   (', CONVERT(VARCHAR(8), SYSDATETIME(), 108), ')');
        RAISERROR(@msg, 0, 1) WITH NOWAIT;

        -- 1. Restore, 2. prime Q6 and Q1, 3. cold reset (loop 1 starts cold)
        EXEC dbo.usp_restore @db = @db;
        EXEC dbo.usp_measure @db = @db, @sql = @q6, @workload = 'tpch', @test = 'mixed',
             @strategy = @strategy, @record = 0;
        EXEC dbo.usp_measure @db = @db, @sql = @q1, @workload = 'tpch', @test = 'mixed',
             @strategy = @strategy, @record = 0;
        EXEC dbo.usp_cold_reset @db = @db;

        -- 4. The loops: DML, Q6, Q1, each measured separately
        SET @loop = 1;
        WHILE @loop <= @loops
        BEGIN
            SET @dml = REPLACE(@template, N'{loop}', CAST(@loop AS NVARCHAR(10)));

            EXEC dbo.usp_measure_dml @db = @db, @sql = @dml, @workload = 'tpch',
                 @test = 'mixed_dml', @position = @p, @strategy = @strategy, @loop_no = @loop;
            EXEC dbo.usp_measure @db = @db, @sql = @q6, @workload = 'tpch', @test = 'mixed',
                 @position = @p, @strategy = @strategy, @query_name = 'Q6', @loop_no = @loop;
            EXEC dbo.usp_measure @db = @db, @sql = @q1, @workload = 'tpch', @test = 'mixed',
                 @position = @p, @strategy = @strategy, @query_name = 'Q1', @loop_no = @loop;

            SET @loop = @loop + 1;
        END

        SET @p = @p + 1;
    END

    -- Leave all four copies clean
    RAISERROR('Restoring all four copies...', 0, 1) WITH NOWAIT;
    EXEC dbo.usp_restore @db = 'TPCH_heap';
    EXEC dbo.usp_restore @db = 'TPCH_ci';
    EXEC dbo.usp_restore @db = 'TPCH_nci';
    EXEC dbo.usp_restore @db = 'TPCH_cs';

    RAISERROR('Done.', 0, 1) WITH NOWAIT;
END
GO
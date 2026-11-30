/* =====================================================================
   05_c_mixed_replicates.sql  -  review point 2c
   ---------------------------------------------------------------------
   Mixed workload, 5 independent replicates per strategy (20 runs), in a
   random order that is saved in dbo.x_order (test 'c_mixed').

   Every run is the procedure of dbo.usp_run_mixed in Benchmark_Driver.sql,
   unchanged: restore the copy (usp_restore), prime Q6 and Q1, cold reset
   (usp_cold_reset), then 10 loops of the same 8 DML operations (same
   template, same keys from dbo.mixed_keys), Q6 and Q1, measured with
   usp_measure_dml and usp_measure.

   Results go to dbo.results like the original run, but with
       test     = 'mixed5_dml' (DML part) or 'mixed5' (Q6, Q1)
       round_no = replicate (1-5)
       position = position of the run in the random order (1-20)
   so they never mix with the original rows (test 'mixed' / 'mixed_dml', and the
   rows of a first attempt, 'mixed_rep' / 'mixed_rep_dml', whose DML timings
   were invalid because the plan cache was not cleared between replicates).
   All four copies are restored at the end, as in the driver.
   Unit of analysis: the replicate (median of loops 2-10 per run).
   Runtime: roughly 40-60 minutes.
   ===================================================================== */
USE BenchResults;
SET NOCOUNT ON;

DECLARE @run_id varchar(40) = 'c_' + CONVERT(varchar(19), SYSDATETIME(), 126);
DECLARE @reps int = 5, @loops int = 10;
DECLARE @first_id int = (SELECT ISNULL(MAX(id), 0) FROM dbo.results);

/* 8 DML operations for one loop, copied unchanged from dbo.usp_run_mixed */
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

DECLARE @q6 NVARCHAR(MAX), @q1 NVARCHAR(MAX);
SELECT @q6 = sql_text FROM dbo.queries WHERE workload = 'tpch' AND query_name = 'Q6';
SELECT @q1 = sql_text FROM dbo.queries WHERE workload = 'tpch' AND query_name = 'Q1';

/* random run order: 5 replicates x 4 strategies */
DECLARE @s TABLE (n int PRIMARY KEY, strategy varchar(10));
INSERT @s VALUES (1, 'heap'), (2, 'ci'), (3, 'nci'), (4, 'cs');

DECLARE @runs TABLE (position int PRIMARY KEY, strategy varchar(10), rep int);
INSERT @runs (position, strategy, rep)
SELECT ROW_NUMBER() OVER (ORDER BY NEWID()), s.strategy, 0
FROM @s AS s CROSS JOIN (SELECT TOP (@reps) 1 AS x FROM sys.all_objects) AS r;
UPDATE r SET rep = x.rep
FROM @runs AS r
JOIN (SELECT position, ROW_NUMBER() OVER (PARTITION BY strategy ORDER BY position) AS rep FROM @runs) AS x
  ON x.position = r.position;
INSERT dbo.x_order (run_id, test, round_no, position, item)
SELECT @run_id, 'c_mixed', rep, position, strategy FROM @runs;

DECLARE @pos int = 1, @total int = (SELECT COUNT(*) FROM @runs), @rep int, @loop int,
        @strategy varchar(10), @db sysname, @dml nvarchar(max), @msg nvarchar(200);

WHILE @pos <= @total
BEGIN
    SELECT @strategy = strategy, @rep = rep FROM @runs WHERE position = @pos;
    SET @db = N'TPCH_' + @strategy;
    SET @msg = CONCAT('C|run ', @pos, ' of ', @total, ': ', @db, ', replicate ', @rep,
                      '   (', CONVERT(varchar(8), SYSDATETIME(), 108), ')');
    RAISERROR(@msg, 0, 1) WITH NOWAIT;

    -- 1. restore, 2. prime Q6 and Q1, 3. cold reset (loop 1 starts cold)
    EXEC dbo.usp_restore @db = @db;
    -- Clear the plan cache once per run. The DML batches run from BenchResults, so
    -- their cached plans survive the restore; in a later replicate their statements
    -- would recompile against the restored copy and reset the statistics that
    -- usp_measure_dml takes the difference of. With the cache cleared, every loop's
    -- batch starts fresh, exactly as in the original single run.
    DBCC FREEPROCCACHE WITH NO_INFOMSGS;
    EXEC dbo.usp_measure @db = @db, @sql = @q6, @workload = 'tpch', @test = 'mixed5',
         @strategy = @strategy, @record = 0;
    EXEC dbo.usp_measure @db = @db, @sql = @q1, @workload = 'tpch', @test = 'mixed5',
         @strategy = @strategy, @record = 0;
    EXEC dbo.usp_cold_reset @db = @db;

    -- 4. the loops: DML, Q6, Q1, each measured separately
    SET @loop = 1;
    WHILE @loop <= @loops
    BEGIN
        SET @dml = REPLACE(@template, N'{loop}', CAST(@loop AS nvarchar(10)));
        EXEC dbo.usp_measure_dml @db = @db, @sql = @dml, @workload = 'tpch', @test = 'mixed5_dml',
             @round_no = @rep, @position = @pos, @strategy = @strategy, @loop_no = @loop;
        EXEC dbo.usp_measure @db = @db, @sql = @q6, @workload = 'tpch', @test = 'mixed5',
             @round_no = @rep, @position = @pos, @strategy = @strategy, @query_name = 'Q6', @loop_no = @loop;
        EXEC dbo.usp_measure @db = @db, @sql = @q1, @workload = 'tpch', @test = 'mixed5',
             @round_no = @rep, @position = @pos, @strategy = @strategy, @query_name = 'Q1', @loop_no = @loop;
        SET @loop += 1;
    END;
    SET @pos += 1;
END;

RAISERROR('Restoring all four copies...', 0, 1) WITH NOWAIT;
EXEC dbo.usp_restore @db = 'TPCH_heap';
EXEC dbo.usp_restore @db = 'TPCH_ci';
EXEC dbo.usp_restore @db = 'TPCH_nci';
EXEC dbo.usp_restore @db = 'TPCH_cs';

/* checks and per-replicate summary (loops 2-10) */
SELECT test, strategy, COUNT(*) AS n_rows, MIN(op_count) AS min_op_count, MAX(op_count) AS max_op_count
FROM dbo.results
WHERE id > @first_id AND test IN ('mixed5', 'mixed5_dml')
GROUP BY test, strategy ORDER BY test, strategy;

SELECT DISTINCT strategy, round_no AS rep, ISNULL(query_name, 'DML') AS part,
       PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY elapsed_ms)
           OVER (PARTITION BY strategy, round_no, ISNULL(query_name, 'DML')) AS median_elapsed_ms_loops_2_10
FROM dbo.results
WHERE id > @first_id AND test IN ('mixed5', 'mixed5_dml') AND loop_no >= 2
ORDER BY strategy, rep, part;
GO

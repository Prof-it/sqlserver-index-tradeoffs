/* =====================================================================
   04_b_dml_plans.sql  -  review point 2b
   ---------------------------------------------------------------------
   Actual plans of one INSERT, one UPDATE and one DELETE of the key-aligned
   batch on lineitem, for each strategy. The plans show how each strategy
   finds the row: seek on the clustered key, scan of the covering index's
   leaf level, or scan of the heap (also for the heap that carries the
   non-clustered columnstore index).

   The statements are those of the key-aligned batch (dml_b) in
   Benchmark_Driver.sql: the UPDATE locates one existing row by
   (l_orderkey, l_linenumber) and sets l_discount; the DELETE removes the
   row the INSERT added (key 6000001, above all existing keys).
   Each copy is restored from its backup afterwards (dbo.usp_restore).
   Runtime: about 5 minutes (four restores).
   ===================================================================== */
USE BenchResults;
SET NOCOUNT ON;

DECLARE @run_id varchar(40) = 'b_' + CONVERT(varchar(19), SYSDATETIME(), 126);

DECLARE @db TABLE (n int PRIMARY KEY, db sysname, strategy varchar(10));
INSERT @db VALUES (1, 'TPCH_heap', 'heap'), (2, 'TPCH_ci', 'ci'), (3, 'TPCH_nci', 'nci'), (4, 'TPCH_cs', 'cs');

/* keys, as in the key-aligned batch of Benchmark_Driver.sql (dml_b):
   @k  = the 220th of its 440 UPDATE keys (every 3,400th order of dbo.orders)
   @nk = the key of a new line item, 6000000 + 1 (above all existing keys) */
DECLARE @k int, @nk int = 6000001;
SELECT @k = o_orderkey
FROM (SELECT o_orderkey, ROW_NUMBER() OVER (ORDER BY o_orderkey) AS rn FROM TPCH_heap.dbo.orders) AS t
WHERE rn = 220 * 3400;
RAISERROR('UPDATE key %d, new key %d', 0, 1, @k, @nk) WITH NOWAIT;

/* The three statements exactly as in dml_b. Keys go into local variables first,
   as in the batch, so the optimiser sees variables, not sniffed parameters. */
DECLARE @ins nvarchar(max) = N'/*#TAG#*/
DECLARE @lmix_i INT = 1, @key BIGINT = @p1;
INSERT INTO dbo.lineitem
    (l_shipdate, l_orderkey, l_discount, l_extendedprice, l_suppkey,
     l_quantity, l_returnflag, l_partkey, l_linestatus, l_tax,
     l_commitdate, l_receiptdate, l_shipmode, l_linenumber,
     l_shipinstruct, l_comment)
VALUES
    (DATEADD(day, @lmix_i % 365, ''1996-01-01''), @key,
     0.05 + (@lmix_i % 5) * 0.01, 1000.00 + @lmix_i, (@lmix_i % 9999) + 1,
     (@lmix_i % 50) + 1, ''N'', (@lmix_i % 199999) + 1, ''O'', 0.08,
     DATEADD(day, (@lmix_i % 365) + 30, ''1996-01-01''),
     DATEADD(day, (@lmix_i % 365) + 60, ''1996-01-01''),
     ''SHIP'', 1, ''DELIVER IN PERSON'', ''test comment'');';
DECLARE @upd nvarchar(max) = N'/*#TAG#*/
DECLARE @lmix_i INT = 45, @upd_key BIGINT = @p2;
UPDATE dbo.lineitem
SET l_discount = 0.05 + (@lmix_i % 5) * 0.01
WHERE l_orderkey = @upd_key AND l_linenumber = 1;';
DECLARE @del nvarchar(max) = N'/*#TAG#*/
DECLARE @ldel_k INT = @p1 - 6000000;
DELETE FROM dbo.lineitem
WHERE l_orderkey = 6000000 + @ldel_k AND l_linenumber = 1;';

DECLARE @i int = 1, @dbn sysname, @st varchar(10), @tag nvarchar(200);
WHILE @i <= 4
BEGIN
    SELECT @dbn = db, @st = strategy FROM @db WHERE n = @i;
    EXEC dbo.x_plan_stats @dbn, 1;

    SET @tag = N'xB' + @dbn + N'ins';
    EXEC dbo.x_measure @run_id, @dbn, @ins, @tag, 'b_dml', @st, @query = 'insert', @op_count = 1, @p1 = @nk, @p2 = @k;
    EXEC dbo.x_capture_plan @run_id, @tag, 'b_plan', @dbn, @st, NULL, 'insert';

    SET @tag = N'xB' + @dbn + N'upd';
    EXEC dbo.x_measure @run_id, @dbn, @upd, @tag, 'b_dml', @st, @query = 'update', @op_count = 1, @p1 = @nk, @p2 = @k;
    EXEC dbo.x_capture_plan @run_id, @tag, 'b_plan', @dbn, @st, NULL, 'update';

    SET @tag = N'xB' + @dbn + N'del';
    EXEC dbo.x_measure @run_id, @dbn, @del, @tag, 'b_dml', @st, @query = 'delete', @op_count = 1, @p1 = @nk, @p2 = @k;
    EXEC dbo.x_capture_plan @run_id, @tag, 'b_plan', @dbn, @st, NULL, 'delete';

    EXEC dbo.x_plan_stats @dbn, 0;
    EXEC dbo.usp_restore @db = @dbn;     -- undo the UPDATE, as the driver does after every batch
    SET @i += 1;
END;

/* how each strategy reaches lineitem in the three statements */
SELECT strategy, query_name, node_id, physical_op, logical_op, exec_mode, object_index, index_kind,
       storage, actual_rows, actual_rows_read, last_logical_reads
FROM dbo.x_plan_operators
WHERE run_id = @run_id
ORDER BY CASE strategy WHEN 'heap' THEN 1 WHEN 'ci' THEN 2 WHEN 'nci' THEN 3 ELSE 4 END,
         CASE query_name WHEN 'insert' THEN 1 WHEN 'update' THEN 2 ELSE 3 END, node_id;

SELECT strategy, query_name, executions, elapsed_ms, logical_reads
FROM dbo.x_results WHERE run_id = @run_id AND test = 'b_dml' ORDER BY id;
GO

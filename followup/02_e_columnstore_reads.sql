/* =====================================================================
   02_e_columnstore_reads.sql  -  review point 2e
   ---------------------------------------------------------------------
   Question: are columnstore logical reads 2.4-2.9 times higher cold than
   warm because last_logical_reads counts LOB (segment) reads?

   For the columnstore copies, and the covering-index copies as a rowstore
   reference, every read query runs cold, then once unrecorded, then warm,
   in 3 rounds. The query texts are taken unchanged from dbo.queries
   (Benchmark_Driver.sql). For each measured execution we record the
   logical reads from sys.dm_exec_query_stats (the counter the original
   driver used) and, in the same execution, SET STATISTICS IO prints the
   split into logical reads, LOB logical reads, read-ahead reads and segment
   reads. That output goes to the log file (run this script with sqlcmd -o,
   see run_all.ps1). Every execution is preceded by a line
   "E|db|query|cache|round" and followed by "E|qs_logical_reads=...", so the
   two can be matched.

   At the end, the physical size of each columnstore index is listed
   (LOB pages, row groups), to compare with the read counts.
   Runtime: about 15 minutes (each cold run waits 10 s, as before).
   ===================================================================== */
USE BenchResults;
SET NOCOUNT ON;

DECLARE @run_id varchar(40) = 'e_' + CONVERT(varchar(19), SYSDATETIME(), 126);
DECLARE @rounds int = 3;

DECLARE @db TABLE (n int IDENTITY(1,1), db sysname, wl varchar(10), strategy varchar(10));
INSERT @db (db, wl, strategy) VALUES
    ('TPCH_cs', 'tpch', 'cs'), ('TPCH_nci', 'tpch', 'nci'),
    ('TPCC_cs', 'tpcc', 'cs'), ('TPCC_nci', 'tpcc', 'nci');

DECLARE @i int = 1, @seq int, @maxseq int, @r int, @k int,
        @dbn sysname, @wl varchar(10), @st varchar(10), @qn varchar(20),
        @text nvarchar(max), @sql nvarchar(max), @tag nvarchar(200), @lr bigint, @c varchar(5), @t varchar(20);

WHILE @i <= (SELECT MAX(n) FROM @db)
BEGIN
    SELECT @dbn = db, @wl = wl, @st = strategy FROM @db WHERE n = @i;
    SELECT @maxseq = MAX(run_seq) FROM dbo.queries WHERE workload = @wl;

    /* compile every query once (test e_compile) */
    SET @seq = 1;
    WHILE @seq <= @maxseq
    BEGIN
        SELECT @qn = query_name, @text = sql_text FROM dbo.queries WHERE workload = @wl AND run_seq = @seq;
        SET @sql = N'/*#TAG#*/ SET STATISTICS IO ON;' + @text + N'
SET STATISTICS IO OFF;';
        SET @tag = N'xE' + @dbn + N'Q' + @qn;
        EXEC dbo.x_measure @run_id, @dbn, @sql, @tag, 'e_compile', @st, @query = @qn;
        SET @seq += 1;
    END;

    SET @r = 1;
    WHILE @r <= @rounds
    BEGIN
        SET @seq = 1;
        WHILE @seq <= @maxseq
        BEGIN
            SELECT @qn = query_name, @text = sql_text FROM dbo.queries WHERE workload = @wl AND run_seq = @seq;
            SET @sql = N'/*#TAG#*/ SET STATISTICS IO ON;' + @text + N'
SET STATISTICS IO OFF;';
            SET @tag = N'xE' + @dbn + N'Q' + @qn;

            SET @k = 1;
            WHILE @k <= 3          -- 1 = cold, 2 = unrecorded warm-up, 3 = warm
            BEGIN
                IF @k = 1 EXEC dbo.usp_cold_reset @db = @dbn;
                SET @c = CASE @k WHEN 1 THEN 'cold' WHEN 2 THEN 'wup' ELSE 'warm' END;
                SET @t = CASE WHEN @k = 2 THEN 'e_warmup' ELSE 'e_reads' END;
                RAISERROR('E|%s|%s|%s|round %d', 0, 1, @dbn, @qn, @c, @r) WITH NOWAIT;
                EXEC dbo.x_measure @run_id, @dbn, @sql, @tag,
                     @test = @t,
                     @strategy = @st, @query = @qn, @cache = @c, @round = @r;
                SELECT TOP (1) @lr = logical_reads FROM dbo.x_results ORDER BY id DESC;
                RAISERROR('E|qs_logical_reads=%I64d', 0, 1, @lr) WITH NOWAIT;
                SET @k += 1;
            END;
            SET @seq += 1;
        END;
        SET @r += 1;
    END;
    SET @i += 1;
END;

/* physical size of the indexes */
DECLARE @phys nvarchar(max) = N'
SELECT DB_NAME() AS db, OBJECT_NAME(ps.object_id) AS table_name, i.name AS index_name, i.type_desc,
       ps.in_row_used_page_count, ps.lob_used_page_count, ps.row_count
FROM sys.dm_db_partition_stats AS ps
JOIN sys.indexes AS i ON i.object_id = ps.object_id AND i.index_id = ps.index_id
WHERE ps.object_id IN (OBJECT_ID(''dbo.lineitem''), OBJECT_ID(''dbo.orders_test''));
SELECT DB_NAME() AS db, OBJECT_NAME(object_id) AS table_name, state_desc,
       COUNT(*) AS row_groups, SUM(total_rows) AS total_rows, SUM(deleted_rows) AS deleted_rows,
       SUM(size_in_bytes) / 8192 AS size_pages
FROM sys.dm_db_column_store_row_group_physical_stats
GROUP BY object_id, state_desc;';
EXEC TPCH_cs.sys.sp_executesql @phys;
EXEC TPCC_cs.sys.sp_executesql @phys;

/* overview of the recorded counter */
SELECT db_name, query_name, cache, COUNT(*) AS n,
       MIN(logical_reads) AS min_logical_reads, MAX(logical_reads) AS max_logical_reads,
       MAX(physical_reads) AS max_physical_reads
FROM dbo.x_results
WHERE run_id = @run_id AND test = 'e_reads'
GROUP BY db_name, query_name, cache
ORDER BY db_name, query_name, cache;
GO

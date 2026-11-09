-- =====================================================================
-- Experiment definition. The measurements are run automatically by
-- Benchmark_Driver.sql, which executes these queries and batches and
-- stores every result in the BenchResults database. This file documents
-- the setup, queries and procedures, and can also be used for manual runs.
-- Timing: the driver uses SQL Server's per-query statistics (microsecond
-- precision), because SYSDATETIME() only advances in ~15.6 ms steps on
-- this machine; the SYSDATETIME() timing below is for manual runs only.
-- =====================================================================

-- Create database for TPC-C schema
CREATE DATABASE ThesisDB_TPCC;

--Create database for TPC-H schema
CREATE DATABASE ThesisDB_TPCH;

-- Server configuration (A4). Run once.
-- max server memory set to 6 GB on an 8 GB machine; MAXDOP (4) and
-- cost threshold for parallelism (5) left at their existing values.

--EXEC sp_configure 'show advanced options', 1;
--RECONFIGURE;

--EXEC sp_configure 'max server memory (MB)', 6144;
--RECONFIGURE;

USE ThesisDB_TPCH;
USE ThesisDB_TPCC;

-- Creating table for index strategy comparison wtih custom queries under OLTP workload
SELECT *
INTO orders_test
FROM orders;

-- Creating backup of initial state of table
-- RUN ONCE ONLY, right after loading. Kept commented out to prevent accidental re-runs.
--USE master;
--
--BACKUP DATABASE ThesisDB_TPCC
--TO DISK = 'ThesisDB_TPCC_Clean.bak'
--WITH CHECKSUM;

-- A5 setup: one database copy per strategy, restored from the clean backup.
-- RUN ONCE ONLY. Kept commented out to prevent accidental re-runs.

/*
USE master;

RESTORE DATABASE TPCC_heap
FROM DISK = 'ThesisDB_TPCC_Clean.bak'
WITH FILE = 1,
     MOVE 'ThesisDB_TPCC'     TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCC_heap.mdf',
     MOVE 'ThesisDB_TPCC_log' TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCC_heap_log.ldf';


USE master;

RESTORE DATABASE TPCC_ci
FROM DISK = 'ThesisDB_TPCC_Clean.bak'
WITH FILE = 1,
     MOVE 'ThesisDB_TPCC'     TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCC_ci.mdf',
     MOVE 'ThesisDB_TPCC_log' TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCC_ci_log.ldf';


USE master;

RESTORE DATABASE TPCC_nci
FROM DISK = 'ThesisDB_TPCC_Clean.bak'
WITH FILE = 1,
     MOVE 'ThesisDB_TPCC'     TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCC_nci.mdf',
     MOVE 'ThesisDB_TPCC_log' TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCC_nci_log.ldf';

USE master;

RESTORE DATABASE TPCC_cs
FROM DISK = 'ThesisDB_TPCC_Clean.bak'
WITH FILE = 1,
     MOVE 'ThesisDB_TPCC'     TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCC_cs.mdf',
     MOVE 'ThesisDB_TPCC_log' TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCC_cs_log.ldf'; 
     
-- Heap: no index, just compact it
USE TPCC_heap;
ALTER TABLE orders_test REBUILD;

-- Clustered index
USE TPCC_ci;
CREATE CLUSTERED INDEX idx_clustered
ON orders_test(o_w_id, o_d_id, o_id);

-- Non-clustered covering index
USE TPCC_nci;
CREATE NONCLUSTERED INDEX idx_nonclustered
ON orders_test(o_w_id, o_d_id)
INCLUDE (o_id, o_c_id, o_entry_d, o_ol_cnt);

-- Columnstore index
USE TPCC_cs;
CREATE COLUMNSTORE INDEX idx_columnstore
ON orders_test(o_id, o_d_id, o_w_id, o_c_id, o_carrier_id, o_ol_cnt, o_all_local, o_entry_d);     
 
-- Verifying every copy
SELECT 'TPCC_heap' AS db, name, type_desc
FROM TPCC_heap.sys.indexes WHERE object_id = OBJECT_ID('TPCC_heap.dbo.orders_test')
UNION ALL
SELECT 'TPCC_ci', name, type_desc
FROM TPCC_ci.sys.indexes WHERE object_id = OBJECT_ID('TPCC_ci.dbo.orders_test')
UNION ALL
SELECT 'TPCC_nci', name, type_desc
FROM TPCC_nci.sys.indexes WHERE object_id = OBJECT_ID('TPCC_nci.dbo.orders_test')
UNION ALL
SELECT 'TPCC_cs', name, type_desc
FROM TPCC_cs.sys.indexes WHERE object_id = OBJECT_ID('TPCC_cs.dbo.orders_test');

-- Backing up databases for each index
USE master;

-- Heap backup
BACKUP DATABASE TPCC_heap TO DISK = 'TPCC_heap_clean.bak' WITH CHECKSUM;

-- Clustered index backup
BACKUP DATABASE TPCC_ci   TO DISK = 'TPCC_ci_clean.bak'   WITH CHECKSUM;

-- Non-clustered index backup
BACKUP DATABASE TPCC_nci  TO DISK = 'TPCC_nci_clean.bak'  WITH CHECKSUM;

--Columnstore backup
BACKUP DATABASE TPCC_cs   TO DISK = 'TPCC_cs_clean.bak'   WITH CHECKSUM;
 */

-- Randomized run order (A5). Generated ONCE; output saved as
-- results_v2/run_order_tpcc.csv. Re-running produces a different order,
-- so the saved file is the order actually used.
/*WITH rounds AS (
    SELECT TOP 10 ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS round_no
    FROM sys.objects
),
strategies AS (
    SELECT strategy FROM (VALUES ('heap'), ('ci'), ('nci'), ('cs')) AS s(strategy)
)
SELECT r.round_no,
       ROW_NUMBER() OVER (PARTITION BY r.round_no ORDER BY NEWID()) AS position,
       s.strategy
FROM rounds r
CROSS JOIN strategies s
ORDER BY r.round_no, position;
*/

-- Restore ThesisDB_TPCC to its clean state (used for one-off checks)
USE master;

ALTER DATABASE ThesisDB_TPCC SET SINGLE_USER WITH ROLLBACK IMMEDIATE;

RESTORE DATABASE ThesisDB_TPCC
FROM DISK = 'ThesisDB_TPCC_Clean.bak'
WITH FILE = 1, REPLACE;

ALTER DATABASE ThesisDB_TPCC SET MULTI_USER;

USE ThesisDB_TPCC;

-- Heap rebuild: compacts ThesisDB_TPCC's heap after the restore
ALTER TABLE orders_test REBUILD;

-- Run procedure (A5): 10 rounds. In each round, run every strategy once,
-- in the order given by results_v2/run_order_tpcc.csv. For each strategy:
--   1. USE the strategy's database
--   2. Cold: for EACH query, run the cold cache block, then the query (record)
--   3. Warm-up: run the three blocks once more (discard)
--   4. Warm: run the three blocks again (record; must show 0 physical/read-ahead)

-- Strategy under test (A5): TPCC_heap | TPCC_ci | TPCC_nci | TPCC_cs
USE TPCC_heap;

-- Cold cache condition
CHECKPOINT;
DBCC DROPCLEANBUFFERS;
WAITFOR DELAY '00:00:10';

-- Point lookup query
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

DECLARE @o_id INT, @o_c_id INT, @o_entry_d DATETIME, @o_ol_cnt INT;

SELECT  @o_id = o_id, 
        @o_c_id = o_c_id, 
        @o_entry_d = o_entry_d,
        @o_ol_cnt = o_ol_cnt
FROM orders_test
WHERE   o_w_id = 5
    AND o_d_id = 3;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

-- Range Scan query
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

DECLARE @r_o_id INT, @r_o_c_id INT, @r_o_entry_d DATETIME, @r_o_ol_cnt INT;

SELECT  @r_o_id = o_id,
        @r_o_c_id = o_c_id, 
        @r_o_entry_d = o_entry_d,
        @r_o_ol_cnt = o_ol_cnt
FROM orders_test
WHERE o_w_id BETWEEN 3 AND 7;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

-- Aggregation query
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

DECLARE @a_o_w_id INT, @a_o_d_id INT, @a_order_count INT, @a_total_items INT, @a_avg_items INT;

SELECT  @a_o_w_id = o_w_id,
        @a_o_d_id = o_d_id, 
        @a_order_count = COUNT(*),
        @a_total_items = SUM(o_ol_cnt),
        @a_avg_items = AVG(o_ol_cnt)
FROM orders_test
GROUP BY o_w_id, o_d_id
ORDER BY o_w_id, o_d_id;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

-- Warm-up run (A4): before each warm measurement, run the point lookup,
-- range scan and aggregation blocks once more and discard the results.
-- Warm runs are only valid if they show 0 physical and 0 read-ahead reads.

-- Storage cost: run once in each strategy database and record data and index_size separately
EXEC sp_spaceused 'orders_test';

-- DML run procedure (A6): 10 rounds, strategy order from
-- results_v2/run_order_tpcc.csv. For each strategy in a round:
--   1. Run its restore section
--   1b. Warm the table: read it once through every index (not timed)
--   2. Run batch (a) and record insert_ms_per_operation
--   3. Run its restore section again, then warm the table again
--   4. Run batch (b) and record mixed_ms_per_operation
-- After all DML runs, restore all four copies before any read tests.

-- Strategy restore (A6): before EACH DML run, run ONLY the section for the
-- strategy under test. Each restores that copy from its own clean backup.
-- Heap restore section
USE master;

ALTER DATABASE TPCC_heap SET SINGLE_USER WITH ROLLBACK IMMEDIATE;

RESTORE DATABASE TPCC_heap
FROM DISK = 'TPCC_heap_clean.bak'
WITH FILE = 1, REPLACE;

ALTER DATABASE TPCC_heap SET MULTI_USER;

USE TPCC_heap;

-- Clustered index restore section
USE master;

ALTER DATABASE TPCC_ci SET SINGLE_USER WITH ROLLBACK IMMEDIATE;

RESTORE DATABASE TPCC_ci
FROM DISK = 'TPCC_ci_clean.bak'
WITH FILE = 1, REPLACE;

ALTER DATABASE TPCC_ci SET MULTI_USER;

USE TPCC_ci;

-- Non-clustered index restore section
USE master;

ALTER DATABASE TPCC_nci SET SINGLE_USER WITH ROLLBACK IMMEDIATE;

RESTORE DATABASE TPCC_nci
FROM DISK = 'TPCC_nci_clean.bak'
WITH FILE = 1, REPLACE;

ALTER DATABASE TPCC_nci SET MULTI_USER;

USE TPCC_nci;

-- Columnstore restore section
USE master;

ALTER DATABASE TPCC_cs SET SINGLE_USER WITH ROLLBACK IMMEDIATE;

RESTORE DATABASE TPCC_cs
FROM DISK = 'TPCC_cs_clean.bak'
WITH FILE = 1, REPLACE;

ALTER DATABASE TPCC_cs SET MULTI_USER;

USE TPCC_cs;

-- DML test (a), A6: insert-only batch. 1,000 single-row INSERTs.
-- Measures index maintenance cost: no existing rows need to be found.
DECLARE @ins_start DATETIME2(7) = SYSDATETIME();
DECLARE @ins_i INT = 1;

WHILE @ins_i <= 1000
BEGIN
        INSERT INTO dbo.orders_test 
            (o_id, o_d_id, o_w_id, o_c_id, o_carrier_id, o_ol_cnt, o_all_local, o_entry_d)
        VALUES 
            (300000 + @ins_i, (@ins_i % 10) + 1, (@ins_i % 10) + 1, (@ins_i % 3000) + 1, 1, 5, 1, GETDATE());

        SET @ins_i = @ins_i + 1;
END

DECLARE @ins_end DATETIME2(7) = SYSDATETIME();

SELECT DATEDIFF(MICROSECOND, @ins_start, @ins_end) / 1000.0 / 1000.0
AS insert_ms_per_operation;

-- DML test (b), A6: key-aligned modifications. 1,000 operations:
-- ~45% INSERT, ~44% UPDATE, ~11% DELETE. UPDATEs and DELETEs look rows up
-- by key columns, so this includes the cost of finding rows, not only
-- index maintenance.
DECLARE @mix_start DATETIME2(7) = SYSDATETIME();
DECLARE @mix_i INT = 1;
DECLARE @del_k INT;

WHILE @mix_i <= 1000
BEGIN
    IF @mix_i % 100 <= 44
    BEGIN
        -- INSERT simulating New Order
        INSERT INTO dbo.orders_test 
            (o_id, o_d_id, o_w_id, o_c_id, o_carrier_id, o_ol_cnt, o_all_local, o_entry_d)
        VALUES 
            (300000 + @mix_i, (@mix_i % 10) + 1, (@mix_i % 10) + 1, (@mix_i % 3000) + 1, 1, 5, 1, GETDATE());
    END
    ELSE IF @mix_i % 100 <= 88
    BEGIN
        -- UPDATE simulating Payment
        UPDATE dbo.orders_test
        SET o_carrier_id = (@mix_i % 10) + 1
        WHERE o_id = (@mix_i % 300000) + 1
        AND o_w_id = (@mix_i % 10) + 1
        AND o_d_id = (@mix_i % 10) + 1;
    END
    ELSE
    BEGIN
        -- DELETE simulating Delivery: removes a row inserted earlier in this batch
        SET @del_k = (@mix_i / 100) * 100 + (@mix_i % 100) - 88;

        DELETE FROM dbo.orders_test
        WHERE o_id   = 300000 + @del_k
          AND o_w_id = (@del_k % 10) + 1
          AND o_d_id = (@del_k % 10) + 1;
    END
       SET @mix_i = @mix_i + 1;
END

DECLARE @mix_end DATETIME2(7) = SYSDATETIME();

SELECT DATEDIFF(MICROSECOND, @mix_start, @mix_end) / 1000.0 / 1000.0
AS mixed_ms_per_operation;

-- =====================================================================
-- PART 2: OLAP WORKLOAD (TPC-H, lineitem)
-- Queries are single-table variants derived from TPC-H Q1, Q3, Q5, Q6,
-- Q14 and Q18; they read lineitem only.
-- =====================================================================

-- One-time setup (A3, A5, A6). RUN ONCE ONLY.
-- Kept commented out to prevent accidental re-runs.
/*
-- A3: Foreign keys on lineitem disabled for the whole experiment, so the
-- DML tests measure index maintenance only (no lookups into other tables).
-- The read queries use lineitem only, so the foreign keys play no role in them.
USE ThesisDB_TPCH;

ALTER TABLE dbo.lineitem NOCHECK CONSTRAINT ALL;

SELECT name, is_disabled, is_not_trusted
FROM sys.foreign_keys
WHERE parent_object_id = OBJECT_ID('dbo.lineitem');

-- A3: Rebuild the heap to remove empty space left by earlier test runs,
-- then record the baseline storage
ALTER TABLE dbo.lineitem REBUILD;

EXEC sp_spaceused 'lineitem';

-- A3: Clean backup of ThesisDB_TPCH
USE master;

BACKUP DATABASE ThesisDB_TPCH
TO DISK = 'ThesisDB_TPCH_Clean.bak'
WITH CHECKSUM;

-- A5: One database copy per strategy, restored from the clean backup
USE master;

RESTORE DATABASE TPCH_heap
FROM DISK = 'ThesisDB_TPCH_Clean.bak'
WITH FILE = 1,
    MOVE 'ThesisDB_TPCH'     TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCH_heap.mdf',
    MOVE 'ThesisDB_TPCH_log' TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCH_heap_log.ldf';

RESTORE DATABASE TPCH_ci
FROM DISK = 'ThesisDB_TPCH_Clean.bak'
WITH FILE = 1,
    MOVE 'ThesisDB_TPCH'     TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCH_ci.mdf',
    MOVE 'ThesisDB_TPCH_log' TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCH_ci_log.ldf';

RESTORE DATABASE TPCH_nci
FROM DISK = 'ThesisDB_TPCH_Clean.bak'
WITH FILE = 1,
    MOVE 'ThesisDB_TPCH'     TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCH_nci.mdf',
    MOVE 'ThesisDB_TPCH_log' TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCH_nci_log.ldf';

RESTORE DATABASE TPCH_cs
FROM DISK = 'ThesisDB_TPCH_Clean.bak'
WITH FILE = 1,
    MOVE 'ThesisDB_TPCH'     TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCH_cs.mdf',
    MOVE 'ThesisDB_TPCH_log' TO 'C:\Program Files\Microsoft SQL Server\MSSQL17.MSSQLSERVER\MSSQL\DATA\TPCH_cs_log.ldf';

SELECT name FROM sys.databases WHERE name LIKE 'TPCH_%';

-- A5: Build each copy's strategy
-- Heap: no index (already compact, since the backup was taken after the rebuild)
USE TPCH_heap;

-- Clustered index on TPC-H's natural key
USE TPCH_ci;
CREATE CLUSTERED INDEX idx_clustered
ON dbo.lineitem(l_orderkey, l_linenumber);

-- Non-clustered covering index
USE TPCH_nci;
CREATE NONCLUSTERED INDEX idx_nonclustered
ON dbo.lineitem(l_shipdate)
INCLUDE (l_orderkey, l_extendedprice, l_discount, l_quantity,
         l_returnflag, l_linestatus, l_linenumber);

-- Columnstore index
USE TPCH_cs;
CREATE NONCLUSTERED COLUMNSTORE INDEX idx_columnstore
ON dbo.lineitem
(l_shipdate, l_orderkey, l_extendedprice, l_discount,
 l_quantity, l_returnflag, l_linestatus, l_linenumber);

-- A5: Fresh, full-detail statistics for every copy (heap included),
-- so plan differences come from the indexes, not from sampling
USE TPCH_heap; UPDATE STATISTICS dbo.lineitem WITH FULLSCAN;
USE TPCH_ci;   UPDATE STATISTICS dbo.lineitem WITH FULLSCAN;
USE TPCH_nci;  UPDATE STATISTICS dbo.lineitem WITH FULLSCAN;
USE TPCH_cs;   UPDATE STATISTICS dbo.lineitem WITH FULLSCAN;

-- A5: Verify every copy
SELECT 'TPCH_heap' AS db, name, type_desc
FROM TPCH_heap.sys.indexes WHERE object_id = OBJECT_ID('TPCH_heap.dbo.lineitem')
UNION ALL
SELECT 'TPCH_ci', name, type_desc
FROM TPCH_ci.sys.indexes WHERE object_id = OBJECT_ID('TPCH_ci.dbo.lineitem')
UNION ALL
SELECT 'TPCH_nci', name, type_desc
FROM TPCH_nci.sys.indexes WHERE object_id = OBJECT_ID('TPCH_nci.dbo.lineitem')
UNION ALL
SELECT 'TPCH_cs', name, type_desc
FROM TPCH_cs.sys.indexes WHERE object_id = OBJECT_ID('TPCH_cs.dbo.lineitem');

-- A6: Back up each strategy copy with its index built
USE master;

BACKUP DATABASE TPCH_heap TO DISK = 'TPCH_heap_clean.bak' WITH CHECKSUM;
BACKUP DATABASE TPCH_ci   TO DISK = 'TPCH_ci_clean.bak'   WITH CHECKSUM;
BACKUP DATABASE TPCH_nci  TO DISK = 'TPCH_nci_clean.bak'  WITH CHECKSUM;
BACKUP DATABASE TPCH_cs   TO DISK = 'TPCH_cs_clean.bak'   WITH CHECKSUM;

-- A5: Randomized run order. Generated ONCE; output saved as
-- results_v2/run_order_tpch.csv. Re-running produces a different order,
-- so the saved file is the order actually used.
WITH rounds AS (
    SELECT TOP 10 ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS round_no
    FROM sys.objects
),
strategies AS (
    SELECT strategy FROM (VALUES ('heap'), ('ci'), ('nci'), ('cs')) AS s(strategy)
)
SELECT r.round_no,
       ROW_NUMBER() OVER (PARTITION BY r.round_no ORDER BY NEWID()) AS position,
       s.strategy
FROM rounds r
CROSS JOIN strategies s
ORDER BY r.round_no, position;
*/

-- A8: indexes on the other TPC-H tables (output: results_v2/other_tables_indexes.csv)
USE TPCH_heap;

SELECT t.name        AS table_name,
       i.name        AS index_name,
       i.type_desc   AS index_type,
       i.is_primary_key,
       STRING_AGG(c.name, ', ') WITHIN GROUP (ORDER BY ic.key_ordinal) AS key_columns
FROM sys.tables t
JOIN sys.indexes i        ON i.object_id = t.object_id
LEFT JOIN sys.index_columns ic ON ic.object_id = i.object_id
                              AND ic.index_id = i.index_id
                              AND ic.is_included_column = 0
LEFT JOIN sys.columns c   ON c.object_id = ic.object_id
                         AND c.column_id = ic.column_id
WHERE t.name <> 'lineitem'
GROUP BY t.name, i.index_id, i.name, i.type_desc, i.is_primary_key
ORDER BY t.name, i.index_id;

-- Restore ThesisDB_TPCH to its clean state (used for one-off checks)
USE master;

ALTER DATABASE ThesisDB_TPCH SET SINGLE_USER WITH ROLLBACK IMMEDIATE;

RESTORE DATABASE ThesisDB_TPCH
FROM DISK = 'ThesisDB_TPCH_Clean.bak'
WITH FILE = 1, REPLACE;

ALTER DATABASE ThesisDB_TPCH SET MULTI_USER;

USE ThesisDB_TPCH;

-- Run procedure (A5): 10 rounds. In each round, run every strategy once,
-- in the order given by results_v2/run_order_tpch.csv. For each strategy:
--   1. USE the strategy's database
--   2. Cold: for EACH query, run the cold cache block, then the query (record)
--   3. Warm-up: run the six queries three more times (discard)
--   4. Warm: run the six queries again (record; must show 0 physical/read-ahead)
-- Before starting: close all other programs and check that Windows has
-- well over 2 GB available (sys.dm_os_sys_memory). On this 8 GB machine,
-- other programs can stop SQL Server from holding lineitem in memory.

-- Strategy under test (A5): TPCH_heap | TPCH_ci | TPCH_nci | TPCH_cs
USE TPCH_heap;

-- Cold cache condition
CHECKPOINT;
DBCC DROPCLEANBUFFERS;
WAITFOR DELAY '00:00:10';

-- Q6 (Range scan: one year of shipments, with discount and quantity filters)
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

DECLARE @q6_revenue DECIMAL(38,6);

SELECT @q6_revenue = SUM(l_extendedprice * l_discount)
FROM dbo.lineitem
WHERE l_shipdate >= '1994-01-01'
AND l_shipdate < '1995-01-01'
AND l_discount BETWEEN 0.05 AND 0.07
AND l_quantity < 24;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

-- Q14 (Narrow range scan: one month of shipments)
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

DECLARE @q14_promo_revenue DECIMAL(38,6);

SELECT @q14_promo_revenue = 100.00 * SUM(CASE 
    WHEN l_linestatus = 'F' 
    THEN l_extendedprice * (1 - l_discount) 
    ELSE 0 END) / SUM(l_extendedprice * (1 - l_discount))
FROM dbo.lineitem
WHERE l_shipdate >= '1995-09-01'
AND l_shipdate < '1995-10-01';

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

-- Q3 (Range Scan)
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

DECLARE @q3_orderkey BIGINT, @q3_revenue DECIMAL(38,6), @q3_shipdate DATE;

SELECT @q3_orderkey = l_orderkey,
       @q3_revenue  = SUM(l_extendedprice * (1 - l_discount)),
       @q3_shipdate = l_shipdate
FROM dbo.lineitem
WHERE l_shipdate > '1995-03-15'
GROUP BY l_orderkey, l_shipdate
ORDER BY SUM(l_extendedprice * (1 - l_discount)) DESC;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

-- A8 (do on measurement day): in TPCH_heap, with Ctrl+M (Include Actual
-- Execution Plan) on, run Q3 four times. On the fourth run, check the Sort
-- and Hash Match operators for spill warnings, and note GrantedMemory and
-- MaxUsedMemory from the SELECT operator's MemoryGrantInfo. Save the plan
-- as results_v2/plans/q3_heap.sqlplan.

-- Q5 (Range Scan)
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

DECLARE @q5_returnflag CHAR(1), @q5_revenue DECIMAL(38,6);

SELECT @q5_returnflag = l_returnflag,
       @q5_revenue    = SUM(l_extendedprice * (1 - l_discount))
FROM dbo.lineitem
WHERE l_discount BETWEEN 0.02 AND 0.09
GROUP BY l_returnflag
ORDER BY l_returnflag;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

-- Q1 (Aggregation)
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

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
WHERE l_shipdate <= '1998-09-02'
GROUP BY l_returnflag, l_linestatus
ORDER BY l_returnflag, l_linestatus;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

-- Q18 (Aggregation)
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

DECLARE @q18_orderkey BIGINT, @q18_sum_qty BIGINT;

SELECT @q18_orderkey = l_orderkey,
       @q18_sum_qty  = SUM(l_quantity)
FROM dbo.lineitem
GROUP BY l_orderkey
HAVING SUM(l_quantity) > 300
ORDER BY SUM(l_quantity) DESC;

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

-- Q18 with MAXDOP 1 (A9): identical to Q18, but forced to run on one CPU.
-- Run in TPCH_heap only, to test whether the heap's advantage over TPCH_ci
-- on Q18 comes from parallelism.
SET STATISTICS IO ON;
SET STATISTICS TIME ON;

DECLARE @q18m_orderkey BIGINT, @q18m_sum_qty BIGINT;

SELECT @q18m_orderkey = l_orderkey,
       @q18m_sum_qty  = SUM(l_quantity)
FROM dbo.lineitem
GROUP BY l_orderkey
HAVING SUM(l_quantity) > 300
ORDER BY SUM(l_quantity) DESC
OPTION (MAXDOP 1);

SET STATISTICS IO OFF;
SET STATISTICS TIME OFF;

-- A9 (do on measurement day):
--   1. With Ctrl+M on, run Q18 in TPCH_heap and in TPCH_ci (after warm-up).
--      Save the plans as results_v2/plans/q18_heap.sqlplan and q18_ci.sqlplan.
--   2. In each plan, right-click the SELECT operator -> Properties. Note
--      whether the plan is parallel (Parallelism operators, "DegreeOfParallelism")
--      and whether a NonParallelPlanReason property appears, and its value.
--   3. In TPCH_heap, after the warm-up, run the MAXDOP 1 block above 10 times
--      and record its elapsed time; compare with Q18 on TPCH_ci.

-- Warm-up (A4): before each warm measurement, run the six queries three
-- times and discard the results (Q3 needs three runs before lineitem is
-- fully in memory; the same count is used for all queries and strategies).
-- Warm runs are only valid if lineitem shows 0 physical and 0 read-ahead
-- reads. Worktable/Workfile reads are tempdb spill files, not cache misses.

-- Storage cost: run once in each strategy database and record data and index_size separately
EXEC sp_spaceused 'lineitem';

-- DML run procedure (A6): 10 rounds, strategy order from
-- results_v2/run_order_tpch.csv. For each strategy in a round:
--   1. Run its restore section
--   1b. Warm the table: read it once through every index (not timed)
--   2. Run batch (a) and record insert_ms_per_operation
--   3. Run its restore section again, then warm the table again
--   4. Run batch (b) and record mixed_ms_per_operation
-- After all DML runs, restore all four copies before any read tests.
-- Note: batch (b) on TPCH_heap takes several minutes, since each UPDATE
-- and DELETE scans lineitem to find its row.

-- Strategy restore (A6): before EACH DML run, run ONLY the section for the
-- strategy under test. Each restores that copy from its own clean backup.
-- Heap restore section
USE master;
ALTER DATABASE TPCH_heap SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
RESTORE DATABASE TPCH_heap FROM DISK = 'TPCH_heap_clean.bak' WITH FILE = 1, REPLACE;
ALTER DATABASE TPCH_heap SET MULTI_USER;
USE TPCH_heap;

-- Clustered index restore section
USE master;
ALTER DATABASE TPCH_ci SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
RESTORE DATABASE TPCH_ci FROM DISK = 'TPCH_ci_clean.bak' WITH FILE = 1, REPLACE;
ALTER DATABASE TPCH_ci SET MULTI_USER;
USE TPCH_ci;

-- Non-clustered index restore section
USE master;
ALTER DATABASE TPCH_nci SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
RESTORE DATABASE TPCH_nci FROM DISK = 'TPCH_nci_clean.bak' WITH FILE = 1, REPLACE;
ALTER DATABASE TPCH_nci SET MULTI_USER;
USE TPCH_nci;

-- Columnstore restore section
USE master;
ALTER DATABASE TPCH_cs SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
RESTORE DATABASE TPCH_cs FROM DISK = 'TPCH_cs_clean.bak' WITH FILE = 1, REPLACE;
ALTER DATABASE TPCH_cs SET MULTI_USER;
USE TPCH_cs;

-- DML test (a), A6: insert-only batch on lineitem. 1,000 single-row INSERTs.
-- Measures index maintenance cost: no existing rows need to be found.
-- New rows use order keys 6000001-6001000, above all existing keys.
DECLARE @lins_start DATETIME2(7) = SYSDATETIME();
DECLARE @lins_i INT = 1;

WHILE @lins_i <= 1000
BEGIN
    INSERT INTO dbo.lineitem
        (l_shipdate, l_orderkey, l_discount, l_extendedprice, l_suppkey,
         l_quantity, l_returnflag, l_partkey, l_linestatus, l_tax,
         l_commitdate, l_receiptdate, l_shipmode, l_linenumber,
         l_shipinstruct, l_comment)
    VALUES
        (DATEADD(day, @lins_i % 365, '1996-01-01'),
         6000000 + @lins_i,
         0.05 + (@lins_i % 5) * 0.01,
         1000.00 + @lins_i,
         (@lins_i % 9999) + 1,
         (@lins_i % 50) + 1,
         'N',
         (@lins_i % 199999) + 1,
         'O',
         0.08,
         DATEADD(day, (@lins_i % 365) + 30, '1996-01-01'),
         DATEADD(day, (@lins_i % 365) + 60, '1996-01-01'),
         'SHIP',
         1,
         'DELIVER IN PERSON',
         'test comment');

    SET @lins_i = @lins_i + 1;
END

DECLARE @lins_end DATETIME2(7) = SYSDATETIME();

SELECT DATEDIFF(MICROSECOND, @lins_start, @lins_end) / 1000.0 / 1000.0
AS insert_ms_per_operation;

-- DML test (b), A6: key-aligned modifications on lineitem. 1,000 operations:
-- 450 INSERTs, 440 UPDATEs, 110 DELETEs. UPDATEs and DELETEs look rows up
-- by (l_orderkey, l_linenumber), so this includes the cost of finding rows,
-- not only index maintenance.
-- UPDATEs target 440 existing order keys, spread evenly over all orders.
-- DELETEs remove rows inserted earlier in the same batch.

-- Preparation (not timed): 440 existing order keys
DECLARE @upd_keys TABLE (n INT PRIMARY KEY, orderkey BIGINT);

INSERT INTO @upd_keys (n, orderkey)
SELECT ROW_NUMBER() OVER (ORDER BY o_orderkey), o_orderkey
FROM (
    SELECT o_orderkey,
           ROW_NUMBER() OVER (ORDER BY o_orderkey) AS rn
    FROM dbo.orders
) AS t
WHERE rn % 3400 = 0
  AND rn <= 440 * 3400;

DECLARE @upd_n INT = 0, @upd_key BIGINT, @ldel_k INT;

-- Timed part
DECLARE @lmix_start DATETIME2(7) = SYSDATETIME();
DECLARE @lmix_i INT = 1;

WHILE @lmix_i <= 1000
BEGIN
    IF @lmix_i % 100 <= 44
    BEGIN
        -- INSERT simulating a new line item
        INSERT INTO dbo.lineitem
            (l_shipdate, l_orderkey, l_discount, l_extendedprice, l_suppkey,
             l_quantity, l_returnflag, l_partkey, l_linestatus, l_tax,
             l_commitdate, l_receiptdate, l_shipmode, l_linenumber,
             l_shipinstruct, l_comment)
        VALUES
            (DATEADD(day, @lmix_i % 365, '1996-01-01'),
             6000000 + @lmix_i,
             0.05 + (@lmix_i % 5) * 0.01,
             1000.00 + @lmix_i,
             (@lmix_i % 9999) + 1,
             (@lmix_i % 50) + 1,
             'N',
             (@lmix_i % 199999) + 1,
             'O',
             0.08,
             DATEADD(day, (@lmix_i % 365) + 30, '1996-01-01'),
             DATEADD(day, (@lmix_i % 365) + 60, '1996-01-01'),
             'SHIP',
             1,
             'DELIVER IN PERSON',
             'test comment');
    END
    ELSE IF @lmix_i % 100 <= 88
    BEGIN
        -- UPDATE simulating an order modification: next key from the list
        SET @upd_n = @upd_n + 1;
        SELECT @upd_key = orderkey FROM @upd_keys WHERE n = @upd_n;

        UPDATE dbo.lineitem
        SET l_discount = 0.05 + (@lmix_i % 5) * 0.01
        WHERE l_orderkey = @upd_key
          AND l_linenumber = 1;
    END
    ELSE
    BEGIN
        -- DELETE simulating line item removal: a row inserted earlier in this batch
        SET @ldel_k = (@lmix_i / 100) * 100 + (@lmix_i % 100) - 88;

        DELETE FROM dbo.lineitem
        WHERE l_orderkey = 6000000 + @ldel_k
          AND l_linenumber = 1;
    END

    SET @lmix_i = @lmix_i + 1;
END

DECLARE @lmix_end DATETIME2(7) = SYSDATETIME();

SELECT DATEDIFF(MICROSECOND, @lmix_start, @lmix_end) / 1000.0 / 1000.0
AS mixed_ms_per_operation;

-- =====================================================================
-- Mixed workload (A7): 10 loops. Each loop runs 8 DML operations
-- (4 INSERT, 3 UPDATE, 1 DELETE) followed by Q6 and Q1. DML, Q6 and Q1
-- are each timed separately; results are returned as one table at the end.
--
-- Run procedure: for each strategy, in the order of round 1 of
-- results_v2/run_order_tpch.csv:
--   1. Run the strategy's restore section (from A6)
--   2. Run the cold cache block
--   3. Run this mixed workload block and save its result table
-- Loop 1 starts from a cold cache.
-- =====================================================================
SET NOCOUNT ON;

-- Preparation (not timed): 30 existing order keys for the UPDATEs
-- (10 loops x 3 UPDATEs), spread evenly over all orders
DECLARE @mx_keys TABLE (n INT PRIMARY KEY, orderkey BIGINT);

INSERT INTO @mx_keys (n, orderkey)
SELECT ROW_NUMBER() OVER (ORDER BY o_orderkey), o_orderkey
FROM (
    SELECT o_orderkey, ROW_NUMBER() OVER (ORDER BY o_orderkey) AS rn
    FROM dbo.orders
) AS t
WHERE rn % 50000 = 0
  AND rn <= 30 * 50000;

-- Results of each loop
DECLARE @mx_results TABLE (
    loop_no         INT,
    dml_ms_per_op   DECIMAL(10,3),
    q6_ms           DECIMAL(10,3),
    q1_ms           DECIMAL(10,3)
);

DECLARE @mx_loop INT = 1, @mx_dml INT, @mx_upd_n INT = 0, @mx_upd_key BIGINT,
        @mx_t0 DATETIME2(7), @mx_t1 DATETIME2(7), @mx_t2 DATETIME2(7), @mx_t3 DATETIME2(7);

-- Variables for Q6 and Q1 results (A1: assigned, not returned)
DECLARE @mx_q6_revenue DECIMAL(38,6);
DECLARE @mx_q1_returnflag CHAR(1), @mx_q1_linestatus CHAR(1),
        @mx_q1_sum_qty BIGINT, @mx_q1_sum_base_price DECIMAL(38,6),
        @mx_q1_sum_disc_price DECIMAL(38,6), @mx_q1_count_order INT;

WHILE @mx_loop <= 10
BEGIN
    -- === 8 DML operations (timed) ===
    SET @mx_t0 = SYSDATETIME();
    SET @mx_dml = 1;

    WHILE @mx_dml <= 8
    BEGIN
        IF @mx_dml <= 4
        BEGIN
            -- INSERT: new line item with order key 6000000 + loop*100 + dml
            INSERT INTO dbo.lineitem
                (l_shipdate, l_orderkey, l_discount, l_extendedprice, l_suppkey,
                 l_quantity, l_returnflag, l_partkey, l_linestatus, l_tax,
                 l_commitdate, l_receiptdate, l_shipmode, l_linenumber,
                 l_shipinstruct, l_comment)
            VALUES
                (DATEADD(day, (@mx_loop * @mx_dml) % 365, '1996-01-01'),
                 6000000 + (@mx_loop * 100) + @mx_dml,
                 0.05 + (@mx_dml % 5) * 0.01,
                 1000.00 + @mx_dml,
                 (@mx_dml % 9999) + 1,
                 (@mx_dml % 50) + 1,
                 'N',
                 (@mx_dml % 199999) + 1,
                 'O',
                 0.08,
                 DATEADD(day, (@mx_loop * @mx_dml) % 365 + 30, '1996-01-01'),
                 DATEADD(day, (@mx_loop * @mx_dml) % 365 + 60, '1996-01-01'),
                 'SHIP', 1, 'DELIVER IN PERSON', 'mixed_test');
        END
        ELSE IF @mx_dml <= 7
        BEGIN
            -- UPDATE: next existing order key from the list
            SET @mx_upd_n = @mx_upd_n + 1;
            SELECT @mx_upd_key = orderkey FROM @mx_keys WHERE n = @mx_upd_n;

            UPDATE dbo.lineitem
            SET l_discount = 0.05 + (@mx_dml % 5) * 0.01
            WHERE l_orderkey = @mx_upd_key
              AND l_linenumber = 1;
        END
        ELSE
        BEGIN
            -- DELETE: the first row inserted in this loop
            DELETE FROM dbo.lineitem
            WHERE l_orderkey = 6000000 + (@mx_loop * 100) + 1
              AND l_linenumber = 1;
        END

        SET @mx_dml = @mx_dml + 1;
    END

    SET @mx_t1 = SYSDATETIME();

    -- === Q6 (timed) ===
    SELECT @mx_q6_revenue = SUM(l_extendedprice * l_discount)
    FROM dbo.lineitem
    WHERE l_shipdate >= '1994-01-01'
    AND l_shipdate < '1995-01-01'
    AND l_discount BETWEEN 0.05 AND 0.07
    AND l_quantity < 24;

    SET @mx_t2 = SYSDATETIME();

    -- === Q1 (timed) ===
    SELECT @mx_q1_returnflag     = l_returnflag,
           @mx_q1_linestatus     = l_linestatus,
           @mx_q1_sum_qty        = SUM(l_quantity),
           @mx_q1_sum_base_price = SUM(l_extendedprice),
           @mx_q1_sum_disc_price = SUM(l_extendedprice * (1 - l_discount)),
           @mx_q1_count_order    = COUNT(*)
    FROM dbo.lineitem
    WHERE l_shipdate <= '1998-09-02'
    GROUP BY l_returnflag, l_linestatus
    ORDER BY l_returnflag, l_linestatus;

    SET @mx_t3 = SYSDATETIME();

    -- Store this loop's timings
    INSERT INTO @mx_results (loop_no, dml_ms_per_op, q6_ms, q1_ms)
    VALUES (@mx_loop,
            DATEDIFF(MICROSECOND, @mx_t0, @mx_t1) / 1000.0 / 8,
            DATEDIFF(MICROSECOND, @mx_t1, @mx_t2) / 1000.0,
            DATEDIFF(MICROSECOND, @mx_t2, @mx_t3) / 1000.0);

    SET @mx_loop = @mx_loop + 1;
END

SELECT * FROM @mx_results ORDER BY loop_no;

SET NOCOUNT OFF;

-- A10: test environment (output: results_v2/environment.csv)
SELECT 'SQL Server version' COLLATE DATABASE_DEFAULT AS setting,
       CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(200)) COLLATE DATABASE_DEFAULT AS value
UNION ALL SELECT 'SQL Server edition',
       CAST(SERVERPROPERTY('Edition') AS NVARCHAR(200)) COLLATE DATABASE_DEFAULT
UNION ALL SELECT 'Operating system',
       (host_distribution + ' ' + host_release) COLLATE DATABASE_DEFAULT
       FROM sys.dm_os_host_info
UNION ALL SELECT 'Logical CPUs',
       CAST(cpu_count AS NVARCHAR(200)) COLLATE DATABASE_DEFAULT
       FROM sys.dm_os_sys_info
UNION ALL SELECT 'Physical memory (MB)',
       CAST(physical_memory_kb / 1024 AS NVARCHAR(200)) COLLATE DATABASE_DEFAULT
       FROM sys.dm_os_sys_info
UNION ALL SELECT name COLLATE DATABASE_DEFAULT,
       CAST(value_in_use AS NVARCHAR(200)) COLLATE DATABASE_DEFAULT
       FROM sys.configurations
       WHERE name IN ('max server memory (MB)',
                      'max degree of parallelism',
                      'cost threshold for parallelism')
UNION ALL SELECT ('Compatibility level (' + name + ')') COLLATE DATABASE_DEFAULT,
       CAST(compatibility_level AS NVARCHAR(200)) COLLATE DATABASE_DEFAULT
       FROM sys.databases WHERE name IN ('TPCC_heap', 'TPCH_heap')
UNION ALL SELECT ('Recovery model (' + name + ')') COLLATE DATABASE_DEFAULT,
       recovery_model_desc COLLATE DATABASE_DEFAULT
       FROM sys.databases WHERE name IN ('TPCC_heap', 'TPCH_heap');
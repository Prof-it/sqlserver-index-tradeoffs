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
--   2. Cold: cold cache block, then point lookup, range scan, aggregation (record)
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
--   2. Run batch (a) and record insert_ms_per_operation
--   3. Run its restore section again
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


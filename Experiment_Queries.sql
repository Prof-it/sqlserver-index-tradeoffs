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

-- Restore table to initial state and run before testing each strategy and DML run
USE master;

ALTER DATABASE ThesisDB_TPCC SET SINGLE_USER WITH ROLLBACK IMMEDIATE;

RESTORE DATABASE ThesisDB_TPCC
FROM DISK = 'ThesisDB_TPCC_Clean.bak'
WITH FILE = 1, REPLACE;

ALTER DATABASE ThesisDB_TPCC SET MULTI_USER;

USE ThesisDB_TPCC;

-- Heap rebuild (heap strategy): compacts the heap before measuring storage
ALTER TABLE orders_test REBUILD;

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

-- Warm-up run (A4): before the 10 measured warm runs, run the point lookup,
-- range scan and aggregation blocks once more and discard the results.
-- Warm runs are only valid if they show 0 physical and 0 read-ahead reads.

-- Storage cost of heap baseline
EXEC sp_spaceused 'orders_test';

-- Write overhead query
-- Ensure no leftover test rows from previous runs
DELETE FROM dbo.orders_test WHERE o_id BETWEEN 300001 AND 301000;

DECLARE @start DATETIME2(7) = SYSDATETIME();
DECLARE @i INT = 1;

WHILE @i <= 1000
BEGIN
    IF @i % 100 <= 44
    BEGIN
        -- INSERT simulating New Order
        INSERT INTO dbo.orders_test 
        VALUES (300000 + @i, 
                (@i % 10) + 1, 
                (@i % 10) + 1, 
                (@i % 3000) + 1, 
                1, 5, 1, GETDATE());
    END
    ELSE IF @i % 100 <= 88
    BEGIN
        -- UPDATE simulating Payment
        UPDATE dbo.orders_test
        SET o_carrier_id = (@i % 10) + 1
        WHERE o_id = (@i % 300000) + 1
        AND o_w_id = (@i % 10) + 1
        AND o_d_id = (@i % 10) + 1;
    END
    ELSE
    BEGIN
        -- DELETE simulating Delivery
        DELETE FROM dbo.orders_test
        WHERE o_id = 300000 + (@i % 44) + 1
        AND o_w_id = (@i % 10) + 1
        AND o_d_id = (@i % 10) + 1;
    END
    SET @i = @i + 1;
END

DECLARE @end DATETIME2(7) = SYSDATETIME();

SELECT DATEDIFF(MICROSECOND, @start, @end) / 1000.0 / 1000.0
AS avg_write_overhead_ms_per_operation;

-- Clean up any remaining test inserts
DELETE FROM dbo.orders_test WHERE o_id BETWEEN 300001 AND 301000;

-- Create clustered index
CREATE CLUSTERED INDEX idx_clustered 
ON orders_test(o_w_id, o_d_id, o_id);

-- Drop clustered index
DROP INDEX idx_clustered ON orders_test;

-- Create non-clustered covering index
CREATE NONCLUSTERED INDEX idx_nonclustered
ON orders_test(o_w_id, o_d_id)
INCLUDE (o_id, o_c_id, o_entry_d, o_ol_cnt);

-- Drop non-clustered index
DROP INDEX idx_nonclustered ON orders_test;

-- Create columnstore index
CREATE COLUMNSTORE INDEX idx_columnstore
ON orders_test(o_id, o_d_id, o_w_id, o_c_id, o_carrier_id, o_ol_cnt, o_all_local, o_entry_d);

-- Drop columnstore index
DROP INDEX idx_columnstore ON orders_test;


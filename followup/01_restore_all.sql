/* =====================================================================
   01_restore_all.sql
   Restores all eight strategy databases from their per-strategy backups
   (<db>_clean.bak, with dbo.usp_restore from Benchmark_Driver.sql),
   so that tests e, a and b start from exactly the state the original read
   experiments started from (the DML and mixed runs changed the copies).
   Takes a few minutes.
   ===================================================================== */
USE BenchResults;
SET NOCOUNT ON;

EXEC dbo.usp_restore @db = N'TPCC_heap';
EXEC dbo.usp_restore @db = N'TPCC_ci';
EXEC dbo.usp_restore @db = N'TPCC_nci';
EXEC dbo.usp_restore @db = N'TPCC_cs';
EXEC dbo.usp_restore @db = N'TPCH_heap';
EXEC dbo.usp_restore @db = N'TPCH_ci';
EXEC dbo.usp_restore @db = N'TPCH_nci';
EXEC dbo.usp_restore @db = N'TPCH_cs';
GO

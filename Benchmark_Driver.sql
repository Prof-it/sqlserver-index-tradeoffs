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
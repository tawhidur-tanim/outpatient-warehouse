IF DB_ID('OutpatientWarehouse') IS NULL CREATE DATABASE OutpatientWarehouse;
GO
ALTER DATABASE OutpatientWarehouse SET RECOVERY SIMPLE;
GO
USE OutpatientWarehouse;
GO
IF SCHEMA_ID('staging') IS NULL EXEC ('CREATE SCHEMA staging');
IF SCHEMA_ID('dw')      IS NULL EXEC ('CREATE SCHEMA dw');
IF SCHEMA_ID('etl')     IS NULL EXEC ('CREATE SCHEMA etl');
IF SCHEMA_ID('report')  IS NULL EXEC ('CREATE SCHEMA report');
IF SCHEMA_ID('answers') IS NULL EXEC ('CREATE SCHEMA answers');   -- only the tests read this
GO
DROP TABLE IF EXISTS etl.load_step, etl.rejected_row, etl.load_run;
CREATE TABLE etl.load_run (
    load_run_id   INT IDENTITY PRIMARY KEY,
    as_of_date    DATE           NOT NULL,
    started_at    DATETIME2(0)   NOT NULL DEFAULT SYSDATETIME(),
    finished_at   DATETIME2(0)   NULL,
    status        VARCHAR(10)    NOT NULL DEFAULT 'Running',
    error_message NVARCHAR(2000) NULL
);
CREATE TABLE etl.load_step (
    load_run_id INT         NOT NULL REFERENCES etl.load_run,
    table_name  VARCHAR(60) NOT NULL,
    inserted    INT         NOT NULL,
    updated     INT         NOT NULL,
    deleted     INT         NOT NULL,
    PRIMARY KEY (load_run_id, table_name)
);
CREATE TABLE etl.rejected_row (
    load_run_id INT          NOT NULL REFERENCES etl.load_run,
    table_name  VARCHAR(60)  NOT NULL,
    row_id      VARCHAR(60)  NULL,
    reason      VARCHAR(200) NOT NULL
);
GO

if db_id('OutpatientWarehouse') is null create database OutpatientWarehouse;
go
alter database OutpatientWarehouse set recovery simple;
go
use OutpatientWarehouse;
go
if schema_id('staging') is null exec ('create schema staging');
if schema_id('dw')      is null exec ('create schema dw');
if schema_id('etl')     is null exec ('create schema etl');
if schema_id('report')  is null exec ('create schema report');
if schema_id('answers') is null exec ('create schema answers');   -- only the tests read this
go
drop table if exists etl.load_step, etl.rejected_row, etl.load_run;
create table etl.load_run (
    load_run_id   int identity primary key,
    as_of_date    date           not null,
    started_at    datetime2(0)   not null default sysdatetime(),
    finished_at   datetime2(0)   null,
    status        varchar(10)    not null default 'Running',
    error_message nvarchar(2000) null
);
create table etl.load_step (
    load_run_id int         not null references etl.load_run,
    table_name  varchar(60) not null,
    inserted    int         not null,
    updated     int         not null,
    deleted     int         not null,
    primary key (load_run_id, table_name)
);
create table etl.rejected_row (
    load_run_id int          not null references etl.load_run,
    table_name  varchar(60)  not null,
    row_id      varchar(60)  null,
    reason      varchar(200) not null
);
go

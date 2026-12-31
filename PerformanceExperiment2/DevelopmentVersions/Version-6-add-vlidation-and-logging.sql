use [Experiment];
go

print concat_ws(' - ', sysdatetime(), 'Begin');

DROP TABLE IF EXISTS [dbo].[Transaction];
DROP TABLE IF EXISTS [dbo].[Staging];
DROP TABLE IF EXISTS [dbo].[Client];
DROP TABLE IF EXISTS [dbo].[AppSetting];
go

-- ============================================================================
-- APP SETTING TABLE
-- ============================================================================
CREATE TABLE [dbo].[AppSetting] (
	AppSettingName varchar(50) not null constraint PK_AppSetting PRIMARY KEY clustered, 
	AppSettingValue    int     not null
);
GO

insert [dbo].[AppSetting] values
	('EXPERIMENT_VERSION', 1), 
	('NUMBER_OF_CLIENTS', 5), -- smallint. More clients means more sessions.
	('STAGED_ROWS_PER_CLIENT', 200000), -- More takes longer to prep.
	('RUN_SECONDS_LIMIT', 1), -- How long should the test run.
	('REQUEST_ROW_COUNT', 1000), -- Rows processed in each loop.
	('READ_COMMITTED_SNAPSHOT', 0),
	('ALLOW_SNAPSHOT_ISOLATION', 0);
go

create or alter function [dbo].[f_GetAppSetting] (@AppSettingName sysname) returns int begin;
	-- Get those settings.
	-- Avoid locks. Nobody writes to this table during experiments.
	return (
		select AppSettingValue 
		from [dbo].[AppSetting] with (nolock) 
		where AppSettingName = @AppSettingName
	);
end;
go

-- These settings change pages. So let's set them before filling tables.
if [dbo].[f_GetAppSetting]('READ_COMMITTED_SNAPSHOT') = 1
	ALTER DATABASE [Experiment] SET READ_COMMITTED_SNAPSHOT ON WITH ROLLBACK IMMEDIATE;
else
	ALTER DATABASE [Experiment] SET READ_COMMITTED_SNAPSHOT OFF WITH ROLLBACK IMMEDIATE;

if [dbo].[f_GetAppSetting]('ALLOW_SNAPSHOT_ISOLATION') = 1
	ALTER DATABASE [Experiment] SET ALLOW_SNAPSHOT_ISOLATION ON;
else
	ALTER DATABASE [Experiment] SET ALLOW_SNAPSHOT_ISOLATION OFF;
go

-- ============================================================================
-- CLIENT TABLE
-- ============================================================================
CREATE TABLE [dbo].[Client] (
	ClientID smallint NOT NULL constraint PK_Client PRIMARY KEY clustered,
);
GO

insert [dbo].[Client] (ClientID)
select [value]
from generate_series(1, [dbo].[f_GetAppSetting]('NUMBER_OF_CLIENTS'));
go

-- ============================================================================
-- STAGING TABLE
-- ============================================================================
create table [dbo].[Staging] (
	StagingID        int      not null identity,
	ClientID    smallint      not null,
	StagingValue varchar(200) not null,
	IsProcessed      bit      not null,
	constraint PK_Staging primary key clustered (StagingID),
);
go

insert [dbo].[Staging] (ClientID, StagingValue, IsProcessed)
select usr.ClientID
	, convert(sysname, HASHBYTES('MD5', cast(val.[value] as sysname)), 2) as StagingValue
	, 0 as IsProcessed
from [dbo].[Client] usr
cross join generate_series(1, [dbo].[f_GetAppSetting]('STAGED_ROWS_PER_CLIENT')) val
go

-- ============================================================================
-- TRANSACTION TABLE
-- ============================================================================
create table [dbo].[Transaction] (
	TransactionID        int      not null identity,
	ClientID        smallint      not null references [dbo].[Client] (ClientID),
	TransactionValue varchar(200) not null,
	constraint PK_Transaction primary key clustered (TransactionID),
);
go

-- ============================================================================
-- LOGGING
-- ============================================================================

-- drop sequence [dbo].[RunID];
if OBJECT_ID('[dbo].[RunID]') is null
	create sequence [dbo].[RunID] as smallint start with 1;
go

-- drop table [dbo].[ExecutionLog];
if OBJECT_ID('[dbo].[ExecutionLog]') is null
	create table [dbo].[ExecutionLog] (
		ExecutionLogID int identity primary key,
		RunID smallint not null,
		UserID tinyint not null,
		SPID smallint not null default @@SPID,
		[Version] tinyint not null,
		IsPartitioned BIT NOT NULL,
		IsSnapshot BIT NOT NULL,
		RowsRequested int not null,
		StartTime datetime2(7) not null,
		EndTime datetime2(7) not null default sysdatetime(),
		ErrorMessage varchar(500) null
	);
go

create or alter proc [dbo].[p_LogExecution]
	@RunID smallint, 
	@UserID tinyint, 
	@RowsRequested int, 
	@Start datetime2(7), 
	@ErrorMessage varchar(500) = null
as
	/*
		exec [dbo].[p_LogExecution] @RunID, @UserID, @RowsRequested, @Start, @ErrorMessage;
	*/
	declare @Version tinyint = 	[dbo].[p_GetAppSetting]('EXPERIMENT VERSION');

	DECLARE @IsPartitioned BIT = (
		SELECT IIF(MAX(partition_number) > 1, 1, 0)
		FROM sys.partitions
		WHERE object_id = OBJECT_ID('[dbo].[Transaction]')
	);

	DECLARE @IsSnapshot BIT = (
		SELECT is_read_committed_snapshot_on
		FROM sys.databases
		WHERE database_id = DB_ID()
	);

	insert [dbo].[ExecutionLog] (
		RunID, UserID, [Version], IsPartitioned, IsSnapshot, RowsRequested, StartTime, ErrorMessage
	)
	values (
		@RunID, @UserID, @Version, @IsPartitioned, @IsSnapshot, @RowsRequested, @Start, @ErrorMessage
	);
go

-- ============================================================================
-- PROC
-- ============================================================================
create or alter proc [dbo].[p_ProcessTransactions] 
	@ClientID smallint,
	@RowCount      int
AS;
	/*
		EXEC [dbo].[p_ProcessTransactions] @ClientID = 1;
	*/
	Create table #Transfer (StagingValue varchar(200) NOT NULL);

	begin tran;

	-- This update must be in a transaction with the insert.
	update top (@RowCount) targt
	set IsProcessed = 1
	output inserted.StagingValue 
	into #Transfer
	from [dbo].[Staging] targt
	where IsProcessed = 0
		and ClientID = @ClientID;

	insert [dbo].[Transaction] (ClientID, TransactionValue)
	select @ClientID, StagingValue
	from #Transfer

	commit;
go

-- ============================================================================
-- BEGIN
-- ============================================================================
declare @CommentText nvarchar(max) = concat(
	'EXEC [dbo].[p_ProcessTransactions] ',
	'@ClientID = [SessionNumber], ',
	'@RowCount = ', [dbo].[f_GetAppSetting]('REQUEST_ROW_COUNT'), ';'
);
declare @Seconds int = [dbo].[f_GetAppSetting]('RUN_SECONDS_LIMIT');
declare @SessionCount smallint = (select MAX(ClientID) from [dbo].[Client]);

EXEC [Async].[p_Execute] 
	@CommandText = @CommentText, 
	@Seconds = @Seconds, 
	@SessionCount = @SessionCount;

EXEC [Async].[p_WaitUntilDone];

select * from [Async].[ErrorLog];

select * from [Async].[v_Sessions];

select ClientID, COUNT(*) as Occurs from [dbo].[Transaction] group by ClientID order by 1;

SELECT * FROM [Async].[f_IndexPhysicalStats](NULL) ORDER BY TableName, IndexType, IndexName;



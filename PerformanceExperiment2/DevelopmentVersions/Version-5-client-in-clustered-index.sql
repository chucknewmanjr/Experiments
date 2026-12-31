use [Experiment];
go

print concat_ws(' - ', sysdatetime(), 'Begin');

DROP TABLE IF EXISTS [dbo].[Transaction];
DROP TABLE IF EXISTS [dbo].[Staging];
DROP TABLE IF EXISTS [dbo].[Client];
DROP TABLE IF EXISTS [dbo].[AppSetting];
go

-- ============================================================================
-- APP SETTINGS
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

-- This setting changes pages. So let's set it before filling tables.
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
-- CLIENTS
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
	constraint PK_Staging primary key clustered (ClientID, StagingID),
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
	constraint PK_Transaction primary key clustered (ClientID, TransactionID),
);
go

-- ============================================================================
-- PROCESS TRANSACTIONS PROC
-- ============================================================================
create or alter proc [dbo].[p_ProcessTransactions] 
	@ClientID smallint,
	@RowCount    int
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



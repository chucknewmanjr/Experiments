use [Experiment];
go

print concat_ws(' - ', sysdatetime(), 'Begin');

DROP TABLE IF EXISTS [dbo].[Transaction];
DROP TABLE IF EXISTS [dbo].[Staging];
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
select usr.[value] as ClientID
	, convert(sysname, HASHBYTES('MD5', cast(val.[value] as sysname)), 2) as StagingValue
	, 0 as IsProcessed
from generate_series(1, 10) usr
cross join generate_series(1, 200000) val -- 200 thousand
go

-- ============================================================================
-- TRANSACTION TABLE
-- ============================================================================
create table [dbo].[Transaction] (
	TransactionID        int      not null identity,
	ClientID        smallint      not null,
	TransactionValue varchar(200) not null,
	constraint PK_Transaction primary key clustered (TransactionID),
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

exec [dbo].[p_ProcessTransactions] @ClientID = 1, @RowCount = 1000;



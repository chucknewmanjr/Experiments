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
select usr.[value], val.[value], 0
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
-- PROCESS TRANSACTIONS PROC
-- ============================================================================
create or alter proc [dbo].[p_ProcessTransactions] 
	@ClientID TINYINT
AS;
	/*
		EXEC [dbo].[p_ProcessTransactions] @ClientID = 1;
	*/
	create table #Transfer (
		StagingID        int      not null,
		StagingValue varchar(200) NOT NULL
	);

	begin tran;

	insert #Transfer
	select top (1000) StagingID, StagingValue
	from [dbo].[Staging]
	where IsProcessed = 0
		and ClientID = @ClientID;

	insert [dbo].[Transaction] (ClientID, TransactionValue)
	select @ClientID, StagingValue
	from #Transfer

	update targt
	set IsProcessed = 1
	from [dbo].[Staging] targt
	join #Transfer src on targt.StagingID = src.StagingID;

	commit;
go

exec [dbo].[p_ProcessTransactions] @ClientID = 1;



use [Experiment];
go

DROP TABLE IF EXISTS [dbo].[Transaction];
DROP TABLE IF EXISTS [dbo].[Staging];
go

-- ============================================================================
-- STAGING TABLE
-- ============================================================================
create table [dbo].[Staging] (
	StagingID             int not null identity constraint PK_Staging primary key clustered,
	UserID            tinyint not null,
	StagingValue varchar(200) not null,
	ProcessDate      datetime     null,
);
go

insert [dbo].[Staging] (UserID, StagingValue)
select usr.[value], val.[value]
from generate_series(1, 10) usr
cross join generate_series(1, 100000) val -- 100 thousand
go

-- ============================================================================
-- TRANSACTION TABLE
-- ============================================================================
create table [dbo].[Transaction] (
	TransactionID             int not null identity constraint PK_Transaction primary key clustered,
	UserID                tinyint not null,
	TransactionValue varchar(200) not null,
);
go

-- ============================================================================
-- PROCESS TRANSACTIONS PROC
-- ============================================================================
create or alter proc [dbo].[p_ProcessTransactions] 
	@UserID TINYINT
AS;

	Create table #Transfer (StagingValue varchar(200) NOT NULL);

	begin tran;

	-- This update must be in a transaction with the insert.
	update top (1000) targt
	set ProcessDate = SYSDATETIME()
	output inserted.StagingValue 
	into #Transfer
	from [dbo].[Staging] targt
	where ProcessDate is null
		and UserID = @UserID;

	insert [dbo].[Transaction] (UserID, TransactionValue)
	select @UserID, StagingValue
	from #Transfer

	commit;
go

exec [dbo].[p_ProcessTransactions] @UserID = 1;



use [Experiment];
go

print concat_ws(' - ', sysdatetime(), 'Begin');

DROP TABLE IF EXISTS [dbo].[Transaction];
DROP TABLE IF EXISTS [dbo].[Staging];
DROP TABLE IF EXISTS [dbo].[User];
go

-- ============================================================================
-- USERS
-- ============================================================================
CREATE TABLE [dbo].[User] (
	UserID tinyint NOT NULL constraint PK_User PRIMARY KEY clustered,
);
GO

insert [dbo].[User] (UserID)
select [value] 
from generate_series(1, 10);
go

-- ============================================================================
-- STAGING TABLE
-- ============================================================================
create table [dbo].[Staging] (
	StagingID             int not null identity,
	UserID            tinyint not null,
	StagingValue varchar(200) not null,
	ProcessDate      datetime     null,
	constraint PK_Staging primary key clustered (UserID, StagingID),
);
go

insert [dbo].[Staging] (UserID, StagingValue)
select usr.UserID, val.[value]
from [dbo].[User] usr
cross join generate_series(1, 200000) val -- 100 thousand
go

-- ============================================================================
-- TRANSACTION TABLE
-- ============================================================================
create table [dbo].[Transaction] (
	TransactionID             int not null identity,
	UserID                tinyint not null references [dbo].[User] (UserID),
	TransactionValue varchar(200) not null,
	constraint PK_Transaction primary key clustered (UserID, TransactionID),
);
go

-- ============================================================================
-- PROCESS TRANSACTIONS PROC
-- ============================================================================
create or alter proc [dbo].[p_ProcessTransactions] 
	@UserID TINYINT
AS;
	/*
		EXEC [dbo].[p_ProcessTransactions] @UserID = 1;
	*/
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

--EXEC [dbo].[p_ProcessTransactions] @UserID = 1;

declare @SessionCount smallint = (select MAX(UserID) from [dbo].[User]);

EXEC [Async].[p_Execute]
		@CommandText = 'EXEC [dbo].[p_ProcessTransactions] @UserID = [SessionNumber];',
		@Seconds = 5,
		@SessionCount = @SessionCount;

EXEC [Async].[p_WaitUntilDone];

select * from [Async].[ErrorLog];

select * from [Async].[v_Sessions];

select UserID, COUNT(*) as Occurs from [dbo].[Transaction] group by UserID order by 1;



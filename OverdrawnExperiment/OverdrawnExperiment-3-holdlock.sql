use [Experiment];
go

drop table if exists [dbo].[Balance];
go

create table [dbo].[Balance] (
	AccountID int not null identity primary key clustered,
	Amount decimal(19,2) not null,
);
go

set nocount on;
go

-- 1 billion lasts 30 withdrawals.
insert into [dbo].[Balance] (Amount) values (1000000000); 
go 10 -- <== Do the insert this many times. That's the number of accounts.

-- This test is without snapshot. That's set at the database level.
ALTER DATABASE Experiment SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
ALTER DATABASE Experiment SET READ_COMMITTED_SNAPSHOT OFF; -- NO SNAPSHOT!
ALTER DATABASE Experiment SET MULTI_USER;
go

create or alter proc [dbo].[p_Withdraw] as
	set nocount, xact_abort on;

	-- Let's double check the transaction isolation level.
	if [Async].[f_IsolationLevel]() <> 'Read Committed' 
		throw 50000, 'Wrong transaction isolation level.', 1;

	-- Outside transaction. So locks not held 
	-- for repeatable read or seializable.
	declare @AccountID int = (
		select ABS(CHECKSUM(newid())) % MAX(AccountID) + 1
		from [dbo].[Balance]
	);

	begin tran;

	-- Do this calculation in a separate statement
	-- so that accounts become overdrawn if locks aren't held.
	declare @Withdrawal decimal(19,2) = (
		select Amount * 0.6
		from [dbo].[Balance] with (holdlock) -- Like serializable.
		where AccountID = @AccountID
	);

	-- If locks are held, they get upgraded from S to X.
	-- That could cause a deadlock.
	update [dbo].[Balance]
	set Amount -= @Withdrawal
	where AccountID = @AccountID
		and @Withdrawal > 0;

	-- See if some other withdrawal snuck inbetween.
	if (
		select Amount
		from [dbo].[Balance]
		where AccountID = @AccountID
			and @Withdrawal > 0
	) < 0
	begin;
		-- This throw causes the transaction to rollback.
		throw 50000, 'Account overdrawn.', 1;
	end;

	commit;
go

EXEC [Async].[p_Execute] 'EXEC [dbo].[p_Withdraw];', 1, 5;

EXEC [Async].[p_WaitUntilDone];

select distinct SessionNumber, SessionID, ExecutionCount, ErrorNumber, ErrorType, ErrorLine, ErrorProcedure, ErrorMessage 
from [Async].[ErrorLog];

select * from [Async].[v_Sessions] order by SessionNumber;



drop table if exists [dbo].[Transaction];
go

create table [dbo].[Transaction] (
	TransactionID int not null identity 
		constraint UX_Transaction_TransactionID unique
	, TransactionCode int not null
		constraint PK_Transactions primary key clustered with (IGNORE_DUP_KEY = ON)
	, Occurred int not null
);
go

create or alter proc [dbo].[p_PerformTransactions] as
	/*
		EXEC [dbo].[p_PerformTransactions];
	*/
	set nocount, xact_abort on;

	create table #Data (
		TransactionCode int not null primary key clustered,
	);

	INSERT #Data WITH (TABLOCKX) (TransactionCode)
	SELECT DISTINCT TOP (100) CHECKSUM(NEWID()) % 10000 AS TransactionCode
	FROM GENERATE_SERIES(1, 105);

	begin tran;

	insert [dbo].[Transaction] (TransactionCode, Occurred)
	select src.TransactionCode, 0
	from #Data src
	--where not exists (
	--		select *
	--		from [dbo].[Transaction] targt
	--		where targt.TransactionCode = src.TransactionCode
	--	);

	update [dbo].[Transaction]
	set Occurred += 1
	from [dbo].[Transaction] targt
	join #Data src on src.TransactionCode = targt.TransactionCode;

	commit;
go

EXEC [Async].[p_Execute] 
	@CommandText = 'EXEC [dbo].[p_PerformTransactions];'
	, @Seconds = 10
	, @SessionCount = 50;

exec [Async].[p_WaitUntilDone];

select ErrorNumber
	, ErrorType
	, ErrorLine
	, ErrorProcedure
	, count(*) as ErrorCount
	, round(avg(ExecutionCount * 1e0), 1) 
from [Async].[ErrorLog]
group by ErrorNumber, ErrorType, ErrorLine, ErrorProcedure;

select COUNT(*) as TotalInserts, SUM(Occurred - 1) as TotalUpdates -- select *
from [dbo].[Transaction];

select * from [Async].[v_Sessions] order by SessionNumber;

/*
	EXEC [Async].[p_GetDeadlocks];

	EXEC [Async].[p_DeleteJobs];
--*/



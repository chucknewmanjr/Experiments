use ConcurrencyExperiment;
go

drop table if exists [dbo].[Transaction];
go

create table [dbo].[Transaction] (
	TransactionID int not null identity 
		constraint PK_Transactions primary key clustered
	, TransactionCode int not null
		constraint UX_TransactionCode unique
	, Occurred int not null
);
go

insert [dbo].[Transaction] (TransactionCode, Occurred)
select value, 1
from GENERATE_SERIES(1, 10000);
go

create or alter proc [dbo].[p_PerformTransactions] as
	set nocount, xact_abort on;

	create table #Data (
		TransactionCode int not null,
	);

	insert #Data with (tablockx) (TransactionCode)
	SELECT CHECKSUM(newid()) % 10000
	FROM GENERATE_SERIES(1, 100);

	update [dbo].[Transaction]
	set Occurred += 1
	from [dbo].[Transaction] targt
	join #Data src on src.TransactionCode = targt.TransactionCode;
go

EXEC [Async].[p_Execute] 
	@CommandText = 'EXEC [dbo].[p_PerformTransactions];'
	, @Seconds = 10
	, @SessionCount = 100;

WAITFOR DELAY '00:00:03.000'; -- Wait a sec.

select * 
from [Async].[v_Locks]
where ResourceType not in ('DATABASE', 'OBJECT')
order by TableName, IndexName, SessionID;

exec [Async].[p_WaitUntilDone];

with e as (
	select ErrorLine, 
		case 
			when ErrorNumber in (2627) then 'UI violation'
			when ErrorMessage like '%deadlocked%' then 'Deadlock'
			else 'Other'
		end as ErrorType
	from [Async].[ErrorLog]
)
select ErrorLine, ErrorType, COUNT(*) as ErrorCount
from e
group by ErrorLine, ErrorType;

select SUM(Occurred - 1) as TotalUpdates -- select *
from [dbo].[Transaction];

/*
	select * from [Async].[ErrorLog] order by SessionNumber;

	select * from [Async].[v_Sessions] order by SessionNumber;
--*/



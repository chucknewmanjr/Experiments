use DeadlockExperiment;
go

drop table if exists [dbo].[Transactions];
go

create table [dbo].[Transactions] (
	TransactionID int not null identity 
		constraint PK_Transactions primary key clustered,
	TransactionCode int 
		index IX_TransactionCode,
);
go

insert [dbo].[Transactions]
select *
from GENERATE_SERIES(0, 9999);
go

create or alter proc [dbo].[p_PerformTransactions] as
	/*
		EXEC [dbo].[p_PerformTransactions];
	*/
	set nocount, xact_abort on;

	declare @RowCount int = 5;
	declare @Seconds int = 5;
	declare @Start datetime2(2) = sysdatetime();

	-- Create temp table with the right number of rows.
	create table #Data (
		TransactionID int not null,
		TransactionCode int not null,
	);

	-- Insert the right number of rows.
	insert #Data (TransactionID, TransactionCode)
	SELECT value, value
	FROM GENERATE_SERIES(1, @RowCount);

	while DATEDIFF(second, @Start, sysdatetime()) < @Seconds begin; 
		-- Generate test data.
		update #Data with (tablockx)
		set TransactionID = CHECKSUM(newid()) % 10000,
			TransactionCode = CHECKSUM(newid()) % 10000;

		update dbo.Transactions --with (updlock)
		set TransactionCode = src.TransactionCode
		from dbo.Transactions targt
		join #Data src on src.TransactionID = targt.TransactionID;
	end;
go

EXEC [Async].[p_Execute] 100, 'EXEC [dbo].[p_PerformTransactions];';

exec [Async].[p_Wait];

select RunStatus
	, COUNT(*) as SessionCount
	, AVG(RunSeconds) as AvgSeconds
from [Async].[f_SessionMessage](default)
group by RunStatus;

select *
from [Async].[f_SessionMessage](default)
order by 1



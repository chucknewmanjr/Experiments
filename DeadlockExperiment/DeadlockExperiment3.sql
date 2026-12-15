use DeadlockExperiment;
go

drop table if exists [dbo].[Transactions];
drop table if exists [dbo].[TransactionLog];
go

create table [dbo].[Transactions] (
	TransactionID int not null identity 
		constraint PK_Transactions primary key clustered,
	TransactionCode int index IX_TransactionCode,
);
go

create table [dbo].[TransactionLog] (
	SessionNumber tinyint not null 
		constraint PK_TransactionLog primary key clustered,
	TotalUpdates int not null,
	TotalInserts int not null,
);
go

create or alter proc [dbo].[p_PerformTransactions] 
	@SessionNumber tinyint
as
	/*
		truncate table [dbo].[TransactionLog];
		EXEC [dbo].[p_PerformTransactions] 1;
		select * from [dbo].[TransactionLog];
	*/
	set nocount, xact_abort on;

	declare @RowCount int = 5;
	declare @Seconds int = 5;
	declare @Start datetime2(2) = sysdatetime();
	declare @TotalUpdates int = 0;
	declare @TotalInserts int = 0;

	SELECT value as TransactionCode
	into #Data
	FROM GENERATE_SERIES(1, @RowCount);

	while DATEDIFF(second, @Start, sysdatetime()) < @Seconds begin; 
		-- Generate test data.
		update #Data with (tablockx)
		set TransactionCode = CHECKSUM(newid()) % 10000;

		begin try;
			-- Put update and insert in a transaction.
			begin tran;

			update dbo.Transactions with (updlock)
			set TransactionCode = CHECKSUM(newid()) % 10000
			from dbo.Transactions targt
			join #Data src on src.TransactionCode = targt.TransactionCode;

			set @TotalUpdates += @@rowcount;

			insert dbo.Transactions (TransactionCode)
			select TransactionCode
			from #Data src
			except
			select TransactionCode
			from dbo.Transactions;

			set @TotalInserts += @@rowcount;

			commit;
		end try
		begin catch;
			rollback;

			print concat('~', error_line(), '~');

			insert dbo.TransactionLog (SessionNumber, TotalUpdates, TotalInserts)
			select @SessionNumber, @TotalUpdates, @TotalInserts;

			throw;
		end catch;
	end;

	insert dbo.TransactionLog (SessionNumber, TotalUpdates, TotalInserts)
	select @SessionNumber, @TotalUpdates, @TotalInserts;
go

EXEC [Async].[p_Execute] 100, 'EXEC [dbo].[p_PerformTransactions] @SessionNumber = ''[SessionNumber]'';';

exec [Async].[p_Wait];

select RunStatus
	, LineNumber
	, COUNT(*) as SessionCount
	, AVG(RunSeconds) as AvgSeconds
	, AVG(TotalUpdates + TotalInserts) as AvgTransactions
from [dbo].[vw_DeadlockReport]
group by RunStatus, LineNumber;

select * 
from [dbo].[vw_DeadlockReport]
order by SessionNumber;



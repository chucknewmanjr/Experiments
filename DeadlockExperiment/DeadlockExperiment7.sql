use DeadlockExperiment;
go

drop table if exists [dbo].[Transaction];
drop table if exists [dbo].[TransactionLog];
go

create table [dbo].[Transaction] (
	TransactionID int not null identity 
		constraint PK_Transactions primary key clustered
	, TransactionCode int not null
		constraint UX_TransactionCode unique
	, Occurred int not null
);
go

create table [dbo].[TransactionLog] (
	SessionNumber        tinyint not null 
		constraint PK_TransactionLog primary key clustered,
	TotalUpdates             int not null,
	TotalInserts             int not null,
	IsolationLevel nvarchar(128) not null,
	IsRCSI                   bit not null,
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

	declare @RowCount int = 100;
	declare @Seconds int = 5;
	declare @Start datetime2(2) = sysdatetime();
	declare @TotalUpdates int = 0;
	declare @TotalInserts int = 0;

	-- Create temp table with the right number of rows.
	create table #Data (
		TransactionCode int not null,
	);

	--set transaction isolation level serializable;

	-- Insert the right number of rows.
	insert #Data with (tablockx) (TransactionCode)
	SELECT value
	FROM GENERATE_SERIES(1, @RowCount);

	while DATEDIFF(second, @Start, sysdatetime()) < @Seconds begin; 
		-- Generate test data.
		update #Data with (tablockx)
		set TransactionCode = CHECKSUM(newid()) % 10000;

		begin try;
			begin tran;

			update [dbo].[Transaction]
			set Occurred += 1
			from [dbo].[Transaction] targt with (xlock, holdlock, rowlock)
			join #Data src on src.TransactionCode = targt.TransactionCode;

			set @TotalUpdates += @@rowcount;

			insert [dbo].[Transaction] (TransactionCode, Occurred)
			select src.TransactionCode, 1
			from #Data src
			where not exists (
					select *
					from [dbo].[Transaction] targt with (xlock, holdlock, rowlock)
					where targt.TransactionCode = src.TransactionCode
				);

			set @TotalInserts += @@rowcount;

			commit;
		end try
		begin catch;
			if XACT_STATE() <> 0 rollback;

			print concat('~', error_line(), '~');

			insert dbo.TransactionLog
			select @SessionNumber, @TotalUpdates, @TotalInserts, IsolationLevel, IsRCSI
			from [Async].[f_IsolationLevel]();

			throw;
		end catch;
	end;

	insert dbo.TransactionLog
	select @SessionNumber, @TotalUpdates, @TotalInserts, IsolationLevel, IsRCSI
	from [Async].[f_IsolationLevel]();
go

EXEC [Async].[p_Execute] 100, 'EXEC [dbo].[p_PerformTransactions] @SessionNumber = ''[SessionNumber]'';';

exec [Async].[p_Wait];

select RunStatus
	, LineNumber
	, IsolationLevel
	, IsRCSI
	, COUNT(*) as SessionCount
	, AVG(RunSeconds) as AvgSeconds
	, AVG(TotalUpdates + TotalInserts) as AvgTransactions
	, round(SUM(TotalUpdates + TotalInserts) / 1e3, 1) as TotalThousands
from [dbo].[vw_DeadlockReport]
group by RunStatus, LineNumber, IsolationLevel, IsRCSI;

select * 
from [dbo].[vw_DeadlockReport]
order by SessionNumber;



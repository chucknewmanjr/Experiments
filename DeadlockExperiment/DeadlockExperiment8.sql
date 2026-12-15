use DeadlockExperiment;
go

drop table if exists [dbo].[Transaction];
drop table if exists [dbo].[ErrorLog];
go

create table [dbo].[Transaction] (
	TransactionID int not null identity 
		constraint PK_Transactions primary key clustered
	, TransactionCode int not null
		constraint UX_TransactionCode unique
	, Occurred int not null
);
go

create table [dbo].[ErrorLog] (
	ErrorLogID                 int not null identity
		constraint PK_ErrorLog primary key clustered
	, ErrorLine                int not null
	, ErrorMessage   varchar(4000) not null
	, SessionNumber            int not null
	, SessionID                int not null
	, IsolationLevel nvarchar(128) not null
	, IsRCSI                   bit not null
);
go

create or alter proc [dbo].[p_PerformTransactions] 
	@SessionNumber tinyint
as
	/*
		EXEC [dbo].[p_PerformTransactions] 1;
	*/
	set nocount, xact_abort on;

	create table #Data (
		TransactionCode int not null,
	);

	--set transaction isolation level serializable;

	begin try;
		begin tran;

		insert #Data with (tablockx) (TransactionCode)
		SELECT CHECKSUM(newid()) % 10000
		FROM GENERATE_SERIES(1, 100);

		update [dbo].[Transaction]
		set Occurred += 1
		from [dbo].[Transaction] targt --with (xlock, holdlock, rowlock)
		join #Data src on src.TransactionCode = targt.TransactionCode;

		insert [dbo].[Transaction] (TransactionCode, Occurred)
		select src.TransactionCode, 1
		from #Data src
		where not exists (
				select *
				from [dbo].[Transaction] targt --with (xlock, holdlock, rowlock)
				where targt.TransactionCode = src.TransactionCode
			);

		commit;
	end try
	begin catch;
		if XACT_STATE() <> 0 rollback;

		insert [dbo].[ErrorLog]
		select ERROR_LINE(), ERROR_MESSAGE(), @SessionNumber, @@SPID, IsolationLevel, IsRCSI
		from [Async].[f_IsolationLevel]();

		throw;
	end catch;
go

EXEC [Async].[p_Execute] 
	@SessionCount = 100
	, @Seconds = 5
	, @Command = 'EXEC [dbo].[p_PerformTransactions] @SessionNumber = ''[SessionNumber]'';';

exec [Async].[p_WaitUntilDone];

select COUNT(*) from [dbo].[ErrorLog];



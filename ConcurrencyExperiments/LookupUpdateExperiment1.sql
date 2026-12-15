use ConcurrencyExperiment;
go

drop table if exists [dbo].[User];
go

create table [dbo].[User] (
	UserID              int not null identity 
		constraint PK_User primary key clustered
	, UserCode          int not null
		constraint UX_UserCode unique
	, PermissionID smallint not null
	, UpdateCount  smallint not null
);
go

insert [dbo].[User] (UserCode, PermissionID, UpdateCount)
select value, 1, 0
from GENERATE_SERIES(1, 1000);
go

create or alter proc [dbo].[p_PerformTransactions] as
	set nocount, xact_abort on;

	declare @UserCode int = CHECKSUM(newid()) % 1000;
	declare @NewPermissionID smallint = CHECKSUM(newid()) % 10;
	declare @UserID int;
	declare @ExistingPermissionID smallint;

	SELECT @ExistingPermissionID = PermissionID
		, @UserID = UserID
	FROM [dbo].[User]
	where UserCode = @UserCode;

	update [dbo].[User]
	set PermissionID = @NewPermissionID,
		UpdateCount += 1
	from [dbo].[User]
	where UserID = @UserID
		and PermissionID <> @NewPermissionID;
go

-- EXEC [dbo].[p_PerformTransactions];
EXEC [Async].[p_Execute] 
	@CommandText = 'EXEC [dbo].[p_PerformTransactions];'
	, @Seconds = 5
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

select SUM(UpdateCount) as TotalUpdates -- select *
from [dbo].[User];

/*
	select * from [Async].[ErrorLog] order by SessionNumber;

	select * from [Async].[v_Sessions] order by SessionNumber;
--*/



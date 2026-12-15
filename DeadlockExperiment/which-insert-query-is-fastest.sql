use Demo;
go

set statistics time off;

set nocount, xact_abort on;

--/*
		drop table if exists [dbo].[Client];
		drop table if exists [dbo].[ClientTransfer];
		go

		if OBJECT_ID('[dbo].[Client]') is null begin;
			create table [dbo].[Client] (
				ClientID int not null identity
					constraint PK_Client primary key clustered,
				ClientName varchar(50) not null
					constraint UQ_Client_ClientName unique,
				LocationID int not null index IX_LocationID,
				PermissionID int not null index IX_PermissionID,
			);
		end;
		go

		if OBJECT_ID('[dbo].[ClientTransfer]') is null begin;
			create table [dbo].[ClientTransfer] (
				ClientName varchar(50) not null
					constraint PK_ClientTransfer primary key clustered,
				LocationID int not null,
				PermissionID int not null,
			);
		end;
		go

		-- insert 500 thousand rows.
		insert into [dbo].[ClientTransfer] (
				ClientName,
				LocationID,
				PermissionID
		)
		select top 500000
			cast(NEWID() as varchar(50))
			, ABS(CHECKSUM(NEWID()) % 1000)
			, ABS(CHECKSUM(NEWID()) % 100)
		from sys.all_columns c1
		cross join sys.all_columns c2;
		go 

		-- Put 100 thousand of them in Client.
		insert into [dbo].[Client] (ClientName, LocationID, PermissionID)
		select top 100000 src.ClientName, src.LocationID, src.PermissionID
		from [dbo].[ClientTransfer] src;
		go
--*/

set nocount off;

begin tran;

print 'before except ----------------------------------------------------------';

set statistics time on;

insert into [dbo].[Client] (ClientName, LocationID, PermissionID)
select src.ClientName, src.LocationID, src.PermissionID
from [dbo].[ClientTransfer] as src
except
select targt.ClientName, targt.LocationID, targt.PermissionID
from [dbo].[Client] as targt;

set statistics time off;

print 'after except ----------------------------------------------------------';

rollback;

begin tran;

print 'before left join ----------------------------------------------------------';

set statistics time on;

insert into [dbo].[Client] (ClientName, LocationID, PermissionID)
select src.ClientName, src.LocationID, src.PermissionID
from [dbo].[ClientTransfer] as src
left join [dbo].[Client] as targt
	on targt.ClientName = src.ClientName
where targt.ClientName is null;

set statistics time off;

print 'after left join ----------------------------------------------------------';

rollback;

begin tran;

print 'before not exists ----------------------------------------------------------';

set statistics time on;

insert into [dbo].[Client] (ClientName, LocationID, PermissionID)
select src.ClientName, src.LocationID, src.PermissionID
from [dbo].[ClientTransfer] as src
where not exists (
		select *
		from [dbo].[Client] as targt
		where targt.ClientName = src.ClientName
	);

set statistics time off;

print 'after not exists ----------------------------------------------------------';

rollback;

begin tran;

print 'before not in';

set statistics time on;

insert into [dbo].[Client] (ClientName, LocationID, PermissionID)
select src.ClientName, src.LocationID, src.PermissionID
from [dbo].[ClientTransfer] as src
where src.ClientName not in (
		select targt.ClientName
		from [dbo].[Client] as targt
	);

set statistics time off;

print 'after not in ----------------------------------------------------------';

rollback;






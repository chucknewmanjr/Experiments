use Experiment;
go

drop table if exists [dbo].[Inventory];
go

create table [dbo].[Inventory] (
	InventoryID  int not null identity constraint PK_Inventory primary key clustered,
	SKU varchar(20) not null, -- In UQ_SKU
	Quantity int not null, -- In UQ_SKU
	Price decimal(9,2) not null
);
go

-- Include quantity so that when it changes, both the clustered and this index get changed.
create unique index UQ_SKU on [dbo].[Inventory] (SKU) include (Quantity);
go

-- Used for test row count and the random row number.
EXEC sys.sp_set_session_context 'Rows', 100;
go

-- Insert test data.
insert [dbo].[Inventory] (SKU, Price, Quantity)
select SUBSTRING(cast(newid() as varchar(50)), 17, 13) as SKU
	, abs(checksum(newid())) % 100000 / 100e0 as Price
	, 100 as Quantity
from GENERATE_SERIES(1, cast(SESSION_CONTEXT(N'Rows') as int));
go

create or alter proc [dbo].[p_PerformTransactions] as
	/*
		EXEC [dbo].[p_PerformTransactions];
	*/
	set nocount, xact_abort on;

	-- Pick a row.
	declare @SKU varchar(20) = (
		select SKU 
		from [dbo].[Inventory] 
		where InventoryID = abs(CHECKSUM(newid())) % cast(SESSION_CONTEXT(N'Rows') as int) + 1
	);
	declare @InventoryID int;
	declare @Quantity int;
	declare @Price int;

	begin tran;

	-- It takes a lookup step in the execution plan to get the Price.
	SELECT @InventoryID = InventoryID
		, @Quantity = Quantity
		, @Price = Price
	FROM [dbo].[Inventory]
	where SKU = @SKU;

	if @Quantity < 50
		set @Quantity = @Quantity + 100; -- Restock.
	else
		set @Quantity = @Quantity - 1; -- Decrement.

	print @InventoryID;

	-- Quantity is in both indexes.
	update [dbo].[Inventory]
	set Quantity = @Quantity
	where InventoryID = @InventoryID;

	commit;
go

select cast(SESSION_CONTEXT(N'Rows') as int)

select count(*), SUM(iif(Quantity = 100, 0, 1)) from [dbo].[Inventory];

EXEC [Async].[p_Execute] 
	@CommandText = 'EXEC [dbo].[p_PerformTransactions];',
	@Seconds = 5,
	@SessionCount = 50;

exec [Async].[p_WaitUntilDone];

select count(*), SUM(iif(Quantity = 100, 0, 1)) from [dbo].[Inventory];

select top 10000 * from [Async].[ErrorLog];



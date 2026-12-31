use [Experiment];
go

drop table if exists #PhysLoc;
go

select c.page_id
	, t.ClientID
	, ROW_NUMBER() over (order by t.ClientID, MIN(t.TransactionID)) as PageOrder
	, ROW_NUMBER() over (partition by t.ClientID order by t.ClientID, MIN(t.TransactionID)) as ClientPageOrder
	, COUNT(*) as [Rows]
into #PhysLoc
from [dbo].[Transaction] t
cross apply sys.fn_PhysLocCracker(t.%%physloc%%) c
group by c.page_id, t.ClientID
order by PageOrder, t.ClientID

declare @MaxClientPageOrder int = (select max(ClientPageOrder) from #PhysLoc);

select * 
from #PhysLoc 
where ClientPageOrder not between 5 and @MaxClientPageOrder - 5
    or [Rows] < 158
order by ClientID, PageOrder;

SELECT 
    concat('C', clientID, ' ', ClientPageOrder) AS Label,
    geometry::Point(
        PageOrder,
        [Rows],
        0
    ).STBuffer(5) AS Shape
FROM #PhysLoc;



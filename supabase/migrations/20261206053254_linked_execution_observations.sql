create function public.department_execution_observations(p_case uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare hi timestamptz:=date_trunc('day',statement_timestamp() at time zone 'Asia/Manila') at time zone 'Asia/Manila';
lo timestamptz:=hi-interval '30 days';
begin
perform commercial_work.admin();
if not exists(select 1 from department_cases.incoming where hq_case=p_case) then return null; end if;
return (
with requests as (
select distinct r.id from department_cases.execution_binding e
join supply_work.invitations i on i.brief_approval_id=e.brief_approval_id
join supply_work.items w on w.invitation_id=i.id
join commercial_work.request r on r.item_id=w.id
join commercial_work.contract c on c.request_id=r.id
where e.hq_case=p_case
), deliveries as (
select d.id from commercial_work.delivery d join requests r on r.id=d.request_id
join commercial_work.acceptance a on a.delivery_id=d.id and a.accepted_units>0
), lots as (
select distinct p.lot_id from deliveries d join merch_stock.procurement_intake p on p.delivery_id=d.id
join merch_stock.lots l on l.lot_id=p.lot_id
where l.accepted_at<hi
), observed as (
select distinct dl.event_ref,dl.units,dl.gross_centavos,dl.cogs_centavos
from lots l join merch_orders.allocations a on a.lot_id=l.lot_id
join merch_orders.fulfillments f on f.allocation_id=a.id and f.kind='delivery'
join merch_orders.delivered_lines dl on dl.event_ref=f.event_ref
where dl.delivered_at>=lo and dl.delivered_at<hi
), credits as (
select coalesce(sum(c.item_credit_centavos),0)::text as amount from observed o
join merch_orders.credits c on c.delivery_ref=o.event_ref where c.effective_at<hi
)
select jsonb_build_object('from',lo,'through',hi,'kind','merch','linked_outputs',(select count(*) from lots),
'delivery_events',count(*)::text,'delivered_units',coalesce(sum(units),0)::text,
'item_amount_centavos',case when count(*)=count(gross_centavos) then coalesce(sum(gross_centavos),0)::text end,
'matched_cost_centavos',case when count(*)=count(cogs_centavos) then coalesce(sum(cogs_centavos),0)::text end,
'credits_on_deliveries_centavos',(select amount from credits))
from observed
); end $$;
revoke all on function public.department_execution_observations(uuid) from public,anon,authenticated,service_role;
grant execute on function public.department_execution_observations(uuid) to authenticated;
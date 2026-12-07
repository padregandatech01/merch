CREATE OR REPLACE FUNCTION public.merch_order_records(p_order uuid DEFAULT NULL::uuid, p_page integer DEFAULT 1, p_admin boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); result jsonb;
begin
 if p_admin then if not merch_orders.is_store_admin() then raise insufficient_privilege;end if; else perform merch_orders.assert_buyer();end if;
 if p_page is null or p_page not between 1 and 100000 then raise exception 'Invalid page';end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',o.id,'state',case when exists(select 1 from merch_orders.full_cancel_receipt z join merch_orders.full_cancel_proposal p on p.id=z.proposal_id where p.order_id=o.id) then 'cancelled_refunded' when o.state='awaiting_payment' and o.expires_at<=now() then 'expired' else o.state end,
   'fulfillment',jsonb_build_object('ordered',(select coalesce(sum(l.quantity),0) from merch_orders.order_lines l where l.order_id=o.id),'dispatched',(select coalesce(sum(f.units),0) from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id join merch_orders.order_lines l on l.id=a.line_id where l.order_id=o.id and f.kind='dispatch'),'delivered',(select coalesce(sum(f.units),0) from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id join merch_orders.order_lines l on l.id=a.line_id where l.order_id=o.id and f.kind='delivery'),'cancelled',(select coalesce(sum(f.units),0) from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id join merch_orders.order_lines l on l.id=a.line_id where l.order_id=o.id and f.kind='cancel_unshipped'),'failed',(select coalesce(sum(f.units),0) from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id join merch_orders.order_lines l on l.id=a.line_id where l.order_id=o.id and f.kind='delivery_failed'),'returned',(select coalesce(sum(f.units),0) from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id join merch_orders.order_lines l on l.id=a.line_id where l.order_id=o.id and f.kind='return_inspected')),'amount',o.amount,'fee',o.fee,'created',o.created_at,'expires',o.expires_at,'paid',o.paid_at,'carrier',o.carrier,
   'address',case when p_order is not null and (not p_admin or o.state='paid') then
    (select jsonb_build_object('recipient',c.recipient,'street',c.street,'municipality',c.municipality,'postal',c.postal_code)
        from merch_orders.shipping_contacts c where c.quote_id=o.quote_id) end,
   'lines',case when p_order is not null then (select jsonb_agg(jsonb_build_object('id',l.id,'title',l.title,'sku',l.sku,'quantity',l.quantity,'price',l.price,
    'events',(select coalesce(jsonb_agg(jsonb_build_object('kind',f.kind,'units',f.units,'at',f.occurred_at,'tracking',f.tracking_ref) order by f.occurred_at),'[]')
      from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id where a.line_id=l.id),
    'requests',(select coalesce(jsonb_agg(jsonb_build_object('kind',r.kind,'qty',r.units,'status',r.state) order by r.requested_at),'[]') from merch_orders.requests r where r.line_id=l.id))
    order by l.title,l.id) from merch_orders.order_lines l where l.order_id=o.id) end,
   'refunds',case when p_order is not null then (select coalesce(jsonb_agg(jsonb_build_object('amount',r.refund_centavos,'at',r.refunded_at,'line',r.line_id) order by r.refunded_at),'[]')
      from merch_orders.cash_refunds r where r.order_id=o.id) end
 ) order by o.created_at desc,o.id),'[]') into result from (
 select * from merch_orders.orders where (p_order is null or id=p_order) and (p_admin or buyer=actor)
 order by created_at desc,id limit 25 offset ((p_page-1)*24)) o;
 return result;
end $function$
;;

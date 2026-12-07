CREATE OR REPLACE FUNCTION public.merch_fulfillment_event(p_ref text, p_allocation uuid, p_kind text, p_units integer, p_at timestamp with time zone, p_evidence text, p_parent text DEFAULT NULL::text, p_tracking text DEFAULT NULL::text, p_recovery bigint DEFAULT NULL::bigint)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare a merch_orders.allocations; l merch_orders.order_lines; o merch_orders.orders; parent merch_orders.fulfillments;
 prior merch_orders.fulfillments; used bigint; cap int; movement text;
begin
 if p_units is null or p_units<=0 or p_at is null or not isfinite(p_at) or p_at>clock_timestamp() or p_evidence is null or length(btrim(p_evidence)) not between 1 and 200
   or p_ref is null or length(btrim(p_ref)) not between 1 and 160 then raise exception 'Invalid warehouse evidence';end if;
 perform merch_orders.lock_return_order((select line_row.order_id from merch_orders.allocations allocation_row join merch_orders.order_lines line_row on line_row.id=allocation_row.line_id where allocation_row.id=p_allocation));
 select * into strict a from merch_orders.allocations where id=p_allocation for update;
 select * into strict l from merch_orders.order_lines where id=a.line_id;
 select * into strict o from merch_orders.orders where id=l.order_id;
 select * into prior from merch_orders.fulfillments where event_ref=p_ref;
 if found then
  if row(prior.allocation_id,prior.kind,prior.units,prior.occurred_at,prior.evidence_ref,prior.parent_ref,prior.tracking_ref,prior.recovered_cost_centavos)
   is distinct from row(p_allocation,p_kind,p_units,p_at,p_evidence,p_parent,p_tracking,p_recovery) then raise exception 'Conflicting warehouse evidence';end if;
  return 'recorded';
 end if;
 if a.state<>'paid' or o.state<>'paid' or p_at<o.paid_at then raise exception 'Paid allocation required';end if;
 if p_kind<>'return_inspected' and p_recovery is not null then raise exception 'Unexpected recovery cost';end if;
 if p_kind in ('dispatch','cancel_unshipped') then
  if p_parent is not null or (p_kind='dispatch' and nullif(btrim(p_tracking),'') is null) then raise exception 'Invalid dispatch or cancellation';end if;
  select coalesce(sum(units),0) into used from merch_orders.fulfillments where allocation_id=a.id and kind in ('dispatch','cancel_unshipped');
  cap:=a.units;
 else
  select * into strict parent from merch_orders.fulfillments where event_ref=p_parent and allocation_id=a.id;
  if p_at<parent.occurred_at or not ((p_kind in('delivery','delivery_failed') and parent.kind='dispatch')
    or (p_kind='return_inspected' and parent.kind='delivery') or (p_kind='return_restock' and parent.kind='return_inspected'))
    then raise exception 'Invalid fulfillment predecessor';end if;
  -- A dispatched unit can have only one initial terminal delivery outcome.
  select coalesce(sum(units),0) into used from merch_orders.fulfillments where parent_ref=p_parent and (case when p_kind in ('delivery','delivery_failed') then kind in ('delivery','delivery_failed') else kind=p_kind end);
  cap:=parent.units;
 end if;
 if used+p_units>cap then raise exception 'Quantity exceeds source';end if;
 if p_recovery is not null and (a.unit_cost is null or p_recovery<0 or p_recovery>a.unit_cost*p_units) then raise exception 'Unsupported cost recovery';end if;
 movement:=case p_kind when 'dispatch' then 'dispatch' when 'cancel_unshipped' then 'release_paid'
   when 'return_inspected' then 'accepted_return' when 'return_restock' then 'release_quarantine' end;
 if movement is not null then perform merch_stock.record_evidence('movement',jsonb_build_object('event_ref','fulfillment/'||p_ref,'kind',movement,
   'lot_id',a.lot_id,'occurred_at',p_at,'authority_ref',p_evidence,'units',p_units));end if;
 insert into merch_orders.fulfillments values(p_ref,a.id,p_kind,p_units,p_at,p_evidence,p_parent,p_tracking,p_recovery);
 return 'recorded';
end $function$;

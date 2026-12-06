create function merch_orders.school_work_allowed(p_order uuid) returns boolean language sql stable set search_path='' as $$
select merch_orders.is_store_admin() and exists(select 1 from auth.users u where u.id=auth.uid() and u.email_confirmed_at is not null and u.raw_app_meta_data->>'loxada_demo'='true')
and exists(select 1 from merch_orders.orders o join auth.users u on u.id=o.buyer where o.id=p_order and o.provider='school-demo' and o.warehouse like 'school-demo/%' and o.state='paid' and u.raw_app_meta_data->>'loxada_demo'='true'
and exists(select 1 from merch_orders.order_lines l where l.order_id=o.id) and not exists(select 1 from merch_orders.order_lines l where l.order_id=o.id and l.sku not like 'school-demo/%'))
$$;
revoke all on function merch_orders.school_work_allowed(uuid) from public,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.merch_work_allocations(p_order uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'sku',l.sku,'lot',a.lot_id,'units',a.units,'school',merch_orders.school_work_allowed(o.id),'events',
  (select coalesce(jsonb_agg(jsonb_build_object('id',f.event_ref,'kind',f.kind,'units',f.units,'at',f.occurred_at) order by f.occurred_at),'[]')
    from merch_orders.fulfillments f where f.allocation_id=a.id)) order by l.sku,a.lot_id),'[]')
 from merch_orders.orders o join merch_orders.order_lines l on l.order_id=o.id join merch_orders.allocations a on a.line_id=l.id
 where o.id=p_order and a.state='paid' and (merch_orders.delegated(o.warehouse) or merch_orders.school_work_allowed(o.id))
$function$
;
create function public.merch_school_advance(p_order uuid,p_allocation uuid,p_kind text,p_parent text default null) returns text language plpgsql security definer set search_path='' as $$
declare a merch_orders.allocations; parent merch_orders.fulfillments; remaining integer; ref text; stamp timestamptz;
begin
 if not merch_orders.school_work_allowed(p_order) then raise insufficient_privilege;end if;
 perform merch_orders.lock_return_order(p_order);
 if not merch_orders.school_work_allowed(p_order) then raise insufficient_privilege;end if;
 select al.* into strict a from merch_orders.allocations al join merch_orders.order_lines l on l.id=al.line_id where al.id=p_allocation and l.order_id=p_order and l.sku like 'school-demo/%' and al.state='paid' for update of al;
 if p_kind='dispatch' and p_parent is null then
  ref:='school-demo/ui-dispatch/'||a.id;
  if exists(select 1 from merch_orders.fulfillments f where f.event_ref=ref) then return 'recorded';end if;
  select a.units-coalesce(sum(f.units),0) into remaining from merch_orders.fulfillments f where f.allocation_id=a.id and f.kind in ('dispatch','cancel_unshipped');
 elsif p_kind='delivery' and p_parent is not null then
  select * into strict parent from merch_orders.fulfillments f where f.event_ref=p_parent and f.allocation_id=a.id and f.kind='dispatch';
  ref:='school-demo/ui-delivery/'||encode(sha256(convert_to(p_parent,'UTF8')),'hex');
  if exists(select 1 from merch_orders.fulfillments f where f.event_ref=ref) then return 'recorded';end if;
  select parent.units-coalesce(sum(f.units),0) into remaining from merch_orders.fulfillments f where f.parent_ref=p_parent and f.kind in ('delivery','delivery_failed');
 else raise exception 'Invalid classroom fulfillment action';end if;
 if remaining<=0 then return 'recorded';end if;
 stamp:=clock_timestamp();
 return public.merch_fulfillment_event(ref,a.id,p_kind,remaining,stamp,'SCHOOL DEMO: simulated classroom fulfillment only; no physical shipment.',p_parent,case when p_kind='dispatch' then 'school-demo/tracking/'||a.id else null end,null);
end $$;
revoke all on function public.merch_school_advance(uuid,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.merch_school_advance(uuid,uuid,text,text) to authenticated;;

create table merch_orders.warehouse_delegations (
 user_id uuid not null references auth.users,warehouse text not null,authority_ref text not null check(btrim(authority_ref)<>''),valid_until timestamptz not null,revoked_at timestamptz,
 primary key(user_id,warehouse)
);
alter table merch_orders.warehouse_delegations enable row level security;
revoke all on merch_orders.warehouse_delegations from public,anon,authenticated,service_role;
create function merch_orders.delegated(p_warehouse text) returns boolean language sql stable set search_path='' as $$
 select merch_orders.is_store_admin() and exists(select 1 from merch_orders.warehouse_delegations where user_id=auth.uid() and warehouse=p_warehouse and valid_until>now() and revoked_at is null)
$$;
create function public.merch_work_allocations(p_order uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(jsonb_build_object('id',a.id,'sku',l.sku,'lot',a.lot_id,'units',a.units,'events',
  (select coalesce(jsonb_agg(jsonb_build_object('id',f.event_ref,'kind',f.kind,'units',f.units,'at',f.occurred_at) order by f.occurred_at),'[]')
    from merch_orders.fulfillments f where f.allocation_id=a.id)) order by l.sku,a.lot_id),'[]')
 from merch_orders.orders o join merch_orders.order_lines l on l.order_id=o.id join merch_orders.allocations a on a.line_id=l.id
 where o.id=p_order and a.state='paid' and merch_orders.delegated(o.warehouse)
$$;
create function public.merch_post_work(p_order uuid,p_key uuid,p_allocation uuid,p_kind text,p_units int,p_at timestamptz,p_evidence text,p_parent text,p_tracking text)
returns text language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from merch_orders.orders o join merch_orders.order_lines l on l.order_id=o.id join merch_orders.allocations a on a.line_id=l.id
    where o.id=p_order and a.id=p_allocation and a.state='paid' and merch_orders.delegated(o.warehouse)) then raise insufficient_privilege;end if;
 if p_kind not in ('dispatch','delivery','delivery_failed','return_inspected','return_restock','cancel_unshipped') or p_key is null then raise exception 'Invalid evidence';end if;
 return public.merch_fulfillment_event('operator/'||p_key,p_allocation,p_kind,p_units,p_at,p_evidence,p_parent,p_tracking,null);
end $$;
revoke all on function merch_orders.delegated(text) from public,anon,authenticated,service_role;
revoke all on function public.merch_work_allocations(uuid),public.merch_post_work(uuid,uuid,uuid,text,int,timestamptz,text,text,text) from public,anon,service_role;
grant execute on function public.merch_work_allocations(uuid),public.merch_post_work(uuid,uuid,uuid,text,int,timestamptz,text,text,text) to authenticated;

create function public.merch_order_payment_cases(p_order uuid,p_admin boolean default false) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if p_admin then if not merch_orders.is_store_admin() then raise insufficient_privilege;end if;else perform merch_orders.assert_buyer(); end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('outcome',e.outcome,'at',e.occurred_at,'amount',e.amount,'currency',e.currency,
   'refunded',coalesce((select sum(r.refund_centavos) from merch_orders.cash_refunds r where r.order_id=o.id and r.payment_ref=e.payment_ref),0)) order by e.occurred_at),'[]')
   from merch_orders.payment_events e join merch_orders.orders o on o.id=e.order_id where o.id=p_order and (p_admin or o.buyer=actor) and e.outcome<>'paid');
end $$;
revoke all on function public.merch_order_payment_cases(uuid,boolean) from public,anon,service_role;
grant execute on function public.merch_order_payment_cases(uuid,boolean) to authenticated;

create table merch_orders.remedy_decisions (
 request_id uuid primary key references merch_orders.requests,
 effective_at timestamptz not null check(isfinite(effective_at)),decision_ref text not null check(length(btrim(decision_ref)) between 1 and 200),
 outcome text not null check(outcome in('resolved','declined'))
);
alter table merch_orders.remedy_decisions enable row level security;
revoke all on merch_orders.remedy_decisions from public,anon,authenticated,service_role;
create function public.merch_close_remedy(p_request uuid,p_result text,p_at timestamptz,p_evidence text) returns void
language plpgsql security definer set search_path='' as $$
declare req merch_orders.requests; prior merch_orders.remedy_decisions;
begin
 select * into strict req from merch_orders.requests where id=p_request for update;
 select * into prior from merch_orders.remedy_decisions where request_id=p_request;
 if found then if (prior.effective_at,prior.decision_ref,prior.outcome) is distinct from (p_at,p_evidence,p_result) then raise exception 'Conflicting decision'; end if;return;end if;
 if p_at<req.requested_at or p_at>clock_timestamp() then raise exception 'Invalid decision time';end if;
 insert into merch_orders.remedy_decisions values(p_request,p_at,p_evidence,p_result);
 update merch_orders.requests set state=p_result where id=p_request;
end $$;
revoke all on function public.merch_close_remedy(uuid,text,timestamptz,text) from public,anon,authenticated;
grant execute on function public.merch_close_remedy(uuid,text,timestamptz,text) to service_role;

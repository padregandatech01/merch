-- Slice 12C: customer home summary. All counters belong exclusively to the authenticated customer.
create function public.merch_customer_overview()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if actor is null or not exists(select 1 from auth.users u join public.portal_accounts a on a.user_id=u.id where u.id=actor and u.email_confirmed_at is not null and a.account_type='buyer' and a.status='active') or exists(select 1 from public.staff_roles where user_id=actor) then raise insufficient_privilege;end if;
 return jsonb_build_object('observed_at',statement_timestamp(),'pending_orders',(select count(*) from merch_orders.orders where buyer=actor and state='awaiting_payment' and expires_at>statement_timestamp()),
 'orders_to_dispatch',(select count(*) from merch_orders.orders o where o.buyer=actor and o.state='paid' and exists(select 1 from merch_orders.order_lines l join merch_orders.allocations a on a.line_id=l.id where l.order_id=o.id and a.state='paid' and a.units>(select coalesce(sum(f.units),0) from merch_orders.fulfillments f where f.allocation_id=a.id and f.kind in ('dispatch','cancel_unshipped')))),
 'orders_in_transit',(select count(*) from merch_orders.orders o where o.buyer=actor and o.state='paid' and exists(select 1 from merch_orders.order_lines l join merch_orders.allocations a on a.line_id=l.id where l.order_id=o.id and a.state='paid' and exists(select 1 from merch_orders.fulfillments f where f.allocation_id=a.id and f.kind='dispatch' and f.units>(select coalesce(sum(d.units),0) from merch_orders.fulfillments d where d.parent_ref=f.event_ref and d.kind in ('delivery','delivery_failed'))))),
 'open_support',(select count(*) from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id join merch_orders.orders o on o.id=l.order_id where o.buyer=actor and q.state='open'),
 'orders',(select count(*) from merch_orders.orders where buyer=actor));
end $$;
revoke all on function public.merch_customer_overview() from public,anon,authenticated,service_role;
grant execute on function public.merch_customer_overview() to authenticated;

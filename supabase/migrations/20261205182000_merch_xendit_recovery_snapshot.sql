-- Ordered after checkout bridge. Hosted migration 20261205111445.
create function public.merch_xendit_recovery_snapshot(p_actor uuid,p_order uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('state',o.state,'request_id',case when o.state in ('awaiting_payment','expired') and c.amount_centavos=o.amount then c.session_id end,'amount_centavos',case when o.state in ('awaiting_payment','expired') and c.amount_centavos=o.amount then c.amount_centavos end)
 from merch_orders.orders o left join payment_bridge.checkout_sessions c on c.order_id=o.id and c.provider='xendit' and not c.live
 where o.id=p_order and o.buyer=p_actor and exists(select 1 from public.portal_accounts a join auth.users u on u.id=a.user_id where a.user_id=p_actor and a.account_type='buyer' and a.status='active' and u.email_confirmed_at is not null) and not exists(select 1 from public.staff_roles where user_id=p_actor) and o.provider='xendit'
$$;
revoke all on function public.merch_xendit_recovery_snapshot(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.merch_xendit_recovery_snapshot(uuid,uuid) to service_role;

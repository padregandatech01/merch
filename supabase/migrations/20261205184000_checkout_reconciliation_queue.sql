-- Read-only department queue, no claim mutation or payment execution.
create function public.checkout_reconciliation_queue(p_view text,p_page integer)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); result jsonb;
begin
 if not (commercial_work.allowed(actor,'payment') or commercial_work.allowed(actor,'finance')) then raise insufficient_privilege;end if;
 if p_view is null or p_view not in ('attention','all') or p_page is null or p_page not between 1 and 100000 then raise exception 'Invalid filters';end if;
 with entries as (
 select c.order_id,c.provider,c.live,c.session_id,c.amount_centavos::text amount,c.created_at,
 coalesce(o.state,'missing') source_state,
 case when o.id is null then 'missing_source'
 when c.amount_centavos is distinct from o.amount or c.provider is distinct from o.provider then 'terms_mismatch'
 when c.session_id is null then 'unbound'
 when o.state in ('awaiting_payment','expired') then 'awaiting_confirmation'
 else 'recorded' end category
 from payment_bridge.checkout_sessions c left join merch_orders.orders o on o.id=c.order_id
 ), page_rows as (
 select * from entries where p_view='all' or category<>'recorded' order by created_at desc,order_id desc limit 26 offset ((p_page-1)::bigint*25)
 ) select jsonb_build_object('attention',(select count(*) from entries where category<>'recorded'),'total',(select count(*) from entries),'rows',(select coalesce(jsonb_agg(to_jsonb(x) order by created_at desc,order_id desc),'[]'::jsonb) from page_rows)) into result;
 return result;
end $$;
revoke all on function public.checkout_reconciliation_queue(text,integer) from public,anon,authenticated,service_role;
grant execute on function public.checkout_reconciliation_queue(text,integer) to authenticated;

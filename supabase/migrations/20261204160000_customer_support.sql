-- Slice 10B: support queue and evidence-linked, item-only cancellation resolution.
create table merch_orders.cancellation_resolution_link(
 request_id uuid primary key references merch_orders.remedy_decisions(request_id),
 cancellation_ref text not null unique references merch_orders.fulfillments(event_ref),
 refund_ref text not null unique references merch_orders.cash_refunds(event_ref),
 reviewer uuid not null references auth.users(id),
 recorded_at timestamptz not null default now()
);
alter table merch_orders.cancellation_resolution_link enable row level security;
revoke all on merch_orders.cancellation_resolution_link from public,anon,authenticated,service_role;

-- Only a single exact item cancellation and original-route refund, with the remaining line delivered.
-- Full-order shipping refunds, returns, disputed payments and ambiguous evidence are outside this path.
create function merch_orders.cancel_resolution_candidate(p_request uuid)
returns table(cancellation_ref text,refund_ref text,refund_amount bigint)
language sql stable set search_path='' as $$
 with candidates as (
 select f.event_ref as cancellation_ref,r.event_ref as refund_ref,r.refund_centavos as refund_amount
 from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id
 join merch_orders.orders o on o.id=l.order_id
 join merch_orders.payment_events p on p.order_id=o.id and p.provider=o.provider and p.payment_ref=o.payment_ref
 join merch_orders.allocations a on a.line_id=l.id
 join merch_orders.fulfillments f on f.allocation_id=a.id and f.kind='cancel_unshipped' and f.units=q.units
 join merch_orders.cash_refunds r on r.order_id=o.id and r.payment_ref=p.payment_ref and r.line_id=l.id and r.units=q.units
 where q.id=p_request and q.kind='cancel' and q.state='open' and o.state='paid' and p.outcome='paid' and p.currency='PHP' and p.amount=o.amount
 and q.units<l.quantity and f.occurred_at>=q.requested_at and r.refunded_at>=f.occurred_at
 and r.refund_centavos=l.price::bigint*q.units and r.refunded_at<=statement_timestamp()
 and (select coalesce(sum(d.units),0) from merch_orders.fulfillments d join merch_orders.allocations da on da.id=d.allocation_id where da.line_id=l.id and d.kind='delivery')=l.quantity-q.units
 and (select coalesce(sum(c.units),0) from merch_orders.fulfillments c join merch_orders.allocations ca on ca.id=c.allocation_id where ca.line_id=l.id and c.kind='cancel_unshipped')=q.units
 and not exists(select 1 from merch_orders.requests other where other.line_id=l.id and other.id<>q.id and other.state='resolved' and other.kind='cancel')
 and not exists(select 1 from merch_orders.cancellation_resolution_link z where z.cancellation_ref=f.event_ref or z.refund_ref=r.event_ref)
 and not exists(select 1 from merch_orders.cash_refunds rr where rr.line_id=l.id and rr.event_ref<>r.event_ref)
 )
 select c.* from candidates c where (select count(*) from candidates)=1
$$;
revoke all on function merch_orders.cancel_resolution_candidate(uuid) from public,anon,authenticated,service_role;

create function public.merch_resolve_matched_cancellation(p_request uuid,p_cancel text,p_refund text,p_evidence text)
returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=commercial_work.admin(); q merch_orders.requests; candidate record;
begin
 if not commercial_work.allowed(actor,'payment') then raise insufficient_privilege;end if;
 if p_evidence is null or length(btrim(p_evidence)) not between 1 and 200 then raise exception 'Review evidence required';end if;
 perform 1 from merch_orders.order_lines l join merch_orders.requests r on r.line_id=l.id where r.id=p_request for update of l;
 select * into strict q from merch_orders.requests where id=p_request for update;
 select * into candidate from merch_orders.cancel_resolution_candidate(p_request);
 if not found or candidate.cancellation_ref is distinct from p_cancel or candidate.refund_ref is distinct from p_refund then raise exception 'Exact current cancellation and confirmed refund evidence required';end if;
 perform public.merch_close_remedy(p_request,'resolved',clock_timestamp(),btrim(p_evidence));
 insert into merch_orders.cancellation_resolution_link(request_id,cancellation_ref,refund_ref,reviewer) values(p_request,p_cancel,p_refund,actor);
end $$;
revoke all on function public.merch_resolve_matched_cancellation(uuid,text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.merch_resolve_matched_cancellation(uuid,text,text,text) to authenticated;

create function public.merch_support_workspace(p_view text default 'open',p_page integer default 1)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=commercial_work.admin(); result jsonb; may_review boolean:=commercial_work.allowed(actor,'payment');
begin
 if p_view is null or p_view not in ('open','history','payments') or p_page is null or p_page not between 1 and 100000 then raise exception 'Invalid support filters';end if;
 with counts as (
 select jsonb_build_object('open',(select count(*) from merch_orders.requests where state='open'),
 'history',(select count(*) from merch_orders.requests where state<>'open'),
 'payments',(select count(*) from merch_orders.payment_events where outcome<>'paid')) as summary
 ), cases as (
 select q.id::text as key,q.requested_at as occurred_at,
 jsonb_build_object('id',q.id,'order_id',l.order_id,'line_id',l.id,'title',l.title,'sku',l.sku,'kind',q.kind,'units',q.units,'reason',q.reason,'status',q.state,'at',q.requested_at,
 'decision_at',d.effective_at,'review_ref',d.decision_ref,'linked_cancellation',z.cancellation_ref,'linked_refund',z.refund_ref,
 'candidate',case when may_review then (select to_jsonb(c) from merch_orders.cancel_resolution_candidate(q.id) c) end) as payload
 from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id
 left join merch_orders.remedy_decisions d on d.request_id=q.id left join merch_orders.cancellation_resolution_link z on z.request_id=q.id
 where (p_view='open' and q.state='open') or (p_view='history' and q.state<>'open')
 union all
 select p.provider||':'||p.event_ref,p.occurred_at,
 jsonb_build_object('order_id',p.order_id,'kind','payment','status',p.outcome,'at',p.occurred_at,'currency',p.currency,'amount',p.amount::text,'refunded',coalesce(r.refunded,0)::text,
 'remaining',case when p.currency='PHP' and p.outcome in ('refund_due','overcharge_refund_due') then greatest(0,p.amount-coalesce(r.refunded,0))::text end,
 'payment_ref',p.payment_ref,'event_ref',p.event_ref)
 from merch_orders.payment_events p left join lateral (select sum(x.refund_centavos) refunded from merch_orders.cash_refunds x where x.order_id=p.order_id and x.payment_ref=p.payment_ref) r on true
 where p_view='payments' and p.outcome<>'paid'
 ), page_rows as (select * from cases order by occurred_at desc,key limit 26 offset ((p_page-1)::bigint*25))
 select jsonb_build_object('summary',counts.summary,'rows',(select coalesce(jsonb_agg(payload order by occurred_at desc,key),'[]'::jsonb) from page_rows)) into result from counts;
 return result;
end $$;
revoke all on function public.merch_support_workspace(text,integer) from public,anon,authenticated,service_role;
grant execute on function public.merch_support_workspace(text,integer) to authenticated;

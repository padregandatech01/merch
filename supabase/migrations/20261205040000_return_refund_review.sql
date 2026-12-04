-- Slice 10G: item-only inspected change-of-mind return refund, single-line paid order.
create table merch_orders.return_refund_proposal(
 id uuid primary key default gen_random_uuid(), request_id uuid not null unique references merch_orders.requests(id),
 order_id uuid not null unique references merch_orders.orders(id), inspection_ref text not null unique references merch_orders.fulfillments(event_ref),
 snapshot jsonb not null, proposer uuid not null references auth.users(id),
 evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 200), created_at timestamptz not null default clock_timestamp()
);
create table merch_orders.return_refund_review(
 proposal_id uuid primary key references merch_orders.return_refund_proposal(id), reviewer uuid not null references auth.users(id),
 approved boolean not null, evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 200), reviewed_at timestamptz not null default clock_timestamp()
);
create table merch_orders.return_refund_receipt(
 proposal_id uuid primary key references merch_orders.return_refund_proposal(id), refund_ref text not null unique references merch_orders.cash_refunds(event_ref)
);
alter table merch_orders.return_refund_proposal enable row level security;
alter table merch_orders.return_refund_review enable row level security;
alter table merch_orders.return_refund_receipt enable row level security;
revoke all on merch_orders.return_refund_proposal,merch_orders.return_refund_review,merch_orders.return_refund_receipt from public,anon,authenticated,service_role;
create function merch_orders.return_refund_snapshot(p_request uuid)
returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('request',q.id,'order',o.id,'line',l.id,'payment',p.payment_ref,'provider',p.provider,
 'units',q.units,'amount',(l.price::bigint*q.units)::text,'inspection',i.event_ref,'inspection_evidence',i.evidence_ref,'inspected_at',i.occurred_at,'delivery',d.event_ref)
 from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id join merch_orders.orders o on o.id=l.order_id
 join merch_orders.payment_events p on p.order_id=o.id and p.payment_ref=o.payment_ref and p.provider=o.provider
 join merch_orders.allocations a on a.line_id=l.id join merch_orders.fulfillments i on i.allocation_id=a.id and i.kind='return_inspected'
 join merch_orders.fulfillments d on d.event_ref=i.parent_ref and d.allocation_id=a.id and d.kind='delivery'
 where q.id=p_request and q.kind='return' and q.reason='change_of_mind' and q.state='open'
 and o.state='paid' and p.outcome='paid' and p.currency='PHP' and p.amount=o.amount
 and (select count(*) from merch_orders.order_lines x where x.order_id=o.id)=1 and (select count(*) from merch_orders.payment_events x where x.order_id=o.id)=1
 and (select count(*) from merch_orders.allocations x where x.line_id=l.id)=1 and a.state='paid' and a.units=l.quantity
 and d.units=l.quantity and i.units=q.units and i.units<=d.units and d.occurred_at<=q.requested_at and q.requested_at<=i.occurred_at and i.occurred_at<=statement_timestamp()
 and ((q.requested_at at time zone 'Asia/Manila')::date-(d.occurred_at at time zone 'Asia/Manila')::date) between 0 and 7
 and length(btrim(i.evidence_ref))>0 and l.price::bigint*q.units between 1 and 200000 and o.amount=l.price::bigint*l.quantity+o.fee
 and (select count(*) from merch_orders.fulfillments x where x.allocation_id=a.id and x.kind='delivery')=1
 and (select count(*) from merch_orders.fulfillments x where x.allocation_id=a.id and x.kind='return_inspected')=1
 and not exists(select 1 from merch_orders.fulfillments x where x.allocation_id=a.id and x.kind in ('delivery_failed','cancel_unshipped'))
 and not exists(select 1 from merch_orders.requests x where x.line_id=l.id and x.id<>q.id and x.state in ('open','resolved'))
 and not exists(select 1 from merch_orders.cash_refunds x where x.order_id=o.id)
$$;
revoke all on function merch_orders.return_refund_snapshot(uuid) from public,anon,authenticated,service_role;

create function merch_orders.lock_return_order(p_order uuid)
returns void language plpgsql set search_path='' as $$
begin
 perform 1 from merch_orders.orders where id=p_order for update;
 perform 1 from merch_orders.order_lines where order_id=p_order order by id for update;
 perform 1 from merch_orders.allocations a join merch_orders.order_lines l on l.id=a.line_id where l.order_id=p_order order by a.id for update of a;
 perform 1 from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id where l.order_id=p_order order by q.id for update of q;
end $$;
revoke all on function merch_orders.lock_return_order(uuid) from public,anon,authenticated,service_role;

create function public.merch_propose_return_refund(p_request uuid,p_evidence text)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=commercial_work.admin(); order_id_value uuid; snap jsonb; saved uuid;
begin
 if not commercial_work.allowed(actor,'payment') then raise insufficient_privilege;end if;
 if p_evidence is null or length(btrim(p_evidence)) not between 1 and 200 then raise exception 'Evidence required';end if;
 select l.order_id into strict order_id_value from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id where q.id=p_request;
 perform merch_orders.lock_return_order(order_id_value);
 snap:=merch_orders.return_refund_snapshot(p_request);
 if snap is null then raise exception 'No exact routine inspected return';end if;
 insert into merch_orders.return_refund_proposal(request_id,order_id,inspection_ref,snapshot,proposer,evidence_ref) values(p_request,order_id_value,snap->>'inspection',snap,actor,btrim(p_evidence)) returning id into saved;
 return saved;
end $$;
create function public.merch_review_return_refund(p_id uuid,p_approved boolean,p_evidence text)
returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=commercial_work.admin(); d merch_orders.return_refund_proposal;
begin
 if not commercial_work.allowed(actor,'finance') then raise insufficient_privilege;end if;
 if p_approved is null or p_evidence is null or length(btrim(p_evidence)) not between 1 and 200 then raise exception 'Evidence required';end if;
 select * into strict d from merch_orders.return_refund_proposal where id=p_id;
 perform merch_orders.lock_return_order(d.order_id);
 select * into strict d from merch_orders.return_refund_proposal where id=p_id for update;
 if d.proposer=actor or (p_approved and (not commercial_work.allowed(d.proposer,'payment') or merch_orders.return_refund_snapshot(d.request_id) is distinct from d.snapshot)) then raise exception 'Independent current finance review required';end if;
 insert into merch_orders.return_refund_review(proposal_id,reviewer,approved,evidence_ref) values(d.id,actor,p_approved,btrim(p_evidence));
end $$;
revoke all on function public.merch_propose_return_refund(uuid,text),public.merch_review_return_refund(uuid,boolean,text) from public,anon,authenticated,service_role;
grant execute on function public.merch_propose_return_refund(uuid,text),public.merch_review_return_refund(uuid,boolean,text) to authenticated;

create function merch_orders.return_refund_gate()
returns trigger language plpgsql security definer set search_path='' as $$
declare d merch_orders.return_refund_proposal; v merch_orders.return_refund_review; candidate uuid;
begin
 perform merch_orders.lock_return_order(new.order_id);
 select * into d from merch_orders.return_refund_proposal x where x.order_id=new.order_id;
 select q.id into candidate from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id where l.order_id=new.order_id and merch_orders.return_refund_snapshot(q.id) is not null;
 if d.id is not null or candidate is not null then
 select * into v from merch_orders.return_refund_review where proposal_id=d.id;
 if d.id is null or v.approved is distinct from true or merch_orders.return_refund_snapshot(d.request_id) is distinct from d.snapshot
 or new.payment_ref is distinct from d.snapshot->>'payment' or new.line_id is distinct from (d.snapshot->>'line')::uuid
 or new.units is distinct from (d.snapshot->>'units')::integer or new.refund_centavos is distinct from (d.snapshot->>'amount')::bigint
 or new.decision_ref is distinct from 'routine-return:'||d.id::text or new.refunded_at is null or new.refunded_at<v.reviewed_at or new.refunded_at>clock_timestamp()
 or length(btrim(coalesce(new.provider_ref,''))) not between 1 and 200 or length(btrim(coalesce(new.event_ref,''))) not between 1 and 200 then raise exception 'Exact independent inspected-return refund required';end if;
 end if;
 return new;
end $$;
create trigger return_refund_gate before insert on merch_orders.cash_refunds for each row execute function merch_orders.return_refund_gate();
create function merch_orders.return_refund_complete()
returns trigger language plpgsql security definer set search_path='' as $$
declare d merch_orders.return_refund_proposal;
begin
 select * into d from merch_orders.return_refund_proposal x where x.order_id=new.order_id;
 if d.id is not null then
  insert into merch_orders.return_refund_receipt values(d.id,new.event_ref);
  perform public.merch_close_remedy(d.request_id,'resolved',new.refunded_at,'routine-return:'||d.id::text);
 end if;
 return null;
end $$;
create trigger return_refund_complete after insert on merch_orders.cash_refunds for each row execute function merch_orders.return_refund_complete();
revoke all on function merch_orders.return_refund_gate(),merch_orders.return_refund_complete() from public,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.merch_close_remedy(p_request uuid, p_result text, p_at timestamp with time zone, p_evidence text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare req merch_orders.requests; prior merch_orders.remedy_decisions;
begin
 select * into strict req from merch_orders.requests where id=p_request for update;
 select * into prior from merch_orders.remedy_decisions where request_id=p_request;
 if found then if (prior.effective_at,prior.decision_ref,prior.outcome) is distinct from (p_at,p_evidence,p_result) then raise exception 'Conflicting decision'; end if;return;end if;
 if req.kind='return' and p_result='resolved' and (exists(select 1 from merch_orders.return_refund_proposal d where d.request_id=req.id) or merch_orders.return_refund_snapshot(req.id) is not null) and not exists(select 1 from merch_orders.return_refund_receipt z join merch_orders.return_refund_proposal d on d.id=z.proposal_id where d.request_id=req.id) then raise exception 'Confirmed reviewed return refund required';end if;
 if p_at<req.requested_at or p_at>clock_timestamp() then raise exception 'Invalid decision time';end if;
 insert into merch_orders.remedy_decisions values(p_request,p_at,p_evidence,p_result);
 update merch_orders.requests set state=p_result where id=p_request;
end $function$;

create function merch_orders.return_review_status(p_request uuid,p_actor uuid)
returns jsonb language plpgsql stable set search_path='' as $$
declare d merch_orders.return_refund_proposal; v merch_orders.return_refund_review; z merch_orders.return_refund_receipt; snap jsonb;
begin
 snap:=merch_orders.return_refund_snapshot(p_request);
 select * into d from merch_orders.return_refund_proposal where request_id=p_request;
 select * into v from merch_orders.return_refund_review where proposal_id=d.id;
 select * into z from merch_orders.return_refund_receipt where proposal_id=d.id;
 return jsonb_build_object('proposal_id',d.id,'amount',coalesce(d.snapshot,snap)->>'amount','inspection_ref',coalesce(d.snapshot,snap)->>'inspection',
 'inspection_evidence',coalesce(d.snapshot,snap)->>'inspection_evidence','delivery_ref',coalesce(d.snapshot,snap)->>'delivery','refund_ref',z.refund_ref,
 'status',case when z.refund_ref is not null then 'confirmed' when v.approved=false then 'declined' when d.id is not null and snap is distinct from d.snapshot then 'changed' when v.approved then 'approved' when d.id is not null then 'pending' when snap is not null then 'eligible' else 'not_eligible' end,
 'can_propose',d.id is null and snap is not null and commercial_work.allowed(p_actor,'payment'),
 'can_review',d.id is not null and v.proposal_id is null and d.proposer<>p_actor and commercial_work.allowed(p_actor,'finance'),
 'can_approve',coalesce(snap=d.snapshot and commercial_work.allowed(d.proposer,'payment'),false),
 'proposal_evidence',d.evidence_ref,'review_evidence',v.evidence_ref,'reviewed_at',v.reviewed_at,'decision_ref',case when v.approved then 'routine-return:'||d.id::text end);
end $$;
revoke all on function merch_orders.return_review_status(uuid,uuid) from public,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION public.merch_support_workspace(p_view text DEFAULT 'open'::text, p_page integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
 'return_review',case when q.kind='return' then merch_orders.return_review_status(q.id,actor) end,
 'candidate',case when may_review then (select to_jsonb(c) from merch_orders.cancel_resolution_candidate(q.id) c) end) as payload
 from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id
 left join merch_orders.remedy_decisions d on d.request_id=q.id left join merch_orders.cancellation_resolution_link z on z.request_id=q.id
 where (p_view='open' and q.state='open') or (p_view='history' and q.state<>'open')
 union all
 select p.provider||':'||p.event_ref,p.occurred_at,
 jsonb_build_object('order_id',p.order_id,'kind','payment','status',p.outcome,'at',p.occurred_at,'currency',p.currency,'amount',p.amount::text,'refunded',coalesce(r.refunded,0)::text,
 'remaining',case when p.currency='PHP' and p.outcome in ('refund_due','overcharge_refund_due') then greatest(0,p.amount-coalesce(r.refunded,0))::text end,
 'payment_ref',p.payment_ref,'event_ref',p.event_ref,'routine',case when p.outcome='overcharge_refund_due' then public.merch_duplicate_refund_status(p.order_id,p.payment_ref) end)
 from merch_orders.payment_events p left join lateral (select sum(x.refund_centavos) refunded from merch_orders.cash_refunds x where x.order_id=p.order_id and x.payment_ref=p.payment_ref) r on true
 where p_view='payments' and p.outcome<>'paid'
 ), page_rows as (select * from cases order by occurred_at desc,key limit 26 offset ((p_page-1)::bigint*25))
 select jsonb_build_object('summary',counts.summary,'rows',(select coalesce(jsonb_agg(payload order by occurred_at desc,key),'[]'::jsonb) from page_rows)) into result from counts;
 return result;
end $function$;

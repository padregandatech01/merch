-- Full cancelled order: refund original charge including shipping, not a delivered-sale credit.
create table merch_orders.full_cancel_proposal(id uuid primary key default gen_random_uuid(),request_id uuid not null unique references merch_orders.requests(id),order_id uuid not null unique references merch_orders.orders(id),snapshot jsonb not null,proposer uuid not null,evidence_ref text not null,created_at timestamptz not null default clock_timestamp());
create table merch_orders.full_cancel_review(proposal_id uuid primary key references merch_orders.full_cancel_proposal(id),reviewer uuid not null,approved boolean not null,evidence_ref text not null,reviewed_at timestamptz not null default clock_timestamp());
create table merch_orders.full_cancel_receipt(proposal_id uuid primary key references merch_orders.full_cancel_proposal(id),refund_ref text not null unique references merch_orders.cash_refunds(event_ref),cancellation_ref text not null unique references merch_orders.fulfillments(event_ref));
alter table merch_orders.full_cancel_proposal enable row level security;
alter table merch_orders.full_cancel_review enable row level security;
alter table merch_orders.full_cancel_receipt enable row level security;
revoke all on merch_orders.full_cancel_proposal,merch_orders.full_cancel_review,merch_orders.full_cancel_receipt from public,anon,authenticated,service_role;
create function merch_orders.full_cancel_snapshot(p_request uuid) returns jsonb language sql stable set search_path='' as $$
 select jsonb_build_object('request',q.id,'order',o.id,'line',l.id,'allocation',a.id,'provider',p.provider,'payment',p.payment_ref,'amount',p.amount::text,'fee',o.fee::text,'units',q.units,'cancellation',f.event_ref,'evidence',f.evidence_ref,'cancelled_at',f.occurred_at)
 from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id join merch_orders.orders o on o.id=l.order_id
 join merch_orders.payment_events p on p.order_id=o.id and p.payment_ref=o.payment_ref and p.provider=o.provider
 join merch_orders.allocations a on a.line_id=l.id join merch_orders.fulfillments f on f.allocation_id=a.id and f.kind='cancel_unshipped'
 where q.id=p_request and q.kind='cancel' and q.state='open' and q.units=l.quantity and a.units=l.quantity and a.state='paid' and f.units=l.quantity
 and o.state='paid' and p.outcome='paid' and p.currency='PHP' and p.amount=o.amount and p.amount between 1 and 200000 and p.amount=l.price::bigint*l.quantity+o.fee
 and f.occurred_at>=q.requested_at and f.occurred_at<=statement_timestamp() and length(btrim(f.evidence_ref))>0
 and (select count(*) from merch_orders.order_lines x where x.order_id=o.id)=1
 and (select count(*) from merch_orders.allocations x where x.line_id=l.id)=1
 and (select count(*) from merch_orders.fulfillments x where x.allocation_id=a.id)=1
 and (select count(*) from merch_orders.payment_events x where x.order_id=o.id)=1
 and not exists(select 1 from merch_orders.cash_refunds x where x.order_id=o.id)
 and not exists(select 1 from merch_orders.requests x where x.line_id=l.id and x.id<>q.id and x.state in ('open','resolved'))
 and not exists(select 1 from merch_orders.return_refund_proposal x where x.order_id=o.id)
 and not exists(select 1 from merch_orders.cancellation_resolution_link x where x.cancellation_ref=f.event_ref)
$$;
create function public.merch_propose_full_cancel(p_request uuid,p_evidence text) returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=commercial_work.admin(); oid uuid; snap jsonb; saved uuid;
begin
 if not commercial_work.allowed(actor,'payment') then raise insufficient_privilege;end if;
 if length(btrim(coalesce(p_evidence,''))) not between 1 and 200 then raise exception 'Evidence required';end if;
 select l.order_id into strict oid from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id where q.id=p_request;
 perform merch_orders.lock_return_order(oid);
 snap:=merch_orders.full_cancel_snapshot(p_request);
 if snap is null then raise exception 'Exact fully cancelled unshipped order required';end if;
 insert into merch_orders.full_cancel_proposal(request_id,order_id,snapshot,proposer,evidence_ref) values(p_request,oid,snap,actor,btrim(p_evidence)) returning id into saved;
 return saved;
end $$;
create function public.merch_review_full_cancel(p_id uuid,p_approved boolean,p_evidence text) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=commercial_work.admin(); p merch_orders.full_cancel_proposal;
begin
 if not commercial_work.allowed(actor,'finance') then raise insufficient_privilege;end if;
 if p_approved is null or length(btrim(coalesce(p_evidence,''))) not between 1 and 200 then raise exception 'Evidence required';end if;
 select * into strict p from merch_orders.full_cancel_proposal where id=p_id;
 perform merch_orders.lock_return_order(p.order_id);
 if actor=p.proposer or (p_approved and (not commercial_work.allowed(p.proposer,'payment') or merch_orders.full_cancel_snapshot(p.request_id) is distinct from p.snapshot)) then raise exception 'Independent current review required';end if;
 insert into merch_orders.full_cancel_review values(p.id,actor,p_approved,btrim(p_evidence),clock_timestamp());
end $$;
create function merch_orders.full_cancel_gate() returns trigger language plpgsql security definer set search_path='' as $$
declare p merch_orders.full_cancel_proposal; v merch_orders.full_cancel_review; candidate uuid;
begin
 perform merch_orders.lock_return_order(new.order_id);
 if not exists(select 1 from merch_orders.orders o where o.id=new.order_id and o.payment_ref=new.payment_ref) then return new;end if;
 select * into p from merch_orders.full_cancel_proposal where order_id=new.order_id;
 select q.id into candidate from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id where l.order_id=new.order_id and merch_orders.full_cancel_snapshot(q.id) is not null;
 if p.id is not null or candidate is not null then
  select * into v from merch_orders.full_cancel_review where proposal_id=p.id;
  if p.id is null or v.approved is distinct from true or merch_orders.full_cancel_snapshot(p.request_id) is distinct from p.snapshot or new.payment_ref is distinct from p.snapshot->>'payment' or new.refund_centavos is distinct from (p.snapshot->>'amount')::bigint or new.line_id is not null or new.units is not null or new.decision_ref is distinct from 'routine-full-cancel:'||p.id or new.refunded_at<v.reviewed_at or new.refunded_at>clock_timestamp() or length(btrim(coalesce(new.provider_ref,''))) not between 1 and 200 or length(btrim(coalesce(new.event_ref,''))) not between 1 and 200 then raise exception 'Exact independent full cancellation refund required';end if;
 end if;
 return new;
end $$;
create function merch_orders.full_cancel_complete() returns trigger language plpgsql security definer set search_path='' as $$
declare p merch_orders.full_cancel_proposal;
begin
 select * into p from merch_orders.full_cancel_proposal where order_id=new.order_id and snapshot->>'payment'=new.payment_ref;
 if p.id is not null then
  insert into merch_orders.full_cancel_receipt values(p.id,new.event_ref,p.snapshot->>'cancellation');
  perform public.merch_close_remedy(p.request_id,'resolved',new.refunded_at,'routine-full-cancel:'||p.id);
 end if;
 return null;
end $$;
create trigger aa_full_cancel_gate before insert on merch_orders.cash_refunds for each row execute function merch_orders.full_cancel_gate();
create trigger zz_full_cancel_complete after insert on merch_orders.cash_refunds for each row execute function merch_orders.full_cancel_complete();
create function merch_orders.full_cancel_status(p_request uuid,p_actor uuid) returns jsonb language plpgsql stable set search_path='' as $$
declare p merch_orders.full_cancel_proposal; v merch_orders.full_cancel_review; z merch_orders.full_cancel_receipt; snap jsonb;
begin
 snap:=merch_orders.full_cancel_snapshot(p_request);
 select * into p from merch_orders.full_cancel_proposal where request_id=p_request;
 select * into v from merch_orders.full_cancel_review where proposal_id=p.id;
 select * into z from merch_orders.full_cancel_receipt where proposal_id=p.id;
 return jsonb_build_object('proposal_id',p.id,'amount',coalesce(p.snapshot,snap)->>'amount','fee',coalesce(p.snapshot,snap)->>'fee','cancellation_ref',coalesce(p.snapshot,snap)->>'cancellation','cancellation_evidence',coalesce(p.snapshot,snap)->>'evidence','refund_ref',z.refund_ref,'proposal_evidence',p.evidence_ref,'review_evidence',v.evidence_ref,'reviewed_at',v.reviewed_at,'decision_ref',case when v.approved then 'routine-full-cancel:'||p.id end,'status',case when z.refund_ref is not null then 'confirmed' when v.approved=false then 'declined' when p.id is not null and p.snapshot is distinct from snap then 'changed' when v.approved then 'approved' when p.id is not null then 'pending' when snap is not null then 'eligible' else 'not_eligible' end,
 'can_propose',p.id is null and snap is not null and commercial_work.allowed(p_actor,'payment'),'can_review',p.id is not null and v.proposal_id is null and p.proposer<>p_actor and commercial_work.allowed(p_actor,'finance'),'can_approve',coalesce(p.snapshot=snap and commercial_work.allowed(p.proposer,'payment'),false));
end $$;
revoke all on function merch_orders.full_cancel_snapshot(uuid),merch_orders.full_cancel_gate(),merch_orders.full_cancel_complete(),merch_orders.full_cancel_status(uuid,uuid) from public,anon,authenticated,service_role;
revoke all on function public.merch_propose_full_cancel(uuid,text),public.merch_review_full_cancel(uuid,boolean,text) from public,anon,authenticated,service_role;
grant execute on function public.merch_propose_full_cancel(uuid,text),public.merch_review_full_cancel(uuid,boolean,text) to authenticated;
CREATE OR REPLACE FUNCTION public.merch_close_remedy(p_request uuid, p_result text, p_at timestamp with time zone, p_evidence text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare req merch_orders.requests; prior merch_orders.remedy_decisions;
begin
 perform merch_orders.lock_return_order((select l.order_id from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id where q.id=p_request));
 select * into strict req from merch_orders.requests where id=p_request for update;
 select * into prior from merch_orders.remedy_decisions where request_id=p_request;
 if found then if (prior.effective_at,prior.decision_ref,prior.outcome) is distinct from (p_at,p_evidence,p_result) then raise exception 'Conflicting decision'; end if;return;end if;
 if req.kind='cancel' and (exists(select 1 from merch_orders.full_cancel_proposal p where p.request_id=req.id) or merch_orders.full_cancel_snapshot(req.id) is not null) and not exists(select 1 from merch_orders.full_cancel_receipt z join merch_orders.full_cancel_proposal p on p.id=z.proposal_id where p.request_id=req.id) then raise exception 'Confirmed independently reviewed full cancellation required';end if;
 if req.kind='return' and p_result='resolved' and (exists(select 1 from merch_orders.return_refund_proposal d where d.request_id=req.id) or merch_orders.return_refund_snapshot(req.id) is not null) and not exists(select 1 from merch_orders.return_refund_receipt z join merch_orders.return_refund_proposal d on d.id=z.proposal_id where d.request_id=req.id) then raise exception 'Confirmed reviewed return refund required';end if;
 if p_at<req.requested_at or p_at>clock_timestamp() then raise exception 'Invalid decision time';end if;
 insert into merch_orders.remedy_decisions values(p_request,p_at,p_evidence,p_result);
 update merch_orders.requests set state=p_result where id=p_request;
end $function$;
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
 perform merch_orders.lock_return_order((select l.order_id from merch_orders.allocations a join merch_orders.order_lines l on l.id=a.line_id where a.id=p_allocation));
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
  select coalesce(sum(units),0) into used from merch_orders.fulfillments where parent_ref=p_parent and kind=p_kind;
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
   'amount',o.amount,'fee',o.fee,'created',o.created_at,'expires',o.expires_at,'paid',o.paid_at,'carrier',o.carrier,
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
end $function$;
CREATE OR REPLACE FUNCTION public.merch_request_remedy(p_line uuid, p_kind text, p_units integer, p_reason text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=merch_orders.assert_buyer(); line merch_orders.order_lines; allowed bigint; saved uuid;
begin
 perform merch_orders.lock_return_order((select l.order_id from merch_orders.order_lines l join merch_orders.orders o on o.id=l.order_id where l.id=p_line and o.buyer=actor));
 select l.* into strict line from merch_orders.order_lines l join merch_orders.orders o on o.id=l.order_id
  where l.id=p_line and o.buyer=actor and o.state='paid' for update of l;
 if exists(select 1 from merch_orders.full_cancel_proposal p join merch_orders.full_cancel_receipt z on z.proposal_id=p.id where p.order_id=line.order_id) then raise exception 'Order fully cancelled and refunded';end if;
 if p_kind='cancel' then
   select line.quantity-coalesce(sum(f.units),0) into allowed from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id
   where a.line_id=p_line and f.kind in ('dispatch','cancel_unshipped');
 elsif p_kind='return' then
   select coalesce(sum(d.units-coalesce((select sum(r.units) from merch_orders.fulfillments r where r.parent_ref=d.event_ref and r.kind='return_inspected'),0)),0)
    into allowed from merch_orders.fulfillments d join merch_orders.allocations a on a.id=d.allocation_id where a.line_id=p_line and d.kind='delivery'
    and (p_reason<>'change_of_mind' or ((now() at time zone 'Asia/Manila')::date-(d.occurred_at at time zone 'Asia/Manila')::date)<=7);
 elsif p_kind='delivery_issue' then allowed:=line.quantity; else raise exception 'Unknown request';end if;
 if p_units is null or p_units<1 or p_units>allowed then raise exception 'Quantity not available for this request';end if;
 insert into merch_orders.requests(line_id,kind,units,reason) values(p_line,p_kind,p_units,p_reason)
 on conflict(line_id,kind) where state='open' do nothing returning id into saved;
 if saved is null then select id into strict saved from merch_orders.requests where line_id=p_line and kind=p_kind and state='open' and units=p_units and reason=p_reason;end if;
 return saved;
end $function$;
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
 'full_cancel_review',case when q.kind='cancel' then merch_orders.full_cancel_status(q.id,actor) end,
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

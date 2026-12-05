-- Link confirmed routine return to original net sales credit; preserve warehouse independence.
alter table merch_orders.return_refund_receipt add column credit_ref text unique references merch_orders.credits(event_ref);
CREATE OR REPLACE FUNCTION merch_orders.return_refund_snapshot(p_request uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 select jsonb_build_object('request',q.id,'order',o.id,'line',l.id,'payment',p.payment_ref,'provider',p.provider,
 'units',q.units,'amount',(l.price::bigint*q.units)::text,'inspection',i.event_ref,'inspection_evidence',i.evidence_ref,'inspected_at',i.occurred_at,'delivery',d.event_ref,'net_credit',(l.net_price::bigint*q.units)::text,'prior_credit',exists(select 1 from merch_orders.credits c where c.delivery_ref=d.event_ref))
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
$function$;

CREATE OR REPLACE FUNCTION public.merch_propose_return_refund(p_request uuid, p_evidence text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=commercial_work.admin(); order_id_value uuid; snap jsonb; saved uuid;
begin
 if not commercial_work.allowed(actor,'payment') then raise insufficient_privilege;end if;
 if p_evidence is null or length(btrim(p_evidence)) not between 1 and 200 then raise exception 'Evidence required';end if;
 select l.order_id into strict order_id_value from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id where q.id=p_request;
 perform merch_orders.lock_return_order(order_id_value);
 snap:=merch_orders.return_refund_snapshot(p_request);
 if snap is null or (snap->>'prior_credit')::boolean is distinct from false then raise exception 'No exact routine inspected return';end if;
 insert into merch_orders.return_refund_proposal(request_id,order_id,inspection_ref,snapshot,proposer,evidence_ref) values(p_request,order_id_value,snap->>'inspection',snap,actor,btrim(p_evidence)) returning id into saved;
 return saved;
end $function$;

CREATE OR REPLACE FUNCTION public.merch_review_return_refund(p_id uuid, p_approved boolean, p_evidence text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=commercial_work.admin(); d merch_orders.return_refund_proposal;
begin
 if not commercial_work.allowed(actor,'finance') then raise insufficient_privilege;end if;
 if p_approved is null or p_evidence is null or length(btrim(p_evidence)) not between 1 and 200 then raise exception 'Evidence required';end if;
 select * into strict d from merch_orders.return_refund_proposal where id=p_id;
 perform merch_orders.lock_return_order(d.order_id);
 select * into strict d from merch_orders.return_refund_proposal where id=p_id for update;
 if d.proposer=actor or (p_approved and ((d.snapshot->>'prior_credit')::boolean is distinct from false or not commercial_work.allowed(d.proposer,'payment') or merch_orders.return_refund_snapshot(d.request_id) is distinct from d.snapshot)) then raise exception 'Independent current finance review required';end if;
 insert into merch_orders.return_refund_review(proposal_id,reviewer,approved,evidence_ref) values(d.id,actor,p_approved,btrim(p_evidence));
end $function$;

CREATE OR REPLACE FUNCTION merch_orders.return_refund_gate()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d merch_orders.return_refund_proposal; v merch_orders.return_refund_review; candidate uuid;
begin
 perform merch_orders.lock_return_order(new.order_id);
 select * into d from merch_orders.return_refund_proposal x where x.order_id=new.order_id;
 select q.id into candidate from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id where l.order_id=new.order_id and merch_orders.return_refund_snapshot(q.id) is not null;
 if d.id is not null or candidate is not null then
 select * into v from merch_orders.return_refund_review where proposal_id=d.id;
 if d.id is null or (d.snapshot->>'prior_credit')::boolean is distinct from false or v.approved is distinct from true or merch_orders.return_refund_snapshot(d.request_id) is distinct from d.snapshot
 or new.payment_ref is distinct from d.snapshot->>'payment' or new.line_id is distinct from (d.snapshot->>'line')::uuid
 or new.units is distinct from (d.snapshot->>'units')::integer or new.refund_centavos is distinct from (d.snapshot->>'amount')::bigint
 or new.decision_ref is distinct from 'routine-return:'||d.id::text or new.refunded_at is null or new.refunded_at<v.reviewed_at or new.refunded_at>clock_timestamp()
 or length(btrim(coalesce(new.provider_ref,''))) not between 1 and 200 or length(btrim(coalesce(new.event_ref,''))) not between 1 and 200 then raise exception 'Exact independent inspected-return refund required';end if;
 end if;
 return new;
end $function$;

CREATE OR REPLACE FUNCTION merch_orders.return_refund_complete()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d merch_orders.return_refund_proposal;
begin
 select * into d from merch_orders.return_refund_proposal x where x.order_id=new.order_id;
 if d.id is not null then
  perform public.merch_record_credit('routine-return-credit:'||d.id::text,d.snapshot->>'delivery',new.units,(d.snapshot->>'net_credit')::bigint,new.refunded_at,'routine-return:'||d.id::text);
  insert into merch_orders.return_refund_receipt(proposal_id,refund_ref,credit_ref) values(d.id,new.event_ref,'routine-return-credit:'||d.id::text);
  perform public.merch_close_remedy(d.request_id,'resolved',new.refunded_at,'routine-return:'||d.id::text);
 end if;
 return null;
end $function$;

CREATE OR REPLACE FUNCTION merch_orders.return_review_status(p_request uuid, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare d merch_orders.return_refund_proposal; v merch_orders.return_refund_review; z merch_orders.return_refund_receipt; snap jsonb;
begin
 snap:=merch_orders.return_refund_snapshot(p_request);
 select * into d from merch_orders.return_refund_proposal where request_id=p_request;
 select * into v from merch_orders.return_refund_review where proposal_id=d.id;
 select * into z from merch_orders.return_refund_receipt where proposal_id=d.id;
 return jsonb_build_object('proposal_id',d.id,'amount',coalesce(d.snapshot,snap)->>'amount','inspection_ref',coalesce(d.snapshot,snap)->>'inspection',
 'inspection_evidence',coalesce(d.snapshot,snap)->>'inspection_evidence','delivery_ref',coalesce(d.snapshot,snap)->>'delivery','refund_ref',z.refund_ref,'credit_ref',z.credit_ref,'net_credit',coalesce(d.snapshot,snap)->>'net_credit',
 'status',case when z.refund_ref is not null then 'confirmed' when v.approved=false then 'declined' when d.id is not null and snap is distinct from d.snapshot then 'changed' when v.approved then 'approved' when d.id is not null then 'pending' when (snap->>'prior_credit')::boolean then 'credit_conflict' when snap is not null then 'eligible' else 'not_eligible' end,
 'can_propose',d.id is null and snap is not null and (snap->>'prior_credit')::boolean is false and commercial_work.allowed(p_actor,'payment'),
 'can_review',d.id is not null and v.proposal_id is null and d.proposer<>p_actor and commercial_work.allowed(p_actor,'finance'),
 'can_approve',coalesce(snap=d.snapshot and (snap->>'prior_credit')::boolean is false and commercial_work.allowed(d.proposer,'payment'),false),
 'proposal_evidence',d.evidence_ref,'review_evidence',v.evidence_ref,'reviewed_at',v.reviewed_at,'decision_ref',case when v.approved then 'routine-return:'||d.id::text end);
end $function$;

CREATE OR REPLACE FUNCTION public.merch_record_credit(p_ref text, p_delivery text, p_units integer, p_amount bigint, p_at timestamp with time zone, p_decision text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare order_id_value uuid; delivery merch_orders.fulfillments; line merch_orders.order_lines; existing merch_orders.credits; total_units bigint; total_credit bigint;
begin
 select l.order_id into strict order_id_value from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id join merch_orders.order_lines l on l.id=a.line_id where f.event_ref=p_delivery and f.kind='delivery';
 perform merch_orders.lock_return_order(order_id_value);
 select * into strict delivery from merch_orders.fulfillments where event_ref=p_delivery and kind='delivery' for update;
 select l.* into strict line from merch_orders.order_lines l join merch_orders.allocations a on a.line_id=l.id where a.id=delivery.allocation_id;
 select * into existing from merch_orders.credits where event_ref=p_ref;
 if found then
  if (existing.delivery_ref,existing.units,existing.item_credit_centavos,existing.effective_at,existing.decision_ref)
    is distinct from (p_delivery,p_units,p_amount,p_at,p_decision) then raise exception 'Conflicting credit';end if;return 'recorded';
 end if;
 select coalesce(sum(units),0),coalesce(sum(item_credit_centavos),0) into total_units,total_credit from merch_orders.credits where delivery_ref=p_delivery;
 if total_units+p_units>delivery.units or p_amount>line.net_price::bigint*p_units or total_credit+p_amount>line.net_price::bigint*delivery.units
   or p_at<delivery.occurred_at or p_at>clock_timestamp() or length(btrim(p_decision)) not between 1 and 200 then raise exception 'Unsupported sales credit';end if;
 insert into merch_orders.credits values(p_ref,p_delivery,p_units,p_amount,p_at,p_decision);return 'recorded';
end $function$;

create function merch_orders.routine_return_credit_gate() returns trigger language plpgsql security definer set search_path='' as $$
declare order_id_value uuid; p merch_orders.return_refund_proposal; r merch_orders.cash_refunds; candidate uuid;
begin
 select l.order_id into strict order_id_value from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id join merch_orders.order_lines l on l.id=a.line_id where f.event_ref=new.delivery_ref and f.kind='delivery';
 perform merch_orders.lock_return_order(order_id_value);
 select * into p from merch_orders.return_refund_proposal where order_id=order_id_value;
 select q.id into candidate from merch_orders.requests q join merch_orders.order_lines l on l.id=q.line_id where l.order_id=order_id_value and merch_orders.return_refund_snapshot(q.id) is not null;
 if p.id is not null or candidate is not null then
  if p.id is null then raise exception 'Routine return requires confirmed reviewed refund before credit';end if;
  select * into r from merch_orders.cash_refunds where order_id=order_id_value and decision_ref='routine-return:'||p.id::text;
  if r.event_ref is null or not exists(select 1 from merch_orders.return_refund_review v where v.proposal_id=p.id and v.approved)
   or new.event_ref is distinct from 'routine-return-credit:'||p.id::text
   or new.delivery_ref is distinct from p.snapshot->>'delivery' or new.units is distinct from r.units
   or new.item_credit_centavos is distinct from (p.snapshot->>'net_credit')::bigint
   or new.effective_at is distinct from r.refunded_at or new.decision_ref is distinct from r.decision_ref
   or exists(select 1 from merch_orders.credits c where c.delivery_ref=new.delivery_ref)
  then raise exception 'Exact linked routine return sales credit required';end if;
 end if;
 return new;
end $$;
revoke all on function merch_orders.routine_return_credit_gate() from public,anon,authenticated,service_role;
create trigger routine_return_credit_gate before insert on merch_orders.credits for each row execute function merch_orders.routine_return_credit_gate();

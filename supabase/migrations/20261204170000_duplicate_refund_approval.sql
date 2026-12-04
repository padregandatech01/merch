-- Slice 10C: narrow routine duplicate-charge approval; no money movement.
create table merch_orders.duplicate_refund_proposal(
 id uuid primary key, order_id uuid not null references merch_orders.orders(id), payment_ref text not null,
 amount bigint not null check(amount between 1 and 200000), proposer uuid not null references auth.users(id),
 evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 200),
 created_at timestamptz not null default clock_timestamp(), unique(order_id,payment_ref)
);
create table merch_orders.duplicate_refund_review(
 proposal_id uuid primary key references merch_orders.duplicate_refund_proposal(id), reviewer uuid not null references auth.users(id),
 approved boolean not null, evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 200),
 reviewed_at timestamptz not null default clock_timestamp()
);
alter table merch_orders.duplicate_refund_proposal enable row level security;
alter table merch_orders.duplicate_refund_review enable row level security;
revoke all on merch_orders.duplicate_refund_proposal,merch_orders.duplicate_refund_review from public,anon,authenticated,service_role;

create function merch_orders.routine_duplicate_amount(p_order uuid,p_payment text)
returns bigint language sql stable set search_path='' as $$
 select e.amount from merch_orders.payment_events e join merch_orders.orders o on o.id=e.order_id
 join merch_orders.payment_events original on original.order_id=o.id and original.provider=o.provider and original.payment_ref=o.payment_ref
 where o.id=p_order and o.state='paid' and e.provider=o.provider and e.payment_ref=p_payment and e.payment_ref<>o.payment_ref
 and e.outcome='overcharge_refund_due' and e.currency='PHP' and e.amount=o.amount and e.amount between 1 and 200000
 and original.outcome='paid' and original.currency='PHP' and original.amount=o.amount
 and (select count(*) from merch_orders.payment_events x where x.order_id=o.id)=2
 and not exists(select 1 from merch_orders.cash_refunds r where r.order_id=o.id)
$$;
revoke all on function merch_orders.routine_duplicate_amount(uuid,text) from public,anon,authenticated,service_role;

create function public.merch_propose_duplicate_refund(p_id uuid,p_order uuid,p_payment text,p_evidence text)
returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=commercial_work.admin(); amount_value bigint;
begin
 if not commercial_work.allowed(actor,'payment') then raise insufficient_privilege;end if;
 if p_id is null or p_evidence is null or length(btrim(p_evidence)) not between 1 and 200 then raise exception 'Invalid proposal';end if;
 perform 1 from merch_orders.orders where id=p_order for update;
 amount_value:=merch_orders.routine_duplicate_amount(p_order,p_payment);
 if amount_value is null then raise exception 'Not an eligible routine duplicate charge';end if;
 insert into merch_orders.duplicate_refund_proposal(id,order_id,payment_ref,amount,proposer,evidence_ref) values(p_id,p_order,p_payment,amount_value,actor,btrim(p_evidence));
end $$;
revoke all on function public.merch_propose_duplicate_refund(uuid,uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.merch_propose_duplicate_refund(uuid,uuid,text,text) to authenticated;

create function public.merch_review_duplicate_refund(p_id uuid,p_approved boolean,p_evidence text)
returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=commercial_work.admin(); d merch_orders.duplicate_refund_proposal;
begin
 if not commercial_work.allowed(actor,'finance') then raise insufficient_privilege;end if;
 if p_approved is null or p_evidence is null or length(btrim(p_evidence)) not between 1 and 200 then raise exception 'Invalid review';end if;
 select * into strict d from merch_orders.duplicate_refund_proposal where id=p_id;
 perform 1 from merch_orders.orders where id=d.order_id for update;
 select * into strict d from merch_orders.duplicate_refund_proposal where id=p_id for update;
 if d.proposer=actor or (p_approved and (not commercial_work.allowed(d.proposer,'payment') or merch_orders.routine_duplicate_amount(d.order_id,d.payment_ref) is distinct from d.amount)) then raise exception 'Independent current finance verification required';end if;
 insert into merch_orders.duplicate_refund_review(proposal_id,reviewer,approved,evidence_ref) values(p_id,actor,p_approved,btrim(p_evidence));
end $$;
revoke all on function public.merch_review_duplicate_refund(uuid,boolean,text) from public,anon,authenticated,service_role;
grant execute on function public.merch_review_duplicate_refund(uuid,boolean,text) to authenticated;

-- Staff workspace is separate from the cash ledger and exposes exact review state.
create function public.merch_duplicate_refund_status(p_order uuid,p_payment text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=commercial_work.admin(); d merch_orders.duplicate_refund_proposal; v merch_orders.duplicate_refund_review; amount_value bigint; refunded boolean;
begin
 amount_value:=merch_orders.routine_duplicate_amount(p_order,p_payment);
 select * into d from merch_orders.duplicate_refund_proposal where order_id=p_order and payment_ref=p_payment;
 select * into v from merch_orders.duplicate_refund_review where proposal_id=d.id;
 refunded:=exists(select 1 from merch_orders.cash_refunds r where r.order_id=p_order and r.payment_ref=p_payment and r.decision_ref='routine-refund:'||d.id::text and r.refund_centavos=d.amount);
 return jsonb_build_object('proposal_id',d.id,'amount',coalesce(d.amount,amount_value)::text,
 'status',case when refunded then 'confirmed' when v.approved=false then 'declined' when d.id is not null and amount_value is null then 'changed' when v.approved then 'approved' when d.id is not null then 'pending' when amount_value is not null then 'eligible' else 'not_eligible' end,
 'can_propose',d.id is null and amount_value is not null and commercial_work.allowed(actor,'payment'),
 'can_review',d.id is not null and v.proposal_id is null and d.proposer<>actor and commercial_work.allowed(actor,'finance'),
 'can_approve',amount_value=d.amount and commercial_work.allowed(d.proposer,'payment'),
 'proposal_evidence',d.evidence_ref,'review_evidence',v.evidence_ref,'reviewed_at',v.reviewed_at,
 'decision_ref',case when v.approved then 'routine-refund:'||d.id::text end);
end $$;
revoke all on function public.merch_duplicate_refund_status(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.merch_duplicate_refund_status(uuid,text) to authenticated;
CREATE OR REPLACE FUNCTION public.merch_confirm_refund(p_ref text, p_order uuid, p_payment text, p_line uuid, p_units integer, p_amount bigint, p_at timestamp with time zone, p_decision text, p_provider_ref text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare pay merch_orders.payment_events; prior merch_orders.cash_refunds; refunded bigint; line merch_orders.order_lines;
begin
 select * into strict pay from merch_orders.payment_events where order_id=p_order and payment_ref=p_payment for update;
 select * into prior from merch_orders.cash_refunds where provider_ref=p_provider_ref or event_ref=p_ref;
 if found then
  if (prior.order_id,prior.payment_ref,prior.line_id,prior.units,prior.refund_centavos,prior.refunded_at,prior.decision_ref,prior.provider_ref)
    is distinct from (p_order,p_payment,p_line,p_units,p_amount,p_at,p_decision,p_provider_ref) then raise exception 'Conflicting refund';end if; return 'recorded';
 end if;
 -- Routine duplicate-charge confirmation is bound to the independent decision.
 if pay.outcome='overcharge_refund_due' and (exists(select 1 from merch_orders.duplicate_refund_proposal d where d.order_id=p_order and d.payment_ref=p_payment)
 or merch_orders.routine_duplicate_amount(p_order,p_payment) is not null) then
  if p_line is not null or p_units is not null or not exists(
    select 1 from merch_orders.duplicate_refund_proposal d join merch_orders.duplicate_refund_review v on v.proposal_id=d.id
    where d.order_id=p_order and d.payment_ref=p_payment and v.approved and p_decision='routine-refund:'||d.id::text
    and d.amount=p_amount and p_at>=v.reviewed_at and merch_orders.routine_duplicate_amount(p_order,p_payment)=d.amount
  ) then raise exception 'Exact independently approved duplicate refund required';end if;
 end if;
 if p_line is not null then
  select * into strict line from merch_orders.order_lines where id=p_line and order_id=p_order;
  if p_units is null or p_units not between 1 and line.quantity then raise exception 'Invalid refunded quantity'; end if;
 elsif p_units is not null then raise exception 'Unexpected line quantity'; end if;
 select coalesce(sum(refund_centavos),0) into refunded from merch_orders.cash_refunds where order_id=p_order and payment_ref=p_payment;
 if pay.currency<>'PHP' or refunded+p_amount>pay.amount or p_at<pay.occurred_at or p_at>clock_timestamp()
  or length(btrim(p_decision)) not between 1 and 200 then raise exception 'Refund exceeds confirmed payment or lacks authority';end if;
 insert into merch_orders.cash_refunds values(p_ref,p_order,p_payment,p_line,p_units,p_amount,p_at,p_decision,p_provider_ref);
 return 'recorded';
end $function$;

-- Slice 13F-C: admission and exact provider confirmation. No provider API calls.
-- Staged only: install and test in isolated database before enabling signed routes.
create table commercial_work.refund_execution(
 command_id uuid primary key references commercial_work.refund_owner_decision(command_id),
 proposal_id uuid not null unique references commercial_work.refund_owner_proposal(id),
 source_key text not null unique,
 snapshot jsonb not null, source_digest text not null,
 amount bigint not null check(amount between 1 and 999999999999),
 dispatch_key uuid not null unique,
 admitted_at timestamptz not null, valid_until timestamptz not null,
 check(admitted_at<valid_until)
);
create table commercial_work.refund_execution_receipt(
 command_id uuid primary key references commercial_work.refund_execution(command_id),
 ledger_ref text not null unique, provider_ref text not null, provider text not null,
 confirmed_at timestamptz not null, evidence_digest text not null,
 recorded_at timestamptz not null default clock_timestamp(),
 unique(provider,provider_ref)
);
alter table commercial_work.refund_execution enable row level security;
alter table commercial_work.refund_execution_receipt enable row level security;
revoke all on commercial_work.refund_execution,commercial_work.refund_execution_receipt from public,anon,authenticated,service_role;

-- Only trusted payment integration can claim dispatch. The command UUID is the
-- provider idempotency key; claim is one-time, not proof a transfer happened.
-- A lost/ambiguous provider response must be reconciled, never blind retried.
create function public.commercial_claim_exceptional_refund(p_command uuid)
returns jsonb language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare d commercial_work.refund_owner_decision; p commercial_work.refund_owner_proposal;
 a commercial_work.refund_exception_assessment; s commercial_work.refund_owner_submission;
 x commercial_work.refund_execution; packet jsonb; deadline timestamptz; stamp timestamptz;
 
begin
 select * into strict d from commercial_work.refund_owner_decision where command_id=p_command;
 select * into strict p from commercial_work.refund_owner_proposal where id=d.proposal_id;
 select * into strict a from commercial_work.refund_exception_assessment where id=p.assessment_id;
 perform merch_orders.lock_return_order((a.snapshot->>'order_id')::uuid);
 perform 1 from merch_orders.payment_events where provider=a.snapshot->>'provider' and event_ref=a.snapshot->>'event_ref' for update;
 if exists(select 1 from merch_orders.duplicate_refund_proposal where order_id=(a.snapshot->>'order_id')::uuid and payment_ref=a.snapshot->>'charge')
 or exists(select 1 from merch_orders.return_refund_proposal where order_id=(a.snapshot->>'order_id')::uuid)
 or exists(select 1 from merch_orders.full_cancel_proposal where order_id=(a.snapshot->>'order_id')::uuid)
 then raise exception 'Competing remedy requires separate reconciliation';end if;
 -- Lock business source first, then command and staff grants; serialized per source.
 perform pg_advisory_xact_lock(hashtextextended('refund-execution:'||a.source_key,0));
 perform 1 from commercial_work.refund_owner_decision where command_id=p_command for update;
 if exists(select 1 from commercial_work.refund_execution where source_key=a.source_key) then
 raise exception 'Dispatch already claimed; reconcile provider outcome';end if;
 -- Prevent concurrent changes to the underlying assignment, identity or grant
 -- between current-packet evaluation and durable claim.
 perform 1 from public.staff_roles where user_id in (a.proposer,(select reviewer from commercial_work.refund_exception_review where assessment_id=a.id)) order by user_id for share;
 perform 1 from commercial_work.delegation where user_id in (a.proposer,(select reviewer from commercial_work.refund_exception_review where assessment_id=a.id)) order by user_id,scope for share;
 perform 1 from auth.users where id in (a.proposer,(select reviewer from commercial_work.refund_exception_review where assessment_id=a.id)) order by id for share;
 select * into strict s from commercial_work.refund_owner_submission where proposal_id=p.id;
 packet:=commercial_work.refund_owner_packet(p.id);deadline:=(d.command->>'valid_until')::timestamptz;stamp:=clock_timestamp();
 if not d.approved or packet is null or packet is distinct from s.packet
 or commercial_work.refund_exception_digest(packet) is distinct from s.digest
 or d.digest is distinct from commercial_work.refund_exception_digest(d.command)
 or d.command->>'submission_digest' is distinct from s.digest or d.command->>'source_digest' is distinct from a.digest
 or d.command->>'amount_centavos' is distinct from p.amount::text
 or d.command->>'department' is distinct from 'merch'
 or d.command->>'owner_email_digest' in (packet->>'requester',packet->>'reviewer')
 or deadline is null or deadline<=stamp or p.expires_at<=stamp
 or a.snapshot->>'routine_state' is distinct from 'outside_scope'
 or commercial_work.refund_owner_amount(a.snapshot) is distinct from p.amount then raise exception 'Current exact exceptional authorization required';end if;
 insert into commercial_work.refund_execution values(d.command_id,p.id,a.source_key,a.snapshot,a.digest,p.amount,d.command_id,stamp,deadline) returning * into x;
 
 return jsonb_build_object('command_id',x.command_id,'dispatch_key',x.dispatch_key,'provider',a.snapshot->>'provider',
 'charge',a.snapshot->>'charge','amount_centavos',x.amount::text,'currency','PHP','admitted_at',x.admitted_at,'valid_until',x.valid_until);
end $$;

-- Shared exact confirmation check, invoked by ledger triggers.
-- After dispatch claim, delayed provider confirmation is legitimate even after
-- expiry or grant revocation. It must still match the original source and amount.
-- Claim alone is NOT payment evidence; caller must independently verify provider.
create function commercial_work.require_refund_execution(p_key text,p_amount bigint,p_provider text,p_confirmed_at timestamptz,p_provider_ref text,p_evidence text)
returns uuid language plpgsql set search_path='' set timezone='UTC' as $$
declare x commercial_work.refund_execution;
begin
 select * into x from commercial_work.refund_execution where source_key=p_key for update;
 if not found or x.amount is distinct from p_amount or x.snapshot->>'provider' is distinct from p_provider
 or p_confirmed_at is null or not isfinite(p_confirmed_at) or p_confirmed_at<x.admitted_at or p_confirmed_at>clock_timestamp()
 or length(btrim(coalesce(p_provider_ref,''))) not between 1 and 200
 or length(btrim(coalesce(p_evidence,''))) not between 1 and 500
 or exists(select 1 from commercial_work.refund_execution_receipt where command_id=x.command_id)
 then raise exception 'Exact admitted exceptional refund and verified provider confirmation required';end if;
 return x.command_id;
end $$;
revoke all on function commercial_work.require_refund_execution(text,bigint,text,timestamptz,text,text),public.commercial_claim_exceptional_refund(uuid) from public,anon,authenticated,service_role;
grant execute on function public.commercial_claim_exceptional_refund(uuid) to service_role;

create function merch_orders.exceptional_refund_gate() returns trigger language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare pay merch_orders.payment_events; k text; cmd uuid;
begin
 perform merch_orders.lock_return_order(new.order_id);
 select * into strict pay from merch_orders.payment_events where order_id=new.order_id and payment_ref=new.payment_ref for update;
 k:=jsonb_build_array(pay.provider,pay.event_ref)::text;
 if exists(select 1 from commercial_work.refund_execution where source_key=k)
 or (pay.outcome='overcharge_refund_due' and pay.currency='PHP' and merch_orders.routine_duplicate_amount(new.order_id,new.payment_ref) is null
 and not exists(select 1 from merch_orders.duplicate_refund_proposal where order_id=new.order_id and payment_ref=new.payment_ref)) then
 if new.line_id is not null or new.units is not null then raise exception 'Exceptional charge refund is not a line remedy';end if;
 cmd:=commercial_work.require_refund_execution(k,new.refund_centavos,pay.provider,new.refunded_at,new.provider_ref,new.decision_ref);
 if new.decision_ref is distinct from 'owner-refund:'||cmd::text then raise exception 'Exact Owner decision reference required';end if;
 insert into commercial_work.refund_execution_receipt(command_id,ledger_ref,provider_ref,provider,confirmed_at,evidence_digest)
 values(cmd,new.event_ref,new.provider_ref,pay.provider,new.refunded_at,commercial_work.refund_exception_digest(jsonb_build_array(new.provider_ref,new.refunded_at,new.decision_ref)));
 end if;
 return new;
end $$;
create trigger ab_exceptional_refund_gate before insert on merch_orders.cash_refunds for each row execute function merch_orders.exceptional_refund_gate();
revoke all on function merch_orders.exceptional_refund_gate() from public,anon,authenticated,service_role;
-- Existing trusted merch_confirm_refund retains its exact replay and ledger cap checks.

-- Local operations read projection. Never show an admission as cash movement.
create function public.commercial_exceptional_refund_execution_status(p_assessment uuid)
returns jsonb language plpgsql stable security definer set search_path='' set timezone='UTC' as $$
declare actor uuid:=commercial_work.admin();
begin
 return (select coalesce(jsonb_agg(jsonb_build_object('proposal_id',p.id,'command_id',x.command_id,
 'status',case when r.command_id is not null then 'provider_confirmed' when x.command_id is not null then 'dispatch_claimed' else 'not_claimed' end,
 'admitted_at',x.admitted_at,'confirmed_at',r.confirmed_at) order by p.created_at desc,p.id),'[]'::jsonb)
 from (select * from commercial_work.refund_owner_proposal where assessment_id=p_assessment order by created_at desc,id limit 50)p
 left join commercial_work.refund_execution x on x.proposal_id=p.id left join commercial_work.refund_execution_receipt r on r.command_id=x.command_id);
end $$;
revoke all on function public.commercial_exceptional_refund_execution_status(uuid) from public,anon,authenticated,service_role;
grant execute on function public.commercial_exceptional_refund_execution_status(uuid) to authenticated;

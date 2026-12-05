-- Local exceptional payment intake; assessment is not refund authorization.
create view commercial_work.refund_exception_source as select jsonb_build_array(p.provider,p.event_ref)::text as source_key,p.occurred_at as occurred_at,
jsonb_build_object('order_id',p.order_id,'provider',p.provider,'charge',p.payment_ref,'event_ref',p.event_ref,'reason',p.outcome,'currency',p.currency,'amount',p.amount::text,'recorded_refunded',r.total::text,'order_state',o.state,'source_at',p.occurred_at,'routine_state',case when v.approved=false then 'declined' when d.id is not null then 'changed' else 'outside_scope' end) snapshot
from merch_orders.payment_events p join merch_orders.orders o on o.id=p.order_id
left join merch_orders.duplicate_refund_proposal d on d.order_id=p.order_id and d.payment_ref=p.payment_ref
left join merch_orders.duplicate_refund_review v on v.proposal_id=d.id
cross join lateral(select coalesce(sum(f.refund_centavos),0) total from merch_orders.cash_refunds f where f.order_id=p.order_id and f.payment_ref=p.payment_ref) r
where p.outcome<>'paid' and (p.outcome='needs_reconciliation' or r.total<p.amount)
and (merch_orders.routine_duplicate_amount(p.order_id,p.payment_ref) is null or v.approved=false);
revoke all on commercial_work.refund_exception_source from public,anon,authenticated,service_role;
create table commercial_work.refund_exception_assessment(id uuid primary key default gen_random_uuid(),source_key text not null,snapshot jsonb not null,digest text not null,proposer uuid not null,disposition text not null check(disposition in ('owner_review','reconcile')),evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 200),created_at timestamptz not null default clock_timestamp(),unique(source_key,digest));
create table commercial_work.refund_exception_review(assessment_id uuid primary key references commercial_work.refund_exception_assessment(id),reviewer uuid not null,agreed boolean not null,evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 200),reviewed_at timestamptz not null default clock_timestamp());
alter table commercial_work.refund_exception_assessment enable row level security;
alter table commercial_work.refund_exception_review enable row level security;
revoke all on commercial_work.refund_exception_assessment,commercial_work.refund_exception_review from public,anon,authenticated,service_role;
create function commercial_work.refund_exception_digest(p_snapshot jsonb) returns text language sql immutable strict set search_path='' as $$ select encode(sha256(convert_to(p_snapshot::text,'UTF8')),'hex') $$;
revoke all on function commercial_work.refund_exception_digest(jsonb) from public,anon,authenticated,service_role;
create function public.commercial_assess_refund_exception(p_key text,p_digest text,p_disposition text,p_evidence text) returns uuid language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare actor uuid:=commercial_work.admin(); snap jsonb; saved uuid;
begin
 if not commercial_work.allowed(actor,'payment') then raise insufficient_privilege;end if;
 if p_key is null or length(p_key)>1000 or p_disposition is null or p_disposition not in ('owner_review','reconcile') or length(btrim(coalesce(p_evidence,''))) not between 1 and 200 then raise exception 'Invalid assessment';end if;
 select snapshot into strict snap from commercial_work.refund_exception_source where source_key=p_key;
 if commercial_work.refund_exception_digest(snap) is distinct from p_digest then raise exception 'Evidence changed';end if;
 if p_disposition='owner_review' and (snap->>'currency' is distinct from 'PHP' or snap->>'reason' in ('mismatch','needs_reconciliation','wrong_amount')) then raise exception 'Reconcile uncertain payment first';end if;
 insert into commercial_work.refund_exception_assessment(source_key,snapshot,digest,proposer,disposition,evidence_ref) values(p_key,snap,p_digest,actor,p_disposition,btrim(p_evidence)) returning id into saved;
 return saved;
end $$;
create function public.commercial_review_refund_exception(p_id uuid,p_agreed boolean,p_evidence text) returns void language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare actor uuid:=commercial_work.admin(); a commercial_work.refund_exception_assessment; snap jsonb;
begin
 if not commercial_work.allowed(actor,'finance') then raise insufficient_privilege;end if;
 if p_agreed is null or length(btrim(coalesce(p_evidence,''))) not between 1 and 200 then raise exception 'Evidence required';end if;
 select * into strict a from commercial_work.refund_exception_assessment where id=p_id for update;
 if a.proposer=actor then raise exception 'Independent reviewer required';end if;
 select snapshot into snap from commercial_work.refund_exception_source where source_key=a.source_key;
 if p_agreed and (snap is distinct from a.snapshot or not commercial_work.allowed(a.proposer,'payment')) then raise exception 'Evidence or authority changed';end if;
 insert into commercial_work.refund_exception_review values(a.id,actor,p_agreed,btrim(p_evidence),clock_timestamp());
end $$;
create function public.commercial_refund_exception_workspace(p_view text default 'open',p_page integer default 1) returns jsonb language plpgsql stable security definer set search_path='' set timezone='UTC' as $$
declare actor uuid:=commercial_work.admin(); result jsonb;
begin
 if p_view is null or p_view not in ('open','history') or p_page is null or p_page not between 1 and 100000 then raise exception 'Invalid filters';end if;
 with current_source as (select s.*,commercial_work.refund_exception_digest(s.snapshot) digest from commercial_work.refund_exception_source s),
 rows as (
 select s.source_key key,s.occurred_at at,jsonb_build_object('key',s.source_key,'snapshot',s.snapshot,'digest',s.digest,'assessment_id',a.id,'disposition',a.disposition,'proposal_evidence',a.evidence_ref,'review_evidence',v.evidence_ref,'status',case when v.agreed=false then 'assessment_disagreed' when v.agreed and (not coalesce(commercial_work.allowed(a.proposer,'payment'),false) or not coalesce(commercial_work.allowed(v.reviewer,'finance'),false)) then 'authority_changed' when v.agreed and a.disposition='owner_review' then 'ready_for_owner_intake' when v.agreed then 'reconciliation_required' when a.id is not null then 'pending_independent_review' else 'unassessed' end,
 'can_assess',a.id is null and commercial_work.allowed(actor,'payment'),'can_owner',s.snapshot->>'currency'='PHP' and s.snapshot->>'reason' not in ('mismatch','needs_reconciliation','wrong_amount'),'can_review',a.id is not null and v.assessment_id is null and actor<>a.proposer and commercial_work.allowed(actor,'finance')) payload
 from current_source s left join commercial_work.refund_exception_assessment a on a.source_key=s.source_key and a.digest=s.digest left join commercial_work.refund_exception_review v on v.assessment_id=a.id where p_view='open'
 union all
 select a.id::text,a.created_at,jsonb_build_object('key',a.source_key,'snapshot',a.snapshot,'digest',a.digest,'assessment_id',a.id,'disposition',a.disposition,'proposal_evidence',a.evidence_ref,'review_evidence',v.evidence_ref,'reviewed_at',v.reviewed_at,'status',case when s.source_key is null then 'source_no_longer_in_queue' when s.snapshot is distinct from a.snapshot then 'source_changed' when v.agreed=false then 'assessment_disagreed' when v.agreed and (not coalesce(commercial_work.allowed(a.proposer,'payment'),false) or not coalesce(commercial_work.allowed(v.reviewer,'finance'),false)) then 'authority_changed' when v.agreed and a.disposition='owner_review' then 'ready_for_owner_intake' when v.agreed then 'reconciliation_required' else 'pending_independent_review' end,'can_assess',false,'can_review',false)
 from commercial_work.refund_exception_assessment a left join current_source s on s.source_key=a.source_key left join commercial_work.refund_exception_review v on v.assessment_id=a.id where p_view='history'
 ), page_rows as (select * from rows order by at desc,key limit 26 offset ((p_page-1)::bigint*25))
 select jsonb_build_object('summary',jsonb_build_object('open',(select count(*) from current_source),'history',(select count(*) from commercial_work.refund_exception_assessment)),'rows',coalesce((select jsonb_agg(payload order by at desc,key) from page_rows),'[]')) into result;
 return result;
end $$;
revoke all on function public.commercial_assess_refund_exception(text,text,text,text),public.commercial_review_refund_exception(uuid,boolean,text),public.commercial_refund_exception_workspace(text,integer) from public,anon,authenticated,service_role;
grant execute on function public.commercial_assess_refund_exception(text,text,text,text),public.commercial_review_refund_exception(uuid,boolean,text),public.commercial_refund_exception_workspace(text,integer) to authenticated;

-- Slice 13F-A: reviewed exact amount and minimized packet. No authorization,
-- signing, transfer, ledger, entitlement or refund execution is introduced.
-- Narrow first scope: full recorded unapplied/refund-due charge; no prior refund.
create function commercial_work.refund_owner_amount(p_snapshot jsonb)
returns bigint language sql immutable strict set search_path='' as $$
select case when p_snapshot->>'currency'='PHP'
 and p_snapshot->>'recorded_refunded'='0'
 and (p_snapshot->>'reason'='overcharge_refund_due')
 and coalesce(p_snapshot->>'amount','') ~ '^[1-9][0-9]{0,11}$'
 then (p_snapshot->>'amount')::bigint else null end
$$;

-- Bind current staff assignment, confirmed identity and exact delegation.
create function commercial_work.refund_owner_authority(p_actor uuid,p_scope text)
returns jsonb language sql stable set search_path='' set timezone='UTC' as $$
select jsonb_build_object('digest',commercial_work.refund_exception_digest(
 jsonb_build_object('staff_assignment',s.created_at,'delegation',to_jsonb(d),
 'email_digest',encode(sha256(convert_to(lower(btrim(u.email)),'UTF8')),'hex'))),
 'email_digest',encode(sha256(convert_to(lower(btrim(u.email)),'UTF8')),'hex'),
 'valid_until',d.valid_until)
from commercial_work.delegation d
join public.staff_roles s on s.user_id=d.user_id and s.role='dept_admin'
join auth.users u on u.id=d.user_id
where d.user_id=p_actor and d.scope=p_scope
 and u.email_confirmed_at is not null and nullif(btrim(u.email),'') is not null
 and commercial_work.allowed(p_actor,p_scope)
$$;

create table commercial_work.refund_owner_proposal(
 id uuid primary key default gen_random_uuid(),
 assessment_id uuid not null references commercial_work.refund_exception_assessment(id),
 amount bigint not null check(amount between 1 and 999999999999),
 proposer_authority jsonb not null, reviewer_authority jsonb not null,
 evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 200),
 created_at timestamptz not null, expires_at timestamptz not null,
 check(expires_at>created_at)
);
create index refund_owner_proposal_assessment on commercial_work.refund_owner_proposal(assessment_id,created_at desc);
create table commercial_work.refund_owner_review(
 proposal_id uuid primary key references commercial_work.refund_owner_proposal(id),
 reviewer uuid not null,
 approved boolean not null,
 evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 200),
 recorded_at timestamptz not null
);
alter table commercial_work.refund_owner_proposal enable row level security;
alter table commercial_work.refund_owner_review enable row level security;
revoke all on commercial_work.refund_owner_proposal,commercial_work.refund_owner_review from public,anon,authenticated,service_role;

-- Return null for stale evidence, missing authority, changed grants or noneligible amounts.
create function commercial_work.refund_owner_current(p_id uuid)
returns boolean language sql stable set search_path='' set timezone='UTC' as $$
select coalesce((
 select a.disposition='owner_review' and v.agreed and a.proposer<>v.reviewer
 and p.expires_at>now() and s.snapshot=a.snapshot
 and commercial_work.refund_exception_digest(s.snapshot)=a.digest
 and commercial_work.refund_owner_amount(s.snapshot)=p.amount
 and commercial_work.refund_owner_authority(a.proposer,'payment')=p.proposer_authority
 and commercial_work.refund_owner_authority(v.reviewer,'finance')=p.reviewer_authority
 and p.proposer_authority->>'email_digest'<>p.reviewer_authority->>'email_digest'
 from commercial_work.refund_owner_proposal p
 join commercial_work.refund_exception_assessment a on a.id=p.assessment_id
 join commercial_work.refund_exception_review v on v.assessment_id=a.id
 join commercial_work.refund_exception_source s on s.source_key=a.source_key
 where p.id=p_id
),false)
$$;

create function public.commercial_propose_owner_refund(p_assessment uuid,p_amount bigint,p_evidence text)
returns uuid language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare actor uuid:=commercial_work.admin(); a commercial_work.refund_exception_assessment;
 v commercial_work.refund_exception_review; snap jsonb; pa jsonb; ra jsonb;
 stamp timestamptz:=clock_timestamp(); deadline timestamptz; result_id uuid;
begin
 if p_amount is null or p_amount<=0 or length(btrim(coalesce(p_evidence,''))) not between 1 and 200 then
   raise exception 'Exact amount and evidence required';end if;
 select * into strict a from commercial_work.refund_exception_assessment where id=p_assessment for update;
 select * into strict v from commercial_work.refund_exception_review where assessment_id=a.id;
 if actor<>a.proposer or not commercial_work.allowed(actor,'payment') then raise insufficient_privilege;end if;
 if a.disposition<>'owner_review' or not v.agreed or a.proposer=v.reviewer then raise exception 'Independent Owner intake assessment required';end if;
 select snapshot into strict snap from commercial_work.refund_exception_source where source_key=a.source_key;
 if snap is distinct from a.snapshot or commercial_work.refund_exception_digest(snap) is distinct from a.digest
 or commercial_work.refund_owner_amount(snap) is distinct from p_amount then raise exception 'Current eligible exact amount required';end if;
 pa:=commercial_work.refund_owner_authority(a.proposer,'payment');
 ra:=commercial_work.refund_owner_authority(v.reviewer,'finance');
 if pa is null or ra is null or pa->>'email_digest'=ra->>'email_digest' then raise exception 'Independent current authority required';end if;
 deadline:=least(stamp+interval '24 hours',(pa->>'valid_until')::timestamptz,(ra->>'valid_until')::timestamptz);
 if deadline<=stamp+interval '5 minutes' then raise exception 'Insufficient remaining authority';end if;
 if exists(select 1 from commercial_work.refund_owner_proposal p
 left join commercial_work.refund_owner_review r on r.proposal_id=p.id
 where p.assessment_id=a.id and p.expires_at>stamp and r.approved is distinct from false)
 then raise exception 'Unresolved exact proposal exists';end if;
 insert into commercial_work.refund_owner_proposal(assessment_id,amount,proposer_authority,reviewer_authority,evidence_ref,created_at,expires_at)
 values(a.id,p_amount,pa,ra,btrim(p_evidence),stamp,deadline) returning id into result_id;
 return result_id;
end $$;

create function public.commercial_review_owner_refund(p_proposal uuid,p_approved boolean,p_evidence text)
returns void language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare actor uuid:=commercial_work.admin(); p commercial_work.refund_owner_proposal;
 a commercial_work.refund_exception_assessment; v commercial_work.refund_exception_review;
begin
 if p_approved is null or length(btrim(coalesce(p_evidence,''))) not between 1 and 200 then raise exception 'Exact review evidence required';end if;
 select * into strict p from commercial_work.refund_owner_proposal where id=p_proposal for update;
 select * into strict a from commercial_work.refund_exception_assessment where id=p.assessment_id;
 select * into strict v from commercial_work.refund_exception_review where assessment_id=a.id;
 if actor<>v.reviewer or actor=a.proposer or not commercial_work.allowed(actor,'finance') then raise insufficient_privilege;end if;
 if not commercial_work.refund_owner_current(p.id) then raise exception 'Source, authority or validity changed';end if;
 insert into commercial_work.refund_owner_review values(p.id,actor,p_approved,btrim(p_evidence),clock_timestamp());
end $$;

-- Private packet constructor for the subsequent authenticated signed transport.
-- Neither raw customer/charge/order identifiers nor free-text evidence leave the department.
-- Hashes bind local evidence; they are NOT proof of independent external confirmation.
create function commercial_work.refund_owner_packet(p_id uuid)
returns jsonb language sql stable set search_path='' set timezone='UTC' as $$
select case when commercial_work.refund_owner_current(p.id) and r.approved and r.reviewer=v.reviewer
 then jsonb_build_object('version',1,'department','merch','id',p.id,
 'assessment_id',a.id,'source_digest',a.digest,
 'reason',a.snapshot->>'reason','currency','PHP','amount_centavos',p.amount::text,
 'requester',p.proposer_authority->>'email_digest','reviewer',p.reviewer_authority->>'email_digest',
 'proposal_evidence_digest',commercial_work.refund_exception_digest(jsonb_build_array(p.evidence_ref)),
 'review_evidence_digest',commercial_work.refund_exception_digest(jsonb_build_array(r.evidence_ref)),
 'reviewed_at',r.recorded_at,'expires_at',p.expires_at)
 else null end
from commercial_work.refund_owner_proposal p
join commercial_work.refund_exception_assessment a on a.id=p.assessment_id
join commercial_work.refund_exception_review v on v.assessment_id=a.id
join commercial_work.refund_owner_review r on r.proposal_id=p.id
where p.id=p_id
$$;

-- Local admin view; no claim of HQ delivery or authorization.
create function public.commercial_owner_refund_proposals(p_assessment uuid)
returns jsonb language plpgsql stable security definer set search_path='' set timezone='UTC' as $$
declare actor uuid:=commercial_work.admin(); a commercial_work.refund_exception_assessment;
 v commercial_work.refund_exception_review; snap jsonb;
begin
 select * into strict a from commercial_work.refund_exception_assessment where id=p_assessment;
 select * into v from commercial_work.refund_exception_review where assessment_id=a.id;
 select snapshot into snap from commercial_work.refund_exception_source where source_key=a.source_key;
 return jsonb_build_object('eligible_amount',case when a.disposition='owner_review' and v.agreed
 and a.proposer<>v.reviewer and snap=a.snapshot
 and commercial_work.allowed(a.proposer,'payment') and commercial_work.allowed(v.reviewer,'finance')
 then commercial_work.refund_owner_amount(snap)::text else null end,
 'can_propose',actor=a.proposer and commercial_work.allowed(actor,'payment'),
 'proposals',(select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'amount',p.amount::text,
 'created_at',p.created_at,'expires_at',p.expires_at,'evidence_ref',p.evidence_ref,
 'review_evidence',r.evidence_ref,'reviewed_at',r.recorded_at,
 'status',case when r.approved=false then 'declined' when not commercial_work.refund_owner_current(p.id) then 'stale'
 when r.approved then 'ready_for_signed_intake' else 'awaiting_exact_review' end,
 'can_review',r.proposal_id is null and actor=v.reviewer and commercial_work.refund_owner_current(p.id)) order by p.created_at desc,p.id),'[]'::jsonb)
 from (select * from commercial_work.refund_owner_proposal where assessment_id=a.id order by created_at desc,id limit 50) p
 left join commercial_work.refund_owner_review r on r.proposal_id=p.id));
end $$;
revoke all on function commercial_work.refund_owner_amount(jsonb),commercial_work.refund_owner_authority(uuid,text),commercial_work.refund_owner_current(uuid),commercial_work.refund_owner_packet(uuid) from public,anon,authenticated,service_role;
revoke all on function public.commercial_propose_owner_refund(uuid,bigint,text),public.commercial_review_owner_refund(uuid,boolean,text),public.commercial_owner_refund_proposals(uuid) from public,anon,authenticated,service_role;
grant execute on function public.commercial_propose_owner_refund(uuid,bigint,text),public.commercial_review_owner_refund(uuid,boolean,text),public.commercial_owner_refund_proposals(uuid) to authenticated;

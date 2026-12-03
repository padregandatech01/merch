-- Trusted operator relay of exact HQ feasibility decisions. No spend authorization.
create schema if not exists department_cases;
revoke all on schema department_cases from public,anon,authenticated,service_role;
create or replace function department_cases.require_admin() returns void language plpgsql stable security invoker set search_path='' as $$
begin
 if not exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=auth.uid() and s.role='dept_admin' and u.email_confirmed_at is not null) then raise insufficient_privilege; end if;
end $$;
create table department_cases.incoming(
 hq_case uuid primary key, source_case uuid not null, revision integer not null check(revision>0),
 path text not null check(path='anime_to_merch'), subject_ref text not null check(length(btrim(subject_ref)) between 1 and 160),
 decided_at timestamptz not null, decision_reason text not null check(length(btrim(decision_reason)) between 1 and 240),
 product_category text check(length(btrim(product_category)) between 1 and 80),
 decision_digest text not null check(decision_digest ~ '^[a-f0-9]{64}$'),
 received_at timestamptz not null default statement_timestamp(), unique(path,source_case,revision)
);
create table department_cases.receipts(
 hq_case uuid primary key references department_cases.incoming,
 actor uuid not null, acknowledged_at timestamptz not null default statement_timestamp()
);
create table department_cases.results(
 hq_case uuid primary key references department_cases.receipts,
 actor uuid not null, conclusion text not null check(conclusion in ('feasible','not_feasible','needs_information')),
 findings text not null check(length(btrim(findings)) between 1 and 1000), recorded_at timestamptz not null default statement_timestamp()
);
alter table department_cases.incoming enable row level security;
alter table department_cases.receipts enable row level security;
alter table department_cases.results enable row level security;
revoke all on all tables in schema department_cases from public,anon,authenticated,service_role;
-- The database operator must obtain this exact packet from HQ's trusted export and verify current decision.
create function department_cases.import_investigation(p jsonb) returns uuid
language plpgsql security invoker set search_path='' as $$
declare id uuid:=(p->>'hq_case')::uuid; fp text:=encode(sha256(convert_to(p::text,'UTF8')),'hex');
begin
 if jsonb_typeof(p) is distinct from 'object' or not(p ?& array['hq_case','source_case','revision','path','subject_ref','decided_at','decision_reason','product_category','outcome']) or p-array['hq_case','source_case','revision','path','subject_ref','decided_at','decision_reason','product_category','outcome']<>'{}'::jsonb
 or p->>'outcome' is distinct from 'investigate' or p->>'path' is distinct from 'anime_to_merch' or (p->>'decided_at')::timestamptz>now() then raise exception 'Invalid investigation packet'; end if;
 insert into department_cases.incoming(hq_case,source_case,revision,path,subject_ref,decided_at,decision_reason,product_category,decision_digest)
 values(id,(p->>'source_case')::uuid,(p->>'revision')::integer,p->>'path',p->>'subject_ref',(p->>'decided_at')::timestamptz,p->>'decision_reason',p->>'product_category',fp) on conflict(hq_case) do nothing;
 if not exists(select 1 from department_cases.incoming i where i.hq_case=id and i.decision_digest=fp) then raise exception 'Conflicting decision'; end if;
 return id;
end $$;
create function public.department_incoming_cases() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 perform department_cases.require_admin();
 return (select coalesce(jsonb_agg(jsonb_build_object('id',i.hq_case,'subject',i.subject_ref,'revision',i.revision,'category',i.product_category,'reason',i.decision_reason,'decided_at',i.decided_at,'received_at',i.received_at,'acknowledged_at',a.acknowledged_at,'conclusion',r.conclusion,'findings',r.findings,'recorded_at',r.recorded_at) order by i.received_at desc),'[]'::jsonb)
 from (select * from department_cases.incoming i where not exists(select 1 from department_cases.incoming newer where newer.path=i.path and newer.source_case=i.source_case and newer.revision>i.revision) order by received_at desc limit 100) i left join department_cases.receipts a using(hq_case) left join department_cases.results r using(hq_case));
end $$;
create function public.department_ack_case(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 perform department_cases.require_admin();
 lock table department_cases.incoming in share mode;
 if not exists(select 1 from department_cases.incoming i where i.hq_case=p_id and not exists(select 1 from department_cases.incoming n where n.path=i.path and n.source_case=i.source_case and n.revision>i.revision)) then raise exception 'Unavailable investigation'; end if;
 insert into department_cases.receipts(hq_case,actor) values(p_id,auth.uid()) on conflict(hq_case) do nothing;
end $$;
create function public.department_record_case_result(p_id uuid,p_conclusion text,p_findings text) returns void language plpgsql security definer set search_path='' as $$
begin
 perform department_cases.require_admin();
 lock table department_cases.incoming in share mode;
 if not exists(select 1 from department_cases.incoming i join department_cases.receipts a using(hq_case) where i.hq_case=p_id and not exists(select 1 from department_cases.incoming n where n.path=i.path and n.source_case=i.source_case and n.revision>i.revision)) then raise exception 'Acknowledgment required'; end if;
 insert into department_cases.results(hq_case,actor,conclusion,findings) values(p_id,auth.uid(),p_conclusion,btrim(p_findings)) on conflict(hq_case) do nothing;
 if not exists(select 1 from department_cases.results r where r.hq_case=p_id and r.conclusion=p_conclusion and r.findings=btrim(p_findings) and r.actor=auth.uid()) then raise exception 'Result already recorded'; end if;
end $$;
create function department_cases.export_receipt(p_id uuid) returns jsonb language sql stable security invoker set search_path='' as $$
 select jsonb_build_object('hq_case',i.hq_case,'decision_digest',i.decision_digest,'acknowledged_at',a.acknowledged_at,'conclusion',r.conclusion,'findings',r.findings,'recorded_at',r.recorded_at) from department_cases.incoming i join department_cases.receipts a using(hq_case) left join department_cases.results r using(hq_case) where i.hq_case=p_id
$$;
revoke all on all functions in schema department_cases from public,anon,authenticated,service_role;
revoke all on function public.department_incoming_cases(),public.department_ack_case(uuid),public.department_record_case_result(uuid,text,text) from public,anon,authenticated,service_role;
grant execute on function public.department_incoming_cases(),public.department_ack_case(uuid),public.department_record_case_result(uuid,text,text) to authenticated;

-- Explicit, independently evidenced investigation-to-brief provenance; no spending or approval authority.
create table department_cases.execution_binding (
 brief_approval_id uuid primary key references supply_work.brief_approvals(id),
 hq_case uuid not null references department_cases.incoming(hq_case),
 findings_digest text not null check(length(findings_digest)=64),
 review_ref text not null check(length(btrim(review_ref)) between 1 and 300),
 recorded_at timestamptz not null default statement_timestamp()
);
create index execution_binding_case_idx on department_cases.execution_binding(hq_case);
alter table department_cases.execution_binding enable row level security;
revoke all on department_cases.execution_binding from public,anon,authenticated,service_role;

-- Trusted operator records independent authorization evidence, not a browser action.
create function department_cases.bind_execution(p_case uuid,p_brief uuid,p_review text)
returns void language plpgsql security invoker set search_path='' as $$
declare digest text;
begin
 if length(btrim(coalesce(p_review,''))) not between 1 and 300 then raise exception 'Independent binding evidence required'; end if;
 select f.digest into strict digest
 from department_cases.incoming i
 join department_cases.results r using(hq_case)
 join department_cases.findings_release f using(hq_case)
 join department_cases.findings_confirmation c using(hq_case)
 where i.hq_case=p_case and r.conclusion='feasible' and c.digest=f.digest
 and f.revoked_at is null and f.valid_until>statement_timestamp()
 and department_cases.active_investigation(i.hq_case)
 and not exists(select 1 from department_cases.incoming n where n.path=i.path and n.source_case=i.source_case and n.revision>i.revision)
 for share of i,r,f,c;
 perform 1 from supply_work.brief_approvals b where b.id=p_brief and b.revoked_at is null and b.starts_at<=statement_timestamp() and b.expires_at>statement_timestamp() for share;
 if not found then raise exception 'Current independently approved brief required'; end if;
 insert into department_cases.execution_binding(brief_approval_id,hq_case,findings_digest,review_ref)
 values(p_brief,p_case,digest,btrim(p_review));
end $$;
revoke all on function department_cases.bind_execution(uuid,uuid,text) from public,anon,authenticated,service_role;

-- Only confirmed department administrators may read local commercial evidence.
create function public.department_execution_progress(p_case uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 perform commercial_work.admin();
 if not exists(select 1 from department_cases.incoming i where i.hq_case=p_case) then return null; end if;
 return (select coalesce(jsonb_agg(jsonb_build_object(
 'brief_id',b.id,'title',b.title,'revision',b.revision,'linked_at',e.recorded_at,
 'current_brief',b.revoked_at is null and b.starts_at<=now() and b.expires_at>now(),
 'current_findings',exists(select 1 from department_cases.findings_release f join department_cases.findings_confirmation c using(hq_case) where f.hq_case=e.hq_case and f.digest=e.findings_digest and c.digest=f.digest and f.revoked_at is null and f.valid_until>now()) and department_cases.active_investigation(e.hq_case) and not exists(select 1 from department_cases.incoming i join department_cases.incoming n on n.path=i.path and n.source_case=i.source_case and n.revision>i.revision where i.hq_case=e.hq_case),
 'invitations',(select count(*) from supply_work.invitations v where v.brief_approval_id=b.id),
 'requests',(select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'title',rev.title,'revision',r.revision,'stage',r.stage,
 'contract_recorded_at',c.recorded_at,'completed_at',done.recorded_at,
 'quantity',r.quantity,'accepted_units',(select coalesce(sum(a.accepted_units),0)::text from commercial_work.delivery d join commercial_work.acceptance a on a.delivery_id=d.id where d.request_id=r.id),
 'contract_amount_centavos',case when c.request_id is not null then r.amount::text end,
 'reconciled_centavos',(select coalesce(sum(p.amount),0)::text from commercial_work.delivery d join commercial_work.payment p on p.delivery_id=d.id where d.request_id=r.id)
 ) order by r.requested_at,r.id),'[]'::jsonb)
 from commercial_work.request r join supply_work.items i on i.id=r.item_id join supply_work.invitations v on v.id=i.invitation_id join supply_work.revisions rev on rev.item_id=r.item_id and rev.revision=r.revision
 left join commercial_work.contract c on c.request_id=r.id left join commercial_work.completion done on done.request_id=r.id where v.brief_approval_id=b.id)
 ) order by e.recorded_at,b.id),'[]'::jsonb) from department_cases.execution_binding e join supply_work.brief_approvals b on b.id=e.brief_approval_id where e.hq_case=p_case);
end $$;
revoke all on function public.department_execution_progress(uuid) from public,anon,authenticated,service_role;
grant execute on function public.department_execution_progress(uuid) to authenticated;

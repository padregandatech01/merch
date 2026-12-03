-- Explicit named disclosure reviewers, separate from finance and business authority.
create schema disclosure_review;
revoke all on schema disclosure_review from public,anon,authenticated,service_role;
create table disclosure_review.delegation(user_id uuid not null references auth.users(id),scope text not null check(scope in ('findings')),authority_ref text not null check(length(btrim(authority_ref)) between 1 and 200),valid_from timestamptz not null,valid_until timestamptz not null,revoked_at timestamptz,primary key(user_id,scope),check(valid_until>valid_from));
create table disclosure_review.audit(id uuid primary key default gen_random_uuid(),scope text not null,case_id uuid not null,actor uuid not null,action text not null check(action in ('approve','withdraw')),review_ref text not null,recorded_at timestamptz not null default statement_timestamp());
alter table disclosure_review.delegation enable row level security;
alter table disclosure_review.audit enable row level security;
revoke all on all tables in schema disclosure_review from public,anon,authenticated,service_role;
create function disclosure_review.allowed(p_scope text) returns boolean language sql stable security invoker set search_path='' as $$
select exists(select 1 from disclosure_review.delegation d join public.staff_roles s on s.user_id=d.user_id and s.role='dept_admin' join auth.users u on u.id=d.user_id where d.user_id=auth.uid() and d.scope=p_scope and u.email_confirmed_at is not null and d.revoked_at is null and d.valid_from<=now() and d.valid_until>now())
$$;
create function public.disclosure_review_queue() returns jsonb language plpgsql stable security definer set search_path='' set timezone='UTC' as $$
begin
 if not (disclosure_review.allowed('findings')) then raise insufficient_privilege;end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('kind',x.kind,'id',x.id,'subject',x.subject,'body',x.body,'digest',encode(sha256(convert_to(x.body::text,'UTF8')),'hex'),'approved_at',x.approved_at,'valid_until',x.valid_until,'revoked_at',x.revoked_at,'can_approve',x.author<>auth.uid() and x.ready and x.approved_at is null,'can_withdraw',x.author<>auth.uid() and x.approved_at is not null and x.revoked_at is null) order by x.approved_at nulls first,x.id),'[]'::jsonb)
 from (select * from (select 'findings'::text as kind,x.hq_case as id,x.subject_ref as subject,department_cases.export_receipt(x.hq_case) as body,f.actor as author,coalesce(department_cases.export_receipt(x.hq_case) is not null,false) as ready,a.approved_at,a.valid_until,a.revoked_at from department_cases.incoming x join department_cases.results f on f.hq_case=x.hq_case left join department_cases.findings_release a on a.hq_case=x.hq_case where disclosure_review.allowed('findings') and (true)) candidates order by approved_at nulls first,id limit 100) x);
end $$;
create function public.disclosure_review_action(p_kind text,p_id uuid,p_action text,p_digest text,p_review text,p_until timestamptz,p_approved_at timestamptz) returns void language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare actor uuid:=auth.uid();origin uuid;packet jsonb;ready boolean;
begin
 if not disclosure_review.allowed(p_kind) then raise insufficient_privilege;end if;
 if p_id is null or p_action is null or p_action not in ('approve','withdraw') or length(btrim(coalesce(p_review,''))) not between 1 and 300 or (p_action='approve' and (p_until is null or p_until<=now() or p_until>now()+interval '7 days')) then raise exception 'Invalid review';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_kind||p_id::text,3917));
 if p_kind='findings' then
 select f.actor,department_cases.export_receipt(x.hq_case),coalesce(department_cases.export_receipt(x.hq_case) is not null,false) into origin,packet,ready from department_cases.incoming x join department_cases.results f on f.hq_case=x.hq_case where x.hq_case=p_id and (true);
 if not found or origin=actor then raise insufficient_privilege;end if;
 if p_action='approve' then
 if not ready or packet is null or p_digest is distinct from encode(sha256(convert_to(packet::text,'UTF8')),'hex') then raise exception 'Current evidence required';end if;
 perform department_cases.approve_findings(p_id,actor::text,btrim(p_review),p_until);
 else
 update department_cases.findings_release set revoked_at=statement_timestamp() where hq_case=p_id and revoked_at is null and approved_at=p_approved_at;
 if not found then raise exception 'Release changed';end if;
 end if;
 end if;
 insert into disclosure_review.audit(scope,case_id,actor,action,review_ref) values(p_kind,p_id,actor,p_action,btrim(p_review));
end $$;
revoke all on all functions in schema disclosure_review from public,anon,authenticated,service_role;
revoke all on function public.disclosure_review_queue(),public.disclosure_review_action(text,uuid,text,text,text,timestamptz,timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.disclosure_review_queue(),public.disclosure_review_action(text,uuid,text,text,text,timestamptz,timestamptz) to authenticated;

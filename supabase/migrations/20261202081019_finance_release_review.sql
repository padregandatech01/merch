-- A department admin needs a current, independently assigned finance release mandate.
create table department_transport.finance_steward (
  user_id uuid primary key references auth.users(id) on delete cascade,
  mandate_ref text not null check(btrim(mandate_ref) <> ''),
  valid_from timestamptz not null, valid_until timestamptz not null check(valid_until>valid_from),
  revoked_at timestamptz
);
alter table department_transport.finance_steward enable row level security;
revoke all on department_transport.finance_steward from public,anon,authenticated,service_role;
alter table department_transport.finance_release add column approved_by uuid, add column withdrawn_by uuid;

create function department_transport.require_finance_steward() returns uuid
language plpgsql security invoker set search_path='' as $$
declare actor uuid;
begin
  select s.user_id into actor from department_transport.finance_steward s
    join public.staff_roles r on r.user_id=s.user_id and r.role='dept_admin'
    join auth.users u on u.id=s.user_id and u.email_confirmed_at is not null
    where s.user_id=(select auth.uid()) and s.revoked_at is null
      and s.valid_from<=statement_timestamp() and s.valid_until>statement_timestamp()
    for share of s,r,u;
  if actor is null then raise insufficient_privilege; end if;
  return actor;
end $$;

create function public.finance_release_review(p_month date) returns jsonb
language plpgsql security definer set search_path='' as $$
declare previous department_transport.finance_release;
        candidate jsonb; cutoff timestamptz:=statement_timestamp(); revision integer;
begin
  perform department_transport.require_finance_steward();
  if p_month is null or extract(day from p_month)<>1 then raise exception 'Select a reporting month'; end if;
  select * into previous from department_transport.finance_release where month=p_month order by finance_release.revision desc limit 1;
  revision:=coalesce(previous.revision,0)+1;
  candidate:=department_transport.finance_month_candidate(p_month,revision,cutoff);
  return jsonb_build_object('packet',candidate,'digest',encode(sha256(convert_to(candidate::text,'UTF8')),'hex'),
    'latest',case when previous.revision is not null then jsonb_build_object(
      'revision',previous.revision,'digest',previous.digest,'expires_at',previous.expires_at,
      'state',case when previous.revoked_at is not null then 'Withdrawn' when previous.expires_at<=cutoff then 'Expired'
        when previous.approved_from>cutoff then 'Scheduled'
        when department_transport.approved_finance_month(p_month,previous.revision,previous.digest) is null then 'Source changed'
        else 'Approved' end) end);
end $$;

create function public.finance_release_decision(p_action text,p_month date,p_revision integer,p_digest text,p_through timestamptz,
  p_reconciliation text,p_disclosure text,p_expires timestamptz) returns text
language plpgsql security definer set search_path='' as $$
declare actor uuid; prev department_transport.finance_release; packet jsonb;
begin
  actor:=department_transport.require_finance_steward();
  if p_month is null or extract(day from p_month)<>1 or coalesce(p_revision,0)<1 or coalesce(p_digest,'') !~ '^[a-f0-9]{64}$'
    then raise exception 'Invalid release selection'; end if;
  perform pg_advisory_xact_lock(139521,p_month-date '2000-01-01');
  select * into prev from department_transport.finance_release where month=p_month order by finance_release.revision desc limit 1 for update;
  if p_action='withdraw' then
    if prev.revision is distinct from p_revision or prev.digest is distinct from p_digest then return 'changed'; end if;
    update department_transport.finance_release set revoked_at=statement_timestamp(),withdrawn_by=actor
      where month=p_month and revision=p_revision and revoked_at is null;
    return 'withdrawn';
  end if;
  if p_action is distinct from 'approve' or p_expires is null or p_expires<=statement_timestamp()
    or length(btrim(coalesce(p_reconciliation,''))) not between 1 and 300
    or length(btrim(coalesce(p_disclosure,''))) not between 1 and 300 then raise exception 'Invalid review evidence or expiry'; end if;
  packet:=department_transport.finance_month_candidate(p_month,p_revision,p_through);
  if packet is null or encode(sha256(convert_to(packet::text,'UTF8')),'hex')<>p_digest then return 'changed'; end if;
  if prev.revision=p_revision and prev.digest=p_digest and prev.approved_by=actor and prev.expires_at=p_expires
    and prev.reconciliation_ref=btrim(p_reconciliation) and prev.disclosure_ref=btrim(p_disclosure) and prev.revoked_at is null then return 'approved'; end if;
  if p_revision<>coalesce(prev.revision,0)+1 then return 'changed'; end if;
  insert into department_transport.finance_release(month,revision,through_time,digest,reconciliation_ref,disclosure_ref,
    approved_from,expires_at,approved_by)
  values(p_month,p_revision,p_through,p_digest,btrim(p_reconciliation),btrim(p_disclosure),statement_timestamp(),p_expires,actor);
  return 'approved';
end $$;

revoke all on function department_transport.require_finance_steward(),public.finance_release_review(date),
 public.finance_release_decision(text,date,integer,text,timestamptz,text,text,timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.finance_release_review(date),
 public.finance_release_decision(text,date,integer,text,timestamptz,text,text,timestamptz) to authenticated;

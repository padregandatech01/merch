-- Owner-approved briefs and the named staff delegation are private evidence.
create table supply_work.brief_approvals (
  id uuid primary key default gen_random_uuid(),
  staff_id uuid not null references auth.users(id),
  brief_id text not null check (length(btrim(brief_id)) between 1 and 160),
  revision integer not null check (revision>0),
  title text not null check (length(btrim(title)) between 2 and 160),
  scope text not null check (length(btrim(scope)) between 5 and 3000),
  approval_ref text not null check (btrim(approval_ref)<>''),
  authority_ref text not null check (btrim(authority_ref)<>''),
  rights_ref text not null check (btrim(rights_ref)<>''),
  starts_at timestamptz not null,
  expires_at timestamptz not null check (expires_at>starts_at),
  revoked_at timestamptz,
  unique (brief_id,revision)
);
alter table supply_work.brief_approvals enable row level security;
revoke all on supply_work.brief_approvals from public,anon,authenticated,service_role;
alter table supply_work.invitations add column brief_approval_id uuid references supply_work.brief_approvals(id);

create function supply_work.brief_revoke_children()
returns trigger language plpgsql set search_path='' as $$
begin
  if new.revoked_at is not null and old.revoked_at is null then
    update supply_work.invitations set revoked_at=new.revoked_at
      where brief_approval_id=new.id and revoked_at is null;
  end if;
  return new;
end $$;
create trigger revoke_approved_brief after update of revoked_at on supply_work.brief_approvals
for each row execute function supply_work.brief_revoke_children();

create function public.department_brief_assignments(p_staff uuid)
returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object(
    'briefs', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.expires_at,x.id) from (
        select b.id,b.title,b.revision,b.scope,b.starts_at,b.expires_at,
          (select count(*) from supply_work.invitations i where i.brief_approval_id=b.id and i.revoked_at is null) assigned
        from supply_work.brief_approvals b
        where b.staff_id=p_staff and b.revoked_at is null and b.expires_at>now()
        order by b.expires_at,b.id limit 50
      ) x
    ),'[]'),
    'suppliers', coalesce((
      select jsonb_agg(to_jsonb(x) order by x.name,x.id) from (
        select q.id,s.legal_name as name
        from supply_work.qualifications q
        join public.supplier_applications s on s.id=q.application_id and s.user_id=q.owner_id
        where q.supplier_role='manufacturer' and q.revoked_at is null and q.owner_id<>p_staff
          and s.status='verified' and s.updated_at=q.application_revision
          and supply_work.active_role(q.owner_id)=q.supplier_role
        order by s.legal_name,q.id limit 100
      ) x
    ),'[]')
  ) where exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id
    where s.user_id=p_staff and s.role='dept_admin' and u.email_confirmed_at is not null)
$$;

create function public.department_assign_approved_brief(p_staff uuid,p_approval uuid,p_qualification uuid)
returns text language plpgsql security definer set search_path='' as $$
declare b supply_work.brief_approvals; q supply_work.qualifications; inviter supply_work.invitations;
begin
  if not exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id
    where s.user_id=p_staff and s.role='dept_admin' and u.email_confirmed_at is not null for share of s) then
    return 'denied'; end if;
  select * into b from supply_work.brief_approvals
    where id=p_approval and staff_id=p_staff and revoked_at is null and expires_at>now() for share;
  if not found then return 'unavailable'; end if;
  select * into q from supply_work.qualifications
    where id=p_qualification and supplier_role='manufacturer' and revoked_at is null and owner_id<>p_staff for share;
  if not found then return 'qualification'; end if;
  if not exists(select 1 from public.supplier_applications a
    where a.id=q.application_id and a.user_id=q.owner_id and a.status='verified'
      and a.updated_at=q.application_revision for share)
    or supply_work.active_role(q.owner_id) is distinct from q.supplier_role then return 'qualification'; end if;

  insert into supply_work.invitations (qualification_id,brief_id,brief_revision,brief_title,scope_summary,
    brief_approval_ref,authority_ref,rights_ref,starts_at,expires_at,brief_approval_id)
  values(q.id,b.brief_id,b.revision,b.title,b.scope,b.approval_ref,b.authority_ref,b.rights_ref,b.starts_at,b.expires_at,b.id)
  on conflict (qualification_id,brief_id,brief_revision) do nothing
  returning * into inviter;
  if found then return 'assigned'; end if;
  select * into inviter from supply_work.invitations
    where qualification_id=q.id and brief_id=b.brief_id and brief_revision=b.revision;
  return case when inviter.brief_approval_id=b.id and inviter.revoked_at is null then 'assigned' else 'unavailable' end;
end $$;
revoke all on function public.department_brief_assignments(uuid),
  public.department_assign_approved_brief(uuid,uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.department_brief_assignments(uuid),
  public.department_assign_approved_brief(uuid,uuid,uuid) to service_role;

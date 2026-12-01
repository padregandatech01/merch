-- Keep the customer identity and entitlement keys. A supplier relationship records
-- a requested local role, and only a verified application activates supply work.
create function public.begin_customer_supplier_application(p_actor uuid,p_kind text)
returns text language plpgsql security definer set search_path='' as $$
declare
  person_email text;
  existing public.supplier_relationships;
begin
  if p_kind is null or p_kind not in ('wholesaler','manufacturer') then return 'invalid'; end if;
  select u.email into person_email from public.portal_accounts a join auth.users u on u.id=a.user_id
    where a.user_id=p_actor and a.account_type='buyer' and a.status='active'
      and u.email_confirmed_at is not null
      and not exists(select 1 from public.staff_roles s where s.user_id=p_actor)
    for update of a;
  if person_email is null then return 'denied'; end if;
  insert into public.supplier_relationships(user_id,supplier_type,invited_email,status,completed_at)
    values(p_actor,p_kind,person_email,'completed',statement_timestamp())
    on conflict(user_id) do nothing;
  select * into existing from public.supplier_relationships where user_id=p_actor;
  return case when existing.supplier_type=p_kind and existing.status='completed' then 'ready' else 'existing' end;
end $$;
revoke all on function public.begin_customer_supplier_application(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.begin_customer_supplier_application(uuid,text) to service_role;

alter policy "supplier can apply once" on public.supplier_applications
with check (
 user_id=(select auth.uid()) and status='pending' and affirmed
 and exists(select 1 from public.portal_accounts a where a.user_id=(select auth.uid())
    and a.status='active' and (a.account_type in ('wholesaler','manufacturer') or (a.account_type='buyer' and exists (
      select 1 from public.supplier_relationships r where r.user_id=a.user_id and r.status='completed'
        and r.supplier_type in ('wholesaler','manufacturer')))))
 and not exists(select 1 from public.supplier_relationships r where r.user_id=(select auth.uid())
    and r.status <> 'completed')
);

create or replace function supply_work.active_role(p_actor uuid) returns text
language sql stable security invoker set search_path='' as $$
  select case
    when a.account_type in ('wholesaler','manufacturer') and ((rel.supplier_type=a.account_type and rel.status='completed'))
      then a.account_type
    when a.account_type='buyer' and rel.status='completed' and rel.supplier_type in ('wholesaler','manufacturer')
      and exists(select 1 from public.supplier_applications s where s.user_id=a.user_id and s.status='verified')
      then rel.supplier_type end
  from public.portal_accounts a
  left join public.supplier_relationships rel on rel.user_id=a.user_id
  where a.user_id=p_actor and a.status='active'
    and not exists(select 1 from public.staff_roles s where s.user_id=p_actor)
$$;

create or replace function public.supplier_work_review_list(p_staff uuid, p_item uuid, p_version integer, p_page integer) returns jsonb
language plpgsql stable security invoker set search_path = ''
as $$
begin
  if not exists (select 1 from public.staff_roles where user_id = p_staff and role = 'dept_admin')
    or p_page is null or p_page not between 1 and 100000 then return null; end if;
  return jsonb_build_object(
    'submissions', coalesce((select jsonb_agg(to_jsonb(x) order by x.recorded_at desc, x.id, x.revision desc) from (
      select i.id, i.supplier_role, a.display_name, r.title, r.revision, r.recorded_at
      from supply_work.revisions r join supply_work.items i on i.id = r.item_id
      join public.portal_accounts a on a.user_id = i.owner_id
      where r.state = 'submitted'
      order by r.recorded_at desc, i.id, r.revision desc limit 26 offset (p_page - 1) * 25
    ) x), '[]'::jsonb),
    'selected', (select jsonb_build_object('id', i.id, 'supplier_role', i.supplier_role, 'title', r.title,
        'fields', r.fields, 'revision', r.revision, 'recordedAt', r.recorded_at,
        'applicationId', i.application_id, 'applicationRevision', r.application_revision,
        'qualification', r.qualification_id, 'invitation', i.invitation_id,
        'feedback', (select f.message from supply_work.feedback f where f.item_id = i.id and f.revision = r.revision),
        'current', not exists (select 1 from supply_work.revisions v where v.item_id = i.id and v.revision > r.revision and v.state = 'submitted'))
      from supply_work.items i join supply_work.revisions r on r.item_id = i.id
      where i.id = p_item and r.revision = p_version and r.state = 'submitted'),
    'supplierApplications', coalesce((select jsonb_agg(to_jsonb(x) order by x.display_name, x.id) from (
      select s.id, s.updated_at, a.display_name, supplier.role as account_type, q.id as qualification_id
      from public.supplier_applications s join public.portal_accounts a on a.user_id = s.user_id
      cross join lateral (select supply_work.active_role(a.user_id) as role) supplier
      left join supply_work.qualifications q on q.application_id = s.id and q.application_revision = s.updated_at
        and q.supplier_role = supplier.role and q.revoked_at is null
      where s.status = 'verified' and s.reviewed_at is not null and supplier.role <> 'creator'
        and supplier.role is not null
      order by a.display_name, s.id limit 26 offset (p_page - 1) * 25
    ) x), '[]'::jsonb)
  );
end
$$;

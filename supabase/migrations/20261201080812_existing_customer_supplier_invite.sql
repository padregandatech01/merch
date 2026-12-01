-- Existing customers receive the supplier invitation in their current account.
create function public.invite_existing_customer_supplier(p_staff uuid,p_email text,p_kind text,p_message text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
  recipient uuid;
  relation_id uuid;
begin
  if p_kind is null or p_kind not in ('wholesaler','manufacturer')
    or p_email is null or length(p_email) not between 3 and 254
    or p_message is null or length(btrim(p_message)) not between 40 and 3000
    or not exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id
        where s.user_id=p_staff and s.role='dept_admin' and u.email_confirmed_at is not null)
    then return jsonb_build_object('state','denied'); end if;

  select a.user_id into recipient from public.portal_accounts a join auth.users u on u.id=a.user_id
    where lower(u.email)=lower(p_email) and u.email_confirmed_at is not null
      and a.account_type='buyer' and a.status='active'
      and not exists(select 1 from public.staff_roles s where s.user_id=a.user_id)
    for update of a;
  if recipient is null then return jsonb_build_object('state','no_customer'); end if;
  insert into public.supplier_relationships(user_id,supplier_type,invited_email,invited_by,status)
  values(recipient,p_kind,lower(p_email),p_staff,'invited')
    on conflict(user_id) do nothing returning id into relation_id;
  if relation_id is null then
    select r.id into relation_id from public.supplier_relationships r where r.user_id=recipient;
    return jsonb_build_object('state','existing','id',relation_id);
  end if;
  insert into public.supplier_messages(relationship_id,sender_user_id,sender_kind,body)
  values(relation_id,p_staff,'admin',btrim(p_message));
  return jsonb_build_object('state','invited','id',relation_id);
end $$;
revoke all on function public.invite_existing_customer_supplier(uuid,text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.invite_existing_customer_supplier(uuid,text,text,text) to service_role;

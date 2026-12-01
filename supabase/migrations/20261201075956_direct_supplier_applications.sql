-- Direct signup creates an applicant identity and its local conversation.
-- Supplier approval and qualification remain independent checks.
create or replace function public.create_department_portal_account()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
 requested text := new.raw_user_meta_data ->> 'requested_portal_role';
 account_kind text := case when requested in ('wholesaler','manufacturer') and new.invited_at is null
   then requested else 'buyer' end;
 member_name text := coalesce(nullif(btrim(new.raw_user_meta_data ->> 'display_name'),''),'Buyer');
 created uuid;
begin
 if char_length(member_name)<2 or char_length(member_name)>80 then member_name:='Member'; end if;
 insert into public.portal_accounts(user_id,account_type,display_name)
 values(new.id,account_kind,member_name)
 on conflict(user_id) do nothing returning user_id into created;
 if created is not null and account_kind in ('wholesaler','manufacturer')
   and char_length(coalesce(new.email,'')) between 3 and 254 then
   insert into public.supplier_relationships(user_id,supplier_type,invited_email,status,completed_at)
   values(created,account_kind,new.email,'completed',statement_timestamp())
   on conflict (user_id) do nothing;
 end if;
 return new;
end $$;

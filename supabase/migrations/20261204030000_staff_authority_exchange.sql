-- HQ-signed scoped authority exchange. No Owner grants, no account creation.
create schema staff_authority;
revoke all on schema staff_authority from public,anon,authenticated,service_role;
create table staff_authority.receipt(id uuid primary key,command_digest text not null,command jsonb not null,prior_state jsonb,result text not null check(result in ('applied','rejected')),recorded_at timestamptz not null default statement_timestamp());
alter table staff_authority.receipt enable row level security;
revoke all on staff_authority.receipt from public,anon,authenticated,service_role;
create function staff_authority.scopes() returns text[] language sql immutable set search_path='' as $$select array['finance_report','disclosure_findings','commercial_rights','commercial_finance','commercial_routine','commercial_acceptance','commercial_payment']::text[]$$;
create function staff_authority.state(p_user uuid,p_scope text) returns jsonb language sql stable security invoker set search_path='' set timezone='UTC' as $$select case p_scope when 'finance_report' then (select to_jsonb(d) from department_transport.finance_steward d where d.user_id=p_user)
when 'disclosure_findings' then (select to_jsonb(d) from disclosure_review.delegation d where d.user_id=p_user and d.scope='findings')
when 'commercial_rights' then (select to_jsonb(d) from commercial_work.delegation d where d.user_id=p_user and d.scope='rights')
when 'commercial_finance' then (select to_jsonb(d) from commercial_work.delegation d where d.user_id=p_user and d.scope='finance')
when 'commercial_routine' then (select to_jsonb(d) from commercial_work.delegation d where d.user_id=p_user and d.scope='routine')
when 'commercial_acceptance' then (select to_jsonb(d) from commercial_work.delegation d where d.user_id=p_user and d.scope='acceptance')
when 'commercial_payment' then (select to_jsonb(d) from commercial_work.delegation d where d.user_id=p_user and d.scope='payment') else null end$$;
create function staff_authority.fingerprint(p_state jsonb) returns text language sql immutable set search_path='' as $$select encode(sha256(convert_to(coalesce(p_state,'null'::jsonb)::text,'UTF8')),'hex')$$;
create function staff_authority.active(p_state jsonb) returns boolean language sql stable set search_path='' as $$select coalesce(p_state is not null and p_state->>'revoked_at' is null and (p_state->>'valid_from')::timestamptz<=now() and (p_state->>'valid_until')::timestamptz>now(),false)$$;
create function staff_authority.roster() returns jsonb language plpgsql stable security invoker set search_path='' set timezone='UTC' as $$
begin
 if (select count(*) from public.staff_roles where role='dept_admin')>100 then raise exception 'Roster capacity exceeded';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('id',s.user_id,'email',u.email,'assigned_at',s.created_at,'scopes',(select jsonb_agg(jsonb_build_object('scope',k,'digest',staff_authority.fingerprint(x.body),'active',staff_authority.active(x.body),'valid_until',x.body->>'valid_until') order by k) from unnest(staff_authority.scopes()) k cross join lateral (select staff_authority.state(s.user_id,k) body) x)) order by s.user_id),'[]'::jsonb) from public.staff_roles s join auth.users u on u.id=s.user_id where s.role='dept_admin' and u.email_confirmed_at is not null and u.email is not null);
end $$;
create function staff_authority.apply_command(p_command jsonb) returns jsonb language plpgsql security invoker set search_path='' set timezone='UTC' as $$
declare p_id uuid;p_user uuid;p_scope text;p_action text;p_ref text;p_until timestamptz;p_deadline timestamptz;p_assigned timestamptz;prev jsonb;fp text;receipt_row staff_authority.receipt;outcome text;
begin
 if jsonb_typeof(p_command) is distinct from 'object' or not(p_command ?& array['id','target','assigned_at','scope','action','expected_digest','authority_ref','valid_until','apply_by']) or p_command-array['id','target','assigned_at','scope','action','expected_digest','authority_ref','valid_until','apply_by']<>'{}'::jsonb then raise exception 'Invalid command';end if;
 p_id:=(p_command->>'id')::uuid;p_user:=(p_command->>'target')::uuid;p_scope:=p_command->>'scope';p_action:=p_command->>'action';p_ref:=p_command->>'authority_ref';p_until:=(p_command->>'valid_until')::timestamptz;p_deadline:=(p_command->>'apply_by')::timestamptz;p_assigned:=(p_command->>'assigned_at')::timestamptz;
 if p_id is null or p_user is null or p_scope is null or not(p_scope=any(staff_authority.scopes())) or p_action is null or p_action not in ('grant','revoke') or p_deadline is null or p_assigned is null or length(btrim(coalesce(p_ref,''))) not between 1 and 200 or coalesce(p_command->>'expected_digest','') !~ '^[a-f0-9]{64}$' then raise exception 'Invalid command';end if;
 perform pg_advisory_xact_lock(395226,22);
 fp:=staff_authority.fingerprint(p_command);select * into receipt_row from staff_authority.receipt where id=p_id;
 if found then
 if receipt_row.command_digest is distinct from fp then raise exception 'Conflicting replay';end if;
 return jsonb_build_object('id',p_id,'digest',fp,'result',receipt_row.result,'recorded_at',receipt_row.recorded_at);end if;
 -- Same lock order as staff revocation: staff assignment then delegation rows.
 lock table public.staff_roles in share row exclusive mode;
 lock table department_transport.finance_steward in share row exclusive mode;
lock table disclosure_review.delegation in share row exclusive mode;
lock table commercial_work.delegation in share row exclusive mode;
 prev:=staff_authority.state(p_user,p_scope);
 outcome:='rejected';
 if p_deadline>now() and p_deadline<=now()+interval '48 hours' and exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=p_user and s.role='dept_admin' and s.created_at=p_assigned and u.email_confirmed_at is not null)
 and staff_authority.fingerprint(prev)=p_command->>'expected_digest'
 and ((p_action='grant' and not staff_authority.active(prev) and (prev is null or prev->>'revoked_at' is not null or (prev->>'valid_until')::timestamptz<=now()) and p_until>now() and p_until<=now()+interval '90 days')
 or (p_action='revoke' and prev is not null and prev->>'revoked_at' is null and p_until is null)) then
 case p_scope when 'finance_report' then
 if p_action='grant' then
 insert into department_transport.finance_steward(user_id,mandate_ref,valid_from,valid_until,revoked_at) values(p_user,p_ref,statement_timestamp(),p_until,null)
 on conflict(user_id) do update set mandate_ref=excluded.mandate_ref,valid_from=excluded.valid_from,valid_until=excluded.valid_until,revoked_at=null;
 else update department_transport.finance_steward set revoked_at=statement_timestamp() where user_id=p_user and revoked_at is null;end if;
when 'disclosure_findings' then
 if p_action='grant' then
 insert into disclosure_review.delegation(user_id,scope,authority_ref,valid_from,valid_until,revoked_at) values(p_user,'findings',p_ref,statement_timestamp(),p_until,null)
 on conflict(user_id,scope) do update set authority_ref=excluded.authority_ref,valid_from=excluded.valid_from,valid_until=excluded.valid_until,revoked_at=null;
 else update disclosure_review.delegation set revoked_at=statement_timestamp() where user_id=p_user and scope='findings' and revoked_at is null;end if;
when 'commercial_rights' then
 if p_action='grant' then
 insert into commercial_work.delegation(user_id,scope,authority_ref,valid_from,valid_until,revoked_at) values(p_user,'rights',p_ref,statement_timestamp(),p_until,null)
 on conflict(user_id,scope) do update set authority_ref=excluded.authority_ref,valid_from=excluded.valid_from,valid_until=excluded.valid_until,revoked_at=null;
 else update commercial_work.delegation set revoked_at=statement_timestamp() where user_id=p_user and scope='rights' and revoked_at is null;end if;
when 'commercial_finance' then
 if p_action='grant' then
 insert into commercial_work.delegation(user_id,scope,authority_ref,valid_from,valid_until,revoked_at) values(p_user,'finance',p_ref,statement_timestamp(),p_until,null)
 on conflict(user_id,scope) do update set authority_ref=excluded.authority_ref,valid_from=excluded.valid_from,valid_until=excluded.valid_until,revoked_at=null;
 else update commercial_work.delegation set revoked_at=statement_timestamp() where user_id=p_user and scope='finance' and revoked_at is null;end if;
when 'commercial_routine' then
 if p_action='grant' then
 insert into commercial_work.delegation(user_id,scope,authority_ref,valid_from,valid_until,revoked_at) values(p_user,'routine',p_ref,statement_timestamp(),p_until,null)
 on conflict(user_id,scope) do update set authority_ref=excluded.authority_ref,valid_from=excluded.valid_from,valid_until=excluded.valid_until,revoked_at=null;
 else update commercial_work.delegation set revoked_at=statement_timestamp() where user_id=p_user and scope='routine' and revoked_at is null;end if;
when 'commercial_acceptance' then
 if p_action='grant' then
 insert into commercial_work.delegation(user_id,scope,authority_ref,valid_from,valid_until,revoked_at) values(p_user,'acceptance',p_ref,statement_timestamp(),p_until,null)
 on conflict(user_id,scope) do update set authority_ref=excluded.authority_ref,valid_from=excluded.valid_from,valid_until=excluded.valid_until,revoked_at=null;
 else update commercial_work.delegation set revoked_at=statement_timestamp() where user_id=p_user and scope='acceptance' and revoked_at is null;end if;
when 'commercial_payment' then
 if p_action='grant' then
 insert into commercial_work.delegation(user_id,scope,authority_ref,valid_from,valid_until,revoked_at) values(p_user,'payment',p_ref,statement_timestamp(),p_until,null)
 on conflict(user_id,scope) do update set authority_ref=excluded.authority_ref,valid_from=excluded.valid_from,valid_until=excluded.valid_until,revoked_at=null;
 else update commercial_work.delegation set revoked_at=statement_timestamp() where user_id=p_user and scope='payment' and revoked_at is null;end if; else raise exception 'Invalid scope';end case;
 outcome:='applied';end if;
 insert into staff_authority.receipt(id,command_digest,command,prior_state,result) values(p_id,fp,p_command,prev,outcome) returning * into receipt_row;
 return jsonb_build_object('id',p_id,'digest',fp,'result',receipt_row.result,'recorded_at',receipt_row.recorded_at);
end $$;
create function public.department_authority_exchange(p_project text,p_payload jsonb,p_expires bigint,p_signature text) returns jsonb language plpgsql strict security definer set search_path='' set timezone='UTC' as $$
declare k bytea;msg text;ts timestamptz;receipt_data jsonb:='null'::jsonb;epoch_now bigint:=floor(extract(epoch from statement_timestamp()))::bigint;
begin
 if p_project<>'tfxsrvmawifmymdhxltw' or p_signature !~ '^[0-9a-f]{128}$' or p_expires<=epoch_now or p_expires>epoch_now+120 or octet_length(p_payload::text)>8000 then return null;end if;
 select verify_key into k from department_transport.hq_verifier where project_ref=p_project;
 if not found then return null;end if;
 msg:=concat_ws('|','loxada-authority-v1',p_project,staff_authority.fingerprint(p_payload),p_expires);
 if not pgsodium.crypto_sign_verify_detached(decode(p_signature,'hex'),convert_to(msg,'UTF8'),k) then return null;end if;
 if jsonb_typeof(p_payload) is distinct from 'object' or not(p_payload ?& array['checked_at','command']) or p_payload-array['checked_at','command']<>'{}'::jsonb then raise exception 'Invalid envelope';end if;
 ts:=(p_payload->>'checked_at')::timestamptz;
 if ts is null or ts<statement_timestamp()-interval '120 seconds' or ts>statement_timestamp()+interval '10 seconds' then raise exception 'Stale envelope';end if;
 if p_payload->'command'<>'null'::jsonb then receipt_data:=staff_authority.apply_command(p_payload->'command');end if;
 return jsonb_build_object('version',1,'project',p_project,'checked_at',ts,'receipt',receipt_data,'staff',staff_authority.roster());
end $$;
create function staff_authority.revoke_on_staff_change() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='UPDATE' and new.user_id is not distinct from old.user_id and new.role is not distinct from old.role and new.created_at is not distinct from old.created_at then return new;end if;
 update department_transport.finance_steward set revoked_at=statement_timestamp() where user_id=old.user_id and revoked_at is null;
update disclosure_review.delegation set revoked_at=statement_timestamp() where user_id=old.user_id and revoked_at is null;
update commercial_work.delegation set revoked_at=statement_timestamp() where user_id=old.user_id and revoked_at is null;
 if tg_op='UPDATE' then return new;end if;return old;
end $$;
create trigger department_scope_revocation after delete or update on public.staff_roles for each row execute function staff_authority.revoke_on_staff_change();
revoke all on all functions in schema staff_authority from public,anon,authenticated,service_role;
revoke all on function public.department_authority_exchange(text,jsonb,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.department_authority_exchange(text,jsonb,bigint,text) to anon;

-- Preserve original HQ budget and every revision; current ceiling/expiry remain in existing ledger.
alter table owner_finance.receipt drop constraint receipt_kind_check;
alter table owner_finance.receipt add constraint receipt_kind_check check(kind in ('budget','decision','budget_adjustment'));
create table owner_finance.budget_adjustment(
 command_id uuid primary key references owner_finance.receipt(id),
 budget_id uuid not null references commercial_work.budget(id),
 revision integer not null check(revision>0),
 prior_snapshot jsonb not null,
 command jsonb not null,
 recorded_at timestamptz not null default statement_timestamp(),
 unique(budget_id,revision)
);
alter table owner_finance.budget_adjustment enable row level security;
revoke all on owner_finance.budget_adjustment from public,anon,authenticated,service_role;
create function owner_finance.budget_snapshot(p_id uuid) returns jsonb language sql stable security invoker set search_path='' set timezone='UTC' as $$
select jsonb_build_object('id',b.id,'label',b.label,'related_ref',b.related_ref,'ceiling',b.ceiling,'reserved',(select coalesce(sum(q.amount),0)::bigint from commercial_work.request q where q.budget_id=b.id and commercial_work.reserved(q.id)),
'open_count',(select count(*)::int from commercial_work.request q where q.budget_id=b.id and commercial_work.cancellation_state(q.id) is distinct from 'cancelled' and not exists(select 1 from commercial_work.contract c where c.request_id=q.id)),
'valid_until',b.valid_until,'revoked',b.revoked_at is not null,'revision',(select coalesce(max(x.revision),0) from owner_finance.budget_adjustment x where x.budget_id=b.id))
from commercial_work.budget b join owner_finance.receipt z on z.id=b.id and z.kind='budget' and z.result='applied' where b.id=p_id
$$;
create function owner_finance.budget_directory() returns jsonb language sql stable security invoker set search_path='' set timezone='UTC' as $$
select coalesce(jsonb_agg(jsonb_build_object('digest',owner_finance.digest(x.packet),'packet',x.packet) order by x.recorded_at desc,x.id),'[]'::jsonb)
from (select b.id,z.recorded_at,owner_finance.budget_snapshot(b.id) packet from commercial_work.budget b join owner_finance.receipt z on z.id=b.id and z.kind='budget' and z.result='applied' order by z.recorded_at desc,b.id limit 100) x
$$;
create function owner_finance.apply_budget_adjustment(p jsonb) returns jsonb language plpgsql security invoker set search_path='' set timezone='UTC' as $$
declare cmd_key uuid;budget_key uuid;owner_key uuid;deadline timestamptz;until_at timestamptz;new_ceiling bigint;fp text;prior owner_finance.receipt;body jsonb;result_name text:='rejected';b commercial_work.budget;
begin
 if jsonb_typeof(p) is distinct from 'object' or not(p ?& array['id','kind','budget_id','expected_digest','ceiling','valid_until','owner_id','owner_ref','decision_ref','apply_by']) or p-array['id','kind','budget_id','expected_digest','ceiling','valid_until','owner_id','owner_ref','decision_ref','apply_by']<>'{}'::jsonb or p->>'kind' is distinct from 'budget_adjustment' then raise exception 'Invalid adjustment command';end if;
 cmd_key:=(p->>'id')::uuid;budget_key:=(p->>'budget_id')::uuid;owner_key:=(p->>'owner_id')::uuid;deadline:=(p->>'apply_by')::timestamptz;until_at:=(p->>'valid_until')::timestamptz;new_ceiling:=(p->>'ceiling')::bigint;
 if cmd_key is null or budget_key is null or owner_key is null or deadline is null or until_at is null or not isfinite(deadline) or not isfinite(until_at) or new_ceiling is null or new_ceiling not between 1 and 100000000000 or coalesce(p->>'expected_digest','') !~ '^[a-f0-9]{64}$' or length(btrim(coalesce(p->>'owner_ref',''))) not between 1 and 200 or length(btrim(coalesce(p->>'decision_ref',''))) not between 1 and 200 then raise exception 'Invalid budget adjustment';end if;
 fp:=owner_finance.digest(p);perform pg_advisory_xact_lock(395226,31);
 select * into prior from owner_finance.receipt where id=cmd_key;
 if found then if prior.command_digest is distinct from fp or prior.kind<>'budget_adjustment' then raise exception 'Conflicting replay';end if;return jsonb_build_object('id',cmd_key,'digest',fp,'result',prior.result,'recorded_at',prior.recorded_at);end if;
 if deadline>now() and deadline<=now()+interval '10 minutes' and until_at>now() and until_at<=now()+interval '90 days' then
 select * into b from commercial_work.budget where id=budget_key for update;
 if found then
 body:=owner_finance.budget_snapshot(budget_key);
 if body is not null and owner_finance.digest(body)=p->>'expected_digest' and not (body->>'revoked')::boolean and (body->>'open_count')::int=0 and new_ceiling>=(body->>'reserved')::bigint and (new_ceiling<>b.ceiling or until_at<>b.valid_until) then
 update commercial_work.budget set ceiling=new_ceiling,valid_until=until_at where id=budget_key;
 result_name:='applied';
 end if;end if;end if;
 insert into owner_finance.receipt(id,command_digest,kind,result) values(cmd_key,fp,'budget_adjustment',result_name) returning * into prior;
 if result_name='applied' then insert into owner_finance.budget_adjustment(command_id,budget_id,revision,prior_snapshot,command) values(cmd_key,budget_key,(body->>'revision')::int+1,body,p);end if;
 return jsonb_build_object('id',cmd_key,'digest',fp,'result',prior.result,'recorded_at',prior.recorded_at);
end $$;
CREATE OR REPLACE FUNCTION public.department_owner_exchange(p_project text, p_payload jsonb, p_expires bigint, p_signature text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STRICT SECURITY DEFINER
 SET search_path TO ''
 SET "TimeZone" TO 'UTC'
AS $function$
declare k bytea;msg text;ts timestamptz;receipt_data jsonb:='null'::jsonb;rows_data jsonb;epoch_now bigint:=floor(extract(epoch from statement_timestamp()))::bigint;
begin
 if p_project<>'tfxsrvmawifmymdhxltw' or p_signature !~ '^[0-9a-f]{128}$' or p_expires<=epoch_now or p_expires>epoch_now+120 or octet_length(p_payload::text)>10000 then return null;end if;
 select verify_key into k from department_transport.hq_verifier where project_ref=p_project;
 if not found then return null;end if;
 msg:=concat_ws('|','loxada-owner-finance-v1',p_project,owner_finance.digest(p_payload),p_expires);
 if not pgsodium.crypto_sign_verify_detached(decode(p_signature,'hex'),convert_to(msg,'UTF8'),k) then return null;end if;
 if jsonb_typeof(p_payload) is distinct from 'object' or not(p_payload ?& array['checked_at','command']) or p_payload-array['checked_at','command']<>'{}'::jsonb then raise exception 'Invalid envelope';end if;
 ts:=(p_payload->>'checked_at')::timestamptz;
 if ts is null or ts<statement_timestamp()-interval '120 seconds' or ts>statement_timestamp()+interval '10 seconds' then raise exception 'Stale envelope';end if;
 if p_payload->'command'<>'null'::jsonb then receipt_data:=case when p_payload->'command'->>'kind'='budget_adjustment' then owner_finance.apply_budget_adjustment(p_payload->'command') else owner_finance.apply_command(p_payload->'command') end;end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',s.request_id,'digest',s.digest,'packet',s.packet) order by s.submitted_at),'[]'::jsonb) into rows_data from owner_finance.submission s where not exists(select 1 from owner_finance.decision d where d.request_id=s.request_id) and s.digest=owner_finance.digest(owner_finance.packet(s.request_id));
 return jsonb_build_object('version',1,'project',p_project,'checked_at',ts,'receipt',receipt_data,'cases',rows_data,'budgets',owner_finance.budget_directory());
end $function$;
revoke all on function owner_finance.budget_snapshot(uuid),owner_finance.budget_directory(),owner_finance.apply_budget_adjustment(jsonb) from public,anon,authenticated,service_role;
revoke all on function public.department_owner_exchange(text,jsonb,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.department_owner_exchange(text,jsonb,bigint,text) to anon;

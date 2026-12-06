-- Signed, minimal read-only response; no identities, raw evidence or budget data.
create or replace function public.department_outcome_exchange(p_project text,p_payload jsonb,p_expires bigint,p_signature text)
returns jsonb language plpgsql strict security definer set search_path='' set timezone='UTC' as $$
declare k bytea; msg text; ts timestamptz; item jsonb; case_id uuid; end_day date; expected_digest text; body jsonb; seen uuid[]:='{}'; rows jsonb:='[]'::jsonb; epoch_now bigint:=floor(extract(epoch from statement_timestamp()))::bigint;
begin
if p_project<>'tfxsrvmawifmymdhxltw' or p_signature !~ '^[0-9a-f]{128}$' or p_expires<=epoch_now or p_expires>epoch_now+120 or octet_length(p_payload::text)>30000 then return null;end if;
select verify_key into k from department_transport.hq_verifier where project_ref=p_project;
if not found then return null;end if;
msg:=concat_ws('|','loxada-outcome-exchange-v1',p_project,encode(sha256(convert_to(p_payload::text,'UTF8')),'hex'),p_expires);
if not pgsodium.crypto_sign_verify_detached(decode(p_signature,'hex'),convert_to(msg,'UTF8'),k) then return null;end if;
if jsonb_typeof(p_payload) is distinct from 'object' or not(p_payload ?& array['checked_at','items']) or p_payload-array['checked_at','items']<>'{}'::jsonb or jsonb_typeof(p_payload->'items') is distinct from 'array' or jsonb_array_length(p_payload->'items')>20 then raise exception 'Invalid query';end if;
ts:=(p_payload->>'checked_at')::timestamptz;
if ts is null or ts<statement_timestamp()-interval '120 seconds' or ts>statement_timestamp()+interval '10 seconds' then raise exception 'Stale query';end if;
for item in select value from jsonb_array_elements(p_payload->'items') loop
 if jsonb_typeof(item) is distinct from 'object' or not(item ?& array['id','decision_digest','window_end','metric']) or item-array['id','decision_digest','window_end','metric']<>'{}'::jsonb then raise exception 'Invalid item';end if;
 case_id:=(item->>'id')::uuid;end_day:=(item->>'window_end')::date;expected_digest:=item->>'decision_digest';
 if case_id is null or case_id=any(seen) or end_day is null or expected_digest is null or expected_digest !~ '^[0-9a-f]{64}$' or item->>'metric' is distinct from 'delivered_units' then raise exception 'Invalid scope';end if;
 seen:=array_append(seen,case_id);body:=null;
 select jsonb_build_object('snapshot_id',s.id,'digest',s.digest,'metric','delivered_units','actual',s.observation->>'delivered_units','window_end',s.window_end,'approved_at',v.approved_at,'valid_until',v.valid_until) into body
 from department_cases.outcome_snapshot s join department_cases.outcome_review v on v.snapshot_id=s.id
 join department_cases.incoming i on i.hq_case=s.hq_case
 where s.hq_case=case_id and s.window_end=end_day and i.path='anime_to_merch' and i.decision_digest=expected_digest
 and not exists(select 1 from department_cases.incoming n where n.path=i.path and n.source_case=i.source_case and n.revision>i.revision)
 and v.revoked_at is null and v.valid_until>statement_timestamp() and v.approved_at<=ts
 and v.reviewer<>s.prepared_by and s.observation->>'delivered_units' ~ '^[0-9]{1,20}$'
 and exists(select 1 from disclosure_review.delegation g join public.staff_roles staff on staff.user_id=g.user_id and staff.role='dept_admin' join auth.users u on u.id=g.user_id where g.user_id=v.reviewer and g.scope='outcomes' and g.revoked_at is null and g.valid_from<=now() and g.valid_until>now() and u.email_confirmed_at is not null)
 and department_cases.outcome_digest(department_cases.outcome_observation(s.hq_case,s.window_end))=s.digest
 order by v.approved_at desc,s.id limit 1;
 rows:=rows||jsonb_build_array(jsonb_build_object('id',case_id,'report',body));
end loop;
return jsonb_build_object('version',1,'project',p_project,'checked_at',ts,'rows',rows);
end $$;
revoke all on function public.department_outcome_exchange(text,jsonb,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.department_outcome_exchange(text,jsonb,bigint,text) to anon;
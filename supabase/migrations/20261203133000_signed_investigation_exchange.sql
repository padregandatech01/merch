-- Signed investigation delivery and reviewed findings return. No spend authority.
create table department_cases.investigation_lease(
 hq_case uuid primary key references department_cases.incoming,
 observed_at timestamptz not null, active_until timestamptz,
 check(active_until is null or (active_until>observed_at and active_until<=observed_at+interval '5 minutes'))
);
create table department_cases.findings_release(
 hq_case uuid primary key references department_cases.results,
 digest text not null check(digest ~ '^[a-f0-9]{64}$'),
 reviewer_ref text not null check(length(btrim(reviewer_ref)) between 1 and 160),
 review_ref text not null check(length(btrim(review_ref)) between 1 and 200),
 approved_at timestamptz not null default statement_timestamp(),
 valid_until timestamptz not null, revoked_at timestamptz,
 check(valid_until>approved_at)
);
create table department_cases.findings_confirmation(
 hq_case uuid primary key references department_cases.results,
 digest text not null check(digest ~ '^[a-f0-9]{64}$'),
 confirmed_at timestamptz not null default statement_timestamp()
);
alter table department_cases.investigation_lease enable row level security;
alter table department_cases.findings_release enable row level security;
alter table department_cases.findings_confirmation enable row level security;
revoke all on department_cases.investigation_lease,department_cases.findings_release,department_cases.findings_confirmation from public,anon,authenticated,service_role;

-- Only trusted independent Steward may authorize the exact result for HQ disclosure.
create function department_cases.approve_findings(p_id uuid,p_reviewer text,p_review text,p_until timestamptz) returns void
language plpgsql security invoker set search_path='' set timezone='UTC' as $$
declare packet jsonb;
begin
 packet:=department_cases.export_receipt(p_id);
 if packet is null or packet->>'conclusion' is null or p_until is null or p_until<=now() or p_until>now()+interval '7 days' then raise exception 'Invalid findings release';end if;
 insert into department_cases.findings_release(hq_case,digest,reviewer_ref,review_ref,valid_until)
 values(p_id,encode(sha256(convert_to(packet::text,'UTF8')),'hex'),p_reviewer,p_review,p_until);
end $$;
create function department_cases.active_investigation(p_id uuid) returns boolean
language sql stable security invoker set search_path='' as $$
 select exists(select 1 from department_cases.investigation_lease l where l.hq_case=p_id and l.active_until>statement_timestamp())
$$;
create function department_cases.reviewed_receipt(p_id uuid) returns jsonb
language plpgsql stable security invoker set search_path='' set timezone='UTC' as $$
declare packet jsonb;
begin
 packet:=department_cases.export_receipt(p_id);
 if packet is null then return null;end if;
 if packet->>'conclusion' is not null and not exists(select 1 from department_cases.findings_release f where f.hq_case=p_id and f.revoked_at is null and now()<f.valid_until and f.digest=encode(sha256(convert_to(packet::text,'UTF8')),'hex')) then
 packet:=packet||jsonb_build_object('conclusion',null,'findings',null,'recorded_at',null);
 end if;
 return packet;
end $$;

create function public.department_investigation_exchange(p_project text,p_payload jsonb,p_expires bigint,p_signature text)
returns jsonb language plpgsql strict security definer set search_path='' set timezone='UTC' as $$
declare k bytea; msg text; ts timestamptz; item jsonb; packet jsonb; id_key uuid; lease_until timestamptz; rec department_cases.incoming; result jsonb:='[]'::jsonb; receipt jsonb; result_digest text; seen uuid[]:='{}'; epoch_now bigint:=floor(extract(epoch from statement_timestamp()))::bigint;
begin
 if p_project<>'tfxsrvmawifmymdhxltw' or p_signature !~ '^[0-9a-f]{128}$' or p_expires<=epoch_now or p_expires>epoch_now+120 or octet_length(p_payload::text)>60000 then return null;end if;
 select verify_key into k from department_transport.hq_verifier where project_ref=p_project;
 if not found then return null;end if;
 msg:=concat_ws('|','loxada-investigation-exchange-v1',p_project,encode(sha256(convert_to(p_payload::text,'UTF8')),'hex'),p_expires);
 if not pgsodium.crypto_sign_verify_detached(decode(p_signature,'hex'),convert_to(msg,'UTF8'),k) then return null;end if;
 if jsonb_typeof(p_payload) is distinct from 'object' or not(p_payload ?& array['checked_at','items']) or p_payload-array['checked_at','items']<>'{}'::jsonb or jsonb_typeof(p_payload->'items') is distinct from 'array' or jsonb_array_length(p_payload->'items')>20 then raise exception 'Invalid exchange';end if;
 ts:=(p_payload->>'checked_at')::timestamptz;
 if ts is null or ts<statement_timestamp()-interval '120 seconds' or ts>statement_timestamp()+interval '10 seconds' then raise exception 'Stale exchange';end if;
 -- Same lock order as department actions: incoming, then lease. No stale replay can reactivate a newer pause.
 lock table department_cases.incoming in share row exclusive mode;
 for item in select value from jsonb_array_elements(p_payload->'items') loop
  if jsonb_typeof(item) is distinct from 'object' or not(item ?& array['id','packet','active_until','confirmed_result']) or item-array['id','packet','active_until','confirmed_result']<>'{}'::jsonb then raise exception 'Invalid item';end if;
  id_key:=(item->>'id')::uuid;packet:=item->'packet';lease_until:=(item->>'active_until')::timestamptz;
  if id_key is null or id_key=any(seen) then raise exception 'Duplicate item';end if;seen:=array_append(seen,id_key);
  if packet<>'null'::jsonb then
   if (packet->>'hq_case')::uuid is distinct from id_key or packet->>'path' is distinct from 'anime_to_merch' or lease_until is null or lease_until<=statement_timestamp() or lease_until>ts+interval '5 minutes' then raise exception 'Invalid active decision';end if;
   perform department_cases.import_investigation(packet);
  elsif lease_until is not null then raise exception 'Invalid pause';end if;
  select * into rec from department_cases.incoming where hq_case=id_key;
  if not found then result:=result||jsonb_build_array(jsonb_build_object('id',id_key,'received_at',null,'decision_digest',null,'active',false,'receipt',null));continue;end if;
  insert into department_cases.investigation_lease(hq_case,observed_at,active_until) values(id_key,ts,lease_until)
   on conflict(hq_case) do update set observed_at=excluded.observed_at,active_until=excluded.active_until
   where department_cases.investigation_lease.observed_at<excluded.observed_at;
  receipt:=department_cases.reviewed_receipt(id_key);
  result_digest:=case when receipt->>'conclusion' is not null then encode(sha256(convert_to(receipt::text,'UTF8')),'hex') end;
  if item->>'confirmed_result' is not null and result_digest=item->>'confirmed_result' then
   insert into department_cases.findings_confirmation(hq_case,digest) values(id_key,result_digest) on conflict(hq_case) do nothing;
  end if;
  result:=result||jsonb_build_array(jsonb_build_object('id',id_key,'received_at',rec.received_at,'decision_digest',rec.decision_digest,'active',department_cases.active_investigation(id_key),'receipt',receipt));
 end loop;
 return jsonb_build_object('version',1,'project',p_project,'checked_at',ts,'rows',result);
end $$;
revoke all on function public.department_investigation_exchange(text,jsonb,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.department_investigation_exchange(text,jsonb,bigint,text) to anon;
create or replace function public.department_ack_case(p_id uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 perform department_cases.require_admin();
 lock table department_cases.incoming in share mode;
 if not exists(select 1 from department_cases.incoming i where i.hq_case=p_id and department_cases.active_investigation(p_id) and not exists(select 1 from department_cases.incoming n where n.path=i.path and n.source_case=i.source_case and n.revision>i.revision)) then raise exception 'Unavailable investigation'; end if;
 insert into department_cases.receipts(hq_case,actor) values(p_id,auth.uid()) on conflict(hq_case) do nothing;
end $$;
create or replace function public.department_record_case_result(p_id uuid,p_conclusion text,p_findings text) returns void language plpgsql security definer set search_path='' as $$
begin
 perform department_cases.require_admin();
 lock table department_cases.incoming in share mode;
 if not exists(select 1 from department_cases.incoming i join department_cases.receipts a using(hq_case) where i.hq_case=p_id and department_cases.active_investigation(p_id) and not exists(select 1 from department_cases.incoming n where n.path=i.path and n.source_case=i.source_case and n.revision>i.revision)) then raise exception 'Acknowledgment required'; end if;
 insert into department_cases.results(hq_case,actor,conclusion,findings) values(p_id,auth.uid(),p_conclusion,btrim(p_findings)) on conflict(hq_case) do nothing;
 if not exists(select 1 from department_cases.results r where r.hq_case=p_id and r.conclusion=p_conclusion and r.findings=btrim(p_findings) and r.actor=auth.uid()) then raise exception 'Result already recorded'; end if;
end $$;

create or replace function public.department_incoming_cases() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 perform department_cases.require_admin();
 return (select coalesce(jsonb_agg(jsonb_build_object('id',i.hq_case,'subject',i.subject_ref,'revision',i.revision,'category',i.product_category,'reason',case when department_cases.active_investigation(i.hq_case) then i.decision_reason else null end,'active',department_cases.active_investigation(i.hq_case),'findings_released',department_cases.reviewed_receipt(i.hq_case)->>'conclusion' is not null,'findings_confirmed',exists(select 1 from department_cases.findings_confirmation f where f.hq_case=i.hq_case),'decided_at',i.decided_at,'received_at',i.received_at,'acknowledged_at',a.acknowledged_at,'conclusion',r.conclusion,'findings',r.findings,'recorded_at',r.recorded_at) order by i.received_at desc),'[]'::jsonb)
 from (select * from department_cases.incoming i where not exists(select 1 from department_cases.incoming newer where newer.path=i.path and newer.source_case=i.source_case and newer.revision>i.revision) order by received_at desc limit 100) i left join department_cases.receipts a using(hq_case) left join department_cases.results r using(hq_case));
end $$;

revoke all on function department_cases.approve_findings(uuid,text,text,timestamptz),department_cases.active_investigation(uuid),department_cases.reviewed_receipt(uuid) from public,anon,authenticated,service_role;

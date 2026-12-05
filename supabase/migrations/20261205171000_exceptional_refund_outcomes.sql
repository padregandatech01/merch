-- Slice 13F-C: bounded outcome observation on existing authenticated refund lane.
-- Only opaque command identifiers and digests; no raw provider or customer details.
create function commercial_work.refund_execution_outcomes(p_checks jsonb)
returns jsonb language plpgsql stable set search_path='' set timezone='UTC' as $$
declare v jsonb; k uuid; seen uuid[]:='{}'; rows_data jsonb:='[]'::jsonb; d commercial_work.refund_owner_decision;
 x commercial_work.refund_execution; r commercial_work.refund_execution_receipt; outcome text;
begin
 if jsonb_typeof(p_checks) is distinct from 'array' or jsonb_array_length(p_checks)>20 then raise exception 'Invalid refund checks';end if;
 for v in select value from jsonb_array_elements(p_checks) loop
 if jsonb_typeof(v) is distinct from 'string' then raise exception 'Invalid check identity';end if;
 k:=(v#>>'{}')::uuid;
 if k is null or k=any(seen) then raise exception 'Duplicate refund check';end if;seen:=array_append(seen,k);
 select * into strict d from commercial_work.refund_owner_decision where command_id=k and approved;
 select * into x from commercial_work.refund_execution where command_id=k;
 select * into r from commercial_work.refund_execution_receipt where command_id=k;
 outcome:=case when r.command_id is not null then 'provider_confirmed' when x.command_id is not null then 'dispatch_claimed' else 'not_claimed' end;
 rows_data:=rows_data||jsonb_build_array(jsonb_build_object('id',k,'decision_digest',d.digest,'status',outcome,
 'admitted_at',x.admitted_at,'confirmed_at',r.confirmed_at,
 'receipt_digest',case when r.command_id is not null then commercial_work.refund_exception_digest(to_jsonb(r)) else null end));
 end loop;
 return rows_data;
end $$;
revoke all on function commercial_work.refund_execution_outcomes(jsonb) from public,anon,authenticated,service_role;
create or replace function public.department_refund_owner_exchange(p_project text,p_payload jsonb,p_expires bigint,p_signature text)
returns jsonb language plpgsql strict security definer set search_path='' set timezone='UTC' as $$
declare k bytea;msg text;ts timestamptz;receipt_data jsonb:='null'::jsonb;
 epoch_now bigint:=floor(extract(epoch from statement_timestamp()))::bigint;
begin
 if p_project<>'tfxsrvmawifmymdhxltw' or p_signature !~ '^[a-f0-9]{128}$' or p_expires<=epoch_now or p_expires>epoch_now+120
 or octet_length(p_payload::text)>10000 then return null;end if;
 select verify_key into k from department_transport.hq_verifier where project_ref=p_project;
 if not found then return null;end if;
 msg:=concat_ws('|','loxada-owner-refund-v1',p_project,commercial_work.refund_exception_digest(p_payload),p_expires);
 if not coalesce(pgsodium.crypto_sign_verify_detached(decode(p_signature,'hex'),convert_to(msg,'UTF8'),k),false) then return null;end if;
 if jsonb_typeof(p_payload) is distinct from 'object' or not(p_payload ?& array['version','checked_at','command'])
 or p_payload-array['version','checked_at','command','refund_checks']<>'{}'::jsonb or p_payload->'version' is distinct from '1'::jsonb then raise exception 'Invalid refund envelope';end if;
 ts:=(p_payload->>'checked_at')::timestamptz;
 if ts is null or not isfinite(ts) or ts<statement_timestamp()-interval '120 seconds' or ts>statement_timestamp()+interval '10 seconds' then raise exception 'Stale refund envelope';end if;
 if p_payload->'command'<>'null'::jsonb then receipt_data:=commercial_work.apply_refund_owner_decision(p_payload->'command');end if;
 return jsonb_build_object('version',1,'project',p_project,'checked_at',ts,'receipt',receipt_data,'refunds',commercial_work.refund_owner_directory()) || case when p_payload ? 'refund_checks' then jsonb_build_object('outcomes',commercial_work.refund_execution_outcomes(p_payload->'refund_checks')) else '{}'::jsonb end;
end $$;

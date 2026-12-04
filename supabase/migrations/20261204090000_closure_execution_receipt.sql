-- Slice 8F: exact requested final closure observations, no new authority or disclosure of references.
create function owner_finance.closure_outcomes(p_checks jsonb) returns jsonb
language plpgsql stable security invoker set search_path='' set timezone='UTC' as $$
declare ids uuid[]; result jsonb;
begin
 if jsonb_typeof(p_checks) is distinct from 'array' or jsonb_array_length(p_checks)>20 then raise exception 'Invalid closure checks';end if;
 if exists(select 1 from jsonb_array_elements(p_checks) e where jsonb_typeof(e) is distinct from 'string') then raise exception 'Invalid closure ID';end if;
 select coalesce(array_agg(v::uuid),'{}'::uuid[]) into ids from jsonb_array_elements_text(p_checks) v;
 if cardinality(ids)<>(select count(distinct v) from unnest(ids) v) then raise exception 'Duplicate closure check';end if;
 select coalesce(jsonb_agg(jsonb_build_object('command_id',d.command_id,'command_digest',z.command_digest,'proposal_id',d.proposal_id,'submission_digest',d.digest,'outcome',r.outcome,'resolved_at',r.recorded_at,'resolution_digest',owner_finance.digest(to_jsonb(r))) order by d.command_id),'[]'::jsonb)
 into result from owner_finance.short_close_decision d join owner_finance.receipt z on z.id=d.command_id join commercial_work.short_close_resolution r on r.proposal_id=d.proposal_id
 where d.command_id=any(ids) and z.kind='short_close' and z.result='applied' and d.approved and r.recorded_at>=d.recorded_at and ((r.outcome='closed' and r.recorded_at<d.valid_until) or (r.outcome='abandoned' and r.recorded_at>=d.valid_until));
 return result;
end $$;
revoke all on function owner_finance.closure_outcomes(jsonb) from public,anon,authenticated,service_role;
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
 if jsonb_typeof(p_payload) is distinct from 'object' or not(p_payload ?& array['checked_at','command']) or p_payload-array['checked_at','command','closure_checks']<>'{}'::jsonb then raise exception 'Invalid envelope';end if;
 ts:=(p_payload->>'checked_at')::timestamptz;
 if ts is null or ts<statement_timestamp()-interval '120 seconds' or ts>statement_timestamp()+interval '10 seconds' then raise exception 'Stale envelope';end if;
 if p_payload->'command'<>'null'::jsonb then receipt_data:=case when p_payload->'command'->>'kind'='budget_adjustment' then owner_finance.apply_budget_adjustment(p_payload->'command') when p_payload->'command'->>'kind'='short_close' then owner_finance.apply_short_close(p_payload->'command') else owner_finance.apply_command(p_payload->'command') end;end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',s.request_id,'digest',s.digest,'packet',s.packet) order by s.submitted_at),'[]'::jsonb) into rows_data from owner_finance.submission s where not exists(select 1 from owner_finance.decision d where d.request_id=s.request_id) and s.digest=owner_finance.digest(owner_finance.packet(s.request_id));
 return jsonb_build_object('version',1,'project',p_project,'checked_at',ts,'receipt',receipt_data,'cases',rows_data,'budgets',owner_finance.budget_directory(),'short_closes',owner_finance.short_close_directory()) || case when p_payload ? 'closure_checks' then jsonb_build_object('closure_outcomes',owner_finance.closure_outcomes(p_payload->'closure_checks')) else '{}'::jsonb end;
end $function$;

create extension if not exists pgsodium;
create schema department_transport;
revoke all on schema department_transport from public,anon,authenticated,service_role;
create table department_transport.hq_verifier (
  project_ref text primary key check(project_ref ~ '^[a-z0-9]{20}$'),
  verify_key bytea not null check(octet_length(verify_key)=32)
);
revoke all on department_transport.hq_verifier from public,anon,authenticated,service_role;

-- Public RPC authenticates the requester using an expiring, scoped Ed25519 signature.
create function public.approved_department_packet(p_project text,p_dataset text,p_period date,p_revision integer,
 p_permission uuid,p_digest text,p_expires bigint,p_signature text)
returns jsonb language plpgsql stable strict security definer set search_path='' as $$
declare message text; k bytea; packet jsonb; epoch_now bigint:=floor(extract(epoch from statement_timestamp()))::bigint;
begin
 if p_dataset<>'merch_inventory_daily' or p_signature !~ '^[0-9a-f]{128}$' or p_digest !~ '^[0-9a-f]{64}$'
   or p_revision<1 or p_expires<=epoch_now or p_expires>epoch_now+120 then return null; end if;
 select verify_key into k from department_transport.hq_verifier where project_ref=p_project;
 if not found then return null; end if;
 message:=concat_ws('|','loxada-transfer-v1',p_project,p_dataset,to_char(p_period,'YYYY-MM-DD'),p_revision,p_permission,p_digest,p_expires);
 if not pgsodium.crypto_sign_verify_detached(decode(p_signature,'hex'),convert_to(message,'UTF8'),k) then return null; end if;
 packet:=merch_analytics.inventory_export_candidate(p_period);
 if packet->>'dataset'=p_dataset and packet->>'revision'=p_revision::text
   and coalesce(packet->>'month',packet->>'day')=to_char(p_period,'YYYY-MM-DD')
   and encode(sha256(convert_to(packet::text,'UTF8')),'hex')=p_digest then return packet; end if;
 return null;
end $$;
revoke all on function public.approved_department_packet(text,text,date,integer,uuid,text,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.approved_department_packet(text,text,date,integer,uuid,text,bigint,text) to anon;

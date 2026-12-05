-- Signed, minimized release metadata only. Distinct signature domain from packet export.
create function public.approved_finance_manifest(p_project text,p_dataset text,p_month date,p_nonce uuid,p_expires bigint,p_signature text)
returns jsonb language plpgsql stable strict security definer set search_path='' set timezone='UTC' as $$
declare key bytea; message text; v department_transport.finance_release; packet jsonb; current_epoch bigint:=floor(extract(epoch from statement_timestamp()))::bigint; basis jsonb;
begin
 if p_project<>'tfxsrvmawifmymdhxltw' or p_dataset<>'merch_sales_monthly' or not isfinite(p_month) or extract(day from p_month)<>1
 or p_month>=date_trunc('month',now() at time zone 'Asia/Manila')::date
 or p_month<date_trunc('month',now() at time zone 'Asia/Manila')::date-interval '24 months'
 or p_expires<=current_epoch or p_expires>current_epoch+120 or p_signature !~ '^[0-9a-f]{128}$' then return null;end if;
 select verify_key into key from department_transport.hq_verifier where project_ref=p_project;
 if not found then return null;end if;
 message:=concat_ws('|','loxada-finance-manifest-v1',p_project,p_dataset,to_char(p_month,'YYYY-MM-DD'),p_nonce,p_expires);
 if not pgsodium.crypto_sign_verify_detached(decode(p_signature,'hex'),convert_to(message,'UTF8'),key) then return null;end if;
 select * into v from department_transport.finance_release where month=p_month order by revision desc limit 1;
 if found and v.approved_by is not null and v.revoked_at is null and v.approved_from<=now() and v.expires_at>now()
 and isfinite(v.approved_from) and isfinite(v.expires_at) and isfinite(v.through_time)
 and length(btrim(v.reconciliation_ref)) between 1 and 300 and length(btrim(v.disclosure_ref)) between 1 and 300 then
  packet:=department_transport.approved_finance_month(v.month,v.revision,v.digest);
  if packet is not null and packet->>'dataset'=p_dataset and packet->>'month'=to_char(p_month,'YYYY-MM-DD')
   and packet->>'revision'=v.revision::text and encode(sha256(convert_to(packet::text,'UTF8')),'hex')=v.digest then
   basis:=jsonb_build_array(p_project,p_dataset,p_month,v.revision,v.digest,v.through_time,v.approved_from,v.expires_at);
   return jsonb_build_object('dataset',p_dataset,'period',to_char(p_month,'YYYY-MM-DD'),'nonce',p_nonce,'state','approved',
   'revision',v.revision,'digest',v.digest,'through',v.through_time,'approved_at',v.approved_from,'expires_at',v.expires_at,
   'steward_proof',encode(sha256(convert_to((basis||jsonb_build_array('steward',v.approved_by))::text,'UTF8')),'hex'),
   'reconciliation_proof',encode(sha256(convert_to((basis||jsonb_build_array('reconciliation',v.reconciliation_ref))::text,'UTF8')),'hex'),
   'disclosure_proof',encode(sha256(convert_to((basis||jsonb_build_array('disclosure',v.disclosure_ref))::text,'UTF8')),'hex'));
  end if;
 end if;
 return jsonb_build_object('dataset',p_dataset,'period',to_char(p_month,'YYYY-MM-DD'),'nonce',p_nonce,'state','unavailable');
end $$;
revoke all on function public.approved_finance_manifest(text,text,date,uuid,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.approved_finance_manifest(text,text,date,uuid,bigint,text) to anon;

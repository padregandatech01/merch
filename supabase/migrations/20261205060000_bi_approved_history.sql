-- Slice 11C: approved six-month intelligence series, using the existing source/release contract.
create or replace function public.merch_bi_closed_months()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb:='[]'::jsonb; m date; r department_transport.finance_release; packet jsonb; val numeric; status text; covered text;
begin
 perform commercial_work.admin();
 for m in select x::date from generate_series(date_trunc('month',statement_timestamp() at time zone 'Asia/Manila')-interval '6 months',date_trunc('month',statement_timestamp() at time zone 'Asia/Manila')-interval '1 month',interval '1 month') x loop
  select * into r from department_transport.finance_release where month=m order by revision desc limit 1;
  val:=null;packet:=null;covered:='unavailable';
  if r.revision is null then status:='not_approved';
  elsif r.revoked_at is not null then status:='withdrawn';
  elsif r.expires_at<=statement_timestamp() then status:='expired';
  elsif r.approved_from>statement_timestamp() then status:='scheduled';
  else
   packet:=department_transport.approved_finance_month(m,r.revision,r.digest);
   if packet is null then status:='source_changed';
   elsif packet->>'dataset' is distinct from 'merch_sales_monthly' or packet->>'month' is distinct from m::text or packet->>'revision' is distinct from r.revision::text or jsonb_typeof(packet->'rows') is distinct from 'array' then status:='invalid';
   elsif packet->>'coverage'='withheld' then status:='withheld';covered:='withheld';
   elsif packet->>'coverage'='no_data' and jsonb_array_length(packet->'rows')=0 then status:='verified_empty';covered:='verified';val:=0;
   elsif packet->>'coverage'='released' and jsonb_array_length(packet->'rows')>0 and not exists(select 1 from jsonb_array_elements(packet->'rows') x where coalesce(x->>'sold_units','') !~ '^[0-9]+$') then
    select sum((x->>'sold_units')::numeric) into val from jsonb_array_elements(packet->'rows') x;
    if val between 0 and 9007199254740991 then status:='verified';covered:='verified';else status:='invalid';val:=null;end if;
   else status:='invalid';
   end if;
  end if;
  result:=result||jsonb_build_array(jsonb_build_object('month',m,'coverage',covered,'status',status,'value',val::text,'revision',r.revision,'through_time',r.through_time));
 end loop;
 return result;
end $$;
revoke all on function public.merch_bi_closed_months() from public,anon,authenticated,service_role;
grant execute on function public.merch_bi_closed_months() to authenticated;

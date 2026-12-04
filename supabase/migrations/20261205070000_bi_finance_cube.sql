-- Slice 11D: bounded, role-gated approved finance facts, no new source or approval.
create function public.merch_bi_finance_cube()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb:='[]'::jsonb; m date; r department_transport.finance_release; packet jsonb; facts jsonb; state text;
begin
 perform commercial_work.admin();
 for m in select x::date from generate_series(date_trunc('month',statement_timestamp() at time zone 'Asia/Manila')-interval '6 months',date_trunc('month',statement_timestamp() at time zone 'Asia/Manila')-interval '1 month',interval '1 month') x loop
  select * into r from department_transport.finance_release where month=m order by revision desc limit 1;
  packet:=null;facts:='[]'::jsonb;
  if r.revision is null then state:='not_approved';
  elsif r.revoked_at is not null then state:='withdrawn';
  elsif r.expires_at<=statement_timestamp() then state:='expired';
  elsif r.approved_from>statement_timestamp() then state:='scheduled';
  else
   packet:=department_transport.approved_finance_month(m,r.revision,r.digest);
   if packet is null then state:='source_changed';
   elsif packet->>'dataset' is distinct from 'merch_sales_monthly' or packet->>'month' is distinct from m::text or packet->>'revision' is distinct from r.revision::text or jsonb_typeof(packet->'rows') is distinct from 'array' then state:='invalid';
   elsif packet->>'coverage' in ('no_data','withheld') and jsonb_array_length(packet->'rows')=0 then state:=packet->>'coverage';
   elsif packet->>'coverage'='released' and jsonb_array_length(packet->'rows') between 1 and 500 then
    state:='released';
    select coalesce(jsonb_agg(jsonb_build_object('sku_id',x->>'sku_id','sold_units',x->>'sold_units','returned_units',x->>'returned_units','recognized_net_sales_centavos',x->>'recognized_net_sales_centavos','matched_cogs_centavos',x->>'matched_cogs_centavos','gross_margin_centavos',x->>'gross_margin_centavos','label',(select l.title from merch_orders.order_lines l where l.sku=x->>'sku_id' order by l.id limit 1)) order by x->>'sku_id'), '[]'::jsonb) into facts from jsonb_array_elements(packet->'rows') x;
   elsif packet->>'coverage'='released' and jsonb_array_length(packet->'rows')>500 then state:='too_large';
   else state:='invalid';end if;
  end if;
  result:=result||jsonb_build_array(jsonb_build_object('month',m,'status',state,'revision',r.revision,'through_time',r.through_time,'rows',facts));
 end loop;
 return result;
end $$;
revoke all on function public.merch_bi_finance_cube() from public,anon,authenticated,service_role;
grant execute on function public.merch_bi_finance_cube() to authenticated;

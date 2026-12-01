-- Monthly release is separately approved for the precise source digest.
create table department_transport.finance_release (
  month date not null check (extract(day from month)=1),
  revision integer not null check (revision>0),
  through_time timestamptz not null,
  digest text not null check (digest ~ '^[a-f0-9]{64}$'),
  reconciliation_ref text not null check(btrim(reconciliation_ref)<>''),
  disclosure_ref text not null check(btrim(disclosure_ref)<>''),
  approved_from timestamptz not null,
  expires_at timestamptz not null check(expires_at>approved_from),
  revoked_at timestamptz,
  primary key(month,revision)
);
alter table department_transport.finance_release enable row level security;
revoke all on department_transport.finance_release from public,anon,authenticated,service_role;

create function department_transport.finance_month_candidate(p_month date,p_revision integer,p_through timestamptz)
returns jsonb language plpgsql stable security invoker set search_path='' as $$
declare
  starts timestamptz:=p_month::timestamp at time zone 'Asia/Manila';
  ends timestamptz:=(p_month+interval '1 month') at time zone 'Asia/Manila';
  protected boolean;
  body jsonb;
begin
  if p_month is null or extract(day from p_month)<>1 or coalesce(p_revision,0)<1
    or p_through is null or p_through<ends or p_through>statement_timestamp()
    or ((p_month+interval '25 months') at time zone 'Asia/Manila')<=statement_timestamp() then return null; end if;
  if not merch_analytics.commercial_covered(p_month,(p_month+interval '1 month')::date-1) then return null; end if;

    with contributions as (
      select e.sku,e.kind,e.units,e.amount,e.cost,coalesce(e.buyer_id,o.buyer) as buyer
      from merch_analytics.commercial_events e
      left join merch_orders.order_lines l on l.id=e.line_id
      left join merch_orders.orders o on o.id=l.order_id
      where e.event_at>=starts and e.event_at<ends
    ), totals as (
      select sku as sku_id,count(distinct buyer) contributors,count(*) filter(where buyer is null) unlinked,
        coalesce(sum(units) filter(where kind='sale'),0) sold_units,
        coalesce(sum(units) filter(where kind='return'),0) returned_units,
        sum(case kind when 'sale' then amount when 'credit' then -amount else 0 end) recognized_net_sales_centavos,
        case when count(*) filter (where kind in ('sale','return') and cost is null)=0
          then sum(case kind when 'sale' then cost when 'return' then -cost else 0 end) end matched_cogs_centavos
      from contributions group by sku
    )
    select coalesce(bool_or(contributors<10 or unlinked>0),false),
      coalesce(jsonb_agg(to_jsonb(t)-'contributors'-'unlinked'||jsonb_build_object('gross_margin_centavos',
        t.recognized_net_sales_centavos-t.matched_cogs_centavos) order by t.sku_id collate "C"),'[]'::jsonb)
    into protected,body from totals t;

  return jsonb_build_object('dataset','merch_sales_monthly','version',1,
    'month',to_char(p_month,'YYYY-MM-DD'),'revision',p_revision,
    'through_time',to_char(p_through at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
    'coverage',case when protected then 'withheld' when body='[]'::jsonb then 'no_data' else 'released' end,
    'rows',case when protected then '[]'::jsonb else body end);
end $$;

create function department_transport.approved_finance_month(p_month date, p_revision int,p_digest text)
returns jsonb language sql stable security invoker set search_path='' as $$
  with latest as (
    select * from department_transport.finance_release
    where month=p_month order by revision desc limit 1
  ), selected as materialized (
    select department_transport.finance_month_candidate(month,revision,through_time) packet
    from latest where revision=p_revision and digest=p_digest and revoked_at is null
      and now()>=approved_from and now()<expires_at
  )
  select packet from selected
  where encode(sha256(convert_to(packet::text,'UTF8')),'hex')=p_digest
$$;
revoke all on function department_transport.finance_month_candidate(date,int,timestamptz),
 department_transport.approved_finance_month(date,int,text) from public,anon,authenticated,service_role;

create or replace function public.approved_department_packet(p_project text,p_dataset text,p_period date,p_revision integer,
 p_permission uuid,p_digest text,p_expires bigint,p_signature text)
returns jsonb language plpgsql stable strict security definer set search_path='' as $$
declare message text; k bytea; packet jsonb; epoch_now bigint:=floor(extract(epoch from statement_timestamp()))::bigint;
begin
 if p_dataset not in ('merch_inventory_daily','merch_sales_monthly') or p_signature !~ '^[0-9a-f]{128}$' or p_digest !~ '^[0-9a-f]{64}$'
   or p_revision<1 or p_expires<=epoch_now or p_expires>epoch_now+120 then return null; end if;
 select verify_key into k from department_transport.hq_verifier where project_ref=p_project;
 if not found then return null; end if;
 message:=concat_ws('|','loxada-transfer-v1',p_project,p_dataset,to_char(p_period,'YYYY-MM-DD'),p_revision,p_permission,p_digest,p_expires);
 if not pgsodium.crypto_sign_verify_detached(decode(p_signature,'hex'),convert_to(message,'UTF8'),k) then return null; end if;
 if p_dataset='merch_sales_monthly' then
   return department_transport.approved_finance_month(p_period,p_revision,p_digest);
 end if;
 packet:=merch_analytics.inventory_export_candidate(p_period);
 if packet->>'dataset'=p_dataset and packet->>'revision'=p_revision::text
   and coalesce(packet->>'month',packet->>'day')=to_char(p_period,'YYYY-MM-DD')
   and encode(sha256(convert_to(packet::text,'UTF8')),'hex')=p_digest then return packet; end if;
 return null;
end $$;
revoke all on function public.approved_department_packet(text,text,date,integer,uuid,text,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.approved_department_packet(text,text,date,integer,uuid,text,bigint,text) to anon;

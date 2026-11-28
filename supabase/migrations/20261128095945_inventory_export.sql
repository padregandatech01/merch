-- One reviewed partition covers the entire department's closed Manila day.
-- Preparers compare the exact SKU/location/revision manifest to an independent warehouse census.
create table merch_analytics.inventory_export_review (
  day date not null,
  revision integer not null check(revision>0),
  through_time timestamptz not null check(isfinite(through_time)),
  coverage text not null check(coverage in ('released','withheld','no_data')),
  scope_manifest jsonb not null check(jsonb_typeof(scope_manifest)='array'),
  scope_review_ref text not null check(length(btrim(scope_review_ref)) between 1 and 200),
  disclosure_review_ref text not null check(length(btrim(disclosure_review_ref)) between 1 and 200),
  primary key(day,revision)
);
create table merch_analytics.inventory_export_permission (
  permission_id uuid primary key default gen_random_uuid(),
  day date not null,
  revision integer not null,
  content_digest text not null check(content_digest ~ '^[0-9a-f]{64}$'),
  decision_ref text not null check(length(btrim(decision_ref)) between 1 and 200),
  audience_ref text not null check(length(btrim(audience_ref)) between 1 and 200),
  purpose_ref text not null check(length(btrim(purpose_ref)) between 1 and 200),
  valid_from timestamptz not null,
  valid_until timestamptz not null check(isfinite(valid_until) and valid_until>valid_from),
  revoked_at timestamptz,
  foreign key(day,revision) references merch_analytics.inventory_export_review
);
create index inventory_export_permission_lookup on merch_analytics.inventory_export_permission(day,revision,content_digest);
alter table merch_analytics.inventory_export_permission enable row level security;
alter table merch_analytics.inventory_export_review enable row level security;
revoke all on merch_analytics.inventory_export_permission,merch_analytics.inventory_export_review from public,anon,authenticated,service_role;

create function merch_analytics.prepare_inventory_export(p_day date)
returns jsonb language sql stable security invoker set search_path='' as $$
  with review as (
    select * from merch_analytics.inventory_export_review where day=p_day order by revision desc limit 1
  ), latest as (
    select distinct on(sku_id,warehouse_id) * from merch_analytics.inventory_day
      where snapshot_day=p_day order by sku_id,warehouse_id,revision desc
  ), contents as (
    select coalesce(jsonb_agg(jsonb_build_object('sku_id',sku_id,'warehouse_id',warehouse_id,'revision',revision)
      order by sku_id collate "C",warehouse_id collate "C"),'[]'::jsonb) manifest,
      coalesce(jsonb_agg(jsonb_build_object('sku_id',sku_id,'warehouse_id',warehouse_id,
        'on_hand',on_hand,'reserved',reserved,'quarantined',quarantined,'available',available,
        'inventory_value_centavos',inventory_value_centavos)
        order by sku_id collate "C",warehouse_id collate "C"),'[]'::jsonb) payload,
      count(*) n from latest
  )
  select jsonb_build_object('dataset','merch_inventory_daily','version',1,
    'day',to_char(r.day,'YYYY-MM-DD'),'revision',r.revision,'through_time',
    to_char(r.through_time at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),'coverage',r.coverage,
    'rows',case when r.coverage='released' then c.payload else '[]'::jsonb end)
  from review r cross join contents c where r.scope_manifest=c.manifest
    and r.through_time >= ((p_day+1)::timestamp at time zone 'Asia/Manila') and r.through_time<=statement_timestamp()
    and statement_timestamp() < (((p_day+1)::timestamp + interval '24 months') at time zone 'Asia/Manila')
    and (r.coverage='withheld' or (r.coverage='no_data' and c.n=0) or (r.coverage='released' and c.n>0));
$$;
-- Trusted transport sees only the latest exact currently permitted packet.
create function merch_analytics.inventory_export_candidate(p_day date)
returns jsonb language sql stable security definer set search_path='' as $$
  with packet as materialized (select merch_analytics.prepare_inventory_export(p_day) as payload)
  select payload from packet where exists (
    select 1 from merch_analytics.inventory_export_permission p
    where p.day=p_day and p.revision=(payload->>'revision')::integer and p.revoked_at is null
      and statement_timestamp()>=p.valid_from and statement_timestamp()<p.valid_until
      and p.content_digest=encode(sha256(convert_to(payload::text,'UTF8')),'hex')
  );
$$;
revoke all on function merch_analytics.prepare_inventory_export(date),merch_analytics.inventory_export_candidate(date) from public,anon,authenticated,service_role;
create role merch_transfer_reader nologin;
grant usage on schema merch_analytics to merch_transfer_reader;
grant execute on function merch_analytics.inventory_export_candidate(date) to merch_transfer_reader;

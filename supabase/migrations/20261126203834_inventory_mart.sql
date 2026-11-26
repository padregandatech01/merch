-- Complete replacement of one reviewed SKU/location/day partition. Prior revisions remain auditable.
create schema merch_analytics;
revoke all on schema merch_analytics from public,anon,authenticated,service_role;

create table merch_analytics.inventory_day (
  sku_id text not null check(length(btrim(sku_id)) between 1 and 160),
  warehouse_id text not null check(length(btrim(warehouse_id)) between 1 and 160),
  snapshot_day date not null,
  revision integer not null check(revision>0),
  run_ref text not null check(length(btrim(run_ref)) between 1 and 200),
  manifest_ref text not null check(length(btrim(manifest_ref)) between 1 and 200),
  reconciliation_ref text not null check(length(btrim(reconciliation_ref)) between 1 and 200),
  loaded_at timestamptz not null default now(),
  opening_units integer not null check(opening_units>=0),
  received_units integer not null check(received_units>=0),
  removed_units integer not null check(removed_units>=0),
  on_hand integer not null check(on_hand>=0 and on_hand=opening_units::bigint+received_units-removed_units),
  unpaid_held integer not null check(unpaid_held>=0),
  paid_allocated integer not null check(paid_allocated>=0),
  quarantined integer not null check(quarantined>=0),
  reserved integer generated always as (unpaid_held+paid_allocated) stored,
  available integer generated always as (on_hand-quarantined-unpaid_held-paid_allocated) stored,
  inventory_value_centavos bigint check(inventory_value_centavos>=0),
  primary key(snapshot_day,sku_id,warehouse_id,revision),
  check(available>=0)
);
alter table merch_analytics.inventory_day enable row level security;
revoke all on merch_analytics.inventory_day from public,anon,authenticated,service_role;

create function merch_analytics.load_inventory_day(p_day date,p_sku text,p_warehouse text,p_revision int,
  p_run text,p_manifest text,p_reconciliation text,p_open int,p_received int,p_removed int,p_on_hand int,
  p_unpaid int,p_paid int,p_quarantined int,p_value bigint) returns void
language plpgsql security definer set search_path='' as $$
declare
  previous merch_analytics.inventory_day%rowtype;
begin
  if p_day >= (now() at time zone 'Asia/Manila')::date then raise exception 'Snapshot day must have closed'; end if;
  perform pg_advisory_xact_lock(hashtextextended(jsonb_build_array(p_day,p_sku,p_warehouse)::text,0));
  select * into previous from merch_analytics.inventory_day
    where snapshot_day=p_day and sku_id=p_sku and warehouse_id=p_warehouse order by revision desc limit 1;
  if found and p_revision=previous.revision and
    row(p_run,p_manifest,p_reconciliation,p_open,p_received,p_removed,p_on_hand,p_unpaid,p_paid,p_quarantined,p_value)
    is not distinct from row(previous.run_ref,previous.manifest_ref,previous.reconciliation_ref,previous.opening_units,
      previous.received_units,previous.removed_units,previous.on_hand,previous.unpaid_held,previous.paid_allocated,
      previous.quarantined,previous.inventory_value_centavos) then return; end if;
  if p_revision <> coalesce(previous.revision,0)+1 then raise exception 'Unexpected inventory revision'; end if;
  insert into merch_analytics.inventory_day(sku_id,warehouse_id,snapshot_day,revision,run_ref,manifest_ref,
    reconciliation_ref,opening_units,received_units,removed_units,on_hand,unpaid_held,paid_allocated,quarantined,inventory_value_centavos)
    values(p_sku,p_warehouse,p_day,p_revision,p_run,p_manifest,p_reconciliation,p_open,p_received,p_removed,
      p_on_hand,p_unpaid,p_paid,p_quarantined,p_value);
end $$;
revoke all on all functions in schema merch_analytics from public,authenticated,anon;
grant usage on schema merch_analytics to service_role;
grant execute on all functions in schema merch_analytics to service_role;

create function public.merch_inventory_snapshot(p_day date,p_sku text,p_warehouse text) returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
  if not exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id
    where s.user_id=auth.uid() and s.role='dept_admin' and u.email_confirmed_at is not null) then raise insufficient_privilege; end if;
  return (with day_choice as (select coalesce(p_day,max(snapshot_day)) d from merch_analytics.inventory_day),
  latest as (select distinct on(sku_id,warehouse_id) i.* from merch_analytics.inventory_day i
    where snapshot_day=(select d from day_choice) order by sku_id,warehouse_id,revision desc)
  select jsonb_build_object('day',(select d from day_choice),
    'skus',(select jsonb_agg(distinct sku_id order by sku_id) from latest),
    'warehouses',(select jsonb_agg(distinct warehouse_id order by warehouse_id) from latest),
    'rows',(select jsonb_agg(jsonb_build_object('sku',sku_id,'warehouse',warehouse_id,'on_hand',on_hand,
      'reserved',reserved,'quarantined',quarantined,'available',available,'value',inventory_value_centavos::text)
      order by sku_id,warehouse_id) from latest where (p_sku is null or sku_id=p_sku) and (p_warehouse is null or warehouse_id=p_warehouse))));
end $$;
revoke all on function public.merch_inventory_snapshot(date,text,text) from public,anon,service_role;
grant execute on function public.merch_inventory_snapshot(date,text,text) to authenticated;

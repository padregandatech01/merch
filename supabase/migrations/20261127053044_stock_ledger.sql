create schema merch_stock;
revoke all on schema merch_stock from public,anon,authenticated,service_role;
create domain merch_stock.ref as text check(length(btrim(value)) between 1 and 200 and value=btrim(value));

-- Written only by the trusted integration after source matching and independent inspection.
create table merch_stock.lots (
  lot_id merch_stock.ref primary key,
  sku merch_stock.ref not null,
  warehouse merch_stock.ref not null,
  check(length(sku)<=160 and length(warehouse)<=160),
  acquisition text not null check(acquisition in ('wholesale','manufactured')),
  contract_ref merch_stock.ref not null,
  inspection_line_ref merch_stock.ref unique not null,
  ownership_ref merch_stock.ref not null,
  eligibility_ref merch_stock.ref,
  accepted integer not null check(accepted>=0),
  quarantined integer not null check(quarantined>=0),
  accepted_at timestamptz not null check(isfinite(accepted_at)),
  check(accepted::bigint+quarantined between 1 and 2147483647),
  check(accepted=0 or eligibility_ref is not null)
);
create index on merch_stock.lots(warehouse,sku);
create table merch_stock.movements (
  event_ref merch_stock.ref primary key,
  lot_id merch_stock.ref not null references merch_stock.lots,
  kind text not null check(kind in ('receipt','quarantine','release_quarantine','reserve','release_hold','commit_paid','release_paid','dispatch','loss','quarantine_loss','accepted_return')),
  occurred_at timestamptz not null check(isfinite(occurred_at)),
  recorded_at timestamptz not null default clock_timestamp(),
  authority_ref merch_stock.ref not null,
  units integer not null check(units>0),
  on_hand_delta integer not null,
  quarantine_delta integer not null,
  unpaid_delta integer not null,
  paid_delta integer not null
);
create index on merch_stock.movements(lot_id,occurred_at);
create table merch_stock.closes (
  sku merch_stock.ref not null,
  warehouse merch_stock.ref not null,
  snapshot_day date not null,
  reconciliation_ref merch_stock.ref unique not null,
  coverage_ref merch_stock.ref not null,
  counted integer not null check(counted>=0),
  quarantined integer not null check(quarantined>=0),
  unpaid integer not null check(unpaid>=0),
  paid integer not null check(paid>=0),
  carrying_value bigint check(carrying_value>=0),
  cost_basis_ref merch_stock.ref,
  check((carrying_value is null)=(cost_basis_ref is null)),
  primary key(sku,warehouse,snapshot_day)
);
create function merch_stock.lock_scope(p_sku text,p_warehouse text) returns void
language sql volatile set search_path='' as $$
 select pg_advisory_xact_lock(hashtextextended(jsonb_build_array('stock',p_sku,p_warehouse)::text,0))
$$;
create function merch_stock.guard_movement() returns trigger language plpgsql set search_path='' as $$
declare
  lot merch_stock.lots%rowtype;
  h bigint; q bigint; u bigint; p bigint; last_event timestamptz;
begin
  select * into strict lot from merch_stock.lots where lot_id=new.lot_id;
  perform merch_stock.lock_scope(lot.sku,lot.warehouse);
  if new.occurred_at>clock_timestamp() or new.occurred_at<lot.accepted_at then raise exception 'Invalid movement time'; end if;
  if exists(select 1 from merch_stock.closes where sku=lot.sku and warehouse=lot.warehouse
    and snapshot_day >= (new.occurred_at at time zone 'Asia/Manila')::date) then raise exception 'Closed day requires a reviewed restatement'; end if;
  select coalesce(sum(on_hand_delta),0),coalesce(sum(quarantine_delta),0),coalesce(sum(unpaid_delta),0),coalesce(sum(paid_delta),0),max(occurred_at)
    into h,q,u,p,last_event from merch_stock.movements where lot_id=lot.lot_id;
  if new.occurred_at<last_event then raise exception 'Movement precedes an existing lot movement'; end if;
  new.on_hand_delta:=0; new.quarantine_delta:=0; new.unpaid_delta:=0; new.paid_delta:=0;
  case new.kind
    when 'receipt' then
      if last_event is not null or new.units<>lot.accepted+lot.quarantined then raise exception 'Receipt must match the inspected owned lot'; end if;
      new.on_hand_delta:=new.units; new.quarantine_delta:=lot.quarantined;
    when 'quarantine' then new.quarantine_delta:=new.units;
    when 'release_quarantine' then new.quarantine_delta:=-new.units;
    when 'reserve' then new.unpaid_delta:=new.units;
    when 'release_hold' then new.unpaid_delta:=-new.units;
    when 'commit_paid' then new.unpaid_delta:=-new.units; new.paid_delta:=new.units;
    when 'release_paid' then new.paid_delta:=-new.units;
    when 'dispatch' then new.paid_delta:=-new.units; new.on_hand_delta:=-new.units;
    when 'loss' then new.on_hand_delta:=-new.units;
    when 'quarantine_loss' then new.on_hand_delta:=-new.units; new.quarantine_delta:=-new.units;
    when 'accepted_return' then new.on_hand_delta:=new.units; new.quarantine_delta:=new.units;
    else raise exception 'Unknown movement';
  end case;
  h:=h+new.on_hand_delta; q:=q+new.quarantine_delta; u:=u+new.unpaid_delta; p:=p+new.paid_delta;
  if least(h,q,u,p,h-q-u-p)<0 then raise exception 'Movement would exceed eligible lot stock'; end if;
  return new;
end $$;
create trigger guard_event before insert on merch_stock.movements for each row execute function merch_stock.guard_movement();
create function merch_stock.receive_lot() returns trigger language plpgsql set search_path='' as $$
begin
  insert into merch_stock.movements(event_ref,lot_id,kind,occurred_at,authority_ref,units)
  values('receipt/'||encode(sha256(convert_to(new.lot_id,'UTF8')),'hex'),new.lot_id,'receipt',new.accepted_at,new.inspection_line_ref,new.accepted+new.quarantined);
  return new;
end $$;
create trigger receive_lot after insert on merch_stock.lots for each row execute function merch_stock.receive_lot();

create function merch_stock.publish_close() returns trigger language plpgsql set search_path='' as $$
declare
  day_start timestamptz:=new.snapshot_day::timestamp at time zone 'Asia/Manila';
  day_end timestamptz:=(new.snapshot_day+1)::timestamp at time zone 'Asia/Manila';
  opening bigint; receipts bigint; removals bigint; h bigint; q bigint; u bigint; p bigint;
  evidence_count bigint; next_revision integer;
begin
  perform merch_stock.lock_scope(new.sku,new.warehouse);
  if day_end>now() then raise exception 'Day is still open'; end if;
  select count(*),coalesce(sum(on_hand_delta) filter(where occurred_at<day_start),0),
    coalesce(sum(on_hand_delta) filter(where occurred_at>=day_start and on_hand_delta>0),0),
    coalesce(-sum(on_hand_delta) filter(where occurred_at>=day_start and on_hand_delta<0),0),
    coalesce(sum(on_hand_delta),0),coalesce(sum(quarantine_delta),0),coalesce(sum(unpaid_delta),0),coalesce(sum(paid_delta),0)
  into evidence_count,opening,receipts,removals,h,q,u,p from merch_stock.movements m join merch_stock.lots l using(lot_id)
  where l.sku=new.sku and l.warehouse=new.warehouse and occurred_at<day_end;
  if evidence_count=0 or row(h,q,u,p) is distinct from row(new.counted::bigint,new.quarantined::bigint,new.unpaid::bigint,new.paid::bigint)
    then raise exception 'Ledger and independently verified close disagree or lack coverage'; end if;
  select coalesce(max(revision),0)+1 into next_revision from merch_analytics.inventory_day
    where sku_id=new.sku and warehouse_id=new.warehouse and snapshot_day=new.snapshot_day;
  perform merch_analytics.load_inventory_day(new.snapshot_day,new.sku,new.warehouse,next_revision,new.reconciliation_ref,
    new.coverage_ref,new.reconciliation_ref,opening::int,receipts::int,removals::int,h::int,u::int,p::int,q::int,new.carrying_value);
  return new;
end $$;
create trigger publish_close after insert on merch_stock.closes for each row execute function merch_stock.publish_close();

-- Service writes pass through a narrow definer function. No UPDATE or DELETE path to the ledger.
create function merch_stock.record_evidence(p_type text,p_record jsonb) returns text
language plpgsql security definer set search_path='' as $$
declare
  source merch_stock.lots; move merch_stock.movements; closing merch_stock.closes; existing jsonb;
begin
  if p_type='lot' then
    source:=jsonb_populate_record(null::merch_stock.lots,p_record);
    perform merch_stock.lock_scope(source.sku,source.warehouse);
    select to_jsonb(l) into existing from merch_stock.lots l where lot_id=source.lot_id;
    if existing is not null then
      if existing=to_jsonb(source) then return 'already_recorded'; end if;
      raise exception 'Conflicting lot identity';
    end if;
    insert into merch_stock.lots select (source).*;
  elsif p_type='movement' then
    move:=jsonb_populate_record(null::merch_stock.movements,p_record);
    select * into strict source from merch_stock.lots where lot_id=move.lot_id;
    perform merch_stock.lock_scope(source.sku,source.warehouse);
    if move.kind='receipt' then raise exception 'Receive inspected lots through lot intake'; end if;
    select to_jsonb(m) into existing from merch_stock.movements m where event_ref=move.event_ref;
    if existing is not null then
      if existing @> jsonb_build_object('lot_id',move.lot_id,'kind',move.kind,'occurred_at',move.occurred_at,
        'authority_ref',move.authority_ref,'units',move.units) then return 'already_recorded'; end if;
      raise exception 'Conflicting movement identity';
    end if;
    insert into merch_stock.movements(event_ref,lot_id,kind,occurred_at,authority_ref,units)
      values(move.event_ref,move.lot_id,move.kind,move.occurred_at,move.authority_ref,move.units);
  elsif p_type='close' then
    closing:=jsonb_populate_record(null::merch_stock.closes,p_record);
    perform merch_stock.lock_scope(closing.sku,closing.warehouse);
    select to_jsonb(c) into existing from merch_stock.closes c where c.sku=closing.sku and c.warehouse=closing.warehouse and c.snapshot_day=closing.snapshot_day;
    if existing is not null then
      if existing=to_jsonb(closing) then return 'already_recorded'; end if;
      raise exception 'Conflicting close requires reviewed restatement';
    end if;
    insert into merch_stock.closes select (closing).*;
  else raise exception 'Unknown evidence type'; end if;
  return 'recorded';
end $$;
alter table merch_stock.lots enable row level security;
alter table merch_stock.movements enable row level security;
alter table merch_stock.closes enable row level security;
revoke all on all tables in schema merch_stock from public,anon,authenticated,service_role;
revoke all on all functions in schema merch_stock from public,anon,authenticated,service_role;
grant usage on schema merch_stock to service_role;
grant execute on function merch_stock.record_evidence(text,jsonb) to service_role;

create function public.merch_record_stock_evidence(p_type text,p_record jsonb) returns text
language sql security invoker set search_path='' as $$
  select merch_stock.record_evidence(p_type,p_record)
$$;
revoke all on function public.merch_record_stock_evidence(text,jsonb) from public,anon,authenticated;
grant execute on function public.merch_record_stock_evidence(text,jsonb) to service_role;

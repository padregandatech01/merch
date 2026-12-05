-- PENDING REVIEW: test on a disposable fully migrated database before numbering/installing.
-- Narrow full-acceptance path. No partial acceptance, rejected or sample stock.
create table merch_stock.procurement_intake (
 delivery_id uuid primary key references commercial_work.delivery,
 lot_id merch_stock.ref not null unique references merch_stock.lots,
 actor uuid not null references auth.users(id),
 recorded_at timestamptz not null default statement_timestamp()
);
alter table merch_stock.procurement_intake enable row level security;
revoke all on merch_stock.procurement_intake from public,anon,authenticated,service_role;

-- Preserve the actor and exact source receipt behind initial retail terms.
create table merch_stock.procurement_retail_review (
 terms_id uuid primary key references merch_products.terms,
 delivery_id uuid not null unique references merch_stock.procurement_intake,
 reviewer_id uuid not null references auth.users(id),
 recorded_at timestamptz not null default statement_timestamp()
);
alter table merch_stock.procurement_retail_review enable row level security;
revoke all on merch_stock.procurement_retail_review from public,anon,authenticated,service_role;

create function public.merch_accepted_stock_queue(p_page integer,p_delivery uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid;
begin
 actor:=commercial_work.admin();
 if p_page is null or p_page not between 1 and 100000 then raise exception 'Invalid page';end if;
 return jsonb_build_object('warehouses',coalesce((select jsonb_agg(w.warehouse order by w.warehouse) from merch_orders.warehouse_delegations w where w.user_id=actor and w.revoked_at is null and w.valid_until>now()),'[]'::jsonb),
 'rows',coalesce((select jsonb_agg(to_jsonb(z) order by accepted_at desc,delivery_id) from (
 select d.id delivery_id,r.id request_id,r.item_id,r.revision,r.stage,v.title,d.subject_ref sku,
 a.accepted_units,d.quantity,a.payable,a.acceptance_ref,c.contract_ref,a.recorded_at accepted_at,
 l.lot_id,l.warehouse,k.unit_cost_centavos,
 coalesce(pi.delivery_id is not null and k.unit_cost_centavos>0 and commercial_work.allowed(actor,'rights') and commercial_work.allowed(actor,'finance')
  and actor not in (r.requested_by,d.submitted_by) and not commercial_work.short_close_hold(r.id) and commercial_work.cancellation_state(r.id) is null
  and not exists(select 1 from merch_products.terms pt where pt.sku=l.sku),false) as can_prepare_terms,
 case when l.lot_id is not null then case when k.lot_id is null then 'cost_missing' when pi.delivery_id is null then 'legacy_received' else 'received' end
 when a.accepted_units<>d.quantity or a.accepted_units<=0 then 'special_review'
 when commercial_work.short_close_hold(r.id) or commercial_work.cancellation_state(r.id) is not null then 'contract_hold'
 when actor in (r.requested_by,d.submitted_by) or not commercial_work.allowed(actor,'acceptance') or not commercial_work.allowed(actor,'finance') then 'independent_review'
 when not exists(select 1 from merch_orders.warehouse_delegations w where w.user_id=actor and w.revoked_at is null and w.valid_until>now()) then 'warehouse_review'
 else 'ready' end state
 from commercial_work.delivery d join commercial_work.acceptance a on a.delivery_id=d.id
 join commercial_work.request r on r.id=d.request_id join commercial_work.contract c on c.request_id=r.id
 join supply_work.revisions v on v.item_id=r.item_id and v.revision=r.revision
 left join merch_stock.lots l on l.inspection_line_ref=a.acceptance_ref and l.contract_ref=c.contract_ref and l.sku=d.subject_ref
 left join merch_orders.lot_cost k on k.lot_id=l.lot_id
 left join merch_stock.procurement_intake pi on pi.delivery_id=d.id and pi.lot_id=l.lot_id
 where r.stage in ('wholesale','bulk') and (p_delivery is null or d.id=p_delivery)
 order by a.recorded_at desc,d.id limit 26 offset ((p_page-1)*25)
 ) z),'[]'::jsonb));
end $$;

create function public.merch_receive_accepted_stock(p_delivery uuid,p_warehouse text,p_ownership text,p_eligibility text,p_unit_cost bigint,p_finance text)
returns text language plpgsql security definer set search_path='' as $$
declare actor uuid; d commercial_work.delivery; a commercial_work.acceptance; r commercial_work.request; c commercial_work.contract; k text; prior merch_stock.lots; cost merch_orders.lot_cost;
begin
 actor:=commercial_work.admin();
 perform 1 from public.staff_roles where user_id=actor and role='dept_admin' for share;
 perform 1 from commercial_work.delegation where user_id=actor and scope in ('acceptance','finance') order by scope for share;
 perform 1 from merch_orders.warehouse_delegations where user_id=actor and warehouse=p_warehouse and revoked_at is null and valid_until>now() for share;
 if not found or not commercial_work.allowed(actor,'acceptance') or not commercial_work.allowed(actor,'finance') then raise insufficient_privilege;end if;
 select * into strict d from commercial_work.delivery where id=p_delivery;
 select * into strict r from commercial_work.request where id=d.request_id for update;
 select * into strict c from commercial_work.contract where request_id=r.id for share;
 select * into strict a from commercial_work.acceptance where delivery_id=d.id for share;
 if r.stage not in ('wholesale','bulk') or actor in (r.requested_by,d.submitted_by) or a.accepted_units<>d.quantity or d.quantity<=0
 or commercial_work.short_close_hold(r.id) or commercial_work.cancellation_state(r.id) is not null
 then raise exception 'Independent full accepted delivery required';end if;
 if p_unit_cost is null or p_unit_cost not between 1 and 100000000 or p_unit_cost::numeric*d.quantity<a.payable
 or exists(select 1 from unnest(array[p_ownership,p_eligibility,p_finance]) s where length(btrim(coalesce(s,''))) not between 1 and 200)
 or length(btrim(coalesce(p_warehouse,''))) not between 1 and 160 then raise exception 'Verified landed cost and ownership evidence required';end if;
 k:='contract-delivery/'||d.id;
 perform merch_stock.lock_scope(d.subject_ref,p_warehouse);
 select * into prior from merch_stock.lots where inspection_line_ref=a.acceptance_ref;
 if found then
  select * into cost from merch_orders.lot_cost where lot_id=prior.lot_id;
  if prior.lot_id=k and prior.contract_ref=c.contract_ref and prior.sku=d.subject_ref and prior.warehouse=p_warehouse and prior.accepted=d.quantity and prior.quarantined=0
  and prior.ownership_ref=btrim(p_ownership) and prior.eligibility_ref=btrim(p_eligibility)
  and cost.unit_cost_centavos=p_unit_cost and cost.finance_ref=btrim(p_finance)
  and exists(select 1 from merch_stock.procurement_intake where delivery_id=d.id and lot_id=k) then return k;end if;
  raise exception 'Existing receipt requires separate reconciliation';
 end if;
 -- Original acceptance time is immutable; never move an old receipt into an open day.
 -- Existing lot/receipt triggers enforce contract scope, stock conservation and closed-day rules.
 insert into merch_stock.lots(lot_id,sku,warehouse,acquisition,contract_ref,inspection_line_ref,ownership_ref,eligibility_ref,accepted,quarantined,accepted_at)
 values(k,d.subject_ref,p_warehouse,case r.stage when 'wholesale' then 'wholesale' else 'manufactured' end,c.contract_ref,a.acceptance_ref,btrim(p_ownership),btrim(p_eligibility),a.accepted_units,0,a.recorded_at);
 insert into merch_orders.lot_cost(lot_id,unit_cost_centavos,finance_ref) values(k,p_unit_cost,btrim(p_finance));
 insert into merch_stock.procurement_intake(delivery_id,lot_id,actor) values(d.id,k,actor);
 return k;
end $$;

-- Retail terms remain a separate rights/finance decision. Reuse the existing writer,
-- never publish a listing or alter stock automatically.
create function public.merch_prepare_received_product(p_id uuid,p_delivery uuid,p_lot text,p_title text,p_category text,p_price integer,p_net integer,
 p_rights text,p_price_ref text,p_from timestamptz,p_until timestamptz)
returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid; l merch_stock.lots; d commercial_work.delivery; r commercial_work.request; v supply_work.revisions; receipt merch_stock.procurement_intake; prior merch_stock.procurement_retail_review; result_id uuid;
begin
 actor:=commercial_work.admin();
 perform 1 from public.staff_roles where user_id=actor and role='dept_admin' for share;
 perform 1 from commercial_work.delegation where user_id=actor and scope in ('rights','finance') order by scope for share;
 if not commercial_work.allowed(actor,'rights') or not commercial_work.allowed(actor,'finance') then raise insufficient_privilege;end if;
 select * into strict receipt from merch_stock.procurement_intake where delivery_id=p_delivery and lot_id=p_lot;
 select * into strict d from commercial_work.delivery where id=receipt.delivery_id;
 select * into strict r from commercial_work.request where id=d.request_id for share;
 select * into strict l from merch_stock.lots where lot_id=p_lot;
 select * into strict v from supply_work.revisions where item_id=r.item_id and revision=r.revision;
 if actor in (r.requested_by,d.submitted_by) or r.stage not in ('wholesale','bulk') or commercial_work.short_close_hold(r.id) or commercial_work.cancellation_state(r.id) is not null
 or not exists(select 1 from merch_orders.lot_cost c where c.lot_id=l.lot_id and c.unit_cost_centavos>0) then raise insufficient_privilege;end if;
 if p_id is null or length(btrim(coalesce(p_title,''))) not between 1 and 180 or p_category not in ('Art prints','Apparel')
 or p_price is null or p_price not between 1 and 100000000 or p_net is null or p_net not between 0 and p_price
 or p_from is null or p_until is null or not isfinite(p_from) or not isfinite(p_until) or p_until<=greatest(now(),p_from)
 or exists(select 1 from unnest(array[p_rights,p_price_ref]) x where length(btrim(coalesce(x,''))) not between 1 and 200)
 then raise exception 'Verified retail terms required';end if;
 if r.stage='wholesale' and p_category is distinct from (case v.fields->>'category' when 'ART_PRINT' then 'Art prints' when 'APPAREL' then 'Apparel' end) then raise exception 'Category must match supplier offer';end if;
 -- Serialize initial terms against the existing product publication lock. Later price changes and legacy terms require reviewed amendment.
 perform pg_advisory_xact_lock(hashtextextended('merch-product/'||l.sku,0));
 select * into prior from merch_stock.procurement_retail_review where delivery_id=p_delivery;
 if found then
  if prior.terms_id is distinct from p_id or prior.reviewer_id is distinct from actor then raise exception 'Initial retail review already recorded';end if;
 elsif exists(select 1 from merch_products.terms where sku=l.sku) then raise exception 'Existing SKU terms require reviewed amendment';end if;
 result_id:=public.merch_register_product_terms(p_id,l.sku,l.warehouse,btrim(p_title),p_category,p_price,p_net,btrim(p_rights),btrim(p_price_ref),l.lot_id,p_from,p_until);
 insert into merch_stock.procurement_retail_review(terms_id,delivery_id,reviewer_id) values(result_id,p_delivery,actor) on conflict(terms_id) do nothing;
 return result_id;
end $$;
revoke all on function public.merch_accepted_stock_queue(integer,uuid),public.merch_receive_accepted_stock(uuid,text,text,text,bigint,text),
 public.merch_prepare_received_product(uuid,uuid,text,text,text,integer,integer,text,text,timestamptz,timestamptz)
 from public,anon,authenticated,service_role;
grant execute on function public.merch_accepted_stock_queue(integer,uuid),public.merch_receive_accepted_stock(uuid,text,text,text,bigint,text),
 public.merch_prepare_received_product(uuid,uuid,text,text,text,integer,integer,text,text,timestamptz,timestamptz) to authenticated;

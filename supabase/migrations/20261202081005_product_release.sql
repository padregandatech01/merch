create schema merch_products;
revoke all on schema merch_products from public,anon,authenticated,service_role;

-- Immutable approved terms. The trusted rights/finance source attests to the exact product and price.
create table merch_products.terms (
 id uuid primary key, sku merch_stock.ref not null, warehouse merch_stock.ref not null,
 title text not null check(length(btrim(title)) between 1 and 180),
 category text not null check(category in ('Art prints','Apparel')),
 price_centavos int not null check(price_centavos>0), net_centavos int not null check(net_centavos between 0 and price_centavos),
 authority_ref merch_stock.ref not null, price_ref merch_stock.ref not null, accepted_lot merch_stock.ref not null references merch_stock.lots(lot_id),
 valid_from timestamptz not null check(isfinite(valid_from)),valid_until timestamptz not null check(isfinite(valid_until) and valid_until>valid_from),
 recorded_at timestamptz not null default clock_timestamp()
);
create index on merch_products.terms(sku,warehouse);
create table merch_products.releases (
 listing_id uuid primary key references customer_catalog.listings, sku text unique not null, warehouse text not null,
 terms_id uuid not null references merch_products.terms, revision int not null check(revision>0),
 status text not null check(status in ('live','paused','withdrawn'))
);
create table merch_products.decisions (
 id uuid primary key,terms_id uuid not null references merch_products.terms,sku text not null,expected int not null,
 action text not null check(action in ('publish','pause','withdraw')),reason text not null,actor uuid not null,recorded_at timestamptz not null default clock_timestamp()
);
create index on merch_products.decisions(terms_id,action);
create function public.merch_register_product_terms(p_id uuid,p_sku text,p_warehouse text,p_title text,p_category text,
 p_price int,p_net int,p_authority text,p_price_ref text,p_lot text,p_from timestamptz,p_until timestamptz)
returns uuid language plpgsql security definer set search_path='' as $$
declare t merch_products.terms;
begin
 if not exists(select 1 from merch_stock.lots l join merch_stock.movements m on m.lot_id=l.lot_id and m.kind='receipt'
  where l.lot_id=p_lot and l.sku=p_sku and l.warehouse=p_warehouse and l.accepted>0 and l.eligibility_ref is not null) then raise exception 'Accepted inspected lot required';end if;
 insert into merch_products.terms(id,sku,warehouse,title,category,price_centavos,net_centavos,authority_ref,price_ref,accepted_lot,valid_from,valid_until)
 values(p_id,p_sku,p_warehouse,btrim(p_title),p_category,p_price,p_net,p_authority,p_price_ref,p_lot,p_from,p_until) on conflict(id) do nothing;
 select * into strict t from merch_products.terms where id=p_id;
 if (t.sku,t.warehouse,t.title,t.category,t.price_centavos,t.net_centavos,t.authority_ref,t.price_ref,t.accepted_lot,t.valid_from,t.valid_until)
 is distinct from (p_sku,p_warehouse,btrim(p_title),p_category,p_price,p_net,p_authority,p_price_ref,p_lot,p_from,p_until) then raise exception 'Conflicting product terms';end if;
 return p_id;
end $$;
create function merch_products.stock(p_sku text,p_warehouse text)
returns table(on_hand bigint,quarantined bigint,unpaid bigint,paid bigint) language sql stable set search_path='' as $$
 select coalesce(sum(m.on_hand_delta),0),coalesce(sum(m.quarantine_delta),0),coalesce(sum(m.unpaid_delta),0),coalesce(sum(m.paid_delta),0)
 from merch_stock.lots l join merch_stock.movements m using(lot_id) where l.sku=p_sku and l.warehouse=p_warehouse
$$;
create function merch_products.sync_stock() returns trigger language plpgsql security definer set search_path='' as $$
declare l merch_stock.lots; r merch_products.releases;
begin
 select * into strict l from merch_stock.lots where lot_id=new.lot_id;
 select * into r from merch_products.releases where sku=l.sku and warehouse=l.warehouse;
 if found then
  update customer_catalog.listings v set on_hand=s.on_hand,quarantined=s.quarantined,held_unpaid=s.unpaid,allocated_paid=s.paid
   from merch_products.stock(l.sku,l.warehouse) s where v.id=r.listing_id and v.publication_ref='release/'||r.terms_id||'/'||r.revision;
 end if;
 return new;
end $$;
create trigger sync_live_stock after insert on merch_stock.movements for each row execute function merch_products.sync_stock();

create function public.merch_product_decision(p_terms uuid,p_expected int,p_action text,p_key uuid,p_reason text)
returns text language plpgsql security definer set search_path='' as $$
declare t merch_products.terms; r merch_products.releases; d merch_products.decisions; stock record;
 listing uuid; revision int; pub text; status text;
begin
 if not merch_orders.is_store_admin() then raise insufficient_privilege;end if;
 if p_action not in('publish','pause','withdraw') or p_key is null or p_expected is null or p_expected<0 or p_reason is null or length(btrim(p_reason)) not between 1 and 240 then raise exception 'Invalid decision';end if;
 select * into strict t from merch_products.terms where id=p_terms;
 perform pg_advisory_xact_lock(hashtextextended('merch-product/'||t.sku,0));
 perform merch_stock.lock_scope(t.sku,t.warehouse);
 select * into d from merch_products.decisions where id=p_key;
 if found then
   if (d.actor,d.terms_id,d.expected,d.action,d.reason) is distinct from (auth.uid(),p_terms,p_expected,p_action,btrim(p_reason)) then raise exception 'Conflicting decision';end if;
   return 'recorded';
 end if;
 select * into r from merch_products.releases where sku=t.sku for update;
 if p_expected<>coalesce(r.revision,0) then raise exception 'Product changed';end if;
 if p_action='publish' then
   if t.valid_from>now() or t.valid_until<=now() or exists(select 1 from merch_products.decisions where terms_id=p_terms and action='withdraw')
    or (r.terms_id=p_terms and r.status='live') then raise exception 'Terms unavailable for publication';end if;
   if r.terms_id is not null and r.terms_id<>p_terms and exists(select 1 from merch_products.decisions where terms_id=p_terms and action='publish')
     then raise exception 'An older release cannot replace newer terms';end if;
   select * into stock from merch_products.stock(t.sku,t.warehouse);
   if stock.on_hand-stock.quarantined-stock.unpaid-stock.paid<=0 then raise exception 'No available owned stock';end if;
   revision:=coalesce(r.revision,0)+1;pub:='release/'||t.id||'/'||revision;
   listing:=r.listing_id;
   if listing is null then
     if exists(select 1 from customer_catalog.listings where sku=t.sku) then raise exception 'Existing listing requires explicit adoption';end if;
     insert into customer_catalog.listings(source_key,title,sku,category,price_centavos,accepted_stock_ref,product_authority_ref,on_hand,quarantined,held_unpaid,allocated_paid,publication_ref,visible_from,visible_until)
      values('merch/'||encode(sha256(convert_to(t.sku,'UTF8')),'hex'),t.title,t.sku,t.category,t.price_centavos,t.accepted_lot,t.authority_ref,stock.on_hand,stock.quarantined,stock.unpaid,stock.paid,pub,t.valid_from,t.valid_until) returning id into listing;
   else
    update customer_catalog.listings set title=t.title,category=t.category,price_centavos=t.price_centavos,accepted_stock_ref=t.accepted_lot,product_authority_ref=t.authority_ref,on_hand=stock.on_hand,quarantined=stock.quarantined,
     held_unpaid=stock.unpaid,allocated_paid=stock.paid,publication_ref=pub,visible_from=t.valid_from,visible_until=t.valid_until,withdrawn_at=null where id=listing;
   end if;
   insert into merch_orders.offer_terms(listing_id,publication_ref,price_centavos,net_unit_centavos,warehouse,source_ref)
     values(listing,pub,t.price_centavos,t.net_centavos,t.warehouse,t.price_ref) on conflict(listing_id) do update
      set publication_ref=excluded.publication_ref,price_centavos=excluded.price_centavos,net_unit_centavos=excluded.net_unit_centavos,warehouse=excluded.warehouse,source_ref=excluded.source_ref;
   insert into merch_products.releases values(listing,t.sku,t.warehouse,t.id,revision,'live') on conflict(listing_id) do update
     set warehouse=excluded.warehouse,terms_id=excluded.terms_id,revision=excluded.revision,status='live';
 else
   if r.terms_id is distinct from p_terms or r.status='withdrawn' or (p_action='pause' and r.status<>'live') then raise exception 'No matching active release';end if;
   update customer_catalog.listings set withdrawn_at=now() where id=r.listing_id;
   update merch_products.releases set status=case p_action when 'pause' then 'paused' else 'withdrawn' end,revision=r.revision+1 where listing_id=r.listing_id;
 end if;
 insert into merch_products.decisions(id,terms_id,sku,expected,action,reason,actor) values(p_key,p_terms,t.sku,p_expected,p_action,btrim(p_reason),auth.uid());
 return 'recorded';
end $$;

create function public.merch_product_queue(p_query text,p_page int) returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not merch_orders.is_store_admin() then raise insufficient_privilege;end if;
 if p_query is null or length(p_query)>160 or p_page is null or p_page not between 1 and 100000 then raise exception 'Invalid filters';end if;
 return (select coalesce(jsonb_agg(to_jsonb(q) order by q.sku,q.recorded_at desc,q.id),'[]') from (
  select t.id,t.sku,t.warehouse,t.title,t.category,t.price_centavos,t.net_centavos,t.authority_ref,t.price_ref,t.accepted_lot,t.valid_until,t.recorded_at,
   coalesce(r.revision,0) revision,s.on_hand-s.quarantined-s.unpaid-s.paid available,
   case when r.terms_id=t.id and r.status='withdrawn' then 'withdrawn' when t.valid_until<=now() then 'expired'
    when t.valid_from>now() then 'scheduled' when r.terms_id=t.id then r.status
    when exists(select 1 from merch_products.decisions d where d.terms_id=t.id and d.action='publish') then 'superseded'
    else 'ready' end state
  from merch_products.terms t left join merch_products.releases r on r.sku=t.sku cross join lateral merch_products.stock(t.sku,t.warehouse) s
  where p_query='' or strpos(lower(t.sku||' '||t.title),lower(p_query))>0
  order by t.sku,t.recorded_at desc,t.id limit 25 offset ((p_page-1)*24)) q);
end $$;
alter table merch_products.terms enable row level security;
alter table merch_products.releases enable row level security;
alter table merch_products.decisions enable row level security;
revoke all on all tables in schema merch_products from public,anon,authenticated,service_role;
revoke all on all functions in schema merch_products from public,anon,authenticated,service_role;
revoke all on function public.merch_register_product_terms(uuid,text,text,text,text,int,int,text,text,text,timestamptz,timestamptz) from public,anon,authenticated;
grant execute on function public.merch_register_product_terms(uuid,text,text,text,text,int,int,text,text,text,timestamptz,timestamptz) to service_role;
revoke all on function public.merch_product_queue(text,int),public.merch_product_decision(uuid,int,text,uuid,text) from public,anon,service_role;
grant execute on function public.merch_product_queue(text,int),public.merch_product_decision(uuid,int,text,uuid,text) to authenticated;

create or replace function public.merch_confirm_checkout(p_quote uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=merch_orders.assert_buyer(); stock_sku text; q merch_orders.quotes; ord merch_orders.orders; line jsonb; rate merch_orders.shipping_rates;
begin
 select * into strict q from merch_orders.quotes where id=p_quote and buyer=actor for update;
 select * into ord from merch_orders.orders where quote_id=q.id;
 if not found then
  if q.expires_at<=clock_timestamp() or not exists(select 1 from merch_orders.carts where buyer_id=actor and revision=q.cart_revision for update)
    then raise exception 'Review the current bag';end if;
  select * into strict rate from merch_orders.shipping_rates where id=q.rate and revoked_at is null and valid_from<=now() and valid_until>now() for share;
  if not exists(select 1 from merch_orders.shipping_contacts c where c.quote_id=q.id and c.municipality=rate.municipality and c.postal_code=rate.postal_code) or (select sum((x->>'qty')::int) from jsonb_array_elements(q.terms) x)>rate.max_units then raise exception 'Shipping route changed'; end if;
  if (rate.fee_centavos,rate.warehouse,rate.carrier,rate.provider) is distinct from (q.fee,q.warehouse,q.carrier,q.provider) then raise exception 'Delivery terms changed';end if;
  insert into merch_orders.orders(quote_id,buyer,expires_at,state,provider,warehouse,carrier,amount,fee)
    values(q.id,actor,clock_timestamp()+interval '15 minutes','awaiting_payment',q.provider,q.warehouse,q.carrier,q.amount,q.fee) returning * into ord;
  -- Acquire the same stock locks as ledger postings before acquiring listing row locks.
  for stock_sku in select value->>'sku' from jsonb_array_elements(q.terms) order by (value->>'sku') collate "C" loop
    perform merch_stock.lock_scope(stock_sku,q.warehouse);
  end loop;
  for line in select value from jsonb_array_elements(q.terms) loop
   if not exists(select 1 from customer_catalog.listings l join merch_orders.offer_terms t on t.listing_id=l.id
     where l.id=(line->>'id')::uuid and l.sku=line->>'sku' and l.publication_ref=line->>'publication'
     and t.publication_ref=l.publication_ref and l.price_centavos=(line->>'price')::int and t.price_centavos=l.price_centavos
     and t.net_unit_centavos=(line->>'net')::int and t.source_ref=line->>'terms' and t.warehouse=q.warehouse
     and l.visible_from<=now() and coalesce(l.visible_until,'infinity')>now() and coalesce(l.withdrawn_at,'infinity')>now() for share)
     then raise exception 'Offer changed';end if;
   insert into merch_orders.order_lines(order_id,listing_id,sku,title,quantity,price,net_price)
   values(ord.id,(line->>'id')::uuid,line->>'sku',line->>'title',(line->>'qty')::integer,(line->>'price')::int,(line->>'net')::int);
  end loop;
  perform merch_orders.allocate(ord.id,'held');
  delete from merch_orders.cart_lines where buyer_id=actor;
  update merch_orders.carts set revision=revision+1 where buyer_id=actor;
 end if;
 return jsonb_build_object('order_id',ord.id,'amount_centavos',ord.amount,'currency','PHP','provider',ord.provider,'state',ord.state,'hold_expires_at',ord.expires_at);
end $$;

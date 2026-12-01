-- Protected, independently approved launch configuration. No routes, amounts or credentials are seeded.
create table merch_orders.shipping_rates (
  id uuid primary key default gen_random_uuid(),
  postal_code text not null check(postal_code ~ '^[0-9]{4}$'), municipality text not null check(btrim(municipality)<>''),
  warehouse text not null, carrier text not null, provider text not null check(provider='paymongo'), approval_ref text not null check(btrim(approval_ref)<>''),
  fee_centavos integer not null check(fee_centavos>=0), max_units integer not null check(max_units>0),
  valid_from timestamptz not null, valid_until timestamptz not null check(valid_until>valid_from), revoked_at timestamptz
);
create table merch_orders.offer_terms (
  listing_id uuid primary key references customer_catalog.listings, publication_ref text not null,
  price_centavos integer not null, net_unit_centavos integer not null check(net_unit_centavos between 0 and price_centavos),
  warehouse text not null, source_ref text not null check(btrim(source_ref)<>'')
);
create table merch_orders.lot_cost (
  lot_id text primary key references merch_stock.lots, unit_cost_centavos bigint not null check(unit_cost_centavos between 0 and 2147483647),
  finance_ref text not null check(btrim(finance_ref)<>'')
);
create table merch_orders.quotes (
  id uuid primary key default gen_random_uuid(), buyer uuid not null, cart_revision bigint not null,
  rate uuid not null references merch_orders.shipping_rates, warehouse text not null, carrier text not null, provider text not null,
  fee integer not null check(fee>=0), amount bigint not null check(amount between 1 and 9007199254740991),
  expires_at timestamptz not null, terms jsonb not null
);
create table merch_orders.shipping_contacts (
  quote_id uuid primary key references merch_orders.quotes on delete cascade,
  recipient text not null, street text not null, postal_code text not null, municipality text not null
);
create table merch_orders.orders (
  id uuid primary key default gen_random_uuid(), quote_id uuid not null unique references merch_orders.quotes,
  buyer uuid not null, created_at timestamptz not null default clock_timestamp(), expires_at timestamptz not null,
  state text not null check(state in ('awaiting_payment','expired','paid','refund_due')),
  provider text not null, warehouse text not null, carrier text not null,
  amount bigint not null, fee integer not null, payment_ref text, paid_at timestamptz
);
create index orders_buyer on merch_orders.orders(buyer,created_at desc);
create index orders_expiring on merch_orders.orders(expires_at) where state='awaiting_payment';
create table merch_orders.order_lines (
 id uuid primary key default gen_random_uuid(),order_id uuid not null references merch_orders.orders,listing_id uuid not null,
 sku text not null,title text not null,quantity int not null check(quantity>0),price int not null,net_price int not null,
 unique(order_id,sku)
);
create table merch_orders.allocations (
 id uuid primary key default gen_random_uuid(),line_id uuid not null references merch_orders.order_lines,
 lot_id text not null references merch_stock.lots, units int not null check(units>0),
 unit_cost bigint, state text not null check(state in ('held','paid','released'))
);
create index alloc_line on merch_orders.allocations(line_id);
create table merch_orders.payment_events (
 provider text not null,event_ref text not null,payment_ref text not null,order_id uuid not null references merch_orders.orders,
 amount bigint not null,currency text not null,occurred_at timestamptz not null,outcome text not null,
 primary key(provider,event_ref),unique(provider,payment_ref)
);
create table merch_orders.fulfillments (
 event_ref text primary key, allocation_id uuid not null references merch_orders.allocations,
 kind text not null check(kind in ('dispatch','delivery','delivery_failed','return_inspected','return_restock','cancel_unshipped')),
 units int not null check(units>0),occurred_at timestamptz not null,evidence_ref text not null,
 parent_ref text references merch_orders.fulfillments,tracking_ref text, recovered_cost_centavos bigint check(recovered_cost_centavos>=0)
);
create index fulfillments_allocation on merch_orders.fulfillments(allocation_id);
create index fulfillments_parent on merch_orders.fulfillments(parent_ref);
create table merch_orders.credits (
 event_ref text primary key,delivery_ref text not null references merch_orders.fulfillments,units int not null check(units>0),
 item_credit_centavos bigint not null check(item_credit_centavos>=0), effective_at timestamptz not null,decision_ref text not null
);
create index credits_delivery on merch_orders.credits(delivery_ref);
create table merch_orders.cash_refunds (
 event_ref text primary key,order_id uuid not null references merch_orders.orders, payment_ref text not null,
 line_id uuid references merch_orders.order_lines,units int,refund_centavos bigint not null check(refund_centavos>0),
 refunded_at timestamptz not null,decision_ref text not null,provider_ref text not null unique
);
create index cash_refunds_order on merch_orders.cash_refunds(order_id);
create table merch_orders.requests (
 id uuid primary key default gen_random_uuid(),line_id uuid not null references merch_orders.order_lines,
 kind text not null check(kind in ('cancel','return','delivery_issue')), units integer not null check(units>0),
 reason text not null check(reason in ('change_of_mind','wrong_item','damaged','defective','missing')),
 requested_at timestamptz not null default clock_timestamp(),state text not null default 'open' check(state in('open','resolved','declined'))
);
create unique index one_open_line_case on merch_orders.requests(line_id,kind) where state='open';
create function merch_orders.assert_buyer() returns uuid language plpgsql stable set search_path='' as $$
declare actor uuid:=auth.uid();
begin
 if not exists(select 1 from public.portal_accounts a join auth.users u on u.id=a.user_id where a.user_id=actor and a.account_type='buyer'
   and a.status='active' and u.email_confirmed_at is not null) or exists(select 1 from public.staff_roles where user_id=actor) then raise insufficient_privilege; end if;
 return actor;
end $$;

create function public.merch_review_checkout(p_postal text,p_recipient text,p_street text,p_revision bigint)
returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=merch_orders.assert_buyer(); rate merch_orders.shipping_rates; items jsonb; total bigint; count_units bigint; item_count int; q uuid;
begin
 if p_postal is null or p_postal!~'^[0-9]{4}$' or p_recipient is null or length(btrim(p_recipient)) not between 2 and 80
    or p_street is null or length(btrim(p_street)) not between 4 and 200 then raise exception 'Invalid address';end if;
 if not exists(select 1 from merch_orders.carts where buyer_id=actor and revision=p_revision for share) then raise exception 'Bag changed';end if;
 select count(*) into item_count from merch_orders.cart_lines where buyer_id=actor;
 if item_count=0 then raise exception 'Empty bag';end if;
 -- Rate selection fails closed for missing or ambiguous approved coverage.
 select * into strict rate from merch_orders.shipping_rates r where postal_code=p_postal and valid_from<=now() and valid_until>now()
   and revoked_at is null and not exists(select 1 from merch_orders.cart_lines c left join merch_orders.offer_terms t on t.listing_id=c.listing_id
     where c.buyer_id=actor and t.warehouse is distinct from r.warehouse);
 select jsonb_agg(jsonb_build_object('id',l.id,'sku',l.sku,'title',l.title,'qty',c.quantity,'price',l.price_centavos,
   'net',t.net_unit_centavos,'publication',l.publication_ref,'terms',t.source_ref) order by l.sku),
   sum(c.quantity::bigint*l.price_centavos),sum(c.quantity) into items,total,count_units from merch_orders.cart_lines c
 join customer_catalog.listings l on l.id=c.listing_id join merch_orders.offer_terms t on t.listing_id=l.id
 where c.buyer_id=actor and l.price_centavos=c.price_centavos and l.price_centavos=t.price_centavos and l.publication_ref=t.publication_ref
 and c.publication_ref=l.publication_ref and l.visible_from<=now() and coalesce(l.visible_until,'infinity')>now()
 and coalesce(l.withdrawn_at,'infinity')>now() and t.warehouse=rate.warehouse;
 if items is null or jsonb_array_length(items)<>item_count or count_units>rate.max_units then raise exception 'Offer changed'; end if;
 insert into merch_orders.quotes(buyer,cart_revision,rate,warehouse,carrier,provider,fee,amount,expires_at,terms)
 values(actor,p_revision,rate.id,rate.warehouse,rate.carrier,rate.provider,rate.fee_centavos,total+rate.fee_centavos,
 least(now()+interval '15 minutes',rate.valid_until),items) returning id into q;
 insert into merch_orders.shipping_contacts values(q,btrim(p_recipient),btrim(p_street),p_postal,rate.municipality);
 return jsonb_build_object('quote_id',q,'items_centavos',total,'delivery_centavos',rate.fee_centavos,'amount_centavos',total+rate.fee_centavos,
   'currency','PHP','carrier',rate.carrier,'municipality',rate.municipality,'recipient',btrim(p_recipient),'street',btrim(p_street),'postal_code',p_postal);
end $$;

create function merch_orders.allocate(p_order uuid,p_state text) returns void language plpgsql set search_path='' as $$
declare ord merch_orders.orders; item merch_orders.order_lines; lot record; remaining int; take int; a uuid;
begin
 select * into strict ord from merch_orders.orders where id=p_order;
 for item in select * from merch_orders.order_lines where order_id=p_order order by sku collate "C" loop
  perform merch_stock.lock_scope(item.sku,ord.warehouse);
  remaining:=item.quantity;
  for lot in select l.lot_id,c.unit_cost_centavos,sum(m.on_hand_delta::bigint-m.quarantine_delta-m.paid_delta-m.unpaid_delta) available
   from merch_stock.lots l join merch_stock.movements m using(lot_id) left join merch_orders.lot_cost c using(lot_id)
   where l.sku=item.sku and l.warehouse=ord.warehouse
   group by l.lot_id,l.accepted_at,c.unit_cost_centavos order by l.accepted_at,l.lot_id loop
    take:=least(remaining,lot.available); if take<=0 then continue; end if;
    insert into merch_orders.allocations(line_id,lot_id,units,unit_cost,state) values(item.id,lot.lot_id,take,lot.unit_cost_centavos,p_state) returning id into a;
    perform merch_stock.record_evidence('movement',jsonb_build_object('event_ref','reserve/'||a,'kind','reserve','lot_id',lot.lot_id,
      'occurred_at',clock_timestamp(),'authority_ref',ord.id,'units',take));
    if p_state='paid' then
      perform merch_stock.record_evidence('movement',jsonb_build_object('event_ref','paid/'||a,'kind','commit_paid','lot_id',lot.lot_id,
       'occurred_at',clock_timestamp(),'authority_ref',ord.id,'units',take));
    end if;
    remaining:=remaining-take;exit when remaining=0;
  end loop;
  if remaining>0 then raise exception 'Insufficient accepted stock' using errcode='P0401';end if;
 end loop;
end $$;
create function merch_orders.release_unpaid(p_order uuid) returns void language plpgsql set search_path='' as $$
declare a record;
begin
 for a in select a1.* from merch_orders.allocations a1 join merch_orders.order_lines l on l.id=a1.line_id
   where l.order_id=p_order and a1.state='held' order by l.sku collate "C",a1.lot_id loop
   perform merch_stock.record_evidence('movement',jsonb_build_object('event_ref','expire/'||a.id,'kind','release_hold',
     'lot_id',a.lot_id,'occurred_at',clock_timestamp(),'authority_ref',p_order,'units',a.units));
   update merch_orders.allocations set state='released' where id=a.id;
 end loop;
 update merch_orders.orders set state='expired' where id=p_order and state='awaiting_payment';
end $$;
create function merch_orders.expire_unpaid() returns integer language plpgsql security definer set search_path='' as $$
declare ord record; n integer:=0;
begin
 for ord in select id from merch_orders.orders where state='awaiting_payment' and expires_at<=clock_timestamp()
   order by expires_at limit 100 for update skip locked loop
   perform merch_orders.release_unpaid(ord.id); n:=n+1;
 end loop;
 return n;
end $$;

create function public.merch_confirm_checkout(p_quote uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=merch_orders.assert_buyer(); q merch_orders.quotes; ord merch_orders.orders; line jsonb; rate merch_orders.shipping_rates;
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
create function public.merch_checkout_payment(p_order uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('order_id',o.id,'amount_centavos',o.amount,'currency','PHP','provider',o.provider,'hold_expires_at',o.expires_at,
  'state',o.state) from merch_orders.orders o join merch_orders.quotes q on q.id=o.quote_id join merch_orders.shipping_rates r on r.id=q.rate
 where o.buyer=merch_orders.assert_buyer() and o.id=p_order and o.state='awaiting_payment' and o.expires_at>now()
 and r.provider=o.provider and r.revoked_at is null and r.valid_from<=now() and r.valid_until>now()
$$;

create function public.merch_record_payment(p_order uuid,p_event text,p_payment text,p_amount bigint,p_currency text,p_occurred timestamptz,p_provider text)
returns text language plpgsql security definer set search_path='' as $$
declare ord merch_orders.orders; ev merch_orders.payment_events; a record; outcome text;
begin
 if p_amount is null or p_amount<=0 or not isfinite(p_occurred) or p_occurred>clock_timestamp() or length(btrim(p_event)) not between 1 and 200
   or length(btrim(p_payment)) not between 1 and 200 then raise exception 'Invalid confirmation';end if;
 select * into strict ord from merch_orders.orders where id=p_order for update;
 if ord.provider is distinct from p_provider then raise exception 'Unexpected provider';end if;
 select * into ev from merch_orders.payment_events where provider=p_provider and (event_ref=p_event or payment_ref=p_payment);
 if found then
   if row(ev.order_id,ev.payment_ref,ev.amount,ev.currency,ev.occurred_at) is distinct from row(p_order,p_payment,p_amount,p_currency,p_occurred)
     then raise exception 'Conflicting confirmation'; end if;
   return ev.outcome;
 end if;
 if p_amount<>ord.amount or p_currency<>'PHP' or p_occurred<ord.created_at then outcome:='needs_reconciliation';
 elsif ord.payment_ref is not null then outcome:='overcharge_refund_due';
 else
   if ord.state='awaiting_payment' and clock_timestamp()>=ord.expires_at then perform merch_orders.release_unpaid(ord.id); ord.state:='expired';end if;
   if ord.state='expired' then
     begin
       perform merch_orders.allocate(ord.id,'paid');outcome:='paid';
     exception when sqlstate 'P0401' then outcome:='refund_due'; end;
   else
     for a in select a1.* from merch_orders.allocations a1 join merch_orders.order_lines l on l.id=a1.line_id
      where l.order_id=ord.id and a1.state='held' order by l.sku collate "C",a1.lot_id loop
       perform merch_stock.record_evidence('movement',jsonb_build_object('event_ref','paid/'||a.id,'kind','commit_paid',
        'lot_id',a.lot_id,'occurred_at',clock_timestamp(),'authority_ref',ord.id,'units',a.units));
       update merch_orders.allocations set state='paid' where id=a.id;
     end loop;
     outcome:='paid';
   end if;
   update merch_orders.orders set state=outcome,payment_ref=p_payment,paid_at=p_occurred where id=ord.id;
 end if;
 insert into merch_orders.payment_events values(p_provider,p_event,p_payment,ord.id,p_amount,p_currency,p_occurred,outcome);
 return outcome;
end $$;

-- Immutable operational observations. Only a trusted, evidence-verifying warehouse/carrier integration can post.
create function public.merch_fulfillment_event(p_ref text,p_allocation uuid,p_kind text,p_units integer,p_at timestamptz,p_evidence text,
 p_parent text default null,p_tracking text default null,p_recovery bigint default null) returns text
language plpgsql security definer set search_path='' as $$
declare a merch_orders.allocations; l merch_orders.order_lines; o merch_orders.orders; parent merch_orders.fulfillments;
 prior merch_orders.fulfillments; used bigint; cap int; movement text;
begin
 if p_units is null or p_units<=0 or p_at is null or not isfinite(p_at) or p_at>clock_timestamp() or p_evidence is null or length(btrim(p_evidence)) not between 1 and 200
   or p_ref is null or length(btrim(p_ref)) not between 1 and 160 then raise exception 'Invalid warehouse evidence';end if;
 select * into strict a from merch_orders.allocations where id=p_allocation for update;
 select * into strict l from merch_orders.order_lines where id=a.line_id;
 select * into strict o from merch_orders.orders where id=l.order_id;
 select * into prior from merch_orders.fulfillments where event_ref=p_ref;
 if found then
  if row(prior.allocation_id,prior.kind,prior.units,prior.occurred_at,prior.evidence_ref,prior.parent_ref,prior.tracking_ref,prior.recovered_cost_centavos)
   is distinct from row(p_allocation,p_kind,p_units,p_at,p_evidence,p_parent,p_tracking,p_recovery) then raise exception 'Conflicting warehouse evidence';end if;
  return 'recorded';
 end if;
 if a.state<>'paid' or o.state<>'paid' or p_at<o.paid_at then raise exception 'Paid allocation required';end if;
 if p_kind<>'return_inspected' and p_recovery is not null then raise exception 'Unexpected recovery cost';end if;
 if p_kind in ('dispatch','cancel_unshipped') then
  if p_parent is not null or (p_kind='dispatch' and nullif(btrim(p_tracking),'') is null) then raise exception 'Invalid dispatch or cancellation';end if;
  select coalesce(sum(units),0) into used from merch_orders.fulfillments where allocation_id=a.id and kind in ('dispatch','cancel_unshipped');
  cap:=a.units;
 else
  select * into strict parent from merch_orders.fulfillments where event_ref=p_parent and allocation_id=a.id;
  if p_at<parent.occurred_at or not ((p_kind in('delivery','delivery_failed') and parent.kind='dispatch')
    or (p_kind='return_inspected' and parent.kind='delivery') or (p_kind='return_restock' and parent.kind='return_inspected'))
    then raise exception 'Invalid fulfillment predecessor';end if;
  select coalesce(sum(units),0) into used from merch_orders.fulfillments where parent_ref=p_parent and kind=p_kind;
  cap:=parent.units;
 end if;
 if used+p_units>cap then raise exception 'Quantity exceeds source';end if;
 if p_recovery is not null and (a.unit_cost is null or p_recovery<0 or p_recovery>a.unit_cost*p_units) then raise exception 'Unsupported cost recovery';end if;
 movement:=case p_kind when 'dispatch' then 'dispatch' when 'cancel_unshipped' then 'release_paid'
   when 'return_inspected' then 'accepted_return' when 'return_restock' then 'release_quarantine' end;
 if movement is not null then perform merch_stock.record_evidence('movement',jsonb_build_object('event_ref','fulfillment/'||p_ref,'kind',movement,
   'lot_id',a.lot_id,'occurred_at',p_at,'authority_ref',p_evidence,'units',p_units));end if;
 insert into merch_orders.fulfillments values(p_ref,a.id,p_kind,p_units,p_at,p_evidence,p_parent,p_tracking,p_recovery);
 return 'recorded';
end $$;

create function public.merch_record_credit(p_ref text,p_delivery text,p_units int,p_amount bigint,p_at timestamptz,p_decision text)
returns text language plpgsql security definer set search_path='' as $$
declare delivery merch_orders.fulfillments; line merch_orders.order_lines; existing merch_orders.credits; total_units bigint; total_credit bigint;
begin
 select * into strict delivery from merch_orders.fulfillments where event_ref=p_delivery and kind='delivery' for update;
 select l.* into strict line from merch_orders.order_lines l join merch_orders.allocations a on a.line_id=l.id where a.id=delivery.allocation_id;
 select * into existing from merch_orders.credits where event_ref=p_ref;
 if found then
  if (existing.delivery_ref,existing.units,existing.item_credit_centavos,existing.effective_at,existing.decision_ref)
    is distinct from (p_delivery,p_units,p_amount,p_at,p_decision) then raise exception 'Conflicting credit';end if;return 'recorded';
 end if;
 select coalesce(sum(units),0),coalesce(sum(item_credit_centavos),0) into total_units,total_credit from merch_orders.credits where delivery_ref=p_delivery;
 if total_units+p_units>delivery.units or p_amount>line.net_price::bigint*p_units or total_credit+p_amount>line.net_price::bigint*delivery.units
   or p_at<delivery.occurred_at or p_at>clock_timestamp() or length(btrim(p_decision)) not between 1 and 200 then raise exception 'Unsupported sales credit';end if;
 insert into merch_orders.credits values(p_ref,p_delivery,p_units,p_amount,p_at,p_decision);return 'recorded';
end $$;
create function public.merch_confirm_refund(p_ref text,p_order uuid,p_payment text,p_line uuid,p_units int,p_amount bigint,p_at timestamptz,p_decision text,p_provider_ref text)
returns text language plpgsql security definer set search_path='' as $$
declare pay merch_orders.payment_events; prior merch_orders.cash_refunds; refunded bigint; line merch_orders.order_lines;
begin
 select * into strict pay from merch_orders.payment_events where order_id=p_order and payment_ref=p_payment for update;
 select * into prior from merch_orders.cash_refunds where provider_ref=p_provider_ref or event_ref=p_ref;
 if found then
  if (prior.order_id,prior.payment_ref,prior.line_id,prior.units,prior.refund_centavos,prior.refunded_at,prior.decision_ref,prior.provider_ref)
    is distinct from (p_order,p_payment,p_line,p_units,p_amount,p_at,p_decision,p_provider_ref) then raise exception 'Conflicting refund';end if; return 'recorded';
 end if;
 if p_line is not null then
  select * into strict line from merch_orders.order_lines where id=p_line and order_id=p_order;
  if p_units is null or p_units not between 1 and line.quantity then raise exception 'Invalid refunded quantity'; end if;
 elsif p_units is not null then raise exception 'Unexpected line quantity'; end if;
 select coalesce(sum(refund_centavos),0) into refunded from merch_orders.cash_refunds where order_id=p_order and payment_ref=p_payment;
 if pay.currency<>'PHP' or refunded+p_amount>pay.amount or p_at<pay.occurred_at or p_at>clock_timestamp()
  or length(btrim(p_decision)) not between 1 and 200 then raise exception 'Refund exceeds confirmed payment or lacks authority';end if;
 insert into merch_orders.cash_refunds values(p_ref,p_order,p_payment,p_line,p_units,p_amount,p_at,p_decision,p_provider_ref);
 return 'recorded';
end $$;

create view merch_orders.delivered_lines as select f.event_ref,l.order_id,l.id line_id,o.buyer buyer_id,l.sku,f.occurred_at delivered_at,f.units,
 l.net_price::bigint*f.units gross_centavos,a.unit_cost*f.units cogs_centavos from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id
 join merch_orders.order_lines l on l.id=a.line_id join merch_orders.orders o on o.id=l.order_id where f.kind='delivery';
create view merch_orders.item_credits as select c.event_ref,d.buyer_id,d.order_id,d.line_id,d.sku,c.effective_at,c.item_credit_centavos
 from merch_orders.credits c join merch_orders.delivered_lines d on d.event_ref=c.delivery_ref;
create view merch_orders.cost_reversals as select f.event_ref,l.order_id,l.id line_id,l.sku,f.occurred_at effective_at,f.units,
 f.recovered_cost_centavos cost_centavos from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id
 join merch_orders.order_lines l on l.id=a.line_id where f.kind='return_inspected';
create view merch_orders.refund_lines as select r.event_ref,r.order_id,r.line_id,o.buyer buyer_id,l.sku,r.refunded_at,r.units,r.refund_centavos
 from merch_orders.cash_refunds r join merch_orders.orders o on o.id=r.order_id left join merch_orders.order_lines l on l.id=r.line_id;

create function public.merch_request_remedy(p_line uuid,p_kind text,p_units int,p_reason text) returns uuid
language plpgsql security definer set search_path='' as $$
declare actor uuid:=merch_orders.assert_buyer(); line merch_orders.order_lines; allowed bigint; saved uuid;
begin
 select l.* into strict line from merch_orders.order_lines l join merch_orders.orders o on o.id=l.order_id
  where l.id=p_line and o.buyer=actor and o.state='paid' for update of l;
 if p_kind='cancel' then
   select line.quantity-coalesce(sum(f.units),0) into allowed from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id
   where a.line_id=p_line and f.kind in ('dispatch','cancel_unshipped');
 elsif p_kind='return' then
   select coalesce(sum(d.units-coalesce((select sum(r.units) from merch_orders.fulfillments r where r.parent_ref=d.event_ref and r.kind='return_inspected'),0)),0)
    into allowed from merch_orders.fulfillments d join merch_orders.allocations a on a.id=d.allocation_id where a.line_id=p_line and d.kind='delivery'
    and (p_reason<>'change_of_mind' or ((now() at time zone 'Asia/Manila')::date-(d.occurred_at at time zone 'Asia/Manila')::date)<=7);
 elsif p_kind='delivery_issue' then allowed:=line.quantity; else raise exception 'Unknown request';end if;
 if p_units is null or p_units<1 or p_units>allowed then raise exception 'Quantity not available for this request';end if;
 insert into merch_orders.requests(line_id,kind,units,reason) values(p_line,p_kind,p_units,p_reason)
 on conflict(line_id,kind) where state='open' do nothing returning id into saved;
 if saved is null then select id into strict saved from merch_orders.requests where line_id=p_line and kind=p_kind and state='open' and units=p_units and reason=p_reason;end if;
 return saved;
end $$;
create function merch_orders.is_store_admin() returns boolean language sql stable set search_path='' as $$
 select exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=auth.uid() and s.role='dept_admin' and u.email_confirmed_at is not null)
$$;
create function public.merch_order_records(p_order uuid default null,p_page int default 1,p_admin boolean default false)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); result jsonb;
begin
 if p_admin then if not merch_orders.is_store_admin() then raise insufficient_privilege;end if; else perform merch_orders.assert_buyer();end if;
 if p_page is null or p_page not between 1 and 100000 then raise exception 'Invalid page';end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',o.id,'state',case when o.state='awaiting_payment' and o.expires_at<=now() then 'expired' else o.state end,
   'amount',o.amount,'fee',o.fee,'created',o.created_at,'expires',o.expires_at,'paid',o.paid_at,'carrier',o.carrier,
   'address',case when p_order is not null and (not p_admin or o.state='paid') then
    (select jsonb_build_object('recipient',c.recipient,'street',c.street,'municipality',c.municipality,'postal',c.postal_code)
        from merch_orders.shipping_contacts c where c.quote_id=o.quote_id) end,
   'lines',case when p_order is not null then (select jsonb_agg(jsonb_build_object('id',l.id,'title',l.title,'sku',l.sku,'quantity',l.quantity,'price',l.price,
    'events',(select coalesce(jsonb_agg(jsonb_build_object('kind',f.kind,'units',f.units,'at',f.occurred_at,'tracking',f.tracking_ref) order by f.occurred_at),'[]')
      from merch_orders.fulfillments f join merch_orders.allocations a on a.id=f.allocation_id where a.line_id=l.id),
    'requests',(select coalesce(jsonb_agg(jsonb_build_object('kind',r.kind,'qty',r.units,'status',r.state) order by r.requested_at),'[]') from merch_orders.requests r where r.line_id=l.id))
    order by l.title,l.id) from merch_orders.order_lines l where l.order_id=o.id) end,
   'refunds',case when p_order is not null then (select coalesce(jsonb_agg(jsonb_build_object('amount',r.refund_centavos,'at',r.refunded_at,'line',r.line_id) order by r.refunded_at),'[]')
      from merch_orders.cash_refunds r where r.order_id=o.id) end
 ) order by o.created_at desc,o.id),'[]') into result from (
 select * from merch_orders.orders where (p_order is null or id=p_order) and (p_admin or buyer=actor)
 order by created_at desc,id limit 25 offset ((p_page-1)*24)) o;
 return result;
end $$;

-- Expired offers do not release a verified paid allocation. Minimize abandoned delivery details.
create function merch_orders.maintain_orders() returns void language plpgsql security definer set search_path='' as $$
begin
 perform merch_orders.expire_unpaid();
 delete from merch_orders.shipping_contacts c using merch_orders.quotes q where c.quote_id=q.id and q.expires_at<=now()
  and not exists(select 1 from merch_orders.orders o where o.quote_id=q.id);
 delete from merch_orders.quotes q where q.expires_at<now()-interval '1 day' and not exists(select 1 from merch_orders.orders o where o.quote_id=q.id);
end $$;
do $$
declare f regprocedure; n text;
begin
 foreach n in array array['shipping_rates','offer_terms','lot_cost','quotes','shipping_contacts','orders','order_lines','allocations','payment_events','fulfillments','credits','cash_refunds','requests'] loop
   execute format('alter table merch_orders.%I enable row level security',n);
 end loop;
 revoke all on all tables in schema merch_orders from public,anon,authenticated,service_role;
 revoke all on all functions in schema merch_orders from public,anon,authenticated,service_role;
 for f in select oid::regprocedure from pg_proc where pronamespace='public'::regnamespace and proname in
 ('merch_review_checkout','merch_confirm_checkout','merch_checkout_payment','merch_request_remedy','merch_order_records') loop
   execute format('revoke all on function %s from public,anon,service_role',f);
   execute format('grant execute on function %s to authenticated',f);
 end loop;
 for f in select oid::regprocedure from pg_proc where pronamespace='public'::regnamespace and proname in
 ('merch_record_payment','merch_fulfillment_event','merch_record_credit','merch_confirm_refund') loop
   execute format('revoke all on function %s from public,anon,authenticated',f);
   execute format('grant execute on function %s to service_role',f);
 end loop;
end $$;
create extension if not exists pg_cron;
select cron.schedule('merch-orders-expire','* * * * *','select merch_orders.maintain_orders()');

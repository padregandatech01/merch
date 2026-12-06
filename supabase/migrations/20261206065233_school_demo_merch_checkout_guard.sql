alter table merch_orders.shipping_rates drop constraint shipping_rates_provider_check;
alter table merch_orders.shipping_rates add constraint shipping_rates_provider_check check(provider in ('paymongo','xendit') or (provider='school-demo' and warehouse like 'school-demo/%' and approval_ref like 'school-demo/%'));
CREATE OR REPLACE FUNCTION public.department_customer_catalog(p_actor uuid, p_query text, p_page integer)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select jsonb_build_object('items', coalesce((
    select jsonb_agg(jsonb_build_object('id', id, 'title', title, 'label', category, 'price', price_centavos, 'available', available_units) order by title, id)
    from (
      select * from customer_catalog.listings
      where visible_from <= statement_timestamp()
        and (visible_until is null or visible_until > statement_timestamp())
        and (withdrawn_at is null or withdrawn_at > statement_timestamp())
        and available_units > 0
        and (sku not like 'school-demo/%' or exists(select 1 from auth.users u where u.id=p_actor and u.email_confirmed_at is not null and u.raw_app_meta_data->>'loxada_demo'='true'))
        and (coalesce(btrim(p_query),'') = '' or strpos(lower(title),lower(btrim(p_query))) > 0)
      order by title,id limit 25 offset ((p_page - 1) * 24)
    ) page
  ), '[]'::jsonb), 'access', 'null'::jsonb)
  where p_page between 1 and 100000 and length(coalesce(p_query,'')) <= 100
    and exists (select 1 from public.portal_accounts a where a.user_id = p_actor
      and a.account_type = 'buyer' and a.status = 'active')
    and not exists (select 1 from public.staff_roles s where s.user_id = p_actor)
$function$
;
CREATE OR REPLACE FUNCTION public.merch_set_cart_line(p_listing uuid, p_quantity integer, p_price integer, p_revision bigint)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_buyer uuid := auth.uid();
  v_revision bigint;
  v_item customer_catalog.listings%rowtype;
begin
  if not exists(select 1 from public.portal_accounts where user_id=v_buyer and account_type='buyer' and status='active')
    or exists(select 1 from public.staff_roles where user_id=v_buyer) then raise insufficient_privilege; end if;
  if p_revision is null or p_revision < 0 or p_quantity is null or p_quantity < 0 or p_listing is null then return 'invalid'; end if;
  insert into merch_orders.carts(buyer_id) values(v_buyer) on conflict do nothing;
  select revision into strict v_revision from merch_orders.carts where buyer_id=v_buyer for update;
  if p_revision <> v_revision then return 'stale'; end if;
  if p_quantity=0 then
    delete from merch_orders.cart_lines where buyer_id=v_buyer and listing_id=p_listing;
  else
    select * into v_item from customer_catalog.listings where id=p_listing and visible_from<=now()
      and (visible_until is null or visible_until>now()) and (withdrawn_at is null or withdrawn_at>now()) for share;
    if not found or v_item.available_units<p_quantity then return 'stock'; end if;
    if v_item.sku like 'school-demo/%' and not exists(select 1 from auth.users u where u.id=v_buyer and u.email_confirmed_at is not null and u.raw_app_meta_data->>'loxada_demo'='true') then return 'stock';end if;
    if v_item.price_centavos is distinct from p_price then return 'price'; end if;
    insert into merch_orders.cart_lines(buyer_id,listing_id,title,quantity,price_centavos,publication_ref)
      values(v_buyer,p_listing,v_item.title,p_quantity,v_item.price_centavos,v_item.publication_ref)
      on conflict(buyer_id,listing_id) do update set title=excluded.title, quantity=excluded.quantity,
      price_centavos=excluded.price_centavos,publication_ref=excluded.publication_ref,selected_at=now();
  end if;
  update merch_orders.carts set revision=revision+1 where buyer_id=v_buyer;
  return 'saved';
end $function$
;
CREATE OR REPLACE FUNCTION public.merch_review_checkout_for_provider(p_postal text, p_recipient text, p_street text, p_revision bigint, p_provider text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=merch_orders.assert_buyer(); rate merch_orders.shipping_rates; items jsonb; total bigint; count_units bigint; item_count int; q uuid;
begin
 if p_provider is null or p_provider not in ('paymongo','xendit','school-demo') then raise exception 'Unsupported provider';end if;
 if p_postal is null or p_postal!~'^[0-9]{4}$' or p_recipient is null or length(btrim(p_recipient)) not between 2 and 80
    or p_street is null or length(btrim(p_street)) not between 4 and 200 then raise exception 'Invalid address';end if;
 if not exists(select 1 from merch_orders.carts where buyer_id=actor and revision=p_revision for share) then raise exception 'Bag changed';end if;
 select count(*) into item_count from merch_orders.cart_lines where buyer_id=actor;
 if item_count=0 then raise exception 'Empty bag';end if;
 if p_provider='school-demo' then
  if not exists(select 1 from auth.users u where u.id=actor and u.email_confirmed_at is not null and u.raw_app_meta_data->>'loxada_demo'='true') or exists(select 1 from merch_orders.cart_lines c join customer_catalog.listings l on l.id=c.listing_id where c.buyer_id=actor and l.sku not like 'school-demo/%') then raise insufficient_privilege;end if;
 elsif exists(select 1 from merch_orders.cart_lines c join customer_catalog.listings l on l.id=c.listing_id where c.buyer_id=actor and l.sku like 'school-demo/%') then raise exception 'School-demo stock requires classroom checkout';end if;
 -- Rate selection fails closed for missing or ambiguous approved coverage.
 select * into strict rate from merch_orders.shipping_rates r where postal_code=p_postal and r.provider=p_provider and valid_from<=now() and valid_until>now()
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
end $function$
;
CREATE OR REPLACE FUNCTION public.merch_checkout_payment(p_order uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select jsonb_build_object('order_id',o.id,'amount_centavos',o.amount,'currency','PHP','provider',o.provider,'hold_expires_at',o.expires_at,
  'state',o.state) from merch_orders.orders o join merch_orders.quotes q on q.id=o.quote_id join merch_orders.shipping_rates r on r.id=q.rate
 where o.buyer=merch_orders.assert_buyer() and o.id=p_order and o.state='awaiting_payment' and o.expires_at>now()
 and o.provider<>'school-demo' and r.provider=o.provider and r.revoked_at is null and r.valid_from<=now() and r.valid_until>now()
$function$
;
CREATE OR REPLACE FUNCTION public.paymongo_claim_checkout(p_order uuid, p_amount bigint, p_live boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare inserted integer;ref payment_bridge.checkout_sessions;
begin
 if p_live and exists(select 1 from merch_orders.orders o join auth.users u on u.id=o.buyer where o.id=p_order and (u.raw_app_meta_data->>'loxada_demo'='true' or o.provider='school-demo')) then raise exception 'Live payment prohibited for school demo';end if;
 insert into payment_bridge.checkout_sessions(order_id,amount_centavos,live,provider) values(p_order,p_amount,p_live,'paymongo') on conflict(order_id) do nothing;
 get diagnostics inserted=row_count;
 select * into strict ref from payment_bridge.checkout_sessions where order_id=p_order;
 if (ref.amount_centavos,ref.live,ref.provider) is distinct from (p_amount,p_live,'paymongo'::text) then raise exception 'Checkout terms or provider mismatch';end if;
 return jsonb_build_object('new',inserted=1,'checkout_url',ref.checkout_url);
end $function$
;;

-- Isolated sandbox only: preserve exact approved carrier/provider association.
alter table merch_orders.shipping_rates drop constraint shipping_rates_provider_check;
alter table merch_orders.shipping_rates add constraint shipping_rates_provider_check check(provider in ('paymongo','xendit'));
CREATE FUNCTION public.merch_review_checkout_for_provider(p_postal text, p_recipient text, p_street text, p_revision bigint, p_provider text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=merch_orders.assert_buyer(); rate merch_orders.shipping_rates; items jsonb; total bigint; count_units bigint; item_count int; q uuid;
begin
 if p_provider is null or p_provider not in ('paymongo','xendit') then raise exception 'Unsupported provider';end if;
 if p_postal is null or p_postal!~'^[0-9]{4}$' or p_recipient is null or length(btrim(p_recipient)) not between 2 and 80
    or p_street is null or length(btrim(p_street)) not between 4 and 200 then raise exception 'Invalid address';end if;
 if not exists(select 1 from merch_orders.carts where buyer_id=actor and revision=p_revision for share) then raise exception 'Bag changed';end if;
 select count(*) into item_count from merch_orders.cart_lines where buyer_id=actor;
 if item_count=0 then raise exception 'Empty bag';end if;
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
end $function$;
revoke all on function public.merch_review_checkout_for_provider(text,text,text,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.merch_review_checkout_for_provider(text,text,text,bigint,text) to authenticated;

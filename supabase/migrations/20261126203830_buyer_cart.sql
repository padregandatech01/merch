create schema merch_orders;
revoke all on schema merch_orders from public,anon,authenticated,service_role;

create table merch_orders.carts (
  buyer_id uuid primary key references public.portal_accounts(user_id) on delete cascade,
  revision bigint not null default 0
);
create table merch_orders.cart_lines (
  buyer_id uuid not null references merch_orders.carts on delete cascade,
  listing_id uuid not null references customer_catalog.listings,
  title text not null,
  quantity integer not null check (quantity > 0),
  price_centavos integer not null check (price_centavos > 0),
  publication_ref text not null,
  selected_at timestamptz not null default now(),
  primary key(buyer_id,listing_id)
);
create index on merch_orders.cart_lines(listing_id);
alter table merch_orders.carts enable row level security;
alter table merch_orders.cart_lines enable row level security;

create function public.merch_buyer_cart() returns jsonb
language sql stable security definer set search_path='' as $$
  select jsonb_build_object('revision',coalesce(c.revision,0),'lines',coalesce((
    select jsonb_agg(jsonb_build_object('id',l.listing_id,'title',l.title,'quantity',l.quantity,'price',l.price_centavos)
      order by l.title,l.listing_id) from merch_orders.cart_lines l where l.buyer_id=a.user_id
  ),'[]'::jsonb))
  from public.portal_accounts a
  left join merch_orders.carts c on c.buyer_id=a.user_id
  where a.user_id=(select auth.uid()) and a.account_type='buyer' and a.status='active'
    and not exists(select 1 from public.staff_roles s where s.user_id=a.user_id)
$$;

create function public.merch_set_cart_line(p_listing uuid,p_quantity integer,p_price integer,p_revision bigint)
returns text language plpgsql security definer set search_path='' as $$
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
    if v_item.price_centavos is distinct from p_price then return 'price'; end if;
    insert into merch_orders.cart_lines(buyer_id,listing_id,title,quantity,price_centavos,publication_ref)
      values(v_buyer,p_listing,v_item.title,p_quantity,v_item.price_centavos,v_item.publication_ref)
      on conflict(buyer_id,listing_id) do update set title=excluded.title, quantity=excluded.quantity,
      price_centavos=excluded.price_centavos,publication_ref=excluded.publication_ref,selected_at=now();
  end if;
  update merch_orders.carts set revision=revision+1 where buyer_id=v_buyer;
  return 'saved';
end $$;
revoke all on function public.merch_buyer_cart(),public.merch_set_cart_line(uuid,integer,integer,bigint) from public,anon,service_role;
grant execute on function public.merch_buyer_cart(),public.merch_set_cart_line(uuid,integer,integer,bigint) to authenticated;
revoke all on all tables in schema merch_orders from public,anon,authenticated,service_role;

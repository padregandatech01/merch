-- Published offer fields only. Personal access, order data and evidence stay private.
create function public.department_public_offers(p_query text, p_page integer)
returns jsonb language sql stable security invoker set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('title', title, 'label', category, 'price', price_centavos) order by title, id),'[]'::jsonb)
  from (
    select * from customer_catalog.listings
    where p_page between 1 and 100000 and length(coalesce(p_query,'')) <= 100
    and visible_from <= statement_timestamp()
    and (visible_until is null or visible_until > statement_timestamp())
    and (withdrawn_at is null or withdrawn_at > statement_timestamp())
    and available_units > 0
    and (coalesce(btrim(p_query),'') = '' or strpos(lower(title),lower(btrim(p_query))) > 0)
    order by title,id limit 25 offset ((least(greatest(p_page,1),100000)-1)*24)
  ) offers
$$;
revoke all on function public.department_public_offers(text,integer) from public,anon,authenticated,service_role;
grant execute on function public.department_public_offers(text,integer) to service_role;

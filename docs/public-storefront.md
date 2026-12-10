# Public storefront — 2026-12-10

What/Why/Puksaan revision of `/shop`: replace the database-style list with a branded responsive storefront, live debounced search, auto-applied category and price/name sorting, true server-side pagination, result count, explicit availability, demo labeling and retry/empty states. Product-specific sign-in carries an encoded title search to the authorized Buyer catalog; staff and suppliers retain their normal routing. No cart, payment, stock or authorization mutation was added. Public demo visibility is unchanged; buyer demo access is still restricted by the existing buyer RPC. No image/description data exists in the current listing contract, so use an honest photo-unavailable placeholder rather than fabricated media.

## Database contract
Applied to merchDB as migration `merch_public_storefront_filters`. Keep the old RPC for compatibility. New RPC is invoker-security and service-role only; server page calls it and passes only public fields to the client. Reproducible SQL:

```sql
create or replace function public.merch_public_storefront(p_query text, p_category text, p_sort text, p_page integer)
returns jsonb language sql stable security invoker set search_path = '' as $$
with visible as (
 select id,title,category,price_centavos,sku
 from customer_catalog.listings
 where visible_from <= statement_timestamp()
 and (visible_until is null or visible_until > statement_timestamp())
 and (withdrawn_at is null or withdrawn_at > statement_timestamp())
 and available_units > 0
), matched as (
 select * from visible
 where (coalesce(btrim(p_query),'')='' or strpos(lower(title),lower(btrim(p_query)))>0 or strpos(lower(category),lower(btrim(p_query)))>0)
 and (coalesce(p_category,'')='' or category=p_category)
), page as (
 select *, row_number() over(order by
 case when p_sort='price-low' then price_centavos end asc nulls last,
 case when p_sort='price-high' then price_centavos end desc nulls last,
 title,id) as position
 from matched
 order by position limit 24 offset ((least(greatest(p_page,1),100000)-1)*24)
)
select jsonb_build_object(
 'items',coalesce((select jsonb_agg(jsonb_build_object('id',id,'title',title,'label',category,'price',price_centavos,'demo',sku like 'school-demo/%') order by position) from page),'[]'::jsonb),
 'categories',coalesce((select jsonb_agg(category order by category) from (select distinct category from visible where category is not null and category<>'') c),'[]'::jsonb),
 'total',(select count(*) from matched)
)
where p_page between 1 and 100000 and length(coalesce(p_query,''))<=100 and length(coalesce(p_category,''))<=200
$$;
revoke all on function public.merch_public_storefront(text,text,text,integer) from public,anon,authenticated;
grant execute on function public.merch_public_storefront(text,text,text,integer) to service_role;
```

## Verification
Service-role queries succeeded for unfiltered, combined title/category, price sort and no-match results. Current demo listing is North Pier Art Print, PHP 200.00. A multi-product sort fixture and browser test at 375px/desktop remain necessary to verify layout, rapid input, navigation, and buyer sign-in end to end. No database business records were edited. Production is deployed from main via Vercel.

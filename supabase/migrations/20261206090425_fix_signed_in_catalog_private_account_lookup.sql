CREATE OR REPLACE FUNCTION public.department_customer_catalog(p_actor uuid, p_query text, p_page integer)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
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
revoke all on function public.department_customer_catalog(uuid,text,integer) from public,anon,authenticated;
grant execute on function public.department_customer_catalog(uuid,text,integer) to service_role;
;

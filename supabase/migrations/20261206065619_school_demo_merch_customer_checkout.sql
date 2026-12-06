-- Only a confirmed, tagged classroom buyer can complete a classroom quote.
create function public.merch_school_confirm_checkout(p_quote uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=merch_orders.assert_buyer(); q merch_orders.quotes; ord jsonb; o merch_orders.orders; result text;
begin
 if not exists(select 1 from auth.users u where u.id=actor and u.email_confirmed_at is not null and u.raw_app_meta_data->>'loxada_demo'='true') then raise insufficient_privilege;end if;
 select * into strict q from merch_orders.quotes where id=p_quote and buyer=actor and provider='school-demo' and warehouse like 'school-demo/%' for update;
 if jsonb_typeof(q.terms)<>'array' or jsonb_array_length(q.terms)=0 or exists(select 1 from jsonb_array_elements(q.terms) x where coalesce(x->>'sku','') not like 'school-demo/%') then raise exception 'Invalid classroom quote';end if;
 ord:=public.merch_confirm_checkout(p_quote);
 select * into strict o from merch_orders.orders where id=(ord->>'order_id')::uuid and buyer=actor and provider='school-demo' for update;
 if o.state='paid' and o.payment_ref='school-demo/payment/'||o.id then return ord;end if;
 if o.state<>'awaiting_payment' or o.expires_at<=clock_timestamp() then raise exception 'Review the current classroom quote';end if;
 result:=public.merch_record_payment(o.id,'school-demo/event/'||o.id,'school-demo/payment/'||o.id,o.amount,'PHP',clock_timestamp(),'school-demo');
 if result<>'paid' then raise exception 'Classroom simulation did not complete';end if;
 return ord||jsonb_build_object('state','paid');
end $$;
revoke all on function public.merch_school_confirm_checkout(uuid) from public,anon,authenticated,service_role;
grant execute on function public.merch_school_confirm_checkout(uuid) to authenticated;;

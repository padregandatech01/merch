-- Xendit sandbox only. One claim per purchase across both providers.
alter table payment_bridge.checkout_sessions add column provider text not null default 'paymongo' check(provider in ('paymongo','xendit'));
alter table payment_bridge.checkout_sessions drop constraint checkout_sessions_session_id_check;
alter table payment_bridge.checkout_sessions add constraint checkout_session_provider_id check (
 session_id is null or (provider='paymongo' and session_id ~ '^cs_[A-Za-z0-9]+$') or
 (provider='xendit' and not live and session_id ~ '^pr-[0-9a-f-]{36}$'));
alter table payment_bridge.checkout_sessions add constraint xendit_test_only check(provider<>'xendit' or not live);

create or replace function public.paymongo_claim_checkout(p_order uuid,p_amount bigint,p_live boolean)
returns jsonb language plpgsql security definer set search_path='' as $$
declare inserted integer;ref payment_bridge.checkout_sessions;
begin
 insert into payment_bridge.checkout_sessions(order_id,amount_centavos,live,provider) values(p_order,p_amount,p_live,'paymongo') on conflict(order_id) do nothing;
 get diagnostics inserted=row_count;
 select * into strict ref from payment_bridge.checkout_sessions where order_id=p_order;
 if (ref.amount_centavos,ref.live,ref.provider) is distinct from (p_amount,p_live,'paymongo'::text) then raise exception 'Checkout terms or provider mismatch';end if;
 return jsonb_build_object('new',inserted=1,'checkout_url',ref.checkout_url);
end $$;
create or replace function public.paymongo_bind_checkout(p_order uuid,p_session text,p_url text)
returns boolean language sql security definer set search_path='' as $$
 with bound as (update payment_bridge.checkout_sessions set session_id=p_session,checkout_url=p_url where order_id=p_order and provider='paymongo' and session_id is null returning order_id) select exists(select from bound)
$$;
create or replace function public.paymongo_matches_checkout(p_order uuid,p_session text,p_live boolean)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select from payment_bridge.checkout_sessions where order_id=p_order and session_id=p_session and live=p_live and provider='paymongo')
$$;

create function public.xendit_claim_checkout(p_order uuid,p_amount bigint)
returns jsonb language plpgsql security definer set search_path='' as $$
declare inserted integer;ref payment_bridge.checkout_sessions;
begin
 if p_amount is null or p_amount not between 100 and 10000000 then raise exception 'Unsupported test amount';end if;
 insert into payment_bridge.checkout_sessions(order_id,amount_centavos,live,provider) values(p_order,p_amount,false,'xendit') on conflict(order_id) do nothing;
 get diagnostics inserted=row_count;
 select * into strict ref from payment_bridge.checkout_sessions where order_id=p_order;
 if (ref.amount_centavos,ref.live,ref.provider) is distinct from (p_amount,false,'xendit'::text) then raise exception 'Checkout terms or provider mismatch';end if;
 return jsonb_build_object('new',inserted=1,'checkout_url',ref.checkout_url);
end $$;
create function public.xendit_bind_checkout(p_order uuid,p_request text,p_url text)
returns boolean language sql security definer set search_path='' as $$
 with bound as (update payment_bridge.checkout_sessions set session_id=p_request,checkout_url=p_url where order_id=p_order and provider='xendit' and not live and session_id is null returning order_id) select exists(select from bound)
$$;
create function public.xendit_matches_checkout(p_order uuid,p_request text,p_amount bigint)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select from payment_bridge.checkout_sessions where order_id=p_order and provider='xendit' and not live and session_id=p_request and amount_centavos=p_amount)
$$;
revoke all on function public.xendit_claim_checkout(uuid,bigint),public.xendit_bind_checkout(uuid,text,text),public.xendit_matches_checkout(uuid,text,bigint) from public,anon,authenticated,service_role;
grant execute on function public.xendit_claim_checkout(uuid,bigint),public.xendit_bind_checkout(uuid,text,text),public.xendit_matches_checkout(uuid,text,bigint) to service_role;

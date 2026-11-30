create schema payment_bridge;
revoke all on schema payment_bridge from public, anon, authenticated, service_role;

create table payment_bridge.checkout_sessions (
  order_id uuid primary key,
  amount_centavos bigint not null check (amount_centavos > 0),
  live boolean not null,
  session_id text unique check (session_id ~ '^cs_[A-Za-z0-9]+$'),
  checkout_url text,
  created_at timestamptz not null default now(),
  check ((session_id is null) = (checkout_url is null))
);
alter table payment_bridge.checkout_sessions enable row level security;

-- Claim before calling the provider. A timeout holds the claim for reconciliation
-- so retrying the same purchase cannot create an additional payable session.
create function public.paymongo_claim_checkout(p_order uuid, p_amount bigint, p_live boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  inserted integer;
  ref payment_bridge.checkout_sessions;
begin
  insert into payment_bridge.checkout_sessions(order_id, amount_centavos, live)
    values(p_order,p_amount,p_live) on conflict(order_id) do nothing;
  get diagnostics inserted = row_count;
  select * into strict ref from payment_bridge.checkout_sessions where order_id=p_order;
  if (ref.amount_centavos,ref.live) is distinct from (p_amount,p_live) then
    raise exception 'Checkout terms mismatch';
  end if;
  return jsonb_build_object('new',inserted=1,'checkout_url',ref.checkout_url);
end $$;

create function public.paymongo_bind_checkout(p_order uuid, p_session text, p_url text)
returns boolean language sql security definer set search_path = '' as $$
  with bound as (
    update payment_bridge.checkout_sessions set session_id=p_session,checkout_url=p_url
    where order_id=p_order and session_id is null
    returning order_id
  )
  select exists(select from bound)
$$;

create function public.paymongo_matches_checkout(p_order uuid, p_session text, p_live boolean)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists(select from payment_bridge.checkout_sessions
    where order_id=p_order and session_id=p_session and live=p_live)
$$;

revoke all on function public.paymongo_claim_checkout(uuid,bigint,boolean),
 public.paymongo_bind_checkout(uuid,text,text),public.paymongo_matches_checkout(uuid,text,boolean)
 from public, anon, authenticated;
grant execute on function public.paymongo_claim_checkout(uuid,bigint,boolean),
 public.paymongo_bind_checkout(uuid,text,text),public.paymongo_matches_checkout(uuid,text,boolean)
 to service_role;

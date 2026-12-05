create table merch_orders.shipping_rate_proposal(
 id uuid primary key, proposer uuid not null references auth.users,
 postal_code text not null check(postal_code ~ '^[0-9]{4}$'),
 municipality text not null check(length(btrim(municipality)) between 1 and 120),
 warehouse text not null check(length(btrim(warehouse)) between 1 and 160),
 carrier text not null check(length(btrim(carrier)) between 1 and 120),
 provider text not null check(provider in ('paymongo','xendit')),
 fee_centavos integer not null check(fee_centavos between 0 and 100000000),
 max_units integer not null check(max_units between 1 and 100000),
 valid_from timestamptz not null,valid_until timestamptz not null,
 carrier_ref text not null check(length(btrim(carrier_ref)) between 1 and 240),
 recorded_at timestamptz not null default statement_timestamp(),
 check(isfinite(valid_from) and isfinite(valid_until) and valid_until>valid_from)
);
create table merch_orders.shipping_rate_decision(
 proposal_id uuid primary key references merch_orders.shipping_rate_proposal,
 reviewer uuid not null references auth.users,
 outcome text not null check(outcome in ('approved','rejected')),
 evidence text not null check(length(btrim(evidence)) between 1 and 240),
 recorded_at timestamptz not null default statement_timestamp()
);
create table merch_orders.shipping_rate_revocation(
 rate_id uuid primary key references merch_orders.shipping_rates,
 actor uuid not null references auth.users,
 reason text not null check(length(btrim(reason)) between 1 and 240),
 recorded_at timestamptz not null default statement_timestamp()
);
alter table merch_orders.shipping_rate_proposal enable row level security;
alter table merch_orders.shipping_rate_decision enable row level security;
alter table merch_orders.shipping_rate_revocation enable row level security;
revoke all on merch_orders.shipping_rate_proposal,merch_orders.shipping_rate_decision,merch_orders.shipping_rate_revocation from public,anon,authenticated,service_role;
create function merch_orders.rate_lock(p_postal text,p_warehouse text,p_provider text) returns void
language sql volatile security invoker set search_path='' as $$
 select pg_advisory_xact_lock(hashtextextended(jsonb_build_array('merch-rate',p_postal,p_warehouse,p_provider)::text,40317))
$$;
revoke all on function merch_orders.rate_lock(text,text,text) from public,anon,authenticated,service_role;
create function public.merch_propose_shipping_rate(p_id uuid,p_postal text,p_municipality text,p_warehouse text,p_carrier text,p_provider text,p_fee integer,p_units integer,p_from timestamptz,p_until timestamptz,p_carrier_ref text)
returns boolean language plpgsql security definer set search_path='' as $$
declare actor_id uuid:=commercial_work.admin(); v merch_orders.shipping_rate_proposal;
begin
 perform 1 from public.staff_roles where user_id=actor_id and role='dept_admin' for share;
 perform 1 from merch_orders.warehouse_delegations where user_id=actor_id and warehouse=p_warehouse and revoked_at is null and valid_until>now() for share;
 if not found or not merch_orders.delegated(p_warehouse) then raise insufficient_privilege;end if;
 if p_id is null or p_postal is null or p_postal !~ '^[0-9]{4}$'
 or length(btrim(coalesce(p_municipality,''))) not between 1 and 120 or length(btrim(coalesce(p_warehouse,''))) not between 1 and 160
 or length(btrim(coalesce(p_carrier,''))) not between 1 and 120 or p_provider is null or p_provider not in ('paymongo','xendit')
 or p_fee is null or p_fee not between 0 and 100000000 or p_units is null or p_units not between 1 and 100000
 or p_from is null or p_until is null or not isfinite(p_from) or not isfinite(p_until) or p_until<=greatest(now(),p_from)
 or p_until>now()+interval '366 days' or length(btrim(coalesce(p_carrier_ref,''))) not between 1 and 240
 then raise exception 'Valid exact carrier quote and scope required';end if;
 insert into merch_orders.shipping_rate_proposal(id,proposer,postal_code,municipality,warehouse,carrier,provider,fee_centavos,max_units,valid_from,valid_until,carrier_ref)
 values(p_id,actor_id,p_postal,btrim(p_municipality),p_warehouse,btrim(p_carrier),p_provider,p_fee,p_units,p_from,p_until,btrim(p_carrier_ref)) on conflict(id) do nothing;
 select * into strict v from merch_orders.shipping_rate_proposal where id=p_id;
 if (v.proposer,v.postal_code,v.municipality,v.warehouse,v.carrier,v.provider,v.fee_centavos,v.max_units,v.valid_from,v.valid_until,v.carrier_ref)
 is distinct from (actor_id,p_postal,btrim(p_municipality),p_warehouse,btrim(p_carrier),p_provider,p_fee,p_units,p_from,p_until,btrim(p_carrier_ref)) then raise exception 'Conflicting proposal';end if;
 return true;
end $$;
create function public.merch_review_shipping_rate(p_id uuid,p_outcome text,p_evidence text)
returns boolean language plpgsql security definer set search_path='' as $$
declare actor_id uuid:=commercial_work.admin(); v merch_orders.shipping_rate_proposal; d merch_orders.shipping_rate_decision;
begin
 perform 1 from public.staff_roles where user_id=actor_id and role='dept_admin' for share;
 perform 1 from commercial_work.delegation where user_id=actor_id and scope='finance' for share;
 if not commercial_work.allowed(actor_id,'finance') then raise insufficient_privilege;end if;
 if p_id is null or p_outcome is null or p_outcome not in ('approved','rejected') or length(btrim(coalesce(p_evidence,''))) not between 1 and 240 then raise exception 'Review evidence required';end if;
 select * into strict v from merch_orders.shipping_rate_proposal where id=p_id for update;
 if actor_id=v.proposer then raise insufficient_privilege;end if;
 select * into d from merch_orders.shipping_rate_decision where proposal_id=v.id;
 if found then
  if (d.reviewer,d.outcome,d.evidence) is distinct from (actor_id,p_outcome,btrim(p_evidence)) then raise exception 'Already decided';end if;
  return true;
 end if;
 if p_outcome='approved' then
  perform 1 from public.staff_roles where user_id=v.proposer and role='dept_admin' for share;
  if not found then raise exception 'Current warehouse proposer required';end if;
  perform 1 from merch_orders.warehouse_delegations where user_id=v.proposer and warehouse=v.warehouse and revoked_at is null and valid_until>now() for share;
  if not found or not exists(select 1 from auth.users where id=v.proposer and email_confirmed_at is not null) or v.valid_until<=now() then raise exception 'Current warehouse proposal required';end if;
  perform merch_orders.rate_lock(v.postal_code,v.warehouse,v.provider);
  if exists(select 1 from merch_orders.shipping_rates r where r.postal_code=v.postal_code and r.warehouse=v.warehouse and r.provider=v.provider
  and r.revoked_at is null and r.valid_from<v.valid_until and v.valid_from<r.valid_until) then raise exception 'Overlapping rate: review the existing coverage first';end if;
  insert into merch_orders.shipping_rates(id,postal_code,municipality,warehouse,carrier,provider,approval_ref,fee_centavos,max_units,valid_from,valid_until)
  values(v.id,v.postal_code,v.municipality,v.warehouse,v.carrier,v.provider,btrim(p_evidence),v.fee_centavos,v.max_units,v.valid_from,v.valid_until);
 end if;
 insert into merch_orders.shipping_rate_decision(proposal_id,reviewer,outcome,evidence) values(v.id,actor_id,p_outcome,btrim(p_evidence));
 return true;
end $$;
create function public.merch_revoke_shipping_rate(p_id uuid,p_reason text)
returns boolean language plpgsql security definer set search_path='' as $$
declare actor_id uuid:=commercial_work.admin(); r merch_orders.shipping_rates; prev merch_orders.shipping_rate_revocation;
begin
 perform 1 from public.staff_roles where user_id=actor_id and role='dept_admin' for share;
 perform 1 from commercial_work.delegation where user_id=actor_id and scope='finance' for share;
 if not commercial_work.allowed(actor_id,'finance') then raise insufficient_privilege;end if;
 if p_id is null or length(btrim(coalesce(p_reason,''))) not between 1 and 240 then raise exception 'Reason required';end if;
 select * into strict r from merch_orders.shipping_rates where id=p_id;
 perform merch_orders.rate_lock(r.postal_code,r.warehouse,r.provider);
 select * into strict r from merch_orders.shipping_rates where id=p_id for update;
 if r.revoked_at is not null then
  select * into prev from merch_orders.shipping_rate_revocation where rate_id=r.id;
  return coalesce(prev.actor=actor_id and prev.reason=btrim(p_reason),false);
 end if;
 if r.valid_until<=now() then raise exception 'Rate already expired';end if;
 update merch_orders.shipping_rates set revoked_at=statement_timestamp() where id=r.id;
 insert into merch_orders.shipping_rate_revocation(rate_id,actor,reason) values(r.id,actor_id,btrim(p_reason));
 return true;
end $$;
create function public.merch_shipping_rate_workspace(p_page integer) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare actor_id uuid:=commercial_work.admin(); finance_ok boolean;
begin
 if p_page is null or p_page not between 1 and 100000 then raise exception 'Invalid page';end if;
 finance_ok:=commercial_work.allowed(actor_id,'finance');
 return jsonb_build_object('can_review',finance_ok,
 'warehouses',coalesce((select jsonb_agg(x.warehouse order by x.warehouse) from (select distinct warehouse from merch_orders.warehouse_delegations where user_id=actor_id and revoked_at is null and valid_until>now()) x),'[]'::jsonb),
 'rows',coalesce((select jsonb_agg(to_jsonb(x) order by x.recorded_at desc,x.id) from (
 select v.id,v.postal_code,v.municipality,v.warehouse,v.carrier,v.provider,v.fee_centavos,v.max_units,v.valid_from,v.valid_until,v.carrier_ref,v.recorded_at,
 v.proposer=actor_id as mine,d.evidence as review_evidence,z.reason as revocation_reason,
 case when d.outcome='rejected' then 'rejected' when r.revoked_at is not null then 'revoked'
 when v.valid_until<=now() then 'expired' when d.outcome is null then 'pending'
 when r.id is null then 'inconsistent' when r.valid_from>now() then 'scheduled' else 'active' end as state,
 (finance_ok and d.outcome is null and v.proposer<>actor_id and v.valid_until>now()) as can_decide,
 (finance_ok and r.id is not null and r.revoked_at is null and r.valid_until>now()) as can_revoke
 from merch_orders.shipping_rate_proposal v left join merch_orders.shipping_rate_decision d on d.proposal_id=v.id
 left join merch_orders.shipping_rates r on r.id=v.id left join merch_orders.shipping_rate_revocation z on z.rate_id=r.id
 order by v.recorded_at desc,v.id limit 26 offset ((p_page-1)*25)) x),'[]'::jsonb),
 'legacy_rates', (select count(*) from merch_orders.shipping_rates r where not exists(select 1 from merch_orders.shipping_rate_proposal v where v.id=r.id)));
end $$;
revoke all on function public.merch_propose_shipping_rate(uuid,text,text,text,text,text,integer,integer,timestamptz,timestamptz,text),public.merch_review_shipping_rate(uuid,text,text),public.merch_revoke_shipping_rate(uuid,text),public.merch_shipping_rate_workspace(integer) from public,anon,authenticated,service_role;
grant execute on function public.merch_propose_shipping_rate(uuid,text,text,text,text,text,integer,integer,timestamptz,timestamptz,text),public.merch_review_shipping_rate(uuid,text,text),public.merch_revoke_shipping_rate(uuid,text),public.merch_shipping_rate_workspace(integer) to authenticated;

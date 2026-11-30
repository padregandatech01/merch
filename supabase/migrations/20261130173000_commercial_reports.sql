-- Verified Manila-period source facts and reconciliation history for local commercial reports.
create view merch_analytics.commercial_events with(security_invoker=true) as
select x.event_ref::text as reference,'sale'::text as kind,x.delivered_at as event_at,
       x.line_id,x.buyer_id,x.sku,x.units::bigint as units,x.gross_centavos as amount,x.cogs_centavos as cost
from merch_orders.delivered_lines x
union all
select x.event_ref,'credit',x.effective_at,x.line_id,x.buyer_id,x.sku,0,x.item_credit_centavos,0
from merch_orders.item_credits x
union all
select x.event_ref,'return',x.effective_at,x.line_id,null::uuid,x.sku,x.units,0,x.cost_centavos
from merch_orders.cost_reversals x;
revoke all on merch_analytics.commercial_events from public,anon,authenticated,service_role;

create function merch_analytics.commercial_digest(p_day date) returns text
language sql stable security invoker set search_path='' as $$
  select encode(sha256(convert_to(coalesce(string_agg(encode(sha256(convert_to(
      (to_jsonb(e)-'event_at' || jsonb_build_object('utc', e.event_at at time zone 'UTC'))::text,
      'UTF8')),'hex'),'' order by e.kind collate "C",e.reference collate "C",to_jsonb(e)::text collate "C"),''),'UTF8')),'hex')
  from merch_analytics.commercial_events e where e.event_at >= p_day::timestamp at time zone 'Asia/Manila'
    and e.event_at < (p_day+1)::timestamp at time zone 'Asia/Manila';
$$;
create table merch_analytics.commercial_close (
  day date not null,revision integer not null check(revision>0), digest text not null check(digest~'^[0-9a-f]{64}$'),
  reconciliation_ref text not null check(length(trim(reconciliation_ref)) between 1 and 300),
  closed_at timestamptz not null default statement_timestamp(), revoked_at timestamptz,
  primary key(day,revision)
);
revoke all on merch_analytics.commercial_close from public,anon,authenticated,service_role;
create function merch_analytics.close_commercial_day(p_day date,p_digest text,p_evidence text) returns integer
language plpgsql security invoker set search_path='' as $$
declare prev merch_analytics.commercial_close;
begin
  if p_day is null or p_day >= (statement_timestamp() at time zone 'Asia/Manila')::date then raise exception 'Select a completed Manila day'; end if;
  perform pg_advisory_xact_lock(40261,p_day-date '2000-01-01');
  if p_digest is distinct from merch_analytics.commercial_digest(p_day) then raise exception 'Source facts have changed'; end if;
  select * into prev from merch_analytics.commercial_close where day=p_day order by revision desc limit 1;
  if prev.digest=p_digest and prev.reconciliation_ref=p_evidence and prev.revoked_at is null then return prev.revision; end if;
  insert into merch_analytics.commercial_close(day,revision,digest,reconciliation_ref)
    values(p_day,coalesce(prev.revision,0)+1,p_digest,p_evidence);
  return coalesce(prev.revision,0)+1;
end $$;
create function merch_analytics.commercial_covered(p_from date,p_to date) returns boolean
language sql stable security invoker set search_path='' as $$
  select p_from<=p_to and not exists (
    select from generate_series(0,p_to-p_from) n
    left join lateral (select c.* from merch_analytics.commercial_close c where c.day=p_from+n order by c.revision desc limit 1) c on true
    where c.day is null or c.revoked_at is not null or c.digest is distinct from merch_analytics.commercial_digest(p_from+n)
  );
$$;
revoke all on function merch_analytics.commercial_digest(date), merch_analytics.close_commercial_day(date,text,text),
 merch_analytics.commercial_covered(date,date) from public,anon,authenticated,service_role;

create function public.merch_commercial_report(p_subject text,p_from date,p_to date) returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
  if not exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=auth.uid() and s.role='dept_admin' and u.email_confirmed_at is not null) then raise insufficient_privilege; end if;
  if p_subject is null or p_subject not in ('buyers','profit') or p_from is null or p_to is null or p_from>p_to or p_to-p_from>365
    or (p_subject='profit' and p_from<>p_to) then raise exception 'Invalid commercial reporting range'; end if;
  if not merch_analytics.commercial_covered(p_from,p_to) then return jsonb_build_object('coverage','unavailable'); end if;
  if p_subject='buyers' then
    with totals as (
      select buyer_id,sum(case kind when 'sale' then amount when 'credit' then -amount end) as spend
      from merch_analytics.commercial_events where kind in ('sale','credit')
      and event_at >= p_from::timestamp at time zone 'Asia/Manila' and event_at < (p_to+1)::timestamp at time zone 'Asia/Manila'
      group by buyer_id)
    select jsonb_build_object('buyers',coalesce(jsonb_agg(jsonb_build_object('buyer',buyer_id,'spend',spend::text) order by buyer_id),'[]'))
    into result from totals where spend>0 and spend=(select max(spend) from totals);
  else
    select jsonb_build_object('earned',coalesce(sum(amount) filter(where kind='sale'),0)::text,
      'credits',coalesce(sum(amount) filter(where kind='credit'),0)::text,
      'original_cost',case when count(*) filter(where kind='sale' and cost is null)=0 then coalesce(sum(cost) filter(where kind='sale'),0)::text end,
      'recovered_cost',case when count(*) filter(where kind='return' and cost is null)=0 then coalesce(sum(cost) filter(where kind='return'),0)::text end)
    into result from merch_analytics.commercial_events
    where event_at >= p_from::timestamp at time zone 'Asia/Manila' and event_at < (p_to+1)::timestamp at time zone 'Asia/Manila';
  end if;
  return result||jsonb_build_object('coverage','verified');
end $$;
revoke all on function public.merch_commercial_report(text,date,date) from public,anon,authenticated,service_role;
grant execute on function public.merch_commercial_report(text,date,date) to authenticated;

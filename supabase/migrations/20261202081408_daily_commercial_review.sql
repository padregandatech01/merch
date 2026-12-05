-- A finance steward verifies the exact daily source digest before closing.
alter table merch_analytics.commercial_close add column reviewed_by uuid;
create function public.commercial_day_review(p_day date) returns jsonb
language plpgsql security definer set search_path='' as $$
declare previous merch_analytics.commercial_close;
        digest text;
begin
  perform department_transport.require_finance_steward();
  if p_day is null or p_day >= (statement_timestamp() at time zone 'Asia/Manila')::date then raise exception 'Choose a completed Manila day'; end if;
  digest:=merch_analytics.commercial_digest(p_day);
  select * into previous from merch_analytics.commercial_close where day=p_day order by revision desc limit 1;
  return jsonb_build_object(
    'digest',digest,'revision',previous.revision,
    'state',case when previous.day is null then 'open' when previous.digest=digest and previous.revoked_at is null then 'closed' else 'changed' end,
    'totals',coalesce((
      select jsonb_agg(row_data order by kind) from (
        select e.kind,jsonb_build_object('kind',e.kind,'count',count(*),'units',sum(e.units)::text,'amount',sum(e.amount)::text, 'cost',case when count(*) filter(where e.cost is null)=0 then sum(e.cost)::text end) row_data
        from merch_analytics.commercial_events e
        where e.event_at >= p_day::timestamp at time zone 'Asia/Manila'
        and e.event_at < (p_day+1)::timestamp at time zone 'Asia/Manila'
        group by e.kind
      ) totals
    ),'[]'));
end $$;
create function public.confirm_commercial_day(p_day date,p_digest text,p_ref text) returns integer
language plpgsql security definer set search_path='' as $$
declare actor uuid:=department_transport.require_finance_steward(); revision_number integer;
begin
  if p_digest is null or p_digest !~ '^[a-f0-9]{64}$' or length(btrim(coalesce(p_ref,''))) not between 1 and 300
    then raise exception 'Verified reconciliation reference required'; end if;
  revision_number:=merch_analytics.close_commercial_day(p_day,p_digest,btrim(p_ref));
  update merch_analytics.commercial_close set reviewed_by=actor
    where day=p_day and revision=revision_number and reviewed_by is null;
  return revision_number;
end $$;
revoke all on function public.commercial_day_review(date),public.confirm_commercial_day(date,text,text)
  from public,anon,authenticated,service_role;
grant execute on function public.commercial_day_review(date),public.confirm_commercial_day(date,text,text) to authenticated;

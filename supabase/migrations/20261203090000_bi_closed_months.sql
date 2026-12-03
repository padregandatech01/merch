-- Read-only scoped analytics from independently reconciled local commercial facts.
create or replace function public.merch_bi_closed_months()
returns table(month text,coverage text,value text)
language plpgsql stable security definer set search_path='' as $$
declare m date; last_day date;
begin
 if not exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=auth.uid() and s.role='dept_admin' and u.email_confirmed_at is not null) then raise insufficient_privilege; end if;
 for m in select (date_trunc('month',statement_timestamp() at time zone 'Asia/Manila') - make_interval(months=>n))::date from generate_series(6,1,-1) n loop
  month:=to_char(m,'YYYY-MM-DD'); coverage:='unavailable'; value:=null;
  last_day:=(m+interval '1 month' - interval '1 day')::date;
  if merch_analytics.commercial_covered(m,last_day) then
   select coalesce(sum(e.units),0)::text into value from merch_analytics.commercial_events e
   where e.kind='sale' and e.event_at>=m::timestamp at time zone 'Asia/Manila' and e.event_at<(last_day+1)::timestamp at time zone 'Asia/Manila';
   coverage:='verified';
  end if;
  return next;
 end loop;
end $$;
revoke all on function public.merch_bi_closed_months() from public,anon,authenticated,service_role;
grant execute on function public.merch_bi_closed_months() to authenticated;

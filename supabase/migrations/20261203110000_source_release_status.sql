-- Read-only source approval observation. Never grants approval, exposes rows, or implies HQ receipt.
create or replace function public.department_report_release_status() returns jsonb
language plpgsql stable security definer set search_path='' as $$
declare m date:=(date_trunc('month',statement_timestamp() at time zone 'Asia/Manila')-interval '1 month')::date;
 d date:=(statement_timestamp() at time zone 'Asia/Manila')::date-1;
 p jsonb; f jsonb; rev integer; rel department_transport.finance_release%rowtype;
begin
 if not exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=auth.uid() and s.role='dept_admin' and u.email_confirmed_at is not null) then raise insufficient_privilege; end if;
 p:=merch_analytics.inventory_export_candidate(d);
 select * into rel from department_transport.finance_release where month=m order by revision desc limit 1;
 if found then f:=department_transport.approved_finance_month(m,rel.revision,rel.digest); end if;
 if p->>'dataset' is distinct from 'merch_inventory_daily' or coalesce(p->>'month',p->>'day') is distinct from to_char(d,'YYYY-MM-DD') then p:=null; end if;
 if f->>'dataset' is distinct from 'merch_sales_monthly' or f->>'month' is distinct from to_char(m,'YYYY-MM-DD') then f:=null; end if;
 return jsonb_build_array(
 jsonb_build_object('dataset','merch_inventory_daily','period',to_char(d,'YYYY-MM-DD'),'coverage',p->>'coverage','revision',p->'revision','through_time',p->>'through_time'),
 jsonb_build_object('dataset','merch_sales_monthly','period',to_char(m,'YYYY-MM-DD'),'coverage',f->>'coverage','revision',f->'revision','through_time',f->>'through_time'));
end $$;
revoke all on function public.department_report_release_status() from public,anon,authenticated,service_role;
grant execute on function public.department_report_release_status() to authenticated;

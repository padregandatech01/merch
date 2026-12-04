-- Slice 10A: a read model over the existing invoice, execution and reconciliation ledger.
-- No new payment source, obligation or authority is created.
create function public.commercial_settlement_workspace(p_status text default 'all',p_page integer default 1,p_delivery uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare viewer uuid:=auth.uid(); staff boolean; may_pay boolean; result jsonb;
begin
 if p_status is null or p_status not in ('all','awaiting_transfer','awaiting_reconciliation','reconciled','no_payment','mismatch') or p_page is null or p_page not between 1 and 100000 then raise exception 'Invalid settlement filter';end if;
 select exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=viewer and s.role='dept_admin' and u.email_confirmed_at is not null) into staff;
 if viewer is null or not (staff or (exists(select 1 from auth.users u where u.id=viewer and u.email_confirmed_at is not null) and coalesce(supply_work.active_role(viewer),'') in ('wholesaler','manufacturer'))) then raise insufficient_privilege;end if;
 may_pay:=staff and commercial_work.allowed(viewer,'payment');
 with scoped as (
 select d.id,d.request_id,v.title,r.stage,c.contract_ref,d.subject_ref,d.quantity,a.accepted_units,a.invoice_ref,a.acceptance_ref,a.recorded_at as accepted_at,a.payable,
 e.amount as execution_amount,e.provider_ref as execution_provider,e.executed_at,e.execution_ref,e.executed_by,
 p.amount as paid_amount,p.provider_ref as payment_provider,p.confirmed_at,p.recorded_at as reconciled_at,p.evidence_ref as reconciliation_ref,p.actor as payment_actor,
 r.requested_by,a.actor as accepted_by,i.supplier_role,pa.display_name as supplier_name,
 case when (p.delivery_id is not null and (e.delivery_id is null or p.amount is distinct from a.payable or e.amount is distinct from a.payable or p.provider_ref is distinct from e.provider_ref or p.confirmed_at is distinct from e.executed_at or p.actor=e.executed_by or p.actor=a.actor))
 or (e.delivery_id is not null and (e.amount is distinct from a.payable or e.executed_at<a.recorded_at or e.executed_by=r.requested_by))
 or (a.payable=0 and (e.delivery_id is not null or p.delivery_id is not null)) then 'mismatch'
 when a.payable=0 then 'no_payment' when p.delivery_id is not null then 'reconciled' when e.delivery_id is not null then 'awaiting_reconciliation' else 'awaiting_transfer' end as status
 from commercial_work.acceptance a
 join commercial_work.delivery d on d.id=a.delivery_id
 join commercial_work.request r on r.id=d.request_id
 join commercial_work.contract c on c.request_id=r.id
 join supply_work.items i on i.id=r.item_id
 join supply_work.revisions v on v.item_id=r.item_id and v.revision=r.revision
 left join public.portal_accounts pa on pa.user_id=i.owner_id
 left join commercial_work.payment_execution e on e.delivery_id=d.id
 left join commercial_work.payment p on p.delivery_id=d.id
 where (staff or i.owner_id=viewer) and (p_delivery is null or d.id=p_delivery)
 ), summary as (
 select jsonb_build_object('accepted_count',count(*),'payable',coalesce(sum(payable),0)::text,
 'awaiting_transfer',coalesce(sum(payable) filter(where status='awaiting_transfer'),0)::text,
 'awaiting_reconciliation',coalesce(sum(payable) filter(where status='awaiting_reconciliation'),0)::text,
 'reconciled',coalesce(sum(payable) filter(where status='reconciled'),0)::text,
 'mismatch_amount',coalesce(sum(payable) filter(where status='mismatch'),0)::text,
 'mismatch_count',count(*) filter(where status='mismatch'),
 'transfer_count',count(*) filter(where status='awaiting_transfer'),
 'reconciliation_count',count(*) filter(where status='awaiting_reconciliation'),
 'reconciled_count',count(*) filter(where status='reconciled'),
 'no_payment_count',count(*) filter(where status='no_payment')) as value from scoped
 ), page_rows as (
 select * from scoped where p_status='all' or status=p_status
 order by case status when 'mismatch' then 0 when 'awaiting_reconciliation' then 1 when 'awaiting_transfer' then 2 else 3 end,accepted_at desc,id
 limit 26 offset ((p_page-1)::bigint*25)
 )
 select jsonb_build_object('staff',staff,'summary',summary.value,'rows',(select coalesce(jsonb_agg(jsonb_build_object(
 'id',x.id,'request_id',x.request_id,'title',x.title,'stage',x.stage,'contract_ref',x.contract_ref,'subject',x.subject_ref,
 'quantity',x.quantity,'accepted_units',x.accepted_units,'invoice_ref',x.invoice_ref,'acceptance_ref',x.acceptance_ref,
 'accepted_at',x.accepted_at,'payable',x.payable::text,'status',x.status,
 'supplier_name',case when staff then x.supplier_name end,'supplier_role',case when staff then x.supplier_role end,
 'executed_at',case when staff or x.status<>'mismatch' then x.executed_at end,
 'confirmed_at',case when x.status='reconciled' then x.confirmed_at end,'reconciled_at',case when x.status='reconciled' then x.reconciled_at end,
 'execution_provider',case when staff then x.execution_provider end,'execution_ref',case when staff then x.execution_ref end,
 'payment_provider',case when staff then x.payment_provider end,'reconciliation_ref',case when staff then x.reconciliation_ref end,
 'execution_amount',case when staff then x.execution_amount::text end,'paid_amount',case when staff or x.status='reconciled' then x.paid_amount::text end,
 'can_execute',may_pay and x.status='awaiting_transfer' and x.requested_by<>viewer,
 'can_reconcile',may_pay and x.status='awaiting_reconciliation' and x.executed_by<>viewer and x.accepted_by<>viewer
 ) order by case x.status when 'mismatch' then 0 when 'awaiting_reconciliation' then 1 when 'awaiting_transfer' then 2 else 3 end,x.accepted_at desc,x.id),'[]'::jsonb) from page_rows x)) into result from summary;
 return result;
end $$;
revoke all on function public.commercial_settlement_workspace(text,integer,uuid) from public,anon,authenticated,service_role;
grant execute on function public.commercial_settlement_workspace(text,integer,uuid) to authenticated;

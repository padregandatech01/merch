-- Slice 12B: own supplier work summary, never department-wide counts.
create function public.merch_supplier_overview()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); role_name text; settlement jsonb;
begin
 role_name:=supply_work.active_role(actor);
 if actor is null or role_name is null or role_name not in ('wholesaler','manufacturer') or not exists(select 1 from auth.users where id=actor and email_confirmed_at is not null) then raise insufficient_privilege;end if;
 settlement:=public.commercial_settlement_workspace('all',1,null)->'summary';
 return jsonb_build_object(
 'observed_at',statement_timestamp(),'supplier_role',role_name,
 'drafts',(select count(*) from supply_work.items i join supply_work.revisions v on v.item_id=i.id and v.revision=i.head where i.owner_id=actor and v.state='draft'),
 'submitted',(select count(*) from supply_work.items i join supply_work.revisions v on v.item_id=i.id and v.revision=i.head where i.owner_id=actor and v.state='submitted'),
 'contracts',(select count(*) from commercial_work.contract c join commercial_work.request r on r.id=c.request_id join supply_work.items i on i.id=r.item_id where i.owner_id=actor),
 'deliveries_under_review',(select count(*) from commercial_work.delivery d join commercial_work.contract c on c.request_id=d.request_id join commercial_work.request r on r.id=c.request_id join supply_work.items i on i.id=r.item_id where i.owner_id=actor and not exists(select 1 from commercial_work.acceptance a where a.delivery_id=d.id)),
 'completed_contracts',(select count(*) from commercial_work.completion c join commercial_work.contract k on k.request_id=c.request_id join commercial_work.request r on r.id=c.request_id join supply_work.items i on i.id=r.item_id where i.owner_id=actor),
 'awaiting_transfer',(settlement->>'transfer_count')::bigint,
 'awaiting_reconciliation',(settlement->>'reconciliation_count')::bigint,
 'reconciled',(settlement->>'reconciled_count')::bigint,
 'settlement_attention',(settlement->>'mismatch_count')::bigint);
end $$;
revoke all on function public.merch_supplier_overview() from public,anon,authenticated,service_role;
grant execute on function public.merch_supplier_overview() to authenticated;

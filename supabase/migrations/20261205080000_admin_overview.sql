-- Slice 12A: role-gated operational overview using existing work queues.
create function public.merch_admin_overview()
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare settlements jsonb; 
begin
 perform commercial_work.admin();
 settlements:=public.commercial_settlement_workspace('all',1,null)->'summary';
 
 return jsonb_build_object(
 'observed_at',statement_timestamp(),
 'pending_applications',(select count(*) from public.supplier_applications where status='pending'),
 'needs_info_applications',(select count(*) from public.supplier_applications where status='needs_info'),
 'accepted_invitations',(select count(*) from public.supplier_relationships where status='accepted'),
 'unread_conversations',(select count(*) from public.supplier_relationships where status in ('invited','discussing','accepted','completed') and last_sender_kind='supplier' and last_message_at is not null and (admin_read_at is null or admin_read_at<last_message_at)),
 'submitted_items',(select count(*) from supply_work.items i join supply_work.revisions r on r.item_id=i.id and r.revision=i.head where r.state='submitted'),
 'deliveries_to_review',(select count(*) from commercial_work.delivery d join commercial_work.contract c on c.request_id=d.request_id where not exists(select 1 from commercial_work.acceptance a where a.delivery_id=d.id)),
 'settlements_to_transfer',(settlements->>'transfer_count')::bigint,
 'settlements_to_reconcile',(settlements->>'reconciliation_count')::bigint,
 'settlement_mismatches',(settlements->>'mismatch_count')::bigint,
 'open_support',(select count(*) from merch_orders.requests where state='open'),
 'orders_to_dispatch',(select count(*) from merch_orders.orders o where o.state='paid' and exists(select 1 from merch_orders.order_lines l join merch_orders.allocations a on a.line_id=l.id where l.order_id=o.id and a.state='paid' and a.units>(select coalesce(sum(f.units),0) from merch_orders.fulfillments f where f.allocation_id=a.id and f.kind in ('dispatch','cancel_unshipped')))),
 'orders_in_transit',(select count(*) from merch_orders.orders o where o.state='paid' and exists(select 1 from merch_orders.order_lines l join merch_orders.allocations a on a.line_id=l.id where l.order_id=o.id and a.state='paid' and exists(select 1 from merch_orders.fulfillments f where f.allocation_id=a.id and f.kind='dispatch' and f.units>(select coalesce(sum(d.units),0) from merch_orders.fulfillments d where d.parent_ref=f.event_ref and d.kind in ('delivery','delivery_failed'))))),
 'return_requests',(select count(*) from merch_orders.requests where state='open' and kind='return'));
end $$;
revoke all on function public.merch_admin_overview() from public,anon,authenticated,service_role;
grant execute on function public.merch_admin_overview() to authenticated;

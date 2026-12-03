CREATE OR REPLACE FUNCTION public.commercial_replacement_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare viewer uuid:=auth.uid();is_staff boolean;begin
 select exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=viewer and s.role='dept_admin' and u.email_confirmed_at is not null) into is_staff;
 if viewer is null or not (is_staff or (exists(select 1 from auth.users u where u.id=viewer and u.email_confirmed_at is not null) and coalesce(supply_work.active_role(viewer),'') in ('wholesaler','manufacturer'))) then raise insufficient_privilege;end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'rejected',coalesce(d.quantity-a.accepted_units,0),'authorized',x.original_id is not null,'replacement_id',y.delivery_id,'replaces',parent.original_id,'can_authorize',is_staff and q.requested_by<>viewer and x.original_id is null and q.stage='wholesale' and coalesce(a.accepted_units<d.quantity,false) and not exists(select 1 from commercial_work.completion c where c.request_id=q.id) and commercial_work.allowed(viewer,'rights') and commercial_work.allowed(viewer,'finance') and commercial_work.allowed(viewer,'acceptance'),'contract_ref',case when is_staff then x.contract_ref end,'disposition_ref',case when is_staff then x.disposition_ref end) order by d.submitted_at),'[]'::jsonb) from commercial_work.delivery d join commercial_work.request q on q.id=d.request_id join supply_work.items i on i.id=q.item_id left join commercial_work.acceptance a on a.delivery_id=d.id left join commercial_work.replacement_authorization x on x.original_id=d.id left join commercial_work.replacement_delivery y on y.original_id=d.id left join commercial_work.replacement_delivery parent on parent.delivery_id=d.id where is_staff or i.owner_id=viewer);
end $function$;
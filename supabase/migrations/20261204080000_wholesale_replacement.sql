-- Rejected wholesale units may be replaced only within original contracted scope.
create table commercial_work.replacement_authorization(
 original_id uuid primary key references commercial_work.acceptance(delivery_id),
 units integer not null check(units>0),
 reviewer_id uuid not null references auth.users(id),
 contract_ref text not null check(length(btrim(contract_ref)) between 1 and 300),
 disposition_ref text not null check(length(btrim(disposition_ref)) between 1 and 300),
 recorded_at timestamptz not null default statement_timestamp()
);
create table commercial_work.replacement_delivery(
 original_id uuid primary key references commercial_work.replacement_authorization,
 delivery_id uuid not null unique references commercial_work.delivery,
 check(original_id<>delivery_id)
);
alter table commercial_work.replacement_authorization enable row level security;
alter table commercial_work.replacement_delivery enable row level security;
revoke all on commercial_work.replacement_authorization,commercial_work.replacement_delivery from public,anon,authenticated,service_role;
create function public.commercial_authorize_replacement(p_original uuid,p_contract_ref text,p_disposition_ref text) returns void language plpgsql security definer set search_path='' as $$
declare actor_id uuid;q commercial_work.request;d commercial_work.delivery;a commercial_work.acceptance;
begin
 actor_id:=commercial_work.admin();
 if not commercial_work.allowed(actor_id,'rights') or not commercial_work.allowed(actor_id,'finance') or not commercial_work.allowed(actor_id,'acceptance') then raise insufficient_privilege;end if;
 select * into strict d from commercial_work.delivery where id=p_original;
 select * into strict q from commercial_work.request where id=d.request_id for update;
 select * into strict a from commercial_work.acceptance where delivery_id=d.id;
 if actor_id in (q.requested_by,d.submitted_by) then raise insufficient_privilege;end if;
 if q.stage<>'wholesale' or exists(select 1 from commercial_work.completion where request_id=q.id) or a.accepted_units>=d.quantity or length(btrim(coalesce(p_contract_ref,''))) not between 1 and 300 or length(btrim(coalesce(p_disposition_ref,''))) not between 1 and 300 then raise exception 'Current rejected wholesale units and verified contract remedy required';end if;
 insert into commercial_work.replacement_authorization(original_id,units,reviewer_id,contract_ref,disposition_ref) values(d.id,d.quantity-a.accepted_units,actor_id,btrim(p_contract_ref),btrim(p_disposition_ref));
end $$;
create function public.commercial_submit_replacement(p_id uuid,p_original uuid,p_reference text) returns void language plpgsql security definer set search_path='' as $$
declare actor_id uuid:=auth.uid();q commercial_work.request;d commercial_work.delivery;x commercial_work.replacement_authorization;
begin
 select * into strict d from commercial_work.delivery where id=p_original;
 select * into strict q from commercial_work.request where id=d.request_id for update;
 if not exists(select 1 from supply_work.items i join auth.users u on u.id=i.owner_id where i.id=q.item_id and i.owner_id=actor_id and u.email_confirmed_at is not null and supply_work.active_role(actor_id)=i.supplier_role) then raise insufficient_privilege;end if;
 select * into strict x from commercial_work.replacement_authorization where original_id=p_original;
 if p_id is null or q.stage<>'wholesale' or exists(select 1 from commercial_work.completion where request_id=q.id) or exists(select 1 from commercial_work.replacement_delivery where original_id=p_original) or length(btrim(coalesce(p_reference,''))) not between 1 and 300 then raise exception 'Unused authorized replacement required';end if;
 insert into commercial_work.delivery(id,request_id,subject_ref,quantity,delivery_ref,submitted_by) values(p_id,q.id,d.subject_ref,x.units,btrim(p_reference),actor_id);
 insert into commercial_work.replacement_delivery(original_id,delivery_id) values(p_original,p_id);
end $$;
create function public.commercial_replacement_status() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare viewer uuid:=auth.uid();is_staff boolean;begin
 select exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=viewer and s.role='dept_admin' and u.email_confirmed_at is not null) into is_staff;
 if viewer is null or not (is_staff or (exists(select 1 from auth.users u where u.id=viewer and u.email_confirmed_at is not null) and coalesce(supply_work.active_role(viewer),'') in ('wholesaler','manufacturer'))) then raise insufficient_privilege;end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'rejected',d.quantity-a.accepted_units,'authorized',x.original_id is not null,'replacement_id',y.delivery_id,'replaces',parent.original_id,'can_authorize',is_staff and q.requested_by<>viewer and x.original_id is null and q.stage='wholesale' and a.accepted_units<d.quantity and not exists(select 1 from commercial_work.completion c where c.request_id=q.id) and commercial_work.allowed(viewer,'rights') and commercial_work.allowed(viewer,'finance') and commercial_work.allowed(viewer,'acceptance'),'contract_ref',case when is_staff then x.contract_ref end,'disposition_ref',case when is_staff then x.disposition_ref end) order by d.submitted_at),'[]'::jsonb) from commercial_work.delivery d join commercial_work.request q on q.id=d.request_id join supply_work.items i on i.id=q.item_id join commercial_work.acceptance a on a.delivery_id=d.id left join commercial_work.replacement_authorization x on x.original_id=d.id left join commercial_work.replacement_delivery y on y.original_id=d.id left join commercial_work.replacement_delivery parent on parent.delivery_id=d.id where is_staff or i.owner_id=viewer);
end $$;
CREATE OR REPLACE FUNCTION public.commercial_submit_delivery(p_id uuid, p_contract uuid, p_subject text, p_quantity integer, p_reference text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); q commercial_work.request;begin
 select r.* into strict q from commercial_work.request r join commercial_work.contract c on c.request_id=r.id where r.id=p_contract for update of r;
 if not exists(select 1 from supply_work.items i join auth.users u on u.id=i.owner_id where i.id=q.item_id and i.owner_id=actor and u.email_confirmed_at is not null and supply_work.active_role(actor)=i.supplier_role) then raise insufficient_privilege;end if;
 if exists(select 1 from commercial_work.completion x where x.request_id=q.id) then raise exception 'Completed contract is immutable';end if;
 if p_quantity is null or p_quantity<1 or p_quantity+(select coalesce(sum(d.quantity),0) from commercial_work.delivery d where d.request_id=q.id and not exists(select 1 from commercial_work.replacement_delivery x where x.delivery_id=d.id))>q.quantity then raise exception 'Delivery exceeds contract scope';end if;
 insert into commercial_work.delivery(id,request_id,subject_ref,quantity,delivery_ref,submitted_by) values(p_id,q.id,btrim(p_subject),p_quantity,btrim(p_reference),actor);
end $function$;
CREATE OR REPLACE FUNCTION commercial_work.completion_ready(p_id uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE
 SET search_path TO ''
AS $function$
declare q commercial_work.request;c commercial_work.contract;units bigint;total numeric;
begin
 select * into q from commercial_work.request where id=p_id;
 if not found then return false;end if;
 select * into c from commercial_work.contract where request_id=p_id;
 if not found or commercial_work.cancellation_state(p_id) is not null then return false;end if;
 if exists(select 1 from commercial_work.completion where request_id=p_id) then return false;end if;
 if exists(select 1 from commercial_work.delivery d left join commercial_work.acceptance a on a.delivery_id=d.id left join commercial_work.payment p on p.delivery_id=d.id where d.request_id=p_id and (a.delivery_id is null or (a.accepted_units<>d.quantity and not exists(select 1 from commercial_work.replacement_authorization x join commercial_work.replacement_delivery y on y.original_id=x.original_id where x.original_id=d.id and x.units=d.quantity-a.accepted_units)) or (a.payable>0 and p.amount is distinct from a.payable) or (a.payable=0 and p.delivery_id is not null) or (a.accepted_units>0 and q.stage in ('wholesale','bulk') and not exists(select 1 from merch_stock.lots l where l.contract_ref=c.contract_ref and l.sku=d.subject_ref and l.inspection_line_ref=a.acceptance_ref and l.accepted=a.accepted_units and l.quarantined=d.quantity-a.accepted_units)))) then return false;end if;
 select coalesce(sum(a.accepted_units),0),coalesce(sum(a.payable),0) into units,total from commercial_work.delivery d join commercial_work.acceptance a on a.delivery_id=d.id where d.request_id=p_id;
 return units=q.quantity and total=q.amount;
end $function$;
revoke all on function public.commercial_authorize_replacement(uuid,text,text),public.commercial_submit_replacement(uuid,uuid,text),public.commercial_replacement_status() from public,anon,authenticated,service_role;
grant execute on function public.commercial_authorize_replacement(uuid,text,text),public.commercial_submit_replacement(uuid,uuid,text),public.commercial_replacement_status() to authenticated;

create table commercial_work.completion(
 request_id uuid primary key references commercial_work.contract,
 reviewer_id uuid not null references auth.users(id),
 evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 300),
 accepted_units bigint not null check(accepted_units>0),
 reconciled_amount bigint not null check(reconciled_amount>0),
 recorded_at timestamptz not null default statement_timestamp()
);
alter table commercial_work.completion enable row level security;
revoke all on commercial_work.completion from public,anon,authenticated,service_role;
-- Completion is an immutable confirmation of exact performance, not cancellation or a budget credit.
create function commercial_work.completion_ready(p_id uuid) returns boolean language plpgsql stable security invoker set search_path='' as $$
declare q commercial_work.request;c commercial_work.contract;units bigint;total numeric;
begin
 select * into q from commercial_work.request where id=p_id;
 if not found then return false;end if;
 select * into c from commercial_work.contract where request_id=p_id;
 if not found or commercial_work.cancellation_state(p_id) is not null then return false;end if;
 if exists(select 1 from commercial_work.completion where request_id=p_id) then return false;end if;
 if exists(select 1 from commercial_work.delivery d left join commercial_work.acceptance a on a.delivery_id=d.id left join commercial_work.payment p on p.delivery_id=d.id where d.request_id=p_id and (a.delivery_id is null or a.accepted_units<>d.quantity or (a.payable>0 and p.amount is distinct from a.payable) or (a.payable=0 and p.delivery_id is not null) or (q.stage in ('wholesale','bulk') and not exists(select 1 from merch_stock.lots l where l.contract_ref=c.contract_ref and l.sku=d.subject_ref and l.inspection_line_ref=a.acceptance_ref and l.accepted=a.accepted_units and l.quarantined=0)))) then return false;end if;
 select coalesce(sum(a.accepted_units),0),coalesce(sum(a.payable),0) into units,total from commercial_work.delivery d join commercial_work.acceptance a on a.delivery_id=d.id where d.request_id=p_id;
 return units=q.quantity and total=q.amount;
end $$;
create function public.commercial_complete(p_id uuid,p_evidence text) returns void language plpgsql security definer set search_path='' as $$
declare actor_id uuid;q commercial_work.request;
begin
 actor_id:=commercial_work.admin();
 if not commercial_work.allowed(actor_id,'finance') or not commercial_work.allowed(actor_id,'rights') then raise insufficient_privilege;end if;
 select * into strict q from commercial_work.request where id=p_id for update;
 if actor_id=q.requested_by then raise insufficient_privilege;end if;
 if length(btrim(coalesce(p_evidence,''))) not between 1 and 300 or not commercial_work.completion_ready(p_id) then raise exception 'Full accepted and reconciled performance required';end if;
 insert into commercial_work.completion(request_id,reviewer_id,evidence_ref,accepted_units,reconciled_amount) values(p_id,actor_id,btrim(p_evidence),q.quantity,q.amount);
end $$;
create function commercial_work.prior_blocks(p_item uuid,p_revision integer,p_stage text,p_budget uuid,p_exclusive boolean,p_self uuid) returns boolean language sql stable security invoker set search_path='' as $$
select exists(select 1 from commercial_work.request old where old.item_id=p_item and old.stage=p_stage and old.id is distinct from p_self and commercial_work.cancellation_state(old.id) is distinct from 'cancelled'
and not (p_stage='wholesale' and not p_exclusive and not old.exclusive and old.revision<p_revision and old.budget_id=p_budget and exists(select 1 from commercial_work.completion x where x.request_id=old.id)))
$$;
create function public.commercial_completion_status() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare viewer uuid:=auth.uid();is_staff boolean;begin
 select exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=viewer and s.role='dept_admin' and u.email_confirmed_at is not null) into is_staff;
 if viewer is null or not (is_staff or (exists(select 1 from auth.users u where u.id=viewer and u.email_confirmed_at is not null) and coalesce(supply_work.active_role(viewer),'') in ('wholesaler','manufacturer'))) then raise insufficient_privilege;end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('id',q.id,'completed_at',x.recorded_at,'evidence',case when is_staff then x.evidence_ref else null end,'can_complete',is_staff and q.requested_by<>viewer and commercial_work.allowed(viewer,'finance') and commercial_work.allowed(viewer,'rights') and commercial_work.completion_ready(q.id)) order by q.requested_at desc),'[]'::jsonb)
 from commercial_work.request q join commercial_work.contract c on c.request_id=q.id join supply_work.items i on i.id=q.item_id left join commercial_work.completion x on x.request_id=q.id where is_staff or i.owner_id=viewer);
end $$;

CREATE OR REPLACE FUNCTION public.commercial_create(p_id uuid, p_item uuid, p_revision integer, p_stage text, p_budget uuid, p_amount bigint, p_quantity integer, p_exclusive boolean, p_scope text, p_until timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid; i supply_work.items; v supply_work.revisions; b commercial_work.budget;begin
 actor:=commercial_work.admin();
 if p_id is null or p_amount is null or p_amount not between 1 and 100000000000 or p_quantity is null or p_quantity not between 1 and 1000000 or p_exclusive is null or p_until is null or p_until<=now() or p_until>now()+interval '30 days' or length(btrim(coalesce(p_scope,''))) not between 1 and 2000 then raise exception 'Invalid commitment';end if;
 select * into strict i from supply_work.items where id=p_item for update;
 if commercial_work.prior_blocks(p_item,p_revision,p_stage,p_budget,p_exclusive,p_id) then raise exception 'Existing commitment requires reviewed cancellation or amendment';end if;select * into strict v from supply_work.revisions where item_id=p_item and revision=p_revision;
 select * into strict b from commercial_work.budget where id=p_budget for share;
 if not commercial_work.current_offer(p_item,p_revision) or i.owner_id=actor or b.revoked_at is not null or b.valid_until<p_until or b.ceiling<p_amount then raise exception 'Current offer and budget required';end if;
 if i.supplier_role='wholesaler' then
 if p_stage is distinct from 'wholesale' or p_quantity not between (v.fields->>'moq')::int and (v.fields->>'quantity')::int or p_amount<(v.fields->>'price_centavos')::bigint*p_quantity or (v.fields->>'valid_until')::date<=(now() at time zone 'Asia/Manila')::date then raise exception 'Invalid wholesale quote';end if;
 else
 if p_stage is null or p_stage not in ('sample','bulk') or p_quantity>(v.fields->>'quantity')::int or p_amount>(v.fields->>'price_centavos')::bigint then raise exception 'Invalid manufacturing proposal';end if;
 if p_stage='bulk' and not exists(select 1 from commercial_work.request s join commercial_work.delivery d on d.request_id=s.id join commercial_work.acceptance a on a.delivery_id=d.id where s.item_id=p_item and s.revision=p_revision and s.stage='sample' and s.budget_id=p_budget and a.accepted_units>0) then raise exception 'Accepted sample required';end if;
 end if;
 insert into commercial_work.request(id,item_id,revision,stage,budget_id,amount,quantity,exclusive,scope,requested_by,expires_at) values(p_id,p_item,p_revision,p_stage,p_budget,p_amount,p_quantity,p_exclusive,btrim(p_scope),actor,p_until);
 return p_id;end $function$;
CREATE OR REPLACE FUNCTION public.commercial_review(p_id uuid, p_kind text, p_evidence text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare reviewer_id uuid; q commercial_work.request; b commercial_work.budget; reserved numeric;begin
 reviewer_id:=commercial_work.admin();
 if p_kind is null or p_kind not in ('rights','finance','routine') or not commercial_work.allowed(reviewer_id,p_kind) or length(btrim(coalesce(p_evidence,''))) not between 1 and 300 then raise insufficient_privilege;end if;
 select * into strict q from commercial_work.request where id=p_id for update;perform 1 from supply_work.items where id=q.item_id for update;select * into strict b from commercial_work.budget where id=q.budget_id for update;
 if commercial_work.cancellation_state(p_id) is not null or q.requested_by=reviewer_id or q.expires_at<=now() or b.revoked_at is not null or b.valid_until<=now() or not commercial_work.current_offer(q.item_id,q.revision) then raise exception 'Current independent review required';end if;
 if p_kind='owner' and exists(select 1 from commercial_work.review v where v.request_id=p_id and v.kind in ('rights','finance') and v.actor=reviewer_id) then raise exception 'Owner approval must be separate from supporting reviews';end if;
 if p_kind in ('rights','finance') and exists(select 1 from commercial_work.review v where v.request_id=p_id and v.kind='owner' and v.actor=reviewer_id) then raise exception 'Owner approval must be separate from supporting reviews';end if;
 if p_kind in ('owner','routine') then
 if commercial_work.prior_blocks(q.item_id,q.revision,q.stage,q.budget_id,q.exclusive,q.id) then raise exception 'Prior commitment requires reviewed amendment';end if;
 if p_kind is distinct from commercial_work.final_kind(p_id) or (select count(*) from commercial_work.review v where v.request_id=p_id and v.kind in ('rights','finance') and commercial_work.allowed(v.actor,v.kind))<>2 then raise exception 'Independent rights and finance reviews required';end if;
 select coalesce(sum(r.amount),0) into reserved from commercial_work.request r where r.budget_id=b.id and commercial_work.reserved(r.id);
 if reserved+q.amount>b.ceiling then raise exception 'Budget exhausted';end if;
 if q.stage in ('sample','bulk') and q.amount+(select coalesce(sum(r.amount),0) from commercial_work.request r where r.item_id=q.item_id and r.revision=q.revision and r.id<>q.id and commercial_work.reserved(r.id))>(select (v.fields->>'price_centavos')::bigint from supply_work.revisions v where v.item_id=q.item_id and v.revision=q.revision) then raise exception 'Bid total exceeded';end if;
 end if;
 insert into commercial_work.review(request_id,kind,actor,evidence) values(p_id,p_kind,reviewer_id,btrim(p_evidence));
end $function$;
CREATE OR REPLACE FUNCTION owner_finance.apply_command(p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
 SET "TimeZone" TO 'UTC'
AS $function$
declare k uuid; kind_name text; fp text; prior owner_finance.receipt; result_name text:='rejected'; q commercial_work.request; b commercial_work.budget; sub owner_finance.submission; body jsonb; until_at timestamptz; deadline timestamptz; owner_id uuid; owner_ref text; decision_ref text; own_hash text; approved_flag boolean; reserved numeric; group_ref text; budget_label text; amount_value bigint; target_id uuid;
begin
 k:=(p->>'id')::uuid;kind_name:=p->>'kind';deadline:=(p->>'apply_by')::timestamptz;owner_id:=(p->>'owner_id')::uuid;owner_ref:=p->>'owner_ref';decision_ref:=p->>'decision_ref';until_at:=(p->>'valid_until')::timestamptz;
 if k is null or kind_name is null or kind_name not in ('budget','decision') or owner_id is null or deadline is null or until_at is null or length(btrim(coalesce(owner_ref,''))) not between 1 and 200 or length(btrim(coalesce(decision_ref,''))) not between 1 and 200 then raise exception 'Invalid financial command';end if;
 if kind_name='budget' then
 if not(p ?& array['id','kind','apply_by','owner_id','owner_ref','decision_ref','valid_until','related_ref','label','ceiling']) or p-array['id','kind','apply_by','owner_id','owner_ref','decision_ref','valid_until','related_ref','label','ceiling']<>'{}'::jsonb then raise exception 'Invalid budget command';end if;
 else
 if not(p ?& array['id','kind','apply_by','owner_id','owner_ref','decision_ref','valid_until','request_id','submission_digest','owner_email_digest','approved']) or p-array['id','kind','apply_by','owner_id','owner_ref','decision_ref','valid_until','request_id','submission_digest','owner_email_digest','approved']<>'{}'::jsonb or jsonb_typeof(p->'approved') is distinct from 'boolean' then raise exception 'Invalid decision command';end if;end if;
 fp:=owner_finance.digest(p);perform pg_advisory_xact_lock(395226,31);
 select * into prior from owner_finance.receipt where id=k;
 if found then if prior.command_digest<>fp then raise exception 'Conflicting command';end if;return jsonb_build_object('id',k,'digest',fp,'result',prior.result,'recorded_at',prior.recorded_at);end if;
 if deadline>now() and deadline<=now()+interval '10 minutes' and until_at>now() then
 if kind_name='budget' then
 group_ref:=btrim(p->>'related_ref');budget_label:=btrim(p->>'label');amount_value:=(p->>'ceiling')::bigint;
 if length(group_ref) between 1 and 200 and length(budget_label) between 1 and 160 and amount_value between 1 and 100000000000 and until_at<=now()+interval '90 days' then
 insert into commercial_work.budget(id,related_ref,label,ceiling,owner_evidence,valid_until) values(k,group_ref,budget_label,amount_value,'HQ:'||k::text||':'||decision_ref,until_at) on conflict do nothing;
 if found then result_name:='applied';end if;end if;
 else
 target_id:=(p->>'request_id')::uuid;own_hash:=p->>'owner_email_digest';approved_flag:=(p->>'approved')::boolean;
 select * into q from commercial_work.request where id=target_id for update;
 if found then
 perform 1 from supply_work.items where id=q.item_id for update;
 select * into strict b from commercial_work.budget where id=q.budget_id for update;
 select * into sub from owner_finance.submission where request_id=q.id;
 body:=owner_finance.packet(q.id);
 if sub.request_id is not null and body is not null and sub.digest=owner_finance.digest(body) and sub.digest=p->>'submission_digest' and own_hash ~ '^[a-f0-9]{64}$' and own_hash<>body->>'requester' and not exists(select 1 from jsonb_array_elements(body->'reviews') j where j->>'reviewer'=own_hash) and until_at<=q.expires_at and until_at<=now()+interval '24 hours' and not exists(select 1 from owner_finance.decision where request_id=q.id) and not exists(select 1 from commercial_work.review where request_id=q.id and kind in ('owner','routine')) then
 select coalesce(sum(r.amount),0) into reserved from commercial_work.request r where r.budget_id=b.id and commercial_work.reserved(r.id);
 if not approved_flag or (reserved+q.amount<=b.ceiling and not commercial_work.prior_blocks(q.item_id,q.revision,q.stage,q.budget_id,q.exclusive,q.id) and (q.stage not in ('sample','bulk') or q.amount+(select coalesce(sum(r.amount),0) from commercial_work.request r where r.item_id=q.item_id and r.revision=q.revision and r.id<>q.id and commercial_work.reserved(r.id))<=(select (v.fields->>'price_centavos')::bigint from supply_work.revisions v where v.item_id=q.item_id and v.revision=q.revision))) then
 insert into owner_finance.decision(request_id,command_id,submission_digest,owner_id,owner_ref,decision_ref,approved,valid_until) values(q.id,k,sub.digest,owner_id,owner_ref,decision_ref,approved_flag,until_at);
 if approved_flag then insert into commercial_work.review(request_id,kind,actor,evidence) values(q.id,'owner',owner_id,'HQ:'||k::text||':'||decision_ref);end if;
 result_name:='applied';end if;end if;end if;
 end if;end if;
 insert into owner_finance.receipt(id,command_digest,kind,result) values(k,fp,kind_name,result_name) returning * into prior;
 return jsonb_build_object('id',k,'digest',fp,'result',prior.result,'recorded_at',prior.recorded_at);
end $function$;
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
 if p_quantity is null or p_quantity<1 or p_quantity+(select coalesce(sum(d.quantity),0) from commercial_work.delivery d where d.request_id=q.id)>q.quantity then raise exception 'Delivery exceeds contract scope';end if;
 insert into commercial_work.delivery(id,request_id,subject_ref,quantity,delivery_ref,submitted_by) values(p_id,q.id,btrim(p_subject),p_quantity,btrim(p_reference),actor);
end $function$;
revoke all on function commercial_work.completion_ready(uuid),commercial_work.prior_blocks(uuid,integer,text,uuid,boolean,uuid) from public,anon,authenticated,service_role;
revoke all on function public.commercial_complete(uuid,text),public.commercial_completion_status() from public,anon,authenticated,service_role;
grant execute on function public.commercial_complete(uuid,text),public.commercial_completion_status() to authenticated;

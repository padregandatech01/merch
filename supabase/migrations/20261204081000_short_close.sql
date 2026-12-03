-- Narrow bilateral short-close amendment: no extra spending, no release of original reserve.
alter table owner_finance.receipt drop constraint receipt_kind_check;
alter table owner_finance.receipt add constraint receipt_kind_check check(kind in ('budget','decision','budget_adjustment','short_close'));
create table commercial_work.short_close_proposal(
 id uuid primary key,request_id uuid not null references commercial_work.contract,
 requester uuid not null references auth.users(id),
 snapshot jsonb not null,reason text not null check(length(btrim(reason)) between 1 and 400),
 disposition_ref text not null check(length(btrim(disposition_ref)) between 1 and 300),
 created_at timestamptz not null default statement_timestamp()
);
create table commercial_work.short_close_consent(
 proposal_id uuid primary key references commercial_work.short_close_proposal,
 supplier uuid not null references auth.users(id),agreed boolean not null,
 evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 300),
 recorded_at timestamptz not null default statement_timestamp()
);
create table commercial_work.short_close_review(
 proposal_id uuid primary key references commercial_work.short_close_proposal,
 reviewer uuid not null references auth.users(id),
 evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 300),
 packet jsonb not null,digest text not null,recorded_at timestamptz not null default statement_timestamp()
);
create table owner_finance.short_close_decision(
 proposal_id uuid primary key references commercial_work.short_close_review,
 command_id uuid not null unique references owner_finance.receipt,
 owner_id uuid not null,approved boolean not null,digest text not null,
 decision_ref text not null,valid_until timestamptz not null,recorded_at timestamptz not null default statement_timestamp()
);
create table commercial_work.short_close_resolution(
 proposal_id uuid primary key references commercial_work.short_close_proposal,
 reviewer uuid not null references auth.users(id),outcome text not null check(outcome in ('closed','abandoned')),
 evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 300),
 recorded_at timestamptz not null default statement_timestamp()
);
alter table commercial_work.short_close_proposal enable row level security;
revoke all on commercial_work.short_close_proposal from public,anon,authenticated,service_role;
alter table commercial_work.short_close_consent enable row level security;
revoke all on commercial_work.short_close_consent from public,anon,authenticated,service_role;
alter table commercial_work.short_close_review enable row level security;
revoke all on commercial_work.short_close_review from public,anon,authenticated,service_role;
alter table owner_finance.short_close_decision enable row level security;
revoke all on owner_finance.short_close_decision from public,anon,authenticated,service_role;
alter table commercial_work.short_close_resolution enable row level security;
revoke all on commercial_work.short_close_resolution from public,anon,authenticated,service_role;
create index short_close_request_idx on commercial_work.short_close_proposal(request_id);
create function commercial_work.short_close_hold(p_request uuid) returns boolean language sql stable security invoker set search_path='' as $$
select exists(select 1 from commercial_work.short_close_proposal p left join commercial_work.short_close_consent c on c.proposal_id=p.id left join owner_finance.short_close_decision d on d.proposal_id=p.id left join commercial_work.short_close_resolution z on z.proposal_id=p.id where p.request_id=p_request and (z.outcome='closed' or (z.proposal_id is null and c.agreed is distinct from false and d.approved is distinct from false)))
$$;
create function commercial_work.short_closed(p_request uuid) returns boolean language sql stable security invoker set search_path='' as $$
select exists(select 1 from commercial_work.short_close_proposal p join commercial_work.short_close_resolution z on z.proposal_id=p.id and z.outcome='closed' where p.request_id=p_request)
$$;
create function commercial_work.short_close_snapshot(p_request uuid) returns jsonb language plpgsql stable security invoker set search_path='' set timezone='UTC' as $$
declare q commercial_work.request;c commercial_work.contract;units bigint;total bigint;rows_data jsonb;
begin
 select * into q from commercial_work.request where id=p_request;if not found then return null;end if;
 select * into c from commercial_work.contract where request_id=p_request;
 if not found or q.stage<>'wholesale' or q.exclusive or exists(select 1 from commercial_work.completion x where x.request_id=q.id) then return null;end if;
 if exists(select 1 from commercial_work.delivery d left join commercial_work.acceptance a on a.delivery_id=d.id left join commercial_work.payment p on p.delivery_id=d.id where d.request_id=q.id and (a.delivery_id is null or (a.payable>0 and p.amount is distinct from a.payable) or (a.payable=0 and p.delivery_id is not null) or (a.accepted_units>0 and not exists(select 1 from merch_stock.lots l where l.contract_ref=c.contract_ref and l.sku=d.subject_ref and l.inspection_line_ref=a.acceptance_ref and l.accepted=a.accepted_units and l.quarantined=d.quantity-a.accepted_units)))) then return null;end if;
 select coalesce(sum(a.accepted_units),0),coalesce(sum(a.payable),0)::bigint,jsonb_agg(jsonb_build_object('delivery',d.id,'quantity',d.quantity,'subject',d.subject_ref,'acceptance',to_jsonb(a),'payment',to_jsonb(p)) order by d.id) into units,total,rows_data from commercial_work.delivery d join commercial_work.acceptance a on a.delivery_id=d.id left join commercial_work.payment p on p.delivery_id=d.id where d.request_id=q.id;
 if units<=0 or units>=q.quantity or total<=0 or total>q.amount then return null;end if;
 return jsonb_build_object('request_id',q.id,'contract_ref',c.contract_ref,'title',(select v.title from supply_work.revisions v where v.item_id=q.item_id and v.revision=q.revision),'quantity',q.quantity,'amount',q.amount,'accepted_units',units,'paid_amount',total,'performance_digest',owner_finance.digest(rows_data));
end $$;
create function commercial_work.short_close_packet(p_id uuid) returns jsonb language sql stable security invoker set search_path='' set timezone='UTC' as $$
select p.snapshot||jsonb_build_object('id',p.id,'reason',p.reason,'disposition_ref',p.disposition_ref,'supplier_consent_ref',c.evidence_ref,'review_ref',r.evidence_ref,'requester',owner_finance.email_digest(u.email),'reviewer',owner_finance.email_digest(v.email),'supplier',(select owner_finance.email_digest(a.email) from auth.users a where a.id=c.supplier))
from commercial_work.short_close_proposal p join commercial_work.short_close_consent c on c.proposal_id=p.id and c.agreed join commercial_work.short_close_review r on r.proposal_id=p.id join auth.users u on u.id=p.requester join auth.users v on v.id=r.reviewer join supply_work.items i on i.id=(select q.item_id from commercial_work.request q where q.id=p.request_id)
where p.id=p_id and p.snapshot= commercial_work.short_close_snapshot(p.request_id) and c.supplier=i.owner_id and supply_work.active_role(c.supplier)=i.supplier_role and exists(select 1 from auth.users a where a.id=c.supplier and a.email_confirmed_at is not null and a.email is not null) and exists(select 1 from public.staff_roles s where s.user_id=p.requester and s.role='dept_admin') and u.email_confirmed_at is not null and v.email_confirmed_at is not null and u.email is not null and v.email is not null and commercial_work.allowed(r.reviewer,'rights') and commercial_work.allowed(r.reviewer,'finance') and not exists(select 1 from commercial_work.short_close_resolution z where z.proposal_id=p.id)
$$;
create function public.commercial_propose_short_close(p_id uuid,p_request uuid,p_reason text,p_disposition text) returns uuid language plpgsql security definer set search_path='' as $$
declare actor_id uuid;q commercial_work.request;body jsonb;begin
 actor_id:=commercial_work.admin();select * into strict q from commercial_work.request where id=p_request for update;
 if actor_id<>q.requested_by then raise insufficient_privilege;end if;
 body:=commercial_work.short_close_snapshot(q.id);
 if p_id is null or body is null or commercial_work.short_close_hold(q.id) or length(btrim(coalesce(p_reason,''))) not between 1 and 400 or length(btrim(coalesce(p_disposition,''))) not between 1 and 300 then raise exception 'Current settled partial performance required';end if;
 insert into commercial_work.short_close_proposal(id,request_id,requester,snapshot,reason,disposition_ref) values(p_id,q.id,actor_id,body,btrim(p_reason),btrim(p_disposition));return p_id;
end $$;
create function public.commercial_consent_short_close(p_id uuid,p_agreed boolean,p_reference text) returns void language plpgsql security definer set search_path='' as $$
declare actor_id uuid:=auth.uid();p commercial_work.short_close_proposal;q commercial_work.request;begin
 select * into strict p from commercial_work.short_close_proposal where id=p_id;
 select * into strict q from commercial_work.request where id=p.request_id for update;
 if not exists(select 1 from supply_work.items i join auth.users u on u.id=i.owner_id where i.id=q.item_id and i.owner_id=actor_id and u.email_confirmed_at is not null and supply_work.active_role(actor_id)=i.supplier_role) then raise insufficient_privilege;end if;
 if p_agreed is null or p.snapshot is distinct from commercial_work.short_close_snapshot(q.id) or exists(select 1 from commercial_work.short_close_resolution z where z.proposal_id=p.id) or length(btrim(coalesce(p_reference,''))) not between 1 and 300 then raise exception 'Current proposal required';end if;
 insert into commercial_work.short_close_consent(proposal_id,supplier,agreed,evidence_ref) values(p.id,actor_id,p_agreed,btrim(p_reference));
end $$;
create function public.commercial_review_short_close(p_id uuid,p_reference text) returns void language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare actor_id uuid;p commercial_work.short_close_proposal;q commercial_work.request;c commercial_work.short_close_consent;body jsonb;begin
 actor_id:=commercial_work.admin();
 if not commercial_work.allowed(actor_id,'rights') or not commercial_work.allowed(actor_id,'finance') then raise insufficient_privilege;end if;
 select * into strict p from commercial_work.short_close_proposal where id=p_id;select * into strict q from commercial_work.request where id=p.request_id for update;
 select * into strict c from commercial_work.short_close_consent where proposal_id=p.id;
 if actor_id in (p.requester,c.supplier) then raise insufficient_privilege;end if;
 if not c.agreed or p.snapshot is distinct from commercial_work.short_close_snapshot(q.id) or exists(select 1 from commercial_work.short_close_resolution z where z.proposal_id=p.id) or length(btrim(coalesce(p_reference,''))) not between 1 and 300 then raise exception 'Current consent and independent review required';end if;
 body:=p.snapshot||jsonb_build_object('id',p.id,'reason',p.reason,'disposition_ref',p.disposition_ref,'supplier_consent_ref',c.evidence_ref,'review_ref',btrim(p_reference),'requester',(select owner_finance.email_digest(email) from auth.users where id=p.requester),'reviewer',(select owner_finance.email_digest(email) from auth.users where id=actor_id),'supplier',(select owner_finance.email_digest(email) from auth.users where id=c.supplier));
 insert into commercial_work.short_close_review(proposal_id,reviewer,evidence_ref,packet,digest) values(p.id,actor_id,btrim(p_reference),body,owner_finance.digest(body));
 if commercial_work.short_close_packet(p.id) is distinct from body then raise exception 'Current parties and evidence required';end if;
end $$;
create function owner_finance.short_close_directory() returns jsonb language sql stable security invoker set search_path='' as $$
select coalesce(jsonb_agg(jsonb_build_object('id',r.proposal_id,'digest',r.digest,'packet',r.packet) order by r.recorded_at),'[]'::jsonb) from (select r.* from commercial_work.short_close_review r where not exists(select 1 from owner_finance.short_close_decision d where d.proposal_id=r.proposal_id) and r.packet=commercial_work.short_close_packet(r.proposal_id) order by r.recorded_at limit 50) r
$$;
create function owner_finance.apply_short_close(p jsonb) returns jsonb language plpgsql security invoker set search_path='' set timezone='UTC' as $$
declare k uuid;target uuid;own uuid;deadline timestamptz;until_at timestamptz;fp text;prior owner_finance.receipt;result_name text:='rejected';proposal commercial_work.short_close_proposal;review_row commercial_work.short_close_review;body jsonb;approved_flag boolean;
begin
 if jsonb_typeof(p) is distinct from 'object' or not(p ?& array['id','kind','proposal_id','submission_digest','owner_id','owner_ref','owner_email_digest','decision_ref','apply_by','valid_until','approved']) or p-array['id','kind','proposal_id','submission_digest','owner_id','owner_ref','owner_email_digest','decision_ref','apply_by','valid_until','approved']<>'{}'::jsonb or p->>'kind' is distinct from 'short_close' or jsonb_typeof(p->'approved') is distinct from 'boolean' then raise exception 'Invalid short-close command';end if;
 k:=(p->>'id')::uuid;target:=(p->>'proposal_id')::uuid;own:=(p->>'owner_id')::uuid;deadline:=(p->>'apply_by')::timestamptz;until_at:=(p->>'valid_until')::timestamptz;approved_flag:=(p->>'approved')::boolean;
 if k is null or target is null or own is null or deadline is null or until_at is null or not isfinite(deadline) or not isfinite(until_at) or coalesce(p->>'submission_digest','') !~ '^[a-f0-9]{64}$' or coalesce(p->>'owner_email_digest','') !~ '^[a-f0-9]{64}$' or length(btrim(coalesce(p->>'owner_ref',''))) not between 1 and 200 or length(btrim(coalesce(p->>'decision_ref',''))) not between 1 and 200 then raise exception 'Invalid short-close command';end if;
 fp:=owner_finance.digest(p);perform pg_advisory_xact_lock(395226,31);
 select * into prior from owner_finance.receipt where id=k;if found then if prior.command_digest is distinct from fp or prior.kind<>'short_close' then raise exception 'Conflicting replay';end if;return jsonb_build_object('id',k,'digest',fp,'result',prior.result,'recorded_at',prior.recorded_at);end if;
 if deadline>now() and deadline<=now()+interval '10 minutes' and until_at>now() and until_at<=now()+interval '24 hours' then
 select * into proposal from commercial_work.short_close_proposal where id=target;
 if found then
 perform 1 from commercial_work.request where id=proposal.request_id for update;
 select * into review_row from commercial_work.short_close_review where proposal_id=target;
 body:=commercial_work.short_close_packet(target);
 if review_row.proposal_id is not null and body is not null and review_row.packet=body and review_row.digest=p->>'submission_digest' and review_row.digest=owner_finance.digest(body) and p->>'owner_email_digest'<>body->>'requester' and p->>'owner_email_digest'<>body->>'reviewer' and p->>'owner_email_digest'<>body->>'supplier' and not exists(select 1 from owner_finance.short_close_decision where proposal_id=target) then result_name:='applied';end if;
 end if;end if;
 insert into owner_finance.receipt(id,command_digest,kind,result) values(k,fp,'short_close',result_name) returning * into prior;
 if result_name='applied' then insert into owner_finance.short_close_decision(proposal_id,command_id,owner_id,approved,digest,decision_ref,valid_until) values(target,k,own,approved_flag,review_row.digest,btrim(p->>'decision_ref'),until_at);end if;
 return jsonb_build_object('id',k,'digest',fp,'result',prior.result,'recorded_at',prior.recorded_at);
end $$;
create function public.commercial_resolve_short_close(p_id uuid,p_outcome text,p_reference text) returns void language plpgsql security definer set search_path='' as $$
declare actor_id uuid;p commercial_work.short_close_proposal;q commercial_work.request;d owner_finance.short_close_decision;body jsonb;begin
 actor_id:=commercial_work.admin();if not commercial_work.allowed(actor_id,'rights') or not commercial_work.allowed(actor_id,'finance') then raise insufficient_privilege;end if;
 select * into strict p from commercial_work.short_close_proposal where id=p_id;select * into strict q from commercial_work.request where id=p.request_id for update;
 if actor_id=p.requester or exists(select 1 from commercial_work.short_close_consent c where c.proposal_id=p.id and c.supplier=actor_id) then raise insufficient_privilege;end if;
 select * into d from owner_finance.short_close_decision where proposal_id=p.id;
 if p_outcome is null or p_outcome not in ('closed','abandoned') or exists(select 1 from commercial_work.short_close_resolution where proposal_id=p.id) or length(btrim(coalesce(p_reference,''))) not between 1 and 300 then raise exception 'Current independent resolution required';end if;
 if p_outcome='closed' then
 body:=commercial_work.short_close_packet(p.id);
 if d.proposal_id is null or not d.approved or d.valid_until<=now() or body is null or d.digest is distinct from owner_finance.digest(body) then raise exception 'Current exact Owner approval and signed bilateral amendment required';end if;
 else
 if d.approved and d.valid_until>now() then raise exception 'Active Owner authorization must be resolved before abandonment';end if;
 end if;
 insert into commercial_work.short_close_resolution(proposal_id,reviewer,outcome,evidence_ref) values(p.id,actor_id,p_outcome,btrim(p_reference));
end $$;
create function public.commercial_short_close_status() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare viewer uuid:=auth.uid();is_staff boolean;begin
 select exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=viewer and s.role='dept_admin' and u.email_confirmed_at is not null) into is_staff;
 if viewer is null or not (is_staff or (exists(select 1 from auth.users u where u.id=viewer and u.email_confirmed_at is not null) and coalesce(supply_work.active_role(viewer),'') in ('wholesaler','manufacturer'))) then raise insufficient_privilege;end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('request_id',q.id,'eligible',is_staff and q.requested_by=viewer and not commercial_work.short_close_hold(q.id) and commercial_work.short_close_snapshot(q.id) is not null,'hold',commercial_work.short_close_hold(q.id),'closed',commercial_work.short_closed(q.id),'proposals',(select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'snapshot',p.snapshot,'reason',p.reason,'disposition',p.disposition_ref,'created_at',p.created_at,'state',case when z.outcome is not null then z.outcome when c.agreed=false then 'supplier_declined' when d.approved=false then 'owner_declined' when d.approved and d.valid_until<=now() then 'approval_expired' when d.approved then 'owner_approved' when r.proposal_id is not null then 'awaiting_owner' when c.agreed then 'awaiting_review' else 'awaiting_supplier' end,'consent_ref',c.evidence_ref,'review_ref',case when is_staff then r.evidence_ref end,'decision_ref',case when is_staff then d.decision_ref end,'resolution_ref',z.evidence_ref,'can_review',is_staff and viewer<>p.requester and commercial_work.allowed(viewer,'rights') and commercial_work.allowed(viewer,'finance'),'valid_until',d.valid_until) order by p.created_at desc),'[]'::jsonb) from commercial_work.short_close_proposal p left join commercial_work.short_close_consent c on c.proposal_id=p.id left join commercial_work.short_close_review r on r.proposal_id=p.id left join owner_finance.short_close_decision d on d.proposal_id=p.id left join commercial_work.short_close_resolution z on z.proposal_id=p.id where p.request_id=q.id)) order by q.requested_at desc),'[]'::jsonb) from commercial_work.request q join commercial_work.contract c on c.request_id=q.id join supply_work.items i on i.id=q.item_id where is_staff or i.owner_id=viewer);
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
 if commercial_work.short_close_hold(q.id) or exists(select 1 from commercial_work.completion x where x.request_id=q.id) then raise exception 'Completed contract is immutable';end if;
 if p_quantity is null or p_quantity<1 or p_quantity+(select coalesce(sum(d.quantity),0) from commercial_work.delivery d where d.request_id=q.id and not exists(select 1 from commercial_work.replacement_delivery x where x.delivery_id=d.id))>q.quantity then raise exception 'Delivery exceeds contract scope';end if;
 insert into commercial_work.delivery(id,request_id,subject_ref,quantity,delivery_ref,submitted_by) values(p_id,q.id,btrim(p_subject),p_quantity,btrim(p_reference),actor);
end $function$;
CREATE OR REPLACE FUNCTION public.commercial_submit_replacement(p_id uuid, p_original uuid, p_reference text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor_id uuid:=auth.uid();q commercial_work.request;d commercial_work.delivery;x commercial_work.replacement_authorization;
begin
 select * into strict d from commercial_work.delivery where id=p_original;
 select * into strict q from commercial_work.request where id=d.request_id for update;
 if not exists(select 1 from supply_work.items i join auth.users u on u.id=i.owner_id where i.id=q.item_id and i.owner_id=actor_id and u.email_confirmed_at is not null and supply_work.active_role(actor_id)=i.supplier_role) then raise insufficient_privilege;end if;
 select * into strict x from commercial_work.replacement_authorization where original_id=p_original;
 if p_id is null or commercial_work.short_close_hold(q.id) or q.stage<>'wholesale' or exists(select 1 from commercial_work.completion where request_id=q.id) or exists(select 1 from commercial_work.replacement_delivery where original_id=p_original) or length(btrim(coalesce(p_reference,''))) not between 1 and 300 then raise exception 'Unused authorized replacement required';end if;
 insert into commercial_work.delivery(id,request_id,subject_ref,quantity,delivery_ref,submitted_by) values(p_id,q.id,d.subject_ref,x.units,btrim(p_reference),actor_id);
 insert into commercial_work.replacement_delivery(original_id,delivery_id) values(p_original,p_id);
end $function$;
CREATE OR REPLACE FUNCTION public.commercial_authorize_replacement(p_original uuid, p_contract_ref text, p_disposition_ref text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor_id uuid;q commercial_work.request;d commercial_work.delivery;a commercial_work.acceptance;
begin
 actor_id:=commercial_work.admin();
 if not commercial_work.allowed(actor_id,'rights') or not commercial_work.allowed(actor_id,'finance') or not commercial_work.allowed(actor_id,'acceptance') then raise insufficient_privilege;end if;
 select * into strict d from commercial_work.delivery where id=p_original;
 select * into strict q from commercial_work.request where id=d.request_id for update;
 select * into strict a from commercial_work.acceptance where delivery_id=d.id;
 if actor_id in (q.requested_by,d.submitted_by) then raise insufficient_privilege;end if;
 if commercial_work.short_close_hold(q.id) or q.stage<>'wholesale' or exists(select 1 from commercial_work.completion where request_id=q.id) or a.accepted_units>=d.quantity or length(btrim(coalesce(p_contract_ref,''))) not between 1 and 300 or length(btrim(coalesce(p_disposition_ref,''))) not between 1 and 300 then raise exception 'Current rejected wholesale units and verified contract remedy required';end if;
 insert into commercial_work.replacement_authorization(original_id,units,reviewer_id,contract_ref,disposition_ref) values(d.id,d.quantity-a.accepted_units,actor_id,btrim(p_contract_ref),btrim(p_disposition_ref));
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
 if not found or commercial_work.short_close_hold(p_id) or commercial_work.cancellation_state(p_id) is not null then return false;end if;
 if exists(select 1 from commercial_work.completion where request_id=p_id) then return false;end if;
 if exists(select 1 from commercial_work.delivery d left join commercial_work.acceptance a on a.delivery_id=d.id left join commercial_work.payment p on p.delivery_id=d.id where d.request_id=p_id and (a.delivery_id is null or (a.accepted_units<>d.quantity and not exists(select 1 from commercial_work.replacement_authorization x join commercial_work.replacement_delivery y on y.original_id=x.original_id where x.original_id=d.id and x.units=d.quantity-a.accepted_units)) or (a.payable>0 and p.amount is distinct from a.payable) or (a.payable=0 and p.delivery_id is not null) or (a.accepted_units>0 and q.stage in ('wholesale','bulk') and not exists(select 1 from merch_stock.lots l where l.contract_ref=c.contract_ref and l.sku=d.subject_ref and l.inspection_line_ref=a.acceptance_ref and l.accepted=a.accepted_units and l.quarantined=d.quantity-a.accepted_units)))) then return false;end if;
 select coalesce(sum(a.accepted_units),0),coalesce(sum(a.payable),0) into units,total from commercial_work.delivery d join commercial_work.acceptance a on a.delivery_id=d.id where d.request_id=p_id;
 return units=q.quantity and total=q.amount;
end $function$;
CREATE OR REPLACE FUNCTION commercial_work.prior_blocks(p_item uuid, p_revision integer, p_stage text, p_budget uuid, p_exclusive boolean, p_self uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
select exists(select 1 from commercial_work.request old where old.item_id=p_item and old.stage=p_stage and old.id is distinct from p_self and commercial_work.cancellation_state(old.id) is distinct from 'cancelled'
and not (p_stage='wholesale' and not p_exclusive and not old.exclusive and old.revision<p_revision and old.budget_id=p_budget and (exists(select 1 from commercial_work.completion x where x.request_id=old.id) or commercial_work.short_closed(old.id))))
$function$;
CREATE OR REPLACE FUNCTION public.department_owner_exchange(p_project text, p_payload jsonb, p_expires bigint, p_signature text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STRICT SECURITY DEFINER
 SET search_path TO ''
 SET "TimeZone" TO 'UTC'
AS $function$
declare k bytea;msg text;ts timestamptz;receipt_data jsonb:='null'::jsonb;rows_data jsonb;epoch_now bigint:=floor(extract(epoch from statement_timestamp()))::bigint;
begin
 if p_project<>'tfxsrvmawifmymdhxltw' or p_signature !~ '^[0-9a-f]{128}$' or p_expires<=epoch_now or p_expires>epoch_now+120 or octet_length(p_payload::text)>10000 then return null;end if;
 select verify_key into k from department_transport.hq_verifier where project_ref=p_project;
 if not found then return null;end if;
 msg:=concat_ws('|','loxada-owner-finance-v1',p_project,owner_finance.digest(p_payload),p_expires);
 if not pgsodium.crypto_sign_verify_detached(decode(p_signature,'hex'),convert_to(msg,'UTF8'),k) then return null;end if;
 if jsonb_typeof(p_payload) is distinct from 'object' or not(p_payload ?& array['checked_at','command']) or p_payload-array['checked_at','command']<>'{}'::jsonb then raise exception 'Invalid envelope';end if;
 ts:=(p_payload->>'checked_at')::timestamptz;
 if ts is null or ts<statement_timestamp()-interval '120 seconds' or ts>statement_timestamp()+interval '10 seconds' then raise exception 'Stale envelope';end if;
 if p_payload->'command'<>'null'::jsonb then receipt_data:=case when p_payload->'command'->>'kind'='budget_adjustment' then owner_finance.apply_budget_adjustment(p_payload->'command') when p_payload->'command'->>'kind'='short_close' then owner_finance.apply_short_close(p_payload->'command') else owner_finance.apply_command(p_payload->'command') end;end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',s.request_id,'digest',s.digest,'packet',s.packet) order by s.submitted_at),'[]'::jsonb) into rows_data from owner_finance.submission s where not exists(select 1 from owner_finance.decision d where d.request_id=s.request_id) and s.digest=owner_finance.digest(owner_finance.packet(s.request_id));
 return jsonb_build_object('version',1,'project',p_project,'checked_at',ts,'receipt',receipt_data,'cases',rows_data,'budgets',owner_finance.budget_directory(),'short_closes',owner_finance.short_close_directory());
end $function$;
revoke all on function commercial_work.short_close_hold(uuid),commercial_work.short_closed(uuid),commercial_work.short_close_snapshot(uuid),commercial_work.short_close_packet(uuid),owner_finance.short_close_directory(),owner_finance.apply_short_close(jsonb) from public,anon,authenticated,service_role;
revoke all on function public.commercial_propose_short_close(uuid,uuid,text,text),public.commercial_consent_short_close(uuid,boolean,text),public.commercial_review_short_close(uuid,text),public.commercial_resolve_short_close(uuid,text,text),public.commercial_short_close_status() from public,anon,authenticated,service_role;
grant execute on function public.commercial_propose_short_close(uuid,uuid,text,text),public.commercial_consent_short_close(uuid,boolean,text),public.commercial_review_short_close(uuid,text),public.commercial_resolve_short_close(uuid,text,text),public.commercial_short_close_status() to authenticated;

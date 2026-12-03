-- Contract evidence ledger. No automatic grant, contract signature or money movement.
create schema commercial_work;
revoke all on schema commercial_work from public,anon,authenticated,service_role;
create table commercial_work.delegation(user_id uuid not null references auth.users(id),scope text not null check(scope in ('rights','finance','owner','routine','acceptance','payment')),authority_ref text not null check(length(btrim(authority_ref)) between 1 and 200),valid_from timestamptz not null,valid_until timestamptz not null,revoked_at timestamptz,primary key(user_id,scope),check(valid_until>valid_from));
-- An independently verified Owner budget decision is staged by a trusted operator.
-- One budget is the whole related commitment group, not a per-invoice spending limit.
create table commercial_work.budget(id uuid primary key,related_ref text not null unique check(length(btrim(related_ref)) between 1 and 200),label text not null,ceiling bigint not null check(ceiling between 1 and 100000000000),owner_evidence text not null check(length(btrim(owner_evidence)) between 1 and 300),valid_until timestamptz not null,revoked_at timestamptz);
create table commercial_work.request(id uuid primary key,item_id uuid not null,revision integer not null,stage text not null check(stage in ('wholesale','sample','bulk')),budget_id uuid not null references commercial_work.budget,amount bigint not null check(amount between 1 and 100000000000),quantity integer not null check(quantity between 1 and 1000000),exclusive boolean not null,scope text not null check(length(btrim(scope)) between 1 and 2000),requested_by uuid not null,requested_at timestamptz not null default statement_timestamp(),expires_at timestamptz not null,foreign key(item_id,revision) references supply_work.revisions(item_id,revision),unique(item_id,revision,stage),check(expires_at>requested_at));
create table commercial_work.review(request_id uuid not null references commercial_work.request,kind text not null check(kind in ('rights','finance','owner','routine')),actor uuid not null,evidence text not null check(length(btrim(evidence)) between 1 and 300),recorded_at timestamptz not null default statement_timestamp(),primary key(request_id,kind),unique(request_id,actor));
create table commercial_work.contract(request_id uuid primary key references commercial_work.request,contract_ref text not null unique check(length(btrim(contract_ref)) between 1 and 300),notice_ref text not null check(length(btrim(notice_ref)) between 1 and 300),recorded_by uuid not null,recorded_at timestamptz not null default statement_timestamp());
create table commercial_work.delivery(id uuid primary key,request_id uuid not null references commercial_work.contract,subject_ref text not null check(length(btrim(subject_ref)) between 1 and 160),quantity integer not null check(quantity>0),delivery_ref text not null check(length(btrim(delivery_ref)) between 1 and 300),submitted_by uuid not null,submitted_at timestamptz not null default statement_timestamp(),unique(request_id,delivery_ref));
create table commercial_work.acceptance(delivery_id uuid primary key references commercial_work.delivery,accepted_units integer not null check(accepted_units>=0),payable bigint not null check(payable>=0),acceptance_ref text not null unique check(length(btrim(acceptance_ref)) between 1 and 300),invoice_ref text not null check(length(btrim(invoice_ref)) between 1 and 300),actor uuid not null,recorded_at timestamptz not null default statement_timestamp());
create table commercial_work.payment(delivery_id uuid primary key references commercial_work.acceptance,provider_ref text not null unique check(length(btrim(provider_ref)) between 1 and 300),evidence_ref text not null check(length(btrim(evidence_ref)) between 1 and 300),amount bigint not null check(amount>0),actor uuid not null,confirmed_at timestamptz not null,recorded_at timestamptz not null default statement_timestamp());
alter table commercial_work.delegation enable row level security;
alter table commercial_work.budget enable row level security;
alter table commercial_work.request enable row level security;
alter table commercial_work.review enable row level security;
alter table commercial_work.contract enable row level security;
alter table commercial_work.delivery enable row level security;
alter table commercial_work.acceptance enable row level security;
alter table commercial_work.payment enable row level security;
revoke all on all tables in schema commercial_work from public,anon,authenticated,service_role;
create function commercial_work.admin() returns uuid language plpgsql stable security invoker set search_path='' as $$
declare actor uuid:=auth.uid();begin
 if not exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=actor and s.role='dept_admin' and u.email_confirmed_at is not null) then raise insufficient_privilege;end if;return actor;end $$;
create function commercial_work.allowed(p_actor uuid,p_scope text) returns boolean language sql stable security invoker set search_path='' as $$
select exists(select 1 from commercial_work.delegation d join public.staff_roles s on s.user_id=d.user_id and s.role='dept_admin' join auth.users u on u.id=d.user_id where d.user_id=p_actor and d.scope=p_scope and u.email_confirmed_at is not null and d.revoked_at is null and d.valid_from<=now() and d.valid_until>now())
$$;
create function commercial_work.current_offer(p_item uuid,p_revision integer) returns boolean language sql stable security invoker set search_path='' as $$
select exists(select 1 from supply_work.items i join supply_work.revisions r on r.item_id=i.id and r.revision=i.head join supply_work.qualifications q on q.id=r.qualification_id join public.supplier_applications a on a.id=i.application_id where i.id=p_item and i.head=p_revision and r.state='submitted' and supply_work.active_role(i.owner_id)=i.supplier_role and q.owner_id=i.owner_id and q.application_id=a.id and q.revoked_at is null and q.application_revision=a.updated_at and a.status='verified')
$$;
create function commercial_work.final_kind(p_id uuid) returns text language sql stable security invoker set search_path='' as $$
select case when not r.exclusive and r.stage in ('wholesale') and b.ceiling<=5000000 then 'routine' else 'owner' end from commercial_work.request r join commercial_work.budget b on b.id=r.budget_id where r.id=p_id
$$;
create function commercial_work.current_reviews(p_id uuid) returns boolean language sql stable security invoker set search_path='' as $$
select count(*)=3 and bool_and(commercial_work.allowed(v.actor,v.kind)) from commercial_work.review v where v.request_id=p_id and v.kind in ('rights','finance',commercial_work.final_kind(p_id))
$$;
create function public.commercial_create(p_id uuid,p_item uuid,p_revision integer,p_stage text,p_budget uuid,p_amount bigint,p_quantity integer,p_exclusive boolean,p_scope text,p_until timestamptz) returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid; i supply_work.items; v supply_work.revisions; b commercial_work.budget;begin
 actor:=commercial_work.admin();
 if p_id is null or p_amount is null or p_amount not between 1 and 100000000000 or p_quantity is null or p_quantity not between 1 and 1000000 or p_exclusive is null or p_until is null or p_until<=now() or p_until>now()+interval '30 days' or length(btrim(coalesce(p_scope,''))) not between 1 and 2000 then raise exception 'Invalid commitment';end if;
 select * into strict i from supply_work.items where id=p_item for share;select * into strict v from supply_work.revisions where item_id=p_item and revision=p_revision;
 select * into strict b from commercial_work.budget where id=p_budget for share;
 if not commercial_work.current_offer(p_item,p_revision) or i.owner_id=actor or b.revoked_at is not null or b.valid_until<p_until or b.ceiling<p_amount then raise exception 'Current offer and budget required';end if;
 if i.supplier_role='wholesaler' then
 if p_stage is distinct from 'wholesale' or p_quantity not between (v.fields->>'moq')::int and (v.fields->>'quantity')::int or p_amount<(v.fields->>'price_centavos')::bigint*p_quantity or (v.fields->>'valid_until')::date<=(now() at time zone 'Asia/Manila')::date then raise exception 'Invalid wholesale quote';end if;
 else
 if p_stage is null or p_stage not in ('sample','bulk') or p_quantity>(v.fields->>'quantity')::int or p_amount>(v.fields->>'price_centavos')::bigint then raise exception 'Invalid manufacturing proposal';end if;
 if p_stage='bulk' and not exists(select 1 from commercial_work.request s join commercial_work.delivery d on d.request_id=s.id join commercial_work.acceptance a on a.delivery_id=d.id where s.item_id=p_item and s.revision=p_revision and s.stage='sample' and s.budget_id=p_budget and a.accepted_units>0) then raise exception 'Accepted sample required';end if;
 end if;
 insert into commercial_work.request(id,item_id,revision,stage,budget_id,amount,quantity,exclusive,scope,requested_by,expires_at) values(p_id,p_item,p_revision,p_stage,p_budget,p_amount,p_quantity,p_exclusive,btrim(p_scope),actor,p_until);
 return p_id;end $$;
create function public.commercial_review(p_id uuid,p_kind text,p_evidence text) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid; q commercial_work.request; b commercial_work.budget; reserved numeric;begin
 actor:=commercial_work.admin();
 if p_kind is null or p_kind not in ('rights','finance','owner','routine') or not commercial_work.allowed(actor,p_kind) or length(btrim(coalesce(p_evidence,''))) not between 1 and 300 then raise insufficient_privilege;end if;
 select * into strict q from commercial_work.request where id=p_id for update;select * into strict b from commercial_work.budget where id=q.budget_id for update;
 if q.requested_by=actor or q.expires_at<=now() or b.revoked_at is not null or b.valid_until<=now() or not commercial_work.current_offer(q.item_id,q.revision) then raise exception 'Current independent review required';end if;
 if p_kind in ('owner','routine') then
 if p_kind is distinct from commercial_work.final_kind(p_id) or (select count(*) from commercial_work.review v where v.request_id=p_id and v.kind in ('rights','finance') and commercial_work.allowed(v.actor,v.kind))<>2 then raise exception 'Independent rights and finance reviews required';end if;
 select coalesce(sum(r.amount),0) into reserved from commercial_work.request r where r.budget_id=b.id and exists(select 1 from commercial_work.review z where z.request_id=r.id and z.kind in ('owner','routine'));
 if reserved+q.amount>b.ceiling then raise exception 'Budget exhausted';end if;
 if q.stage in ('sample','bulk') and q.amount+(select coalesce(sum(r.amount),0) from commercial_work.request r where r.item_id=q.item_id and r.revision=q.revision and r.id<>q.id and exists(select 1 from commercial_work.review z where z.request_id=r.id and z.kind in ('owner','routine')))>(select (v.fields->>'price_centavos')::bigint from supply_work.revisions v where v.item_id=q.item_id and v.revision=q.revision) then raise exception 'Bid total exceeded';end if;
 end if;
 insert into commercial_work.review(request_id,kind,actor,evidence) values(p_id,p_kind,actor,btrim(p_evidence));
end $$;
create function public.commercial_record_contract(p_id uuid,p_contract text,p_notice text) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid; q commercial_work.request; b commercial_work.budget;begin
 actor:=commercial_work.admin();select * into strict q from commercial_work.request where id=p_id for update;select * into strict b from commercial_work.budget where id=q.budget_id for share;
 if q.requested_by<>actor or q.expires_at<=now() or b.revoked_at is not null or b.valid_until<=now() or not commercial_work.current_offer(q.item_id,q.revision) or not commercial_work.current_reviews(p_id) then raise exception 'Authorized current commitment required';end if;
 insert into commercial_work.contract values(p_id,btrim(p_contract),btrim(p_notice),actor,statement_timestamp());
end $$;
create function public.commercial_submit_delivery(p_id uuid,p_contract uuid,p_subject text,p_quantity integer,p_reference text) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); q commercial_work.request;begin
 select r.* into strict q from commercial_work.request r join commercial_work.contract c on c.request_id=r.id where r.id=p_contract for update of r;
 if not exists(select 1 from supply_work.items i join auth.users u on u.id=i.owner_id where i.id=q.item_id and i.owner_id=actor and u.email_confirmed_at is not null and supply_work.active_role(actor)=i.supplier_role) then raise insufficient_privilege;end if;
 if p_quantity is null or p_quantity<1 or p_quantity+(select coalesce(sum(d.quantity),0) from commercial_work.delivery d where d.request_id=q.id)>q.quantity then raise exception 'Delivery exceeds contract scope';end if;
 insert into commercial_work.delivery(id,request_id,subject_ref,quantity,delivery_ref,submitted_by) values(p_id,q.id,btrim(p_subject),p_quantity,btrim(p_reference),actor);
end $$;
create function public.commercial_accept(p_delivery uuid,p_units integer,p_payable bigint,p_acceptance text,p_invoice text) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid; d commercial_work.delivery; q commercial_work.request;begin
 actor:=commercial_work.admin();if not commercial_work.allowed(actor,'acceptance') then raise insufficient_privilege;end if;
 select * into strict d from commercial_work.delivery where id=p_delivery;select * into strict q from commercial_work.request where id=d.request_id for update;
 if actor=q.requested_by or actor=d.submitted_by or p_units is null or p_units not between 0 and d.quantity or p_payable is null or p_payable<0 or (p_units=0 and p_payable<>0) or p_payable+(select coalesce(sum(a.payable),0) from commercial_work.acceptance a join commercial_work.delivery x on x.id=a.delivery_id where x.request_id=q.id)>q.amount then raise exception 'Independent acceptance and contract cap required';end if;
 insert into commercial_work.acceptance(delivery_id,accepted_units,payable,acceptance_ref,invoice_ref,actor) values(p_delivery,p_units,p_payable,btrim(p_acceptance),btrim(p_invoice),actor);
end $$;
create function public.commercial_confirm_payment(p_delivery uuid,p_amount bigint,p_provider text,p_evidence text,p_at timestamptz) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid; a commercial_work.acceptance; q commercial_work.request;begin
 actor:=commercial_work.admin();if not commercial_work.allowed(actor,'payment') then raise insufficient_privilege;end if;
 select * into strict a from commercial_work.acceptance where delivery_id=p_delivery for update;select r.* into strict q from commercial_work.request r join commercial_work.delivery d on d.request_id=r.id where d.id=p_delivery;
 if actor=a.actor or actor=q.requested_by or p_amount is distinct from a.payable or p_amount<=0 or p_at is null or p_at<a.recorded_at or p_at>now() then raise exception 'Independent matched payment evidence required';end if;
 insert into commercial_work.payment(delivery_id,provider_ref,evidence_ref,amount,actor,confirmed_at) values(p_delivery,btrim(p_provider),btrim(p_evidence),p_amount,actor,p_at);
end $$;
-- Only department staff can inspect budget and pre-contract reviews; supplier sees own executed contracts.
create function public.commercial_workspace() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); staff boolean;begin
 staff:=exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=actor and s.role='dept_admin' and u.email_confirmed_at is not null);
 if not staff and not exists(select 1 from auth.users u where u.id=actor and u.email_confirmed_at is not null and supply_work.active_role(actor) in ('wholesaler','manufacturer')) then raise insufficient_privilege;end if;
 return jsonb_build_object('staff',staff,'scopes',case when staff then (select coalesce(jsonb_agg(scope),'[]'::jsonb) from commercial_work.delegation where user_id=actor and commercial_work.allowed(actor,scope)) else '[]'::jsonb end,
 'budgets',case when staff then (select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'label',b.label,'ceiling',b.ceiling,'reserved',(select coalesce(sum(r.amount),0) from commercial_work.request r where r.budget_id=b.id and exists(select 1 from commercial_work.review v where v.request_id=r.id and v.kind in ('owner','routine'))))), '[]'::jsonb) from commercial_work.budget b where b.revoked_at is null and b.valid_until>now()) else '[]'::jsonb end,
 'offers',case when staff then (select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'revision',i.head,'title',v.title,'role',i.supplier_role,'fields',v.fields)), '[]'::jsonb) from supply_work.items i join supply_work.revisions v on v.item_id=i.id and v.revision=i.head where commercial_work.current_offer(i.id,i.head)) else '[]'::jsonb end,
 'cases',(select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'title',v.title,'stage',r.stage,'amount',r.amount,'quantity',r.quantity,'scope',r.scope,'revision',r.revision,'contract_ref',c.contract_ref,'notice_ref',c.notice_ref,'expires_at',r.expires_at,'final_kind',case when staff then commercial_work.final_kind(r.id) end,'mine',r.requested_by=actor,'reviews',case when staff then (select coalesce(jsonb_agg(kind),'[]'::jsonb) from commercial_work.review where request_id=r.id) else '[]'::jsonb end,'deliveries',(select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'subject',d.subject_ref,'quantity',d.quantity,'reference',d.delivery_ref,'accepted_units',a.accepted_units,'acceptance_ref',a.acceptance_ref,'payable',a.payable,'paid',p.amount,'confirmed_at',p.confirmed_at) order by d.submitted_at),'[]'::jsonb) from commercial_work.delivery d left join commercial_work.acceptance a on a.delivery_id=d.id left join commercial_work.payment p on p.delivery_id=d.id where d.request_id=r.id)) order by r.requested_at desc),'[]'::jsonb) from commercial_work.request r join supply_work.items i on i.id=r.item_id join supply_work.revisions v on v.item_id=r.item_id and v.revision=r.revision left join commercial_work.contract c on c.request_id=r.id where staff or (i.owner_id=actor and c.request_id is not null)));
end $$;
create function commercial_work.revoke_staff() returns trigger language plpgsql security definer set search_path='' as $$
begin update commercial_work.delegation set revoked_at=statement_timestamp() where user_id=old.user_id and revoked_at is null;return old;end $$;
create trigger commercial_staff_revocation after delete on public.staff_roles for each row execute function commercial_work.revoke_staff();
-- New inventory receipts must match exact independently inspected contract delivery.
create function commercial_work.lot_gate() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if not exists(select 1 from commercial_work.contract c join commercial_work.request r on r.id=c.request_id join commercial_work.delivery d on d.request_id=r.id join commercial_work.acceptance a on a.delivery_id=d.id where c.contract_ref=new.contract_ref and d.subject_ref=new.sku and a.acceptance_ref=new.inspection_line_ref and a.accepted_units=new.accepted and d.quantity=new.accepted+new.quarantined and ((r.stage='wholesale' and new.acquisition='wholesale') or (r.stage='bulk' and new.acquisition='manufactured'))) then raise exception 'Accepted contracted lot evidence required';end if;return new;
end $$;
create trigger commercial_lot_gate before insert on merch_stock.lots for each row execute function commercial_work.lot_gate();
revoke all on all functions in schema commercial_work from public,anon,authenticated,service_role;
revoke all on function public.commercial_create(uuid,uuid,integer,text,uuid,bigint,integer,boolean,text,timestamptz) from public,anon,authenticated,service_role;grant execute on function public.commercial_create(uuid,uuid,integer,text,uuid,bigint,integer,boolean,text,timestamptz) to authenticated;
revoke all on function public.commercial_review(uuid,text,text) from public,anon,authenticated,service_role;grant execute on function public.commercial_review(uuid,text,text) to authenticated;
revoke all on function public.commercial_record_contract(uuid,text,text) from public,anon,authenticated,service_role;grant execute on function public.commercial_record_contract(uuid,text,text) to authenticated;
revoke all on function public.commercial_submit_delivery(uuid,uuid,text,integer,text) from public,anon,authenticated,service_role;grant execute on function public.commercial_submit_delivery(uuid,uuid,text,integer,text) to authenticated;
revoke all on function public.commercial_accept(uuid,integer,bigint,text,text) from public,anon,authenticated,service_role;grant execute on function public.commercial_accept(uuid,integer,bigint,text,text) to authenticated;
revoke all on function public.commercial_confirm_payment(uuid,bigint,text,text,timestamptz) from public,anon,authenticated,service_role;grant execute on function public.commercial_confirm_payment(uuid,bigint,text,text,timestamptz) to authenticated;
revoke all on function public.commercial_workspace() from public,anon,authenticated,service_role;grant execute on function public.commercial_workspace() to authenticated;

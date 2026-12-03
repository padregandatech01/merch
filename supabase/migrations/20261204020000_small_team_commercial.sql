-- Small-team control: duties are scopes, not unique persons. Keep per-kind immutable review.
alter table commercial_work.review drop constraint review_request_id_actor_key;
create table commercial_work.payment_execution(
 delivery_id uuid primary key references commercial_work.acceptance,
 executed_by uuid not null, provider_ref text not null unique check(length(btrim(provider_ref)) between 1 and 300),
 amount bigint not null check(amount>0), executed_at timestamptz not null,
 execution_ref text not null check(length(btrim(execution_ref)) between 1 and 300),
 recorded_at timestamptz not null default statement_timestamp()
);
alter table commercial_work.payment_execution enable row level security;
revoke all on commercial_work.payment_execution from public,anon,authenticated,service_role;
create function public.commercial_record_execution(p_delivery uuid,p_amount bigint,p_provider text,p_evidence text,p_at timestamptz) returns void
language plpgsql security definer set search_path='' as $$
declare actor uuid; a commercial_work.acceptance; q commercial_work.request;
begin
 actor:=commercial_work.admin();if not commercial_work.allowed(actor,'payment') then raise insufficient_privilege;end if;
 select * into strict a from commercial_work.acceptance where delivery_id=p_delivery for update;
 select r.* into strict q from commercial_work.request r join commercial_work.delivery d on d.request_id=r.id where d.id=p_delivery;
 if actor=q.requested_by or p_amount is distinct from a.payable or p_amount<=0 or p_at is null or p_at<a.recorded_at or p_at>now() or exists(select 1 from commercial_work.payment where delivery_id=p_delivery) then raise exception 'Matched external execution required';end if;
 insert into commercial_work.payment_execution(delivery_id,executed_by,provider_ref,amount,executed_at,execution_ref) values(p_delivery,actor,btrim(p_provider),p_amount,p_at,btrim(p_evidence));
end $$;
revoke all on function public.commercial_record_execution(uuid,bigint,text,text,timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.commercial_record_execution(uuid,bigint,text,text,timestamptz) to authenticated;
create or replace function public.commercial_review(p_id uuid,p_kind text,p_evidence text) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid; q commercial_work.request; b commercial_work.budget; reserved numeric;begin
 actor:=commercial_work.admin();
 if p_kind is null or p_kind not in ('rights','finance','owner','routine') or not commercial_work.allowed(actor,p_kind) or length(btrim(coalesce(p_evidence,''))) not between 1 and 300 then raise insufficient_privilege;end if;
 select * into strict q from commercial_work.request where id=p_id for update;perform 1 from supply_work.items where id=q.item_id for update;select * into strict b from commercial_work.budget where id=q.budget_id for update;
 if q.requested_by=actor or q.expires_at<=now() or b.revoked_at is not null or b.valid_until<=now() or not commercial_work.current_offer(q.item_id,q.revision) then raise exception 'Current independent review required';end if;
 if p_kind='owner' and exists(select 1 from commercial_work.review v where v.request_id=p_id and v.kind in ('rights','finance') and v.actor=actor) then raise exception 'Owner approval must be separate from supporting reviews';end if;
 if p_kind in ('rights','finance') and exists(select 1 from commercial_work.review v where v.request_id=p_id and v.kind='owner' and v.actor=actor) then raise exception 'Owner approval must be separate from supporting reviews';end if;
 if p_kind in ('owner','routine') then
 if exists(select 1 from commercial_work.request r where r.item_id=q.item_id and r.stage=q.stage and r.id<>q.id and exists(select 1 from commercial_work.review v where v.request_id=r.id and v.kind in ('owner','routine'))) then raise exception 'Prior commitment requires reviewed amendment';end if;
 if p_kind is distinct from commercial_work.final_kind(p_id) or (select count(*) from commercial_work.review v where v.request_id=p_id and v.kind in ('rights','finance') and commercial_work.allowed(v.actor,v.kind))<>2 then raise exception 'Independent rights and finance reviews required';end if;
 select coalesce(sum(r.amount),0) into reserved from commercial_work.request r where r.budget_id=b.id and exists(select 1 from commercial_work.review z where z.request_id=r.id and z.kind in ('owner','routine'));
 if reserved+q.amount>b.ceiling then raise exception 'Budget exhausted';end if;
 if q.stage in ('sample','bulk') and q.amount+(select coalesce(sum(r.amount),0) from commercial_work.request r where r.item_id=q.item_id and r.revision=q.revision and r.id<>q.id and exists(select 1 from commercial_work.review z where z.request_id=r.id and z.kind in ('owner','routine')))>(select (v.fields->>'price_centavos')::bigint from supply_work.revisions v where v.item_id=q.item_id and v.revision=q.revision) then raise exception 'Bid total exceeded';end if;
 end if;
 insert into commercial_work.review(request_id,kind,actor,evidence) values(p_id,p_kind,actor,btrim(p_evidence));
end $$;
create or replace function public.commercial_confirm_payment(p_delivery uuid,p_amount bigint,p_provider text,p_evidence text,p_at timestamptz) returns void language plpgsql security definer set search_path='' as $$
declare actor uuid; a commercial_work.acceptance; q commercial_work.request; e commercial_work.payment_execution;begin
 actor:=commercial_work.admin();if not commercial_work.allowed(actor,'payment') then raise insufficient_privilege;end if;
 select * into strict a from commercial_work.acceptance where delivery_id=p_delivery for update;select r.* into strict q from commercial_work.request r join commercial_work.delivery d on d.request_id=r.id where d.id=p_delivery;
 select * into strict e from commercial_work.payment_execution where delivery_id=p_delivery;
 if actor=a.actor or actor=e.executed_by or p_provider is distinct from e.provider_ref or p_at is distinct from e.executed_at or p_amount is distinct from e.amount or p_amount is distinct from a.payable or p_amount<=0 or p_at is null or p_at<a.recorded_at or p_at>now() then raise exception 'Independent matched payment evidence required';end if;
 insert into commercial_work.payment(delivery_id,provider_ref,evidence_ref,amount,actor,confirmed_at) values(p_delivery,btrim(p_provider),btrim(p_evidence),p_amount,actor,p_at);
end $$;
create or replace function public.commercial_workspace() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); staff boolean;begin
 staff:=exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=actor and s.role='dept_admin' and u.email_confirmed_at is not null);
 if not staff and not exists(select 1 from auth.users u where u.id=actor and u.email_confirmed_at is not null and supply_work.active_role(actor) in ('wholesaler','manufacturer')) then raise insufficient_privilege;end if;
 return jsonb_build_object('staff',staff,'scopes',case when staff then (select coalesce(jsonb_agg(scope),'[]'::jsonb) from commercial_work.delegation where user_id=actor and commercial_work.allowed(actor,scope)) else '[]'::jsonb end,
 'budgets',case when staff then (select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'label',b.label,'ceiling',b.ceiling,'reserved',(select coalesce(sum(r.amount),0) from commercial_work.request r where r.budget_id=b.id and exists(select 1 from commercial_work.review v where v.request_id=r.id and v.kind in ('owner','routine'))))), '[]'::jsonb) from commercial_work.budget b where b.revoked_at is null and b.valid_until>now()) else '[]'::jsonb end,
 'offers',case when staff then (select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'revision',i.head,'title',v.title,'role',i.supplier_role,'fields',v.fields)), '[]'::jsonb) from supply_work.items i join supply_work.revisions v on v.item_id=i.id and v.revision=i.head where commercial_work.current_offer(i.id,i.head)) else '[]'::jsonb end,
 'cases',(select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'title',v.title,'stage',r.stage,'amount',r.amount,'quantity',r.quantity,'scope',r.scope,'revision',r.revision,'contract_ref',c.contract_ref,'notice_ref',c.notice_ref,'expires_at',r.expires_at,'final_kind',case when staff then commercial_work.final_kind(r.id) end,'mine',r.requested_by=actor,'current_authorization',case when staff then r.expires_at>now() and commercial_work.current_offer(r.item_id,r.revision) and commercial_work.current_reviews(r.id) and exists(select 1 from commercial_work.budget b where b.id=r.budget_id and b.revoked_at is null and b.valid_until>now()) else false end,'my_reviews',case when staff then (select coalesce(jsonb_agg(kind),'[]'::jsonb) from commercial_work.review where request_id=r.id and commercial_work.review.actor=auth.uid()) else '[]'::jsonb end,'reviews',case when staff then (select coalesce(jsonb_agg(kind),'[]'::jsonb) from commercial_work.review where request_id=r.id) else '[]'::jsonb end,'deliveries',(select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'subject',d.subject_ref,'quantity',d.quantity,'reference',d.delivery_ref,'accepted_units',a.accepted_units,'acceptance_ref',a.acceptance_ref,'payable',a.payable,'paid',p.amount,'confirmed_at',p.confirmed_at,'execution_recorded',e.delivery_id is not null,'executed_by_me',case when staff then e.executed_by=auth.uid() else false end,'accepted_by_me',case when staff then a.actor=auth.uid() else false end) order by d.submitted_at),'[]'::jsonb) from commercial_work.delivery d left join commercial_work.acceptance a on a.delivery_id=d.id left join commercial_work.payment p on p.delivery_id=d.id left join commercial_work.payment_execution e on e.delivery_id=d.id where d.request_id=r.id)) order by r.requested_at desc),'[]'::jsonb) from commercial_work.request r join supply_work.items i on i.id=r.item_id join supply_work.revisions v on v.item_id=r.item_id and v.revision=r.revision left join commercial_work.contract c on c.request_id=r.id where staff or (i.owner_id=actor and c.request_id is not null)));
end $$;

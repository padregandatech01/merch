-- Reviewed pre-contract cancellation. Never erase original reviews, contracts or payment evidence.
create table commercial_work.cancellation_request(id uuid primary key,request_id uuid not null references commercial_work.request,requester uuid not null,reason text not null check(length(btrim(reason)) between 1 and 400),evidence text not null check(length(btrim(evidence)) between 1 and 300),recorded_at timestamptz not null default statement_timestamp());
create table commercial_work.cancellation_resolution(cancel_id uuid primary key references commercial_work.cancellation_request,reviewer uuid not null,outcome text not null check(outcome in ('cancelled','retained')),evidence text not null check(length(btrim(evidence)) between 1 and 300),recorded_at timestamptz not null default statement_timestamp());
alter table commercial_work.cancellation_request enable row level security;
alter table commercial_work.cancellation_resolution enable row level security;
revoke all on commercial_work.cancellation_request,commercial_work.cancellation_resolution from public,anon,authenticated,service_role;
create index commercial_cancellation_request_idx on commercial_work.cancellation_request(request_id);
create function commercial_work.cancellation_state(p_id uuid) returns text language sql stable security invoker set search_path='' as $$
select case when exists(select 1 from commercial_work.cancellation_request c join commercial_work.cancellation_resolution z on z.cancel_id=c.id where c.request_id=p_id and z.outcome='cancelled') then 'cancelled'
when exists(select 1 from commercial_work.cancellation_request c where c.request_id=p_id and not exists(select 1 from commercial_work.cancellation_resolution z where z.cancel_id=c.id)) then 'pending' else null end
$$;
create function commercial_work.reserved(p_id uuid) returns boolean language sql stable security invoker set search_path='' as $$
select commercial_work.cancellation_state(p_id) is distinct from 'cancelled' and exists(select 1 from commercial_work.review v where v.request_id=p_id and v.kind in ('owner','routine'))
$$;
-- Keep same-stage uniqueness through serialized item lock; a reviewed cancelled request can be replaced.
alter table commercial_work.request drop constraint request_item_id_revision_stage_key;
create index commercial_request_item_stage_idx on commercial_work.request(item_id,stage);
create function public.commercial_request_cancel(p_id uuid,p_request uuid,p_reason text,p_evidence text) returns uuid language plpgsql security definer set search_path='' as $$
declare actor_id uuid;q commercial_work.request;
begin
 actor_id:=commercial_work.admin();select * into strict q from commercial_work.request where id=p_request for update;
 if actor_id<>q.requested_by or exists(select 1 from commercial_work.contract where request_id=p_request) then raise insufficient_privilege;end if;
 if p_id is null or commercial_work.cancellation_state(p_request) is not null or length(btrim(coalesce(p_reason,''))) not between 1 and 400 or length(btrim(coalesce(p_evidence,''))) not between 1 and 300 then raise exception 'Current cancellation evidence required';end if;
 insert into commercial_work.cancellation_request(id,request_id,requester,reason,evidence) values(p_id,p_request,actor_id,btrim(p_reason),btrim(p_evidence));return p_id;
end $$;
create function public.commercial_review_cancel(p_cancel uuid,p_outcome text,p_evidence text) returns void language plpgsql security definer set search_path='' as $$
declare actor_id uuid;c commercial_work.cancellation_request;q commercial_work.request;
begin
 actor_id:=commercial_work.admin();if not commercial_work.allowed(actor_id,'finance') then raise insufficient_privilege;end if;
 select * into strict c from commercial_work.cancellation_request where id=p_cancel;
 select * into strict q from commercial_work.request where id=c.request_id for update;
 perform 1 from supply_work.items where id=q.item_id for update;
 perform 1 from commercial_work.budget where id=q.budget_id for update;
 if actor_id=c.requester or actor_id=q.requested_by or exists(select 1 from commercial_work.contract where request_id=q.id) then raise insufficient_privilege;end if;
 if p_outcome is null or p_outcome not in ('cancelled','retained') or commercial_work.cancellation_state(q.id) is distinct from 'pending' or exists(select 1 from commercial_work.cancellation_resolution where cancel_id=p_cancel) or length(btrim(coalesce(p_evidence,''))) not between 1 and 300 then raise exception 'Current independent review required';end if;
 insert into commercial_work.cancellation_resolution(cancel_id,reviewer,outcome,evidence) values(p_cancel,actor_id,p_outcome,btrim(p_evidence));
end $$;
create function public.commercial_cancellation_status() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare viewer uuid;begin viewer:=commercial_work.admin();
return (select coalesce(jsonb_agg(jsonb_build_object('request_id',c.request_id,'id',c.id,'reason',c.reason,'evidence',c.evidence,'recorded_at',c.recorded_at,'state',coalesce(z.outcome,'pending'),'review_evidence',z.evidence,'reviewed_at',z.recorded_at,'can_review',viewer<>c.requester and commercial_work.allowed(viewer,'finance')) order by c.recorded_at desc),'[]'::jsonb) from commercial_work.cancellation_request c left join commercial_work.cancellation_resolution z on z.cancel_id=c.id);
end $$;
create or replace function public.commercial_create(p_id uuid,p_item uuid,p_revision integer,p_stage text,p_budget uuid,p_amount bigint,p_quantity integer,p_exclusive boolean,p_scope text,p_until timestamptz) returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid; i supply_work.items; v supply_work.revisions; b commercial_work.budget;begin
 actor:=commercial_work.admin();
 if p_id is null or p_amount is null or p_amount not between 1 and 100000000000 or p_quantity is null or p_quantity not between 1 and 1000000 or p_exclusive is null or p_until is null or p_until<=now() or p_until>now()+interval '30 days' or length(btrim(coalesce(p_scope,''))) not between 1 and 2000 then raise exception 'Invalid commitment';end if;
 select * into strict i from supply_work.items where id=p_item for update;
 if exists(select 1 from commercial_work.request r where r.item_id=p_item and r.stage=p_stage and commercial_work.cancellation_state(r.id) is distinct from 'cancelled') then raise exception 'Existing commitment requires reviewed cancellation or amendment';end if;select * into strict v from supply_work.revisions where item_id=p_item and revision=p_revision;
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
create or replace function public.commercial_review(p_id uuid,p_kind text,p_evidence text) returns void language plpgsql security definer set search_path='' as $$
declare reviewer_id uuid; q commercial_work.request; b commercial_work.budget; reserved numeric;begin
 reviewer_id:=commercial_work.admin();
 if p_kind is null or p_kind not in ('rights','finance','routine') or not commercial_work.allowed(reviewer_id,p_kind) or length(btrim(coalesce(p_evidence,''))) not between 1 and 300 then raise insufficient_privilege;end if;
 select * into strict q from commercial_work.request where id=p_id for update;perform 1 from supply_work.items where id=q.item_id for update;select * into strict b from commercial_work.budget where id=q.budget_id for update;
 if commercial_work.cancellation_state(p_id) is not null or q.requested_by=reviewer_id or q.expires_at<=now() or b.revoked_at is not null or b.valid_until<=now() or not commercial_work.current_offer(q.item_id,q.revision) then raise exception 'Current independent review required';end if;
 if p_kind='owner' and exists(select 1 from commercial_work.review v where v.request_id=p_id and v.kind in ('rights','finance') and v.actor=reviewer_id) then raise exception 'Owner approval must be separate from supporting reviews';end if;
 if p_kind in ('rights','finance') and exists(select 1 from commercial_work.review v where v.request_id=p_id and v.kind='owner' and v.actor=reviewer_id) then raise exception 'Owner approval must be separate from supporting reviews';end if;
 if p_kind in ('owner','routine') then
 if exists(select 1 from commercial_work.request r where r.item_id=q.item_id and r.stage=q.stage and r.id<>q.id and commercial_work.reserved(r.id)) then raise exception 'Prior commitment requires reviewed amendment';end if;
 if p_kind is distinct from commercial_work.final_kind(p_id) or (select count(*) from commercial_work.review v where v.request_id=p_id and v.kind in ('rights','finance') and commercial_work.allowed(v.actor,v.kind))<>2 then raise exception 'Independent rights and finance reviews required';end if;
 select coalesce(sum(r.amount),0) into reserved from commercial_work.request r where r.budget_id=b.id and commercial_work.reserved(r.id);
 if reserved+q.amount>b.ceiling then raise exception 'Budget exhausted';end if;
 if q.stage in ('sample','bulk') and q.amount+(select coalesce(sum(r.amount),0) from commercial_work.request r where r.item_id=q.item_id and r.revision=q.revision and r.id<>q.id and commercial_work.reserved(r.id))>(select (v.fields->>'price_centavos')::bigint from supply_work.revisions v where v.item_id=q.item_id and v.revision=q.revision) then raise exception 'Bid total exceeded';end if;
 end if;
 insert into commercial_work.review(request_id,kind,actor,evidence) values(p_id,p_kind,reviewer_id,btrim(p_evidence));
end $$;
create or replace function owner_finance.packet(p_id uuid) returns jsonb language sql stable security invoker set search_path='' set timezone='UTC' as $$
select jsonb_build_object('id',q.id,'item_id',q.item_id,'revision',q.revision,'title',v.title,'offer_digest',owner_finance.digest(v.fields),'stage',q.stage,'budget_id',b.id,'budget_label',b.label,'budget_ceiling',b.ceiling,'amount',q.amount,'quantity',q.quantity,'exclusive',q.exclusive,'scope',q.scope,'expires_at',q.expires_at,'requester',owner_finance.email_digest(u.email),'reviews',(select jsonb_agg(jsonb_build_object('kind',x.kind,'reviewer',owner_finance.email_digest(au.email),'evidence',x.evidence,'recorded_at',x.recorded_at) order by x.kind) from commercial_work.review x join auth.users au on au.id=x.actor where x.request_id=q.id and x.kind in ('rights','finance')))
from commercial_work.request q join commercial_work.budget b on b.id=q.budget_id join supply_work.revisions v on v.item_id=q.item_id and v.revision=q.revision join auth.users u on u.id=q.requested_by join public.staff_roles s on s.user_id=q.requested_by and s.role='dept_admin'
where q.id=p_id and commercial_work.cancellation_state(p_id) is null and u.email_confirmed_at is not null and u.email is not null and q.expires_at>now() and b.revoked_at is null and b.valid_until>=q.expires_at and commercial_work.final_kind(q.id)='owner' and commercial_work.current_offer(q.item_id,q.revision)
and (select count(*) from commercial_work.review x join auth.users au on au.id=x.actor where x.request_id=q.id and x.kind in ('rights','finance') and x.actor<>q.requested_by and au.email is not null and commercial_work.allowed(x.actor,x.kind))=2
$$;
create or replace function commercial_work.current_reviews(p_id uuid) returns boolean language sql stable security invoker set search_path='' set timezone='UTC' as $$
select case when commercial_work.cancellation_state(p_id) is not null then false when commercial_work.final_kind(p_id)='owner' then
 exists(select 1 from owner_finance.decision d join commercial_work.review r on r.request_id=d.request_id and r.kind='owner' and r.actor=d.owner_id where d.request_id=p_id and d.approved and d.valid_until>now() and d.submission_digest=owner_finance.digest(owner_finance.packet(p_id)))
 else coalesce((select count(*)=3 and bool_and(commercial_work.allowed(v.actor,v.kind)) from commercial_work.review v where v.request_id=p_id and v.kind in ('rights','finance','routine')),false) end
$$;
create or replace function owner_finance.apply_command(p jsonb) returns jsonb language plpgsql security invoker set search_path='' set timezone='UTC' as $$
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
 if not approved_flag or (reserved+q.amount<=b.ceiling and not exists(select 1 from commercial_work.request r where r.item_id=q.item_id and r.stage=q.stage and r.id<>q.id and commercial_work.reserved(r.id)) and (q.stage not in ('sample','bulk') or q.amount+(select coalesce(sum(r.amount),0) from commercial_work.request r where r.item_id=q.item_id and r.revision=q.revision and r.id<>q.id and commercial_work.reserved(r.id))<=(select (v.fields->>'price_centavos')::bigint from supply_work.revisions v where v.item_id=q.item_id and v.revision=q.revision))) then
 insert into owner_finance.decision(request_id,command_id,submission_digest,owner_id,owner_ref,decision_ref,approved,valid_until) values(q.id,k,sub.digest,owner_id,owner_ref,decision_ref,approved_flag,until_at);
 if approved_flag then insert into commercial_work.review(request_id,kind,actor,evidence) values(q.id,'owner',owner_id,'HQ:'||k::text||':'||decision_ref);end if;
 result_name:='applied';end if;end if;end if;
 end if;end if;
 insert into owner_finance.receipt(id,command_digest,kind,result) values(k,fp,kind_name,result_name) returning * into prior;
 return jsonb_build_object('id',k,'digest',fp,'result',prior.result,'recorded_at',prior.recorded_at);
end $$;
create or replace function public.commercial_workspace() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare actor uuid:=auth.uid(); staff boolean;begin
 staff:=exists(select 1 from public.staff_roles s join auth.users u on u.id=s.user_id where s.user_id=actor and s.role='dept_admin' and u.email_confirmed_at is not null);
 if not staff and not exists(select 1 from auth.users u where u.id=actor and u.email_confirmed_at is not null and supply_work.active_role(actor) in ('wholesaler','manufacturer')) then raise insufficient_privilege;end if;
 return jsonb_build_object('staff',staff,'scopes',case when staff then (select coalesce(jsonb_agg(scope),'[]'::jsonb) from commercial_work.delegation where user_id=actor and commercial_work.allowed(actor,scope)) else '[]'::jsonb end,
 'budgets',case when staff then (select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'label',b.label,'ceiling',b.ceiling,'reserved',(select coalesce(sum(r.amount),0) from commercial_work.request r where r.budget_id=b.id and commercial_work.reserved(r.id)))), '[]'::jsonb) from commercial_work.budget b where b.revoked_at is null and b.valid_until>now()) else '[]'::jsonb end,
 'offers',case when staff then (select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'revision',i.head,'title',v.title,'role',i.supplier_role,'fields',v.fields)), '[]'::jsonb) from supply_work.items i join supply_work.revisions v on v.item_id=i.id and v.revision=i.head where commercial_work.current_offer(i.id,i.head)) else '[]'::jsonb end,
 'cases',(select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'title',v.title,'stage',r.stage,'amount',r.amount,'quantity',r.quantity,'scope',r.scope,'revision',r.revision,'contract_ref',c.contract_ref,'notice_ref',c.notice_ref,'expires_at',r.expires_at,'final_kind',case when staff then commercial_work.final_kind(r.id) end,'mine',r.requested_by=actor,'current_authorization',case when staff then r.expires_at>now() and commercial_work.current_offer(r.item_id,r.revision) and commercial_work.current_reviews(r.id) and exists(select 1 from commercial_work.budget b where b.id=r.budget_id and b.revoked_at is null and b.valid_until>now()) else false end,'my_reviews',case when staff then (select coalesce(jsonb_agg(kind),'[]'::jsonb) from commercial_work.review where request_id=r.id and commercial_work.review.actor=auth.uid()) else '[]'::jsonb end,'reviews',case when staff then (select coalesce(jsonb_agg(kind),'[]'::jsonb) from commercial_work.review where request_id=r.id) else '[]'::jsonb end,'deliveries',(select coalesce(jsonb_agg(jsonb_build_object('id',d.id,'subject',d.subject_ref,'quantity',d.quantity,'reference',d.delivery_ref,'accepted_units',a.accepted_units,'acceptance_ref',a.acceptance_ref,'payable',a.payable,'paid',p.amount,'confirmed_at',p.confirmed_at,'execution_recorded',e.delivery_id is not null,'executed_by_me',case when staff then e.executed_by=auth.uid() else false end,'accepted_by_me',case when staff then a.actor=auth.uid() else false end) order by d.submitted_at),'[]'::jsonb) from commercial_work.delivery d left join commercial_work.acceptance a on a.delivery_id=d.id left join commercial_work.payment p on p.delivery_id=d.id left join commercial_work.payment_execution e on e.delivery_id=d.id where d.request_id=r.id)) order by r.requested_at desc),'[]'::jsonb) from commercial_work.request r join supply_work.items i on i.id=r.item_id join supply_work.revisions v on v.item_id=r.item_id and v.revision=r.revision left join commercial_work.contract c on c.request_id=r.id where staff or (i.owner_id=actor and c.request_id is not null)));
end $$;
revoke all on all functions in schema commercial_work from public,anon,authenticated,service_role;
revoke all on all functions in schema owner_finance from public,anon,authenticated,service_role;
revoke all on function public.commercial_request_cancel(uuid,uuid,text,text),public.commercial_review_cancel(uuid,text,text),public.commercial_cancellation_status() from public,anon,authenticated,service_role;
grant execute on function public.commercial_request_cancel(uuid,uuid,text,text),public.commercial_review_cancel(uuid,text,text),public.commercial_cancellation_status() to authenticated;

-- Central Owner decision, separate from any local staff identity or generic delegation.
create schema owner_finance;
revoke all on schema owner_finance from public,anon,authenticated,service_role;
create table owner_finance.submission(request_id uuid primary key references commercial_work.request,packet jsonb not null,digest text not null,submitted_at timestamptz not null default statement_timestamp());
create table owner_finance.receipt(id uuid primary key,command_digest text not null,kind text not null check(kind in ('budget','decision')),result text not null check(result in ('applied','rejected')),recorded_at timestamptz not null default statement_timestamp());
create table owner_finance.decision(request_id uuid primary key references owner_finance.submission,command_id uuid not null unique,submission_digest text not null,owner_id uuid not null,owner_ref text not null,decision_ref text not null,approved boolean not null,valid_until timestamptz not null,recorded_at timestamptz not null default statement_timestamp());
alter table owner_finance.submission enable row level security;
alter table owner_finance.receipt enable row level security;
alter table owner_finance.decision enable row level security;
revoke all on all tables in schema owner_finance from public,anon,authenticated,service_role;
create function owner_finance.digest(p jsonb) returns text language sql immutable set search_path='' as $$select encode(sha256(convert_to(p::text,'UTF8')),'hex')$$;
create function owner_finance.email_digest(p text) returns text language sql immutable set search_path='' as $$select encode(sha256(convert_to(lower(btrim(p)),'UTF8')),'hex')$$;
create function owner_finance.packet(p_id uuid) returns jsonb language sql stable security invoker set search_path='' set timezone='UTC' as $$
select jsonb_build_object('id',q.id,'item_id',q.item_id,'revision',q.revision,'title',v.title,'offer_digest',owner_finance.digest(v.fields),'stage',q.stage,'budget_id',b.id,'budget_label',b.label,'budget_ceiling',b.ceiling,'amount',q.amount,'quantity',q.quantity,'exclusive',q.exclusive,'scope',q.scope,'expires_at',q.expires_at,'requester',owner_finance.email_digest(u.email),'reviews',(select jsonb_agg(jsonb_build_object('kind',x.kind,'reviewer',owner_finance.email_digest(au.email),'evidence',x.evidence,'recorded_at',x.recorded_at) order by x.kind) from commercial_work.review x join auth.users au on au.id=x.actor where x.request_id=q.id and x.kind in ('rights','finance')))
from commercial_work.request q join commercial_work.budget b on b.id=q.budget_id join supply_work.revisions v on v.item_id=q.item_id and v.revision=q.revision join auth.users u on u.id=q.requested_by join public.staff_roles s on s.user_id=q.requested_by and s.role='dept_admin'
where q.id=p_id and u.email_confirmed_at is not null and u.email is not null and q.expires_at>now() and b.revoked_at is null and b.valid_until>=q.expires_at and commercial_work.final_kind(q.id)='owner' and commercial_work.current_offer(q.item_id,q.revision)
and (select count(*) from commercial_work.review x join auth.users au on au.id=x.actor where x.request_id=q.id and x.kind in ('rights','finance') and x.actor<>q.requested_by and au.email is not null and commercial_work.allowed(x.actor,x.kind))=2
$$;
create function public.commercial_submit_owner(p_id uuid) returns void language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare actor_id uuid; q commercial_work.request; body jsonb;
begin
 actor_id:=commercial_work.admin();perform pg_advisory_xact_lock(395226,31);
 select * into strict q from commercial_work.request where id=p_id for update;
 if q.requested_by<>actor_id or exists(select 1 from commercial_work.contract where request_id=p_id) then raise insufficient_privilege;end if;
 body:=owner_finance.packet(p_id);
 if body is null then raise exception 'Current rights and finance evidence required';end if;
 if (select count(*) from owner_finance.submission x join commercial_work.request a on a.id=x.request_id where a.expires_at>now() and not exists(select 1 from owner_finance.decision d where d.request_id=x.request_id))>=50 then raise exception 'Owner queue capacity reached';end if;
 insert into owner_finance.submission(request_id,packet,digest) values(p_id,body,owner_finance.digest(body)) on conflict(request_id) do nothing;
 if not exists(select 1 from owner_finance.submission x where x.request_id=p_id and x.digest=owner_finance.digest(body)) then raise exception 'Reviewed revision changed';end if;
end $$;
create function owner_finance.apply_command(p jsonb) returns jsonb language plpgsql security invoker set search_path='' set timezone='UTC' as $$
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
 select coalesce(sum(r.amount),0) into reserved from commercial_work.request r where r.budget_id=b.id and exists(select 1 from commercial_work.review z where z.request_id=r.id and z.kind in ('owner','routine'));
 if not approved_flag or (reserved+q.amount<=b.ceiling and not exists(select 1 from commercial_work.request r where r.item_id=q.item_id and r.stage=q.stage and r.id<>q.id and exists(select 1 from commercial_work.review z where z.request_id=r.id and z.kind in ('owner','routine'))) and (q.stage not in ('sample','bulk') or q.amount+(select coalesce(sum(r.amount),0) from commercial_work.request r where r.item_id=q.item_id and r.revision=q.revision and r.id<>q.id and exists(select 1 from commercial_work.review z where z.request_id=r.id and z.kind in ('owner','routine')))<=(select (v.fields->>'price_centavos')::bigint from supply_work.revisions v where v.item_id=q.item_id and v.revision=q.revision))) then
 insert into owner_finance.decision(request_id,command_id,submission_digest,owner_id,owner_ref,decision_ref,approved,valid_until) values(q.id,k,sub.digest,owner_id,owner_ref,decision_ref,approved_flag,until_at);
 if approved_flag then insert into commercial_work.review(request_id,kind,actor,evidence) values(q.id,'owner',owner_id,'HQ:'||k::text||':'||decision_ref);end if;
 result_name:='applied';end if;end if;end if;
 end if;end if;
 insert into owner_finance.receipt(id,command_digest,kind,result) values(k,fp,kind_name,result_name) returning * into prior;
 return jsonb_build_object('id',k,'digest',fp,'result',prior.result,'recorded_at',prior.recorded_at);
end $$;
create or replace function commercial_work.current_reviews(p_id uuid) returns boolean language sql stable security invoker set search_path='' set timezone='UTC' as $$
select case when commercial_work.final_kind(p_id)='owner' then
 exists(select 1 from owner_finance.decision d join commercial_work.review r on r.request_id=d.request_id and r.kind='owner' and r.actor=d.owner_id where d.request_id=p_id and d.approved and d.valid_until>now() and d.submission_digest=owner_finance.digest(owner_finance.packet(p_id)))
 else coalesce((select count(*)=3 and bool_and(commercial_work.allowed(v.actor,v.kind)) from commercial_work.review v where v.request_id=p_id and v.kind in ('rights','finance','routine')),false) end
$$;
create or replace function public.commercial_review(p_id uuid,p_kind text,p_evidence text) returns void language plpgsql security definer set search_path='' as $$
declare reviewer_id uuid; q commercial_work.request; b commercial_work.budget; reserved numeric;begin
 reviewer_id:=commercial_work.admin();
 if p_kind is null or p_kind not in ('rights','finance','routine') or not commercial_work.allowed(reviewer_id,p_kind) or length(btrim(coalesce(p_evidence,''))) not between 1 and 300 then raise insufficient_privilege;end if;
 select * into strict q from commercial_work.request where id=p_id for update;perform 1 from supply_work.items where id=q.item_id for update;select * into strict b from commercial_work.budget where id=q.budget_id for update;
 if q.requested_by=reviewer_id or q.expires_at<=now() or b.revoked_at is not null or b.valid_until<=now() or not commercial_work.current_offer(q.item_id,q.revision) then raise exception 'Current independent review required';end if;
 if p_kind='owner' and exists(select 1 from commercial_work.review v where v.request_id=p_id and v.kind in ('rights','finance') and v.actor=reviewer_id) then raise exception 'Owner approval must be separate from supporting reviews';end if;
 if p_kind in ('rights','finance') and exists(select 1 from commercial_work.review v where v.request_id=p_id and v.kind='owner' and v.actor=reviewer_id) then raise exception 'Owner approval must be separate from supporting reviews';end if;
 if p_kind in ('owner','routine') then
 if exists(select 1 from commercial_work.request r where r.item_id=q.item_id and r.stage=q.stage and r.id<>q.id and exists(select 1 from commercial_work.review v where v.request_id=r.id and v.kind in ('owner','routine'))) then raise exception 'Prior commitment requires reviewed amendment';end if;
 if p_kind is distinct from commercial_work.final_kind(p_id) or (select count(*) from commercial_work.review v where v.request_id=p_id and v.kind in ('rights','finance') and commercial_work.allowed(v.actor,v.kind))<>2 then raise exception 'Independent rights and finance reviews required';end if;
 select coalesce(sum(r.amount),0) into reserved from commercial_work.request r where r.budget_id=b.id and exists(select 1 from commercial_work.review z where z.request_id=r.id and z.kind in ('owner','routine'));
 if reserved+q.amount>b.ceiling then raise exception 'Budget exhausted';end if;
 if q.stage in ('sample','bulk') and q.amount+(select coalesce(sum(r.amount),0) from commercial_work.request r where r.item_id=q.item_id and r.revision=q.revision and r.id<>q.id and exists(select 1 from commercial_work.review z where z.request_id=r.id and z.kind in ('owner','routine')))>(select (v.fields->>'price_centavos')::bigint from supply_work.revisions v where v.item_id=q.item_id and v.revision=q.revision) then raise exception 'Bid total exceeded';end if;
 end if;
 insert into commercial_work.review(request_id,kind,actor,evidence) values(p_id,p_kind,reviewer_id,btrim(p_evidence));
end $$;
create function public.department_owner_exchange(p_project text,p_payload jsonb,p_expires bigint,p_signature text) returns jsonb language plpgsql strict security definer set search_path='' set timezone='UTC' as $$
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
 if p_payload->'command'<>'null'::jsonb then receipt_data:=owner_finance.apply_command(p_payload->'command');end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',s.request_id,'digest',s.digest,'packet',s.packet) order by s.submitted_at),'[]'::jsonb) into rows_data from owner_finance.submission s where not exists(select 1 from owner_finance.decision d where d.request_id=s.request_id) and s.digest=owner_finance.digest(owner_finance.packet(s.request_id));
 return jsonb_build_object('version',1,'project',p_project,'checked_at',ts,'receipt',receipt_data,'cases',rows_data);
end $$;
create function public.commercial_owner_status() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin perform commercial_work.admin();
 return (select coalesce(jsonb_agg(jsonb_build_object('id',s.request_id,'state',case when d.request_id is not null then case when d.approved then 'approved' else 'declined' end when s.digest=owner_finance.digest(owner_finance.packet(s.request_id)) then 'submitted' else 'stale' end,'valid_until',d.valid_until,'decision_ref',d.decision_ref)),'[]'::jsonb) from owner_finance.submission s left join owner_finance.decision d on d.request_id=s.request_id);
end $$;
revoke all on all functions in schema owner_finance from public,anon,authenticated,service_role;
revoke all on function public.commercial_submit_owner(uuid),public.commercial_owner_status(),public.department_owner_exchange(text,jsonb,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.commercial_submit_owner(uuid),public.commercial_owner_status() to authenticated;
grant execute on function public.department_owner_exchange(text,jsonb,bigint,text) to anon;

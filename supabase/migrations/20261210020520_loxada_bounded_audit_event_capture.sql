
create schema if not exists loxada_audit;
revoke all on schema loxada_audit from public,anon,authenticated;
create table loxada_audit.event (
 id uuid primary key default gen_random_uuid(),
 occurred_at timestamptz not null default clock_timestamp(),
 actor_id uuid, actor_role text not null,
 resource text not null, operation text not null check(operation in ('INSERT','UPDATE','DELETE')),
 target_id text, previous_state text, new_state text,
 constraint event_role_length check(length(actor_role)<=80),
 constraint event_target_length check(target_id is null or length(target_id)<=100)
);
alter table loxada_audit.event enable row level security;
revoke all on loxada_audit.event from public,anon,authenticated;
create index audit_time_idx on loxada_audit.event(occurred_at desc,id);
create index audit_actor_idx on loxada_audit.event(actor_id,occurred_at desc);
create function loxada_audit.safe_state(row_data jsonb) returns text language sql immutable set search_path='' as $$
 select case when coalesce(row_data->>'state',row_data->>'status','') ~ '^[a-zA-Z][a-zA-Z0-9_ -]{0,49}$' then coalesce(row_data->>'state',row_data->>'status') end
$$;
create function loxada_audit.capture() returns trigger language plpgsql security definer set search_path='' as $$
declare before_row jsonb; after_row jsonb; actor uuid:=auth.uid(); actor_kind text; target text;
begin
 if tg_op<>'INSERT' then before_row:=to_jsonb(old); end if;
 if tg_op<>'DELETE' then after_row:=to_jsonb(new); end if;
 if tg_op='UPDATE' and before_row=after_row then return new; end if;
 if actor is not null then
 select s.role::text into actor_kind from public.staff_roles s where s.user_id=actor limit 1;
 if actor_kind is null then select p.account_type::text into actor_kind from public.portal_accounts p where p.user_id=actor limit 1; end if;
 end if;
 target:=coalesce(after_row->>'id',before_row->>'id',after_row->>'user_id',before_row->>'user_id',after_row->>'request_id',before_row->>'request_id');
 if target is not null and target !~ '^[0-9a-fA-F-]{36}$' and target !~ '^[0-9]{1,20}$' then target:=null; end if;
 insert into loxada_audit.event(actor_id,actor_role,resource,operation,target_id,previous_state,new_state)
 values(actor,coalesce(actor_kind,case when actor is null then 'system_or_unattributed' else 'unknown_account' end),tg_table_schema||'.'||tg_table_name,tg_op,target,loxada_audit.safe_state(before_row),loxada_audit.safe_state(after_row));
 if tg_op='DELETE' then return old; end if; return new;
end $$;
revoke all on function loxada_audit.capture() from public,anon,authenticated;
revoke all on function loxada_audit.safe_state(jsonb) from public,anon,authenticated;
do $$ declare t text; begin foreach t in array array['public.portal_accounts','public.staff_roles','public.portal_account_audit','public.supplier_applications','public.supplier_messages','public.supplier_relationships','supply_work.items','supply_work.revisions','supply_work.qualifications','supply_work.invitations','supply_work.feedback','supply_work.brief_approvals','merch_orders.orders','merch_orders.payment_events','merch_orders.fulfillments','merch_orders.requests','merch_orders.remedy_decisions','merch_orders.cash_refunds','merch_orders.full_cancel_proposal','merch_orders.full_cancel_review','merch_orders.return_refund_proposal','merch_orders.return_refund_review','merch_products.decisions','merch_products.releases','merch_products.terms','merch_stock.lots','merch_stock.movements','merch_stock.procurement_intake','merch_stock.procurement_retail_review','commercial_work.request','commercial_work.review','commercial_work.contract','commercial_work.delivery','commercial_work.acceptance','commercial_work.payment','commercial_work.payment_execution','commercial_work.cancellation_request','commercial_work.cancellation_resolution','commercial_work.refund_exception_assessment','commercial_work.refund_exception_review','department_cases.incoming','department_cases.findings_confirmation','department_cases.findings_release','department_cases.outcome_review','owner_finance.submission','owner_finance.decision','owner_finance.receipt','department_transport.finance_release','staff_authority.receipt','disclosure_review.audit'] loop
 if to_regclass(t) is null then raise exception 'Missing audit resource %',t; end if;
 execute format('create trigger loxada_audit_change after insert or update or delete on %s for each row execute function loxada_audit.capture()',to_regclass(t));
 end loop; end $$;

create table loxada_audit.delivery(event_id uuid primary key references loxada_audit.event(id), acknowledged_at timestamptz not null default clock_timestamp());
alter table loxada_audit.delivery enable row level security;
revoke all on loxada_audit.delivery from public,anon,authenticated;
create function public.department_audit_exchange(p_project text,p_payload jsonb,p_expires bigint,p_signature text) returns jsonb
language plpgsql strict security definer set search_path='' set timezone='UTC' as $$
declare k bytea; msg text; epoch_now bigint:=floor(extract(epoch from statement_timestamp()))::bigint; result jsonb;
begin
 if p_project<>'tfxsrvmawifmymdhxltw' or p_signature !~ '^[0-9a-f]{128}$' or p_expires<=epoch_now or p_expires>epoch_now+120 or octet_length(p_payload::text)>16000 then return null; end if;
 select verify_key into k from department_transport.hq_verifier where project_ref=p_project;
 if not found then return null; end if;
 msg:=concat_ws('|','loxada-audit-v1',p_project,staff_authority.fingerprint(p_payload),p_expires);
 if not pgsodium.crypto_sign_verify_detached(decode(p_signature,'hex'),convert_to(msg,'UTF8'),k) then return null; end if;
 if jsonb_typeof(p_payload) is distinct from 'object' or jsonb_typeof(p_payload->'ack') is distinct from 'array' or jsonb_array_length(p_payload->'ack')>100 or p_payload-'ack'<>'{}'::jsonb then raise exception 'Invalid audit envelope'; end if;
 insert into loxada_audit.delivery(event_id) select e.id from loxada_audit.event e join jsonb_array_elements_text(p_payload->'ack') a(v) on e.id::text=a.v on conflict do nothing;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.occurred_at,x.id),'[]'::jsonb) into result from (select e.* from loxada_audit.event e where not exists(select 1 from loxada_audit.delivery d where d.event_id=e.id) order by occurred_at,id limit 100) x;
 return jsonb_build_object('version',1,'project',p_project,'events',result);
end $$;
revoke all on function public.department_audit_exchange(text,jsonb,bigint,text) from public,authenticated,anon;
grant execute on function public.department_audit_exchange(text,jsonb,bigint,text) to anon;


-- Slice 13F-B: separate refund command lane reuses the existing fixed HQ verifier.
-- No procurement transport change, no money movement or trusted-writer authority.
create table commercial_work.refund_owner_submission(
 proposal_id uuid primary key references commercial_work.refund_owner_proposal(id),
 packet jsonb not null, digest text not null check(digest ~ '^[a-f0-9]{64}$'),
 disclosed_by uuid not null, disclosure_ref text not null check(length(btrim(disclosure_ref)) between 1 and 200),
 submitted_at timestamptz not null
);
create table commercial_work.refund_owner_decision(
 command_id uuid primary key, proposal_id uuid not null unique references commercial_work.refund_owner_submission(proposal_id),
 command jsonb not null, digest text not null check(digest ~ '^[a-f0-9]{64}$'),
 approved boolean not null, recorded_at timestamptz not null
);
create table commercial_work.refund_owner_receipt(
 command_id uuid primary key, digest text not null check(digest ~ '^[a-f0-9]{64}$'),
 result text not null check(result in ('applied','rejected')), recorded_at timestamptz not null
);
alter table commercial_work.refund_owner_submission enable row level security;
alter table commercial_work.refund_owner_decision enable row level security;
alter table commercial_work.refund_owner_receipt enable row level security;
revoke all on commercial_work.refund_owner_submission,commercial_work.refund_owner_decision,commercial_work.refund_owner_receipt from public,anon,authenticated,service_role;

create function public.commercial_submit_refund_owner(p_proposal uuid,p_digest text,p_disclosure_ref text)
returns void language plpgsql security definer set search_path='' set timezone='UTC' as $$
declare actor uuid:=commercial_work.admin(); p commercial_work.refund_owner_proposal;
 r commercial_work.refund_owner_review; packet jsonb; prior commercial_work.refund_owner_submission;
begin
 if coalesce(p_digest,'') !~ '^[a-f0-9]{64}$' or length(btrim(coalesce(p_disclosure_ref,''))) not between 1 and 200 then raise exception 'Exact packet and disclosure evidence required';end if;
 select * into strict p from commercial_work.refund_owner_proposal where id=p_proposal for update;
 select * into strict r from commercial_work.refund_owner_review where proposal_id=p.id;
 if actor<>r.reviewer or not commercial_work.allowed(actor,'finance') then raise insufficient_privilege;end if;
 packet:=commercial_work.refund_owner_packet(p.id);
 if packet is null or commercial_work.refund_exception_digest(packet) is distinct from p_digest then raise exception 'Current reviewed packet unavailable';end if;
 select * into prior from commercial_work.refund_owner_submission where proposal_id=p.id;
 if found then
 if prior.digest is distinct from p_digest or prior.disclosure_ref is distinct from btrim(p_disclosure_ref) or prior.disclosed_by<>actor then raise exception 'Conflicting submission';end if;
 return;end if;
 insert into commercial_work.refund_owner_submission values(p.id,packet,p_digest,actor,btrim(p_disclosure_ref),clock_timestamp());
end $$;

-- Explicit unavailable on overflow, not a truncated queue or false zero.
create function commercial_work.refund_owner_directory()
returns jsonb language sql stable set search_path='' set timezone='UTC' as $$
with current_entries as (
 select s.proposal_id,s.digest,s.packet,s.submitted_at
 from commercial_work.refund_owner_submission s
 where not exists(select 1 from commercial_work.refund_owner_decision d where d.proposal_id=s.proposal_id)
 and s.packet= commercial_work.refund_owner_packet(s.proposal_id)
 and s.digest= commercial_work.refund_exception_digest(s.packet)
 order by s.submitted_at,s.proposal_id limit 51
)
select case when count(*)>50 then null else coalesce(jsonb_agg(jsonb_build_object('id',proposal_id,'digest',digest,'packet',packet) order by submitted_at,proposal_id),'[]'::jsonb) end
from current_entries
$$;

-- Private command applicator called only by verified envelope. Receipt means delivery,
-- never provider execution or ledger confirmation. Exact replay is immutable.
create function commercial_work.apply_refund_owner_decision(p_command jsonb)
returns jsonb language plpgsql set search_path='' set timezone='UTC' as $$
declare cmd_id uuid; proposal uuid; owner_id uuid; fp text; s commercial_work.refund_owner_submission;
 previous commercial_work.refund_owner_receipt; current_packet jsonb; deadline timestamptz; apply_by timestamptz;
 outcome text:='rejected'; stamp timestamptz:=clock_timestamp();
begin
 if jsonb_typeof(p_command) is distinct from 'object'
 or not(p_command ?& array['version','kind','department','id','proposal_id','submission_digest','source_digest','amount_centavos','owner_id','owner_email_digest','decision_ref','evidence_review_digest','approved','apply_by','valid_until'])
 or p_command-array['version','kind','department','id','proposal_id','submission_digest','source_digest','amount_centavos','owner_id','owner_email_digest','decision_ref','evidence_review_digest','approved','apply_by','valid_until']<>'{}'::jsonb
 or p_command->'version' is distinct from '1'::jsonb or p_command->>'kind' is distinct from 'exceptional_refund'
 or p_command->>'department' is distinct from 'merch'
 or jsonb_typeof(p_command->'approved') is distinct from 'boolean'
 or coalesce(p_command->>'submission_digest','') !~ '^[a-f0-9]{64}$'
 or coalesce(p_command->>'source_digest','') !~ '^[a-f0-9]{64}$'
 or coalesce(p_command->>'owner_email_digest','') !~ '^[a-f0-9]{64}$'
 or coalesce(p_command->>'evidence_review_digest','') !~ '^[a-f0-9]{64}$'
 or coalesce(p_command->>'decision_ref','') !~ '^[a-f0-9]{64}$'
 or jsonb_typeof(p_command->'amount_centavos') is distinct from 'string'
 or coalesce(p_command->>'amount_centavos','') !~ '^[1-9][0-9]{0,11}$' then raise exception 'Invalid exceptional refund command';end if;
 cmd_id:=(p_command->>'id')::uuid;proposal:=(p_command->>'proposal_id')::uuid;owner_id:=(p_command->>'owner_id')::uuid;
 deadline:=(p_command->>'valid_until')::timestamptz;apply_by:=(p_command->>'apply_by')::timestamptz;
 if cmd_id is null or proposal is null or owner_id is null or deadline is null or apply_by is null
 or not isfinite(deadline) or not isfinite(apply_by) or apply_by>deadline then raise exception 'Invalid decision identity or validity';end if;
 fp:=commercial_work.refund_exception_digest(p_command);
 perform pg_advisory_xact_lock(hashtextextended('refund-owner-command:'||cmd_id::text,0));
 select * into previous from commercial_work.refund_owner_receipt where command_id=cmd_id;
 if found then
 if previous.digest is distinct from fp then raise exception 'Conflicting decision replay';end if;
 return jsonb_build_object('id',cmd_id,'digest',fp,'result',previous.result,'recorded_at',previous.recorded_at);end if;
 select * into s from commercial_work.refund_owner_submission where proposal_id=proposal for update;
 if found then
 current_packet:=commercial_work.refund_owner_packet(proposal);
 if current_packet is not null and current_packet=s.packet and s.digest=commercial_work.refund_exception_digest(current_packet)
 and s.digest=p_command->>'submission_digest' and current_packet->>'source_digest'=p_command->>'source_digest'
 and current_packet->>'amount_centavos'=p_command->>'amount_centavos'
 and p_command->>'owner_email_digest' not in (current_packet->>'requester',current_packet->>'reviewer')
 and apply_by>stamp and apply_by<=stamp+interval '10 minutes' and deadline>stamp
 and deadline<=(current_packet->>'expires_at')::timestamptz and deadline<=stamp+interval '24 hours'
 and not exists(select 1 from commercial_work.refund_owner_decision where proposal_id=proposal) then
 insert into commercial_work.refund_owner_decision values(cmd_id,proposal,p_command,fp,(p_command->>'approved')::boolean,stamp);
 outcome:='applied';end if;end if;
 insert into commercial_work.refund_owner_receipt values(cmd_id,fp,outcome,stamp);
 return jsonb_build_object('id',cmd_id,'digest',fp,'result',outcome,'recorded_at',stamp);
end $$;

-- Same fixed project and verification key as the existing Owner exchange;
-- separate signature domain prevents cross-protocol replay. No anonymous read path
-- without a valid HQ signature. Responses are received over fixed-project HTTPS.
create function public.department_refund_owner_exchange(p_project text,p_payload jsonb,p_expires bigint,p_signature text)
returns jsonb language plpgsql strict security definer set search_path='' set timezone='UTC' as $$
declare k bytea;msg text;ts timestamptz;receipt_data jsonb:='null'::jsonb;
 epoch_now bigint:=floor(extract(epoch from statement_timestamp()))::bigint;
begin
 if p_project<>'tfxsrvmawifmymdhxltw' or p_signature !~ '^[a-f0-9]{128}$' or p_expires<=epoch_now or p_expires>epoch_now+120
 or octet_length(p_payload::text)>10000 then return null;end if;
 select verify_key into k from department_transport.hq_verifier where project_ref=p_project;
 if not found then return null;end if;
 msg:=concat_ws('|','loxada-owner-refund-v1',p_project,commercial_work.refund_exception_digest(p_payload),p_expires);
 if not coalesce(pgsodium.crypto_sign_verify_detached(decode(p_signature,'hex'),convert_to(msg,'UTF8'),k),false) then return null;end if;
 if jsonb_typeof(p_payload) is distinct from 'object' or not(p_payload ?& array['version','checked_at','command'])
 or p_payload-array['version','checked_at','command']<>'{}'::jsonb or p_payload->'version' is distinct from '1'::jsonb then raise exception 'Invalid refund envelope';end if;
 ts:=(p_payload->>'checked_at')::timestamptz;
 if ts is null or not isfinite(ts) or ts<statement_timestamp()-interval '120 seconds' or ts>statement_timestamp()+interval '10 seconds' then raise exception 'Stale refund envelope';end if;
 if p_payload->'command'<>'null'::jsonb then receipt_data:=commercial_work.apply_refund_owner_decision(p_payload->'command');end if;
 return jsonb_build_object('version',1,'project',p_project,'checked_at',ts,'receipt',receipt_data,'refunds',commercial_work.refund_owner_directory());
end $$;

-- Local read projection, retaining the existing exact-review RPC and permissions.
create function public.commercial_refund_owner_exchange_status(p_assessment uuid)
returns jsonb language plpgsql stable security definer set search_path='' set timezone='UTC' as $$
declare actor uuid:=commercial_work.admin();
begin
 return (select coalesce(jsonb_agg(jsonb_build_object('id',p.id,
 'packet_digest',case when s.proposal_id is null and r.reviewer=actor then commercial_work.refund_exception_digest(commercial_work.refund_owner_packet(p.id)) else null end,
 'can_submit',coalesce(s.proposal_id is null and r.reviewer=actor and commercial_work.refund_owner_packet(p.id) is not null,false),
 'submitted_at',s.submitted_at,'disclosure_ref',s.disclosure_ref,
 'status',case when d.command_id is not null and not d.approved then 'owner_declined'
 when d.command_id is not null and ((d.command->>'valid_until')::timestamptz<=now() or not commercial_work.refund_owner_current(p.id)) then 'decision_stale'
 when d.command_id is not null then 'decision_delivered'
 when s.proposal_id is not null and commercial_work.refund_owner_packet(p.id) is null then 'submission_stale'
 when s.proposal_id is not null then 'submitted' else 'not_submitted' end,
 'decision_at',d.recorded_at,'decision_valid_until',d.command->>'valid_until')
 order by p.created_at desc,p.id),'[]'::jsonb)
 from (select * from commercial_work.refund_owner_proposal where assessment_id=p_assessment order by created_at desc,id limit 50)p
 left join commercial_work.refund_owner_review r on r.proposal_id=p.id
 left join commercial_work.refund_owner_submission s on s.proposal_id=p.id
 left join commercial_work.refund_owner_decision d on d.proposal_id=p.id);
end $$;
revoke all on function commercial_work.refund_owner_directory(),commercial_work.apply_refund_owner_decision(jsonb) from public,anon,authenticated,service_role;
revoke all on function public.commercial_submit_refund_owner(uuid,text,text),public.commercial_refund_owner_exchange_status(uuid),public.department_refund_owner_exchange(text,jsonb,bigint,text) from public,anon,authenticated,service_role;
grant execute on function public.commercial_submit_refund_owner(uuid,text,text),public.commercial_refund_owner_exchange_status(uuid) to authenticated;
grant execute on function public.department_refund_owner_exchange(text,jsonb,bigint,text) to anon;

create or replace function public.commercial_review(p_id uuid,p_kind text,p_evidence text) returns void language plpgsql security definer set search_path='' as $$
declare reviewer_id uuid; q commercial_work.request; b commercial_work.budget; reserved numeric;begin
 reviewer_id:=commercial_work.admin();
 if p_kind is null or p_kind not in ('rights','finance','owner','routine') or not commercial_work.allowed(reviewer_id,p_kind) or length(btrim(coalesce(p_evidence,''))) not between 1 and 300 then raise insufficient_privilege;end if;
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
create or replace function public.commercial_create(p_id uuid,p_item uuid,p_revision integer,p_stage text,p_budget uuid,p_amount bigint,p_quantity integer,p_exclusive boolean,p_scope text,p_until timestamptz) returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid; i supply_work.items; v supply_work.revisions; b commercial_work.budget;begin
 actor:=commercial_work.admin();
 if p_id is null or p_amount is null or p_amount not between 1 and 100000000000 or p_quantity is null or p_quantity not between 1 and 1000000 or p_exclusive is null or p_until is null or p_until<=now() or p_until>now()+interval '30 days' or length(btrim(coalesce(p_scope,''))) not between 1 and 2000 then raise exception 'Invalid commitment';end if;
 select * into strict i from supply_work.items where id=p_item for update;
 if exists(select 1 from commercial_work.request r where r.item_id=p_item and r.stage=p_stage and exists(select 1 from commercial_work.review prior_review where prior_review.request_id=r.id and prior_review.kind in ('owner','routine'))) then raise exception 'Prior commitment requires reviewed amendment';end if;select * into strict v from supply_work.revisions where item_id=p_item and revision=p_revision;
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

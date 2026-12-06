-- Noncommercial original samples for confirmed, explicitly tagged school-demo customers.
create table customer_catalog.school_samples(
 id uuid primary key default gen_random_uuid(),
 source_item uuid not null, source_revision integer not null,
 slug text not null unique check(slug ~ '^[a-z0-9-]{3,60}$'),
 title text not null check(length(btrim(title)) between 2 and 180),
 summary text not null check(length(btrim(summary)) between 10 and 800),
 kind text not null check(kind='art'),
 content jsonb not null check(jsonb_typeof(content)='object' and octet_length(content::text)<=30000),
 source_ref text not null check(length(btrim(source_ref)) between 3 and 300),
 created_at timestamptz not null default statement_timestamp(), withdrawn_at timestamptz,
 foreign key(source_item,source_revision) references supply_work.revisions(item_id,revision),
 unique(source_item,source_revision)
);
alter table customer_catalog.school_samples enable row level security;
revoke all on customer_catalog.school_samples from public,anon,authenticated,service_role;
create function public.school_customer_samples(p_query text default '') returns jsonb
language plpgsql stable security definer set search_path='' as $$
begin
 if not exists(select 1 from auth.users u join public.portal_accounts a on a.user_id=u.id
 where u.id=auth.uid() and u.email_confirmed_at is not null and u.raw_app_meta_data->>'loxada_demo'='true'
 and a.account_type='buyer' and a.status='active') then raise insufficient_privilege; end if;
 if p_query is null or length(p_query)>100 then raise exception 'Invalid search';end if;
 return (select coalesce(jsonb_agg(jsonb_build_object('id',s.id,'slug',s.slug,'title',s.title,'summary',s.summary,'kind',s.kind,'content',s.content) order by s.title),'[]'::jsonb)
 from (select s.* from customer_catalog.school_samples s join supply_work.items i on i.id=s.source_item
 join supply_work.revisions r on r.item_id=i.id and r.revision=s.source_revision
 join auth.users owner on owner.id=i.owner_id
 where s.withdrawn_at is null and i.head=s.source_revision and r.state='submitted'
 and i.supplier_role='wholesaler' and owner.raw_app_meta_data->>'loxada_demo'='true'
 and (btrim(p_query)='' or strpos(lower(s.title),lower(btrim(p_query)))>0)
 order by s.title limit 24) s);
end $$;
revoke all on function public.school_customer_samples(text) from public,anon,authenticated,service_role;
grant execute on function public.school_customer_samples(text) to authenticated;
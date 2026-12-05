create table if not exists public.staff_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role = 'dept_admin'),
  created_at timestamptz not null default now()
);
alter table public.staff_roles enable row level security;
revoke all on table public.staff_roles from anon, authenticated;
grant select on table public.staff_roles to authenticated;
create policy "Staff can read only their own verified role" on public.staff_roles
  for select to authenticated using ((select auth.uid()) = user_id);
comment on table public.staff_roles is 'Trusted, backend-provisioned staff RBAC; no client self-assignment.';
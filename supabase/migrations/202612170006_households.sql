create table if not exists public.households (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 120),
  invite_code text not null unique check (char_length(invite_code) between 6 and 12),
  created_at timestamptz not null default now()
);

create table if not exists public.household_members (
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','member')),
  created_at timestamptz not null default now(),
  primary key (household_id, user_id)
);

create table if not exists public.shared_expenses (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  merchant text not null check (char_length(merchant) between 1 and 160),
  category text not null default 'Sin categoría' check (char_length(category) between 1 and 80),
  amount_cents bigint not null check (amount_cents > 0),
  occurred_on date not null default current_date,
  created_at timestamptz not null default now()
);

create index if not exists shared_expenses_household_idx on public.shared_expenses (household_id, occurred_on desc);
create index if not exists household_members_user_idx on public.household_members (user_id);

alter table public.households enable row level security;
alter table public.households force row level security;
alter table public.household_members enable row level security;
alter table public.household_members force row level security;
alter table public.shared_expenses enable row level security;
alter table public.shared_expenses force row level security;

revoke all on table public.households from anon;
revoke all on table public.household_members from anon;
revoke all on table public.shared_expenses from anon;
grant select, insert, update, delete on table public.households to authenticated;
grant select, insert, update, delete on table public.household_members to authenticated;
grant select, insert, update, delete on table public.shared_expenses to authenticated;

-- SECURITY DEFINER membership check so policies can test membership without
-- recursive RLS evaluation between households and household_members.
create or replace function public.is_household_member(p_household uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select auth.uid() is not null and exists (
    select 1 from public.household_members
    where household_id = p_household and user_id = auth.uid()
  );
$$;

create or replace function public.join_household_by_code(p_code text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  target_household uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  select id into target_household from public.households
    where invite_code = upper(trim(p_code));
  if target_household is null then raise exception 'Código no válido'; end if;
  insert into public.household_members (household_id, user_id, role)
    values (target_household, auth.uid(), 'member')
    on conflict (household_id, user_id) do nothing;
  return target_household;
end;
$$;

revoke execute on function public.is_household_member(uuid) from public, anon;
revoke execute on function public.join_household_by_code(text) from public, anon;
grant execute on function public.is_household_member(uuid) to authenticated;
grant execute on function public.join_household_by_code(text) to authenticated;

create policy "members read their households" on public.households for select to authenticated
  using (owner_id = (select auth.uid()) or public.is_household_member(id));
create policy "users create households they own" on public.households for insert to authenticated
  with check (owner_id = (select auth.uid()));
create policy "owners update their households" on public.households for update to authenticated
  using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy "owners delete their households" on public.households for delete to authenticated
  using (owner_id = (select auth.uid()));

create policy "members read membership" on public.household_members for select to authenticated
  using (public.is_household_member(household_id));
create policy "users join as themselves" on public.household_members for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy "users can leave a household" on public.household_members for delete to authenticated
  using (user_id = (select auth.uid()));

create policy "members read shared expenses" on public.shared_expenses for select to authenticated
  using (public.is_household_member(household_id));
create policy "members add shared expenses" on public.shared_expenses for insert to authenticated
  with check (public.is_household_member(household_id) and user_id = (select auth.uid()));
create policy "payers update shared expenses" on public.shared_expenses for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "payers delete shared expenses" on public.shared_expenses for delete to authenticated
  using (user_id = (select auth.uid()));

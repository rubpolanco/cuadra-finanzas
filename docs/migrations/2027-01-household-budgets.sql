-- PROPOSED, NOT APPLIED. Needs approval before it is run. Do NOT copy it to supabase/migrations until then.
-- A planned amount per category and month that every member of a household can read and edit.
-- The app keeps this behind HouseholdBudgets.enabled = false: nothing is fetched, queued, uploaded or shown until the flag is switched on after this runs.
-- Personal budgets stay in public.budgets and are never touched. The partner sees only this table and shared_expenses.
-- The app sends writes as upserts on (household_id, category, month), so a replay never duplicates a row.
-- Policies follow shared_expenses (members read, members write), using the same is_household_member check, and the
-- update policy keeps the row inside a household the writer belongs to (the hole closed in 2026-12-security-fixes.sql).

create table if not exists public.household_budgets (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  category text not null check (char_length(category) between 1 and 80),
  month date not null check (month = date_trunc('month', month)::date),
  planned_cents bigint not null check (planned_cents >= 0),
  updated_by uuid not null references auth.users(id) on delete cascade,
  updated_at timestamptz not null default now(),
  unique (household_id, category, month)
);

create index if not exists household_budgets_household_idx on public.household_budgets (household_id, month desc);

alter table public.household_budgets enable row level security;
alter table public.household_budgets force row level security;

revoke all on table public.household_budgets from anon;
revoke all on table public.household_budgets from public;
revoke all on table public.household_budgets from authenticated;
grant select, insert, update, delete on table public.household_budgets to authenticated;

create policy "members read household budgets" on public.household_budgets for select to authenticated
  using (public.is_household_member(household_id));
create policy "members add household budgets" on public.household_budgets for insert to authenticated
  with check (public.is_household_member(household_id) and updated_by = (select auth.uid()));
create policy "members update household budgets" on public.household_budgets for update to authenticated
  using (public.is_household_member(household_id))
  with check (public.is_household_member(household_id) and updated_by = (select auth.uid()));
create policy "members delete household budgets" on public.household_budgets for delete to authenticated
  using (public.is_household_member(household_id));

-- Rollback:
--   drop table if exists public.household_budgets;

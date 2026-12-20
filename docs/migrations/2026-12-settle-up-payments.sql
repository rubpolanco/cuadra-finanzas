-- PROPOSED, NOT APPLIED. Needs approval before it is copied to supabase/migrations and run.
-- Records "A paid B" inside a household so SettleUp balances can close.
-- The payer records the payment; either side can remove a mistake. The app sends inserts as upserts
-- (so an offline retry never duplicates), which is why the payer also needs update rights on their own rows.

create table if not exists public.household_settlements (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  from_user uuid not null references auth.users(id) on delete cascade,
  to_user uuid not null references auth.users(id) on delete cascade,
  amount_cents bigint not null check (amount_cents > 0),
  paid_on date not null default current_date,
  created_at timestamptz not null default now(),
  check (from_user <> to_user)
);

create index if not exists household_settlements_household_idx on public.household_settlements (household_id, paid_on desc);

alter table public.household_settlements enable row level security;
alter table public.household_settlements force row level security;

revoke all on table public.household_settlements from anon;
grant select, insert, update, delete on table public.household_settlements to authenticated;

create policy "members read settlements" on public.household_settlements for select to authenticated
  using (public.is_household_member(household_id));
-- The payer records it, and the receiver has to belong to the same household.
create policy "payers record settlements" on public.household_settlements for insert to authenticated
  with check (
    from_user = (select auth.uid())
    and public.is_household_member(household_id)
    and exists (select 1 from public.household_members m where m.household_id = household_settlements.household_id and m.user_id = to_user)
  );
create policy "payers update their settlements" on public.household_settlements for update to authenticated
  using (from_user = (select auth.uid()))
  with check (
    from_user = (select auth.uid())
    and exists (select 1 from public.household_members m where m.household_id = household_settlements.household_id and m.user_id = to_user)
  );
create policy "either side removes a settlement" on public.household_settlements for delete to authenticated
  using (from_user = (select auth.uid()) or to_user = (select auth.uid()));

-- Rollback:
--   drop table if exists public.household_settlements;

-- SECURITY FIXES. NOT APPLIED. Run once in the Supabase SQL editor after reading each block.
-- Nothing here changes a column or deletes data; it only tightens row level security policies.
-- Every block is idempotent (drop policy if exists, then create).

-- 1. HIGH. Anyone signed in could join ANY household by id, and as role 'owner'.
--    The old policy "users join as themselves" only checked user_id = auth.uid(), so
--    insert into household_members (household_id, user_id, role) values ('<any id>', auth.uid(), 'owner')
--    skipped the invite code and gave read access to that household's members, expenses and settlements.
--    Now the only direct insert allowed is the owner adding themselves to a household they created
--    (what both apps do right after creating a space). Everyone else joins through join_household_by_code,
--    which is SECURITY DEFINER and ignores this policy.
drop policy if exists "users join as themselves" on public.household_members;
create policy "owners add themselves to their household" on public.household_members for insert to authenticated
  with check (
    user_id = (select auth.uid())
    and role = 'owner'
    and exists (select 1 from public.households h where h.id = household_id and h.owner_id = (select auth.uid()))
  );

-- 2. MEDIUM. A payer could move their own shared expense into a household they do not belong to
--    (update ... set household_id = '<other>'), and keep editing after leaving the household.
--    The update must now stay inside a household the payer is a member of.
drop policy if exists "payers update shared expenses" on public.shared_expenses;
create policy "payers update shared expenses" on public.shared_expenses for update to authenticated
  using (user_id = (select auth.uid()) and public.is_household_member(household_id))
  with check (user_id = (select auth.uid()) and public.is_household_member(household_id));

-- 3. MEDIUM. Same hole on settlements: the update check never required the payer to be a member
--    of the (possibly changed) household_id.
drop policy if exists "payers update their settlements" on public.household_settlements;
create policy "payers update their settlements" on public.household_settlements for update to authenticated
  using (from_user = (select auth.uid()) and public.is_household_member(household_id))
  with check (
    from_user = (select auth.uid())
    and public.is_household_member(household_id)
    and exists (select 1 from public.household_members m where m.household_id = household_settlements.household_id and m.user_id = to_user)
  );

-- 4. LOW. Rows could point at another user's account or debt id. RLS kept the row private to the writer
--    and exposed no data, but the foreign key error versus success told a caller whether a guessed uuid exists.
--    The referenced account or debt must belong to the caller.
drop policy if exists "debt payments are private" on public.debt_payments;
create policy "debt payments are private" on public.debt_payments for all to authenticated
  using ((select auth.uid()) = user_id)
  with check (
    (select auth.uid()) = user_id
    and exists (select 1 from public.debts d where d.id = debt_id and d.user_id = (select auth.uid()))
    and (account_id is null or exists (select 1 from public.financial_accounts a where a.id = account_id and a.user_id = (select auth.uid())))
  );

drop policy if exists "transfers are private" on public.account_transfers;
create policy "transfers are private" on public.account_transfers for all to authenticated
  using ((select auth.uid()) = user_id)
  with check (
    (select auth.uid()) = user_id
    and exists (select 1 from public.financial_accounts a where a.id = from_account_id and a.user_id = (select auth.uid()))
    and exists (select 1 from public.financial_accounts a where a.id = to_account_id and a.user_id = (select auth.uid()))
  );

drop policy if exists "recurring items are private" on public.recurring_items;
create policy "recurring items are private" on public.recurring_items for all to authenticated
  using ((select auth.uid()) = user_id)
  with check (
    (select auth.uid()) = user_id
    and (account_id is null or exists (select 1 from public.financial_accounts a where a.id = account_id and a.user_id = (select auth.uid())))
  );

-- 5. Defense in depth: app_events had RLS on but not forced, and keeps Supabase's default grants.
--    Devices only need to insert; nobody reads through the API.
alter table public.app_events force row level security;
revoke all on table public.app_events from anon, authenticated;
grant insert on table public.app_events to anon, authenticated;

-- NOT FIXED HERE (needs a product decision, see the audit report):
--   join_household_by_code has no attempt limit and invite codes are 6 characters from a 32 letter alphabet
--   (about 10^9 codes). Plan: longer codes plus an attempts table, which needs an app change as well.

-- Rollback for block 1 (restores the hole, do not use unless the apps break):
--   drop policy "owners add themselves to their household" on public.household_members;
--   create policy "users join as themselves" on public.household_members for insert to authenticated
--     with check (user_id = (select auth.uid()));

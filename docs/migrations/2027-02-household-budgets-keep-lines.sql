-- PROPOSED, NOT APPLIED. Needs approval before it is run in the Supabase SQL editor.
-- Problem: household_budgets.updated_by references auth.users with ON DELETE CASCADE. When a member deletes their
-- account, every planned line that member last edited is deleted for the whole household, so the partner loses
-- part of the shared plan. The lines belong to the household, not to the editor.
-- Fix: the column may become null when its user is deleted. The insert and update policies still require
-- updated_by = auth.uid() on every write, so a live row always names its editor.
-- The app already reads a null updated_by (HouseholdBudgets.Row.updatedBy is optional), so this can run at any time.

alter table public.household_budgets alter column updated_by drop not null;
alter table public.household_budgets drop constraint if exists household_budgets_updated_by_fkey;
alter table public.household_budgets
  add constraint household_budgets_updated_by_fkey foreign key (updated_by) references auth.users(id) on delete set null;

-- Rollback (fails if any row already has a null updated_by; fill those first):
--   alter table public.household_budgets drop constraint household_budgets_updated_by_fkey;
--   alter table public.household_budgets alter column updated_by set not null;
--   alter table public.household_budgets
--     add constraint household_budgets_updated_by_fkey foreign key (updated_by) references auth.users(id) on delete cascade;

-- NOT FIXED HERE (product decision): households.owner_id and shared_expenses.user_id also cascade, so deleting the
-- owner's account deletes the whole household, and every expense the other member paid in it, for both people.

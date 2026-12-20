-- Rule conditions: match kind, amount range, expense or income, and priority for transaction_rules.
-- Run this once in the Supabase SQL editor. Not applied by the app, and the app does not send these
-- columns until RuleConditions.enabled is switched on after this has run.
-- Additive only: every column is nullable, existing rows and the existing row level security are untouched.

alter table public.transaction_rules
  add column if not exists match_kind text,
  add column if not exists min_cents bigint,
  add column if not exists max_cents bigint,
  add column if not exists applies_to text,
  add column if not exists priority integer;

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'transaction_rules_match_kind_check') then
    alter table public.transaction_rules add constraint transaction_rules_match_kind_check
      check (match_kind is null or match_kind in ('contains', 'startsWith', 'containsAny'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'transaction_rules_applies_to_check') then
    alter table public.transaction_rules add constraint transaction_rules_applies_to_check
      check (applies_to is null or applies_to in ('expense', 'income', 'any'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'transaction_rules_amount_range_check') then
    alter table public.transaction_rules add constraint transaction_rules_amount_range_check
      check ((min_cents is null or min_cents >= 0) and (max_cents is null or max_cents >= 0)
             and (min_cents is null or max_cents is null or min_cents <= max_cents));
  end if;
end $$;

-- Rollback (run only if you need to undo this; it drops the new columns and their data):
-- alter table public.transaction_rules drop constraint if exists transaction_rules_match_kind_check;
-- alter table public.transaction_rules drop constraint if exists transaction_rules_applies_to_check;
-- alter table public.transaction_rules drop constraint if exists transaction_rules_amount_range_check;
-- alter table public.transaction_rules
--   drop column if exists match_kind,
--   drop column if exists min_cents,
--   drop column if exists max_cents,
--   drop column if exists applies_to,
--   drop column if exists priority;

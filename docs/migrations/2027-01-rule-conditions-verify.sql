-- Read-only check for 2027-01-rule-conditions.sql. Changes nothing.

-- 1. The five columns exist and are nullable (expect 5 rows, is_nullable = YES).
select column_name, data_type, is_nullable
from information_schema.columns
where table_schema = 'public' and table_name = 'transaction_rules'
  and column_name in ('match_kind', 'min_cents', 'max_cents', 'applies_to', 'priority')
order by column_name;

-- 2. The three check constraints exist (expect 3 rows).
select conname
from pg_constraint
where conrelid = 'public.transaction_rules'::regclass
  and conname in ('transaction_rules_match_kind_check', 'transaction_rules_applies_to_check', 'transaction_rules_amount_range_check')
order by conname;

-- 3. Row level security is still on and the policies are unchanged (expect rowsecurity = true).
select relrowsecurity as rowsecurity, relforcerowsecurity as forced
from pg_class where oid = 'public.transaction_rules'::regclass;
select policyname, cmd from pg_policies where schemaname = 'public' and tablename = 'transaction_rules' order by policyname;

-- 4. Existing rules are untouched: the new columns are all null until the app sends them (expect 0 rows with values on old data).
select count(*) as rules_total,
       count(match_kind) + count(min_cents) + count(max_cents) + count(applies_to) + count(priority) as new_values_set
from public.transaction_rules;

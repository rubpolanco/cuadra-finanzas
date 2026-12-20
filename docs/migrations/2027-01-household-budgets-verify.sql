-- READ ONLY. Run in the Supabase SQL editor after 2027-01-household-budgets.sql. It changes nothing.
-- Expected: 1 table row; rls_enabled true and rls_forced true; anon with no privileges; authenticated with
-- DELETE, INSERT, SELECT, UPDATE only; 4 policies (select, insert, update, delete), none for anon or public.

-- 1. The table, and whether row level security is on and forced.
select c.relname as table_name, c.relrowsecurity as rls_enabled, c.relforcerowsecurity as rls_forced
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relname = 'household_budgets';

-- 2. Grants by role. No row for anon, and nothing beyond select, insert, update and delete for authenticated.
select grantee, string_agg(privilege_type, ', ' order by privilege_type) as privileges
from information_schema.role_table_grants
where table_schema = 'public' and table_name = 'household_budgets'
group by grantee order by grantee;

-- 3. Policies: name, command, roles and the expressions.
select policyname, cmd, roles, qual as using_expression, with_check
from pg_policies
where schemaname = 'public' and tablename = 'household_budgets'
order by cmd, policyname;

-- 4. Columns and constraints, to compare with the migration.
select column_name, data_type, is_nullable from information_schema.columns
where table_schema = 'public' and table_name = 'household_budgets' order by ordinal_position;

select conname, pg_get_constraintdef(oid) as definition from pg_constraint
where conrelid = 'public.household_budgets'::regclass order by conname;

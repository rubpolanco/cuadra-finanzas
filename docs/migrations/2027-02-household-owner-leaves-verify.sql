-- READ ONLY. Run after 2027-02-household-owner-leaves.sql. Changes nothing.

-- 1. The trigger and the function (expect 1 row: tgenabled = 'O', before delete on auth.users).
select tgname, tgenabled, pg_get_triggerdef(oid) as definition
from pg_trigger
where tgrelid = 'auth.users'::regclass and tgname = 'transfer_household_ownership' and not tgisinternal;

-- 2. Function settings (expect prosecdef = true, proconfig = {search_path=""}) and that the owner role bypasses RLS (expect true).
select p.proname, p.prosecdef, p.proconfig, pg_get_userbyid(p.proowner) as owner,
       (select rolbypassrls from pg_roles where rolname = pg_get_userbyid(p.proowner)) as owner_bypasses_rls
from pg_proc p
where p.pronamespace = 'public'::regnamespace and p.proname = 'transfer_household_ownership_before_user_delete';

-- 3. Foreign keys to auth.users in the household tables.
--    Expect NO rows for shared_expenses.user_id, household_settlements.from_user and to_user.
--    Expect on delete cascade (confdeltype = 'c') for households.owner_id and household_members.user_id.
select con.conrelid::regclass as table_name, a.attname as column_name, con.conname,
       case con.confdeltype when 'c' then 'cascade' when 'n' then 'set null' when 'a' then 'no action' else con.confdeltype::text end as on_delete
from pg_constraint con
join pg_attribute a on a.attrelid = con.conrelid and a.attnum = any (con.conkey)
where con.contype = 'f' and con.confrelid = 'auth.users'::regclass
  and con.conrelid in ('public.households'::regclass, 'public.household_members'::regclass, 'public.shared_expenses'::regclass,
                       'public.household_settlements'::regclass, 'public.household_budgets'::regclass)
order by 1, 2;

-- 4. Policies on the household tables.
select tablename, policyname, cmd, qual, with_check
from pg_policies
where schemaname = 'public' and tablename in ('households', 'household_members', 'shared_expenses', 'household_settlements')
order by tablename, policyname;

-- 5. Dry run for one user. Replace the uuid below. Shows what deleting that account would do to every household they belong to.
--    action: 'transfer to <uuid>' (owner, others exist), 'delete household' (owner, nobody else), 'keep, member only' (not the owner).
--    kept_expenses / kept_settlements: rows that stay and show as "Miembro anterior".
with target as (select '00000000-0000-0000-0000-000000000000'::uuid as uid)
select h.id as household_id, h.name,
       case
         when h.owner_id <> t.uid then 'keep, member only'
         when n.next_owner is null then 'delete household'
         else 'transfer to ' || n.next_owner::text
       end as action,
       (select count(*) from public.household_members m where m.household_id = h.id) as members_now,
       (select count(*) from public.shared_expenses e where e.household_id = h.id and e.user_id = t.uid) as kept_expenses,
       (select count(*) from public.household_settlements s where s.household_id = h.id and (s.from_user = t.uid or s.to_user = t.uid)) as kept_settlements
from target t
join public.household_members me on me.user_id = t.uid
join public.households h on h.id = me.household_id
left join lateral (
  select m.user_id as next_owner from public.household_members m
  where m.household_id = h.id and m.user_id <> t.uid
  order by m.created_at asc, m.user_id asc limit 1
) n on true;

-- 6. After a real deletion: rows whose user no longer exists (these are the kept "Miembro anterior" rows). Counts only.
select
  (select count(*) from public.shared_expenses e where not exists (select 1 from auth.users u where u.id = e.user_id)) as expenses_of_former_members,
  (select count(*) from public.household_settlements s where not exists (select 1 from auth.users u where u.id = s.from_user)
                                                        or not exists (select 1 from auth.users u where u.id = s.to_user)) as settlements_of_former_members;

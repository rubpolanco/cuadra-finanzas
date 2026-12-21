-- NOT APPLIED. Run by the user in the Supabase SQL editor (role postgres). Do not copy to supabase/migrations until it has run.
--
-- PROBLEM
--   households.owner_id, household_members.user_id, shared_expenses.user_id and household_settlements.from_user / to_user
--   all reference auth.users ON DELETE CASCADE. So:
--     * owner deletes their account  -> the whole household is deleted, with every expense and payment the OTHER member made.
--     * member deletes their account -> every shared expense and settlement they are part of is deleted for the household,
--                                       and the remaining balances silently change.
--
-- DESIGN (product decision "Option 1")
--   1. Owner leaves and at least one other member exists: ownership passes to the OLDEST other member.
--      Rule: order by household_members.created_at ascending, ties broken by user_id ascending. The new owner gets role 'owner'.
--      The household, its invite code, expenses, settlements and budgets stay.
--   2. Owner leaves and is the only member: nothing is transferred, the household is deleted by the existing cascade (as today).
--   3. A non owner leaves: no transfer needed. Their household_members row still cascades away (they are no longer a member).
--   4. Expenses and settlements keep the leaver's uuid. We DROP the foreign keys on shared_expenses.user_id,
--      household_settlements.from_user and household_settlements.to_user instead of using ON DELETE SET NULL.
--      Why not NULL: the app derives the participants of an equal split from payers (SettleUp.balances). A NULL payer
--      would merge every former member into one anonymous person and drop the identity of "who owes whom", which changes
--      the balances of the people who stay. With the uuid kept, each former member stays a distinct participant and the
--      books keep closing to zero. The app shows any id that is not a current member as "Miembro anterior".
--   5. household_members.user_id and households.owner_id keep ON DELETE CASCADE (membership is gone; owner_id never points
--      at the leaver because the trigger moves it first, and still cascades for the sole member case).
--   Privacy: after the user is deleted only an opaque random uuid remains on those rows. No name, email or profile is stored
--   next to it (auth.users is deleted). The merchant and amount of a shared expense stay because they are the household's
--   shared record. Auth uuids are random (gen_random_uuid), so a new account can never receive a deleted uuid.
--
-- THE ONE DECISION ABOUT A TRIGGER ON auth.users
--   We create ONE trigger on auth.users (BEFORE DELETE, row level). Supabase allows this from the SQL editor as postgres
--   (same way profile triggers on auth.users are normally created). It is the only place that catches every way an account is
--   deleted: the delete_my_account() RPC the app calls, the dashboard, and the admin API. The function lives in schema public,
--   touches nothing in auth, and does not change delete_my_account().
--
-- READ TWICE: recursion, locking, permissions
--   Recursion: the function only UPDATEs public.households and public.household_members. Neither table has triggers (checked in
--   every file of supabase/migrations), and nothing here deletes from auth.users, so the trigger cannot fire itself.
--   Locking: BEFORE DELETE ROW triggers run before the row is deleted and before any ON DELETE CASCADE (those are AFTER triggers
--   at end of statement). We lock only the households rows the leaver owns (FOR UPDATE), then update the same rows. The new
--   owner's auth.users row gets a KEY SHARE lock from the owner_id foreign key check, which does not block normal reads or the
--   deletion of a different user. If two members of one household are deleted in the same statement the owner may hop from one
--   to the other; the last delete leaves no member and the household is removed by cascade, as it should.
--   Permissions: SECURITY DEFINER, owner postgres, which has BYPASSRLS on Supabase, so the FORCE ROW LEVEL SECURITY on these
--   tables does not block it. If that were ever false an UPDATE would silently touch zero rows and the household would then be
--   deleted. To make that impossible the function RAISES when an update touches no row, which aborts the whole account deletion.
--   search_path is '' and every name is schema qualified. EXECUTE is revoked from everyone (a trigger does not need it).

-- 1. Function

create or replace function public.transfer_household_ownership_before_user_delete()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  h record;
  next_owner uuid;
begin
  for h in
    select id from public.households where owner_id = old.id order by created_at, id for update
  loop
    select m.user_id into next_owner
      from public.household_members m
      where m.household_id = h.id and m.user_id <> old.id
      order by m.created_at asc, m.user_id asc
      limit 1;
    -- Sole member: leave the household to the existing cascade.
    if next_owner is null then continue; end if;

    update public.households set owner_id = next_owner where id = h.id;
    if not found then raise exception 'ownership transfer failed for household %', h.id; end if;
    update public.household_members set role = 'owner' where household_id = h.id and user_id = next_owner;
    if not found then raise exception 'ownership role update failed for household %', h.id; end if;
  end loop;
  return old;
end;
$$;

revoke all on function public.transfer_household_ownership_before_user_delete() from public, anon, authenticated;

-- 2. Trigger (idempotent)

drop trigger if exists transfer_household_ownership on auth.users;
create trigger transfer_household_ownership
  before delete on auth.users
  for each row execute function public.transfer_household_ownership_before_user_delete();

-- 3. Keep the leaver's rows: drop the foreign keys to auth.users on the three columns.
--    Looked up by definition, so it works whatever the constraint names are, and runs safely twice.

do $$
declare c record;
begin
  for c in
    select con.conrelid::regclass as tbl, con.conname
    from pg_constraint con
    join pg_attribute a on a.attrelid = con.conrelid and a.attnum = any (con.conkey)
    where con.contype = 'f'
      and con.confrelid = 'auth.users'::regclass
      and ((con.conrelid = 'public.shared_expenses'::regclass and a.attname = 'user_id')
        or (con.conrelid = 'public.household_settlements'::regclass and a.attname in ('from_user', 'to_user')))
  loop
    execute format('alter table %s drop constraint %I', c.tbl, c.conname);
  end loop;
end $$;

-- 4. RLS review (no policy changes needed)
--    * "members read shared expenses" / "members read settlements" use is_household_member(household_id), not the payer id,
--      so members still read rows of former members.
--    * insert policies require user_id / from_user = auth.uid() and (settlements) to_user to be a CURRENT member. A former
--      member's uuid is never a live auth.uid(), so nobody can write as them and nobody can be paid through the app.
--    * update/delete policies on shared_expenses and the update policy on settlements test the payer = auth.uid(): rows of
--      former members become read only. "either side removes a settlement" still lets the remaining side delete.
--    * the new owner passes "owners update their households" / "owners delete their households" (owner_id = auth.uid()).
--    No FK means an insert could carry a non existing uuid only if a policy allowed it; none does.

-- Rollback (do the second step only after removing or fixing orphan rows, or the add constraint fails):
--   drop trigger if exists transfer_household_ownership on auth.users;
--   drop function if exists public.transfer_household_ownership_before_user_delete();
--   delete from public.shared_expenses where user_id not in (select id from auth.users);
--   delete from public.household_settlements where from_user not in (select id from auth.users) or to_user not in (select id from auth.users);
--   alter table public.shared_expenses add constraint shared_expenses_user_id_fkey foreign key (user_id) references auth.users(id) on delete cascade;
--   alter table public.household_settlements add constraint household_settlements_from_user_fkey foreign key (from_user) references auth.users(id) on delete cascade;
--   alter table public.household_settlements add constraint household_settlements_to_user_fkey foreign key (to_user) references auth.users(id) on delete cascade;
-- Ownership already transferred stays transferred; that is not undone by the rollback.

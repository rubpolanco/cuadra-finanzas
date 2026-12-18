-- SECURITY DEFINER is not used, but Postgres grants EXECUTE on new functions
-- to PUBLIC by default. Restrict money-moving RPCs to authenticated users;
-- RLS + the auth.uid() checks inside each function still scope every row.

revoke execute on function public.record_debt_payment(uuid, uuid, bigint, date, text) from public, anon;
revoke execute on function public.record_account_transfer(uuid, uuid, bigint, bigint, date, text) from public, anon;

grant execute on function public.record_debt_payment(uuid, uuid, bigint, date, text) to authenticated;
grant execute on function public.record_account_transfer(uuid, uuid, bigint, bigint, date, text) to authenticated;

-- Defense in depth: keep table grants explicit and authenticated-only.
revoke all on table public.transactions from anon;
revoke all on table public.financial_accounts from anon;
revoke all on table public.debts from anon;
revoke all on table public.debt_payments from anon;
revoke all on table public.account_transfers from anon;
revoke all on table public.recurring_items from anon;

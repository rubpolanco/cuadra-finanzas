-- Lent and owed: loans between you and other people, with partial repayments.
-- Run this once in the Supabase SQL editor. Only the owner can read or write their rows.
-- Nothing in the app reads these tables until the LentAndOwed.enabled flag is switched on.

create table if not exists public.loans (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  counterparty text not null check (char_length(counterparty) between 1 and 120),
  direction text not null check (direction in ('lent', 'owed')),
  amount_cents bigint not null check (amount_cents > 0),
  currency text not null check (char_length(currency) between 3 and 8),
  loan_date date not null default current_date,
  due_on date,
  note text check (note is null or char_length(note) <= 500),
  status text not null default 'open' check (status in ('open', 'settled')),
  created_at timestamptz not null default now(),
  check (due_on is null or due_on >= loan_date)
);

create table if not exists public.loan_repayments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  loan_id uuid not null references public.loans(id) on delete cascade,
  amount_cents bigint not null check (amount_cents > 0),
  repaid_on date not null default current_date,
  created_at timestamptz not null default now()
);

create index if not exists loans_user_idx on public.loans (user_id, status, loan_date desc);
create index if not exists loan_repayments_loan_idx on public.loan_repayments (loan_id, repaid_on desc);
create index if not exists loan_repayments_user_idx on public.loan_repayments (user_id);

alter table public.loans enable row level security;
alter table public.loans force row level security;
alter table public.loan_repayments enable row level security;
alter table public.loan_repayments force row level security;

revoke all on table public.loans from anon;
revoke all on table public.loan_repayments from anon;
grant select, insert, update, delete on table public.loans to authenticated;
grant select, insert, update, delete on table public.loan_repayments to authenticated;

create policy "owner reads loans" on public.loans for select to authenticated
  using (user_id = (select auth.uid()));
create policy "owner adds loans" on public.loans for insert to authenticated
  with check (user_id = (select auth.uid()));
create policy "owner updates loans" on public.loans for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "owner deletes loans" on public.loans for delete to authenticated
  using (user_id = (select auth.uid()));

-- A repayment must belong to the same user and to one of their own loans.
create policy "owner reads repayments" on public.loan_repayments for select to authenticated
  using (user_id = (select auth.uid()));
create policy "owner adds repayments" on public.loan_repayments for insert to authenticated
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.loans l where l.id = loan_id and l.user_id = (select auth.uid())));
create policy "owner updates repayments" on public.loan_repayments for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid())
    and exists (select 1 from public.loans l where l.id = loan_id and l.user_id = (select auth.uid())));
create policy "owner deletes repayments" on public.loan_repayments for delete to authenticated
  using (user_id = (select auth.uid()));

-- Rollback (deletes all loan data):
--   drop table if exists public.loan_repayments;
--   drop table if exists public.loans;

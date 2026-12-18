alter table public.transactions
  add column if not exists splits jsonb not null default '[]'::jsonb;

alter table public.transactions
  drop constraint if exists transactions_splits_array;
alter table public.transactions
  add constraint transactions_splits_array check (jsonb_typeof(splits) = 'array');

alter table public.financial_accounts
  add column if not exists last_reconciled_at timestamptz;

alter table public.budgets
  add column if not exists rollover boolean not null default false;

create table if not exists public.transaction_rules (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  merchant_contains text not null check (char_length(merchant_contains) between 2 and 120),
  category text not null check (char_length(category) between 1 and 80),
  account_name text check (account_name is null or char_length(account_name) <= 120),
  tags text[] not null default '{}',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists transaction_rules_user_idx on public.transaction_rules (user_id, merchant_contains);

alter table public.transaction_rules enable row level security;
alter table public.transaction_rules force row level security;
revoke all on table public.transaction_rules from anon;
grant select, insert, update, delete on table public.transaction_rules to authenticated;

create policy "transaction rules are private" on public.transaction_rules for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

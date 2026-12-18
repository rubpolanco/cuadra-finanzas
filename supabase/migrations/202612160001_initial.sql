create extension if not exists pgcrypto;

create table if not exists public.transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  merchant text not null check (char_length(merchant) between 1 and 160),
  category text not null check (char_length(category) between 1 and 80),
  account_name text not null check (char_length(account_name) between 1 and 120),
  amount_cents bigint not null check (amount_cents between -999999999999 and 999999999999),
  currency text not null default 'DOP' check (currency in ('DOP', 'USD')),
  occurred_on date not null default current_date,
  reviewed boolean not null default false,
  fingerprint text not null check (char_length(fingerprint) between 1 and 300),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, fingerprint)
);

create index if not exists transactions_user_occurred_idx on public.transactions (user_id, occurred_on desc, created_at desc);

alter table public.transactions enable row level security;
alter table public.transactions force row level security;

revoke all on table public.transactions from anon, authenticated;
grant select, insert, update, delete on table public.transactions to authenticated;

create policy "Users read only their transactions"
on public.transactions for select to authenticated
using ((select auth.uid()) = user_id);

create policy "Users insert only their transactions"
on public.transactions for insert to authenticated
with check ((select auth.uid()) = user_id);

create policy "Users update only their transactions"
on public.transactions for update to authenticated
using ((select auth.uid()) = user_id)
with check ((select auth.uid()) = user_id);

create policy "Users delete only their transactions"
on public.transactions for delete to authenticated
using ((select auth.uid()) = user_id);

comment on table public.transactions is 'Cuadra financial transactions isolated per authenticated user by RLS.';

-- Mobills-style credit-card closing day + Monarch-style transaction tags.
alter table public.debts
  add column if not exists closing_day smallint check (closing_day between 1 and 31);

alter table public.transactions
  add column if not exists tags text[] not null default '{}'
    check (cardinality(tags) <= 10);

create table if not exists public.budgets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  month text not null check (month ~ '^\d{4}-\d{2}$'),
  category text not null check (char_length(category) between 1 and 80),
  planned_cents bigint not null check (planned_cents between 0 and 999999999999),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, month, category)
);

create table if not exists public.networth_snapshots (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  snapshot_on date not null default current_date,
  assets_cents bigint not null check (assets_cents between -999999999999 and 999999999999),
  debt_cents bigint not null check (debt_cents between 0 and 999999999999),
  net_cents bigint not null check (net_cents between -999999999999 and 999999999999),
  created_at timestamptz not null default now(),
  unique (user_id, snapshot_on)
);

create index if not exists budgets_user_month_idx on public.budgets (user_id, month);
create index if not exists networth_snapshots_user_on_idx on public.networth_snapshots (user_id, snapshot_on desc);

alter table public.budgets enable row level security;
alter table public.budgets force row level security;
alter table public.networth_snapshots enable row level security;
alter table public.networth_snapshots force row level security;

revoke all on table public.budgets from anon;
revoke all on table public.networth_snapshots from anon;
grant select, insert, update, delete on table public.budgets to authenticated;
grant select, insert, update, delete on table public.networth_snapshots to authenticated;

create policy "budgets are private" on public.budgets for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "networth snapshots are private" on public.networth_snapshots for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

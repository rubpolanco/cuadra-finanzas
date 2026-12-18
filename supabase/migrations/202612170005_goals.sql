create table if not exists public.savings_goals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 120),
  target_cents bigint not null check (target_cents between 1 and 999999999999),
  current_cents bigint not null default 0 check (current_cents >= 0),
  currency text not null default 'DOP' check (currency in ('DOP','USD','EUR','GBP','CAD')),
  deadline date,
  photo_url text check (photo_url is null or char_length(photo_url) <= 400000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists savings_goals_user_created_idx on public.savings_goals (user_id, created_at);

alter table public.savings_goals enable row level security;
alter table public.savings_goals force row level security;

revoke all on table public.savings_goals from anon;
grant select, insert, update, delete on table public.savings_goals to authenticated;

create policy "goals are private" on public.savings_goals for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

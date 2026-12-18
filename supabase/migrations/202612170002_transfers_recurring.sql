create table if not exists public.account_transfers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  from_account_id uuid not null references public.financial_accounts(id) on delete cascade,
  to_account_id uuid not null references public.financial_accounts(id) on delete cascade,
  source_amount_cents bigint not null check (source_amount_cents > 0),
  destination_amount_cents bigint not null check (destination_amount_cents > 0),
  source_currency text not null check (source_currency in ('DOP','USD','EUR','GBP','CAD')),
  destination_currency text not null check (destination_currency in ('DOP','USD','EUR','GBP','CAD')),
  transferred_on date not null default current_date,
  note text check (note is null or char_length(note) <= 240),
  created_at timestamptz not null default now(),
  check (from_account_id <> to_account_id)
);

create table if not exists public.recurring_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 120),
  amount_cents bigint not null check (amount_cents > 0),
  currency text not null check (currency in ('DOP','USD','EUR','GBP','CAD')),
  category text not null check (char_length(category) between 1 and 80),
  account_id uuid references public.financial_accounts(id) on delete set null,
  item_type text not null default 'expense' check (item_type in ('expense','income')),
  frequency text not null default 'monthly' check (frequency in ('weekly','monthly','yearly')),
  next_on date not null,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.account_transfers enable row level security;
alter table public.account_transfers force row level security;
alter table public.recurring_items enable row level security;
alter table public.recurring_items force row level security;

create policy "transfers are private" on public.account_transfers for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "recurring items are private" on public.recurring_items for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

create or replace function public.record_account_transfer(
  p_from uuid,
  p_to uuid,
  p_source_cents bigint,
  p_destination_cents bigint,
  p_transferred_on date,
  p_note text default null
) returns uuid
language plpgsql
security invoker
set search_path = public
as $$
declare
  transfer_id uuid;
  from_currency text;
  to_currency text;
begin
  if p_from = p_to then raise exception 'Accounts must be different'; end if;
  if p_source_cents <= 0 or p_destination_cents <= 0 then raise exception 'Amounts must be positive'; end if;

  select currency into from_currency from public.financial_accounts
    where id = p_from and user_id = auth.uid() for update;
  select currency into to_currency from public.financial_accounts
    where id = p_to and user_id = auth.uid() for update;
  if from_currency is null or to_currency is null then raise exception 'Account not found'; end if;

  update public.financial_accounts
    set balance_cents = balance_cents - p_source_cents, updated_at = now()
    where id = p_from and user_id = auth.uid();
  update public.financial_accounts
    set balance_cents = balance_cents + p_destination_cents, updated_at = now()
    where id = p_to and user_id = auth.uid();

  insert into public.account_transfers(
    user_id, from_account_id, to_account_id, source_amount_cents,
    destination_amount_cents, source_currency, destination_currency,
    transferred_on, note
  ) values (
    auth.uid(), p_from, p_to, p_source_cents,
    p_destination_cents, from_currency, to_currency,
    p_transferred_on, p_note
  ) returning id into transfer_id;
  return transfer_id;
end;
$$;

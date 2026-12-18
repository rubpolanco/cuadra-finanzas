create table if not exists public.financial_accounts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 120),
  institution text not null check (char_length(institution) between 1 and 120),
  account_type text not null check (account_type in ('checking','savings','cash','credit','wallet','investment')),
  currency text not null check (currency in ('DOP','USD','EUR','GBP','CAD')),
  country text not null default 'DO' check (char_length(country) = 2),
  balance_cents bigint not null default 0,
  last_four text check (last_four is null or last_four ~ '^[0-9]{4}$'),
  origin text not null default 'manual' check (origin in ('manual','paypal','wise','revolut','local_bank','international_bank')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.debts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 120),
  debt_type text not null check (debt_type in ('credit_card','personal_loan','auto_loan','mortgage','bnpl','other')),
  currency text not null check (currency in ('DOP','USD','EUR','GBP','CAD')),
  original_balance_cents bigint not null check (original_balance_cents >= 0),
  current_balance_cents bigint not null check (current_balance_cents >= 0),
  apr numeric(7,3) not null default 0 check (apr between 0 and 999),
  minimum_payment_cents bigint not null default 0 check (minimum_payment_cents >= 0),
  due_day smallint check (due_day between 1 and 31),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.debt_payments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  debt_id uuid not null references public.debts(id) on delete cascade,
  account_id uuid references public.financial_accounts(id) on delete set null,
  amount_cents bigint not null check (amount_cents > 0),
  paid_on date not null default current_date,
  note text check (note is null or char_length(note) <= 240),
  created_at timestamptz not null default now()
);

alter table public.financial_accounts enable row level security;
alter table public.financial_accounts force row level security;
alter table public.debts enable row level security;
alter table public.debts force row level security;
alter table public.debt_payments enable row level security;
alter table public.debt_payments force row level security;

create policy "accounts are private" on public.financial_accounts for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "debts are private" on public.debts for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "debt payments are private" on public.debt_payments for all to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

create or replace function public.record_debt_payment(p_debt uuid, p_account uuid, p_amount_cents bigint, p_paid_on date, p_note text default null)
returns public.debts
language plpgsql
security invoker
set search_path = public
as $$
declare updated_debt public.debts;
begin
  if p_amount_cents <= 0 then raise exception 'Payment must be positive'; end if;
  update public.debts
    set current_balance_cents = greatest(0, current_balance_cents - p_amount_cents), updated_at = now()
    where id = p_debt and user_id = auth.uid()
    returning * into updated_debt;
  if updated_debt.id is null then raise exception 'Debt not found'; end if;
  if p_account is not null then
    update public.financial_accounts set balance_cents = balance_cents - p_amount_cents, updated_at = now()
      where id = p_account and user_id = auth.uid();
  end if;
  insert into public.debt_payments(user_id,debt_id,account_id,amount_cents,paid_on,note)
    values(auth.uid(),p_debt,p_account,p_amount_cents,p_paid_on,p_note);
  return updated_debt;
end;
$$;

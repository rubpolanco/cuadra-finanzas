-- The app offers more currencies than the first schema allowed (transactions only accepted DOP and USD,
-- other tables only five). A write in any other currency was rejected by the server.
-- This relaxes the lists to any ISO-style three letter code. Existing rows are not touched.
do $$
declare
  spec record;
  con record;
begin
  for spec in
    select * from (values
      ('transactions', 'currency'),
      ('financial_accounts', 'currency'),
      ('debts', 'currency'),
      ('recurring_items', 'currency'),
      ('savings_goals', 'currency'),
      ('account_transfers', 'source_currency'),
      ('account_transfers', 'destination_currency')
    ) as v(tbl, col)
  loop
    for con in
      select conname from pg_constraint
      where conrelid = format('public.%I', spec.tbl)::regclass
        and contype = 'c'
        and pg_get_constraintdef(oid) ilike '%' || spec.col || '%'
        and pg_get_constraintdef(oid) ilike '% in (%'
    loop
      execute format('alter table public.%I drop constraint %I', spec.tbl, con.conname);
    end loop;
    execute format('alter table public.%I drop constraint if exists %I', spec.tbl, spec.tbl || '_' || spec.col || '_code_check');
    execute format('alter table public.%I add constraint %I check (%I ~ ''^[A-Z]{3}$'')', spec.tbl, spec.tbl || '_' || spec.col || '_code_check', spec.col);
  end loop;
end $$;

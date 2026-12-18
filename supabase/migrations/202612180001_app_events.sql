-- Anonymous app diagnostics: crash reports from MetricKit and a few usage events.
-- No financial data, no user id. Devices may insert, nobody can read through the API.
create table if not exists public.app_events (
  id uuid primary key default gen_random_uuid(),
  device_id text not null,
  name text not null check (char_length(name) <= 64),
  props jsonb not null default '{}'::jsonb,
  app_version text,
  build text,
  os text,
  model text,
  lang text,
  occurred_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

alter table public.app_events enable row level security;

drop policy if exists app_events_insert on public.app_events;
create policy app_events_insert on public.app_events
  for insert to anon, authenticated
  with check (char_length(device_id) between 8 and 64 and pg_column_size(props) < 65536);

create index if not exists app_events_name_time on public.app_events (name, occurred_at desc);

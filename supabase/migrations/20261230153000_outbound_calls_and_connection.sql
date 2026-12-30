-- Add Sarvam connection tracking to assistants and create user-isolated outbound_calls queue
alter table public.assistants
  add column if not exists sarvam_connection_id text default '411b2831-10-596ac9d1-b08d';

alter table public.assistants
  alter column sarvam_app_version set default 3,
  alter column sarvam_deployment_id set default 'Telugu-call-6296dde8-6a86',
  alter column sarvam_connection_id set default '411b2831-10-596ac9d1-b08d';

update public.assistants
set
  sarvam_connection_id = coalesce(nullif(sarvam_connection_id, ''), '411b2831-10-596ac9d1-b08d'),
  sarvam_deployment_id = coalesce(nullif(sarvam_deployment_id, ''), 'Telugu-call-6296dde8-6a86'),
  sarvam_app_version = greatest(sarvam_app_version, 3)
where sarvam_app_id = 'Conversatio-136ac491-e406';

-- Allow authenticated users to inspect sarvam_connection_id cleanly via existing SELECT policy
-- Updates remain gated through setup-assistant Edge Function (service_role) or column grants below

create table if not exists public.outbound_calls (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  phone_number text not null check (char_length(trim(phone_number)) >= 7),
  contact_name text,
  purpose text not null default '',
  status text not null default 'queued'
    check (status in ('queued', 'dialing', 'completed', 'failed', 'cancelled')),
  sarvam_attempt_id text,
  sarvam_interaction_id text,
  failure_reason text,
  error_message text,
  duration_seconds numeric(10,2),
  started_at timestamptz,
  ended_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists outbound_calls_user_created_idx
  on public.outbound_calls (user_id, created_at desc, id desc);

create index if not exists outbound_calls_attempt_idx
  on public.outbound_calls (sarvam_attempt_id)
  where sarvam_attempt_id is not null;

drop trigger if exists outbound_calls_updated_at on public.outbound_calls;
create trigger outbound_calls_updated_at
  before update on public.outbound_calls
  for each row execute function private.set_updated_at();

alter table public.outbound_calls enable row level security;

revoke all on table public.outbound_calls from anon, authenticated;
grant select, insert, update, delete on table public.outbound_calls to authenticated;

drop policy if exists "outbound_calls_select_own" on public.outbound_calls;
create policy "outbound_calls_select_own" on public.outbound_calls
  for select to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "outbound_calls_insert_own" on public.outbound_calls;
create policy "outbound_calls_insert_own" on public.outbound_calls
  for insert to authenticated
  with check ((select auth.uid()) = user_id);

drop policy if exists "outbound_calls_update_own" on public.outbound_calls;
create policy "outbound_calls_update_own" on public.outbound_calls
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

drop policy if exists "outbound_calls_delete_own" on public.outbound_calls;
create policy "outbound_calls_delete_own" on public.outbound_calls
  for delete to authenticated
  using ((select auth.uid()) = user_id);

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'outbound_calls'
  ) then
    alter publication supabase_realtime add table public.outbound_calls;
  end if;
end $$;

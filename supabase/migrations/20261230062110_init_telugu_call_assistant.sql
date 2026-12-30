-- Telugu AI Call Assistant — Initial Schema, RLS, Least-Privilege Grants, Indexes & Cron Hooks
-- Project: CALLER (zhpayihqgbpxlxlkxrfy)

-- ============================================================================
-- 1. Extensions & Private Schema
-- ============================================================================
create schema if not exists extensions;
create schema if not exists private;

revoke all on schema private from public, anon, authenticated;

create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron with schema pg_catalog;

grant usage on schema cron to postgres;
grant all privileges on all tables in schema cron to postgres;

-- Reusable updated_at trigger function (immutable search_path)
create or replace function private.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- ============================================================================
-- 2. Profiles
-- ============================================================================
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  email text,
  dpdp_consent_accepted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger profiles_updated_at
  before update on public.profiles
  for each row execute function private.set_updated_at();

alter table public.profiles enable row level security;

revoke all on table public.profiles from anon, authenticated;
grant select, insert, update on table public.profiles to authenticated;

create policy "profiles_select_own" on public.profiles
  for select to authenticated
  using ((select auth.uid()) = id);

create policy "profiles_insert_own" on public.profiles
  for insert to authenticated
  with check ((select auth.uid()) = id);

create policy "profiles_update_own" on public.profiles
  for update to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

-- ============================================================================
-- 3. Devices (FCM Push Tokens)
-- ============================================================================
create table public.devices (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  fcm_token text not null unique,
  platform text not null default 'android' check (platform in ('android', 'ios')),
  device_label text,
  is_active boolean not null default true,
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index devices_user_id_idx on public.devices (user_id);
create index devices_user_active_idx on public.devices (user_id) where is_active = true;

create trigger devices_updated_at
  before update on public.devices
  for each row execute function private.set_updated_at();

alter table public.devices enable row level security;

revoke all on table public.devices from anon, authenticated;
grant select, insert, update, delete on table public.devices to authenticated;

create policy "devices_select_own" on public.devices
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "devices_insert_own" on public.devices
  for insert to authenticated
  with check ((select auth.uid()) = user_id);

create policy "devices_update_own" on public.devices
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "devices_delete_own" on public.devices
  for delete to authenticated
  using ((select auth.uid()) = user_id);

-- ============================================================================
-- 4. Assistants
-- ============================================================================
create table public.assistants (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  sarvam_app_id text not null default '',
  sarvam_app_version integer not null default 1 check (sarvam_app_version > 0),
  sarvam_deployment_id text,
  owner_display_name text not null default '',
  greeting_template text not null default 'నమస్కారం! నేను {owner_name} గారి AI అసిస్టెంట్‌ని. ఈ కాల్ రికార్డ్ అవుతుంది. చెప్పండి, ఏ విషయం?',
  status_note text not null default '',
  status_expires_at timestamptz,
  allowed_info text not null default '',
  preferred_language text not null default 'te-IN' check (preferred_language in ('te-IN', 'en-IN', 'auto')),
  summary_language text not null default 'en' check (summary_language in ('en', 'te')),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger assistants_updated_at
  before update on public.assistants
  for each row execute function private.set_updated_at();

alter table public.assistants enable row level security;

revoke all on table public.assistants from anon, authenticated;
grant select on table public.assistants to authenticated;
grant update (
  owner_display_name,
  greeting_template,
  status_note,
  status_expires_at,
  allowed_info,
  preferred_language,
  summary_language,
  is_active
) on table public.assistants to authenticated;

create policy "assistants_select_own" on public.assistants
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "assistants_update_own" on public.assistants
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- ============================================================================
-- 5. Numbers (AI DIDs & User SIM Mapping)
-- ============================================================================
create table public.numbers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references auth.users(id) on delete cascade,
  ai_number text not null unique,
  own_number text,
  carrier text check (carrier in ('jio', 'airtel', 'vi', 'bsnl', 'other')),
  status text not null default 'pending_verification'
    check (status in ('pending_verification', 'active', 'paused', 'released')),
  setup_test_requested_at timestamptz,
  forwarding_verified_at timestamptz,
  last_test_caller_number text,
  renewal_due_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create trigger numbers_updated_at
  before update on public.numbers
  for each row execute function private.set_updated_at();

alter table public.numbers enable row level security;

revoke all on table public.numbers from anon, authenticated;
grant select on table public.numbers to authenticated;
grant update (own_number, carrier, setup_test_requested_at) on table public.numbers to authenticated;

create policy "numbers_select_own" on public.numbers
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "numbers_update_own" on public.numbers
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- ============================================================================
-- 6. Known Callers
-- ============================================================================
create table public.known_callers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  phone_number text not null check (char_length(trim(phone_number)) >= 7),
  name text not null check (char_length(trim(name)) >= 1),
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, phone_number)
);

create trigger known_callers_updated_at
  before update on public.known_callers
  for each row execute function private.set_updated_at();

alter table public.known_callers enable row level security;

revoke all on table public.known_callers from anon, authenticated;
grant select, insert, update, delete on table public.known_callers to authenticated;

create policy "known_callers_select_own" on public.known_callers
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "known_callers_insert_own" on public.known_callers
  for insert to authenticated
  with check ((select auth.uid()) = user_id);

create policy "known_callers_update_own" on public.known_callers
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy "known_callers_delete_own" on public.known_callers
  for delete to authenticated
  using ((select auth.uid()) = user_id);

-- ============================================================================
-- 7. Calls
-- ============================================================================
create table public.calls (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  interaction_id text not null unique,
  agent_id text not null,
  deployment_id text,
  caller_number text,
  caller_name text,
  start_time timestamptz not null default now(),
  end_time timestamptz,
  duration_seconds numeric(10,2) not null default 0 check (duration_seconds >= 0),
  billed_minutes integer generated always as (
    case
      when duration_seconds <= 0 then 0
      else ceil(duration_seconds / 60.0)::integer
    end
  ) stored,
  reason text,
  callback_time text,
  urgency text not null default 'normal'
    check (urgency in ('urgent', 'normal', 'spam', 'in_progress', 'incomplete')),
  summary text,
  transcript jsonb,
  recording_available boolean not null default true,
  urgent_alerted_at timestamptz,
  is_read boolean not null default false,
  is_called_back boolean not null default false,
  source text not null default 'webhook' check (source in ('urgent_tool', 'webhook', 'sync')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index calls_user_start_idx on public.calls (user_id, start_time desc, id desc);
create index calls_user_urgent_unread_idx on public.calls (user_id, start_time desc)
  where urgency = 'urgent' and is_read = false;

create trigger calls_updated_at
  before update on public.calls
  for each row execute function private.set_updated_at();

alter table public.calls enable row level security;

revoke all on table public.calls from anon, authenticated;
grant select on table public.calls to authenticated;
grant update (is_read, is_called_back) on table public.calls to authenticated;

create policy "calls_select_own" on public.calls
  for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "calls_update_flags_own" on public.calls
  for update to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- ============================================================================
-- 8. Internal Backend Tables (Service-Role Only)
-- ============================================================================
create table public.sync_cursors (
  sarvam_app_id text primary key,
  last_synced_at timestamptz not null default now() - interval '1 day',
  updated_at timestamptz not null default now()
);

create trigger sync_cursors_updated_at
  before update on public.sync_cursors
  for each row execute function private.set_updated_at();

alter table public.sync_cursors enable row level security;
revoke all on table public.sync_cursors from public, anon, authenticated;
grant all on table public.sync_cursors to service_role;

create policy "sync_cursors_service_only" on public.sync_cursors
  for all to service_role
  using (true)
  with check (true);

create table public.webhook_audit_logs (
  id bigint generated always as identity primary key,
  endpoint text not null,
  status text not null,
  interaction_id text,
  details jsonb,
  created_at timestamptz not null default now()
);

create index webhook_audit_logs_created_idx on public.webhook_audit_logs (created_at desc);

alter table public.webhook_audit_logs enable row level security;
revoke all on table public.webhook_audit_logs from public, anon, authenticated;
grant all on table public.webhook_audit_logs to service_role;

create policy "webhook_audit_logs_service_only" on public.webhook_audit_logs
  for all to service_role
  using (true)
  with check (true);

-- ============================================================================
-- 9. Auth User Provisioning Trigger
-- ============================================================================
create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_display_name text;
begin
  v_display_name := coalesce(
    nullif(trim(new.raw_user_meta_data->>'full_name'), ''),
    nullif(trim(new.raw_user_meta_data->>'name'), ''),
    nullif(split_part(coalesce(new.email, ''), '@', 1), ''),
    'Owner'
  );

  insert into public.profiles (id, full_name, email)
  values (new.id, v_display_name, new.email)
  on conflict (id) do nothing;

  insert into public.assistants (user_id, owner_display_name)
  values (new.id, v_display_name)
  on conflict (user_id) do nothing;

  return new;
end;
$$;

revoke all on function private.handle_new_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.handle_new_user();

-- ============================================================================
-- 10. Fast Single-Trip RPC for call-start Edge Function (service_role only)
-- ============================================================================
create or replace function public.get_call_start_context(
  p_ai_number text,
  p_caller_number text default null
)
returns table (
  user_id uuid,
  number_id uuid,
  ai_number text,
  own_number text,
  setup_test_requested_at timestamptz,
  forwarding_verified_at timestamptz,
  sarvam_app_id text,
  owner_name text,
  greeting_template text,
  status_note text,
  allowed_info text,
  preferred_language text,
  summary_language text,
  is_active boolean,
  caller_name text
)
language sql
security invoker
set search_path = ''
as $$
  select
    n.user_id,
    n.id as number_id,
    n.ai_number,
    n.own_number,
    n.setup_test_requested_at,
    n.forwarding_verified_at,
    a.sarvam_app_id,
    coalesce(nullif(a.owner_display_name, ''), nullif(p.full_name, ''), 'Owner') as owner_name,
    a.greeting_template,
    case
      when a.status_expires_at is not null and a.status_expires_at <= now() then ''
      else coalesce(a.status_note, '')
    end as status_note,
    coalesce(a.allowed_info, '') as allowed_info,
    a.preferred_language,
    a.summary_language,
    a.is_active,
    coalesce(kc.name, '') as caller_name
  from public.numbers n
  join public.assistants a on a.user_id = n.user_id
  left join public.profiles p on p.id = n.user_id
  left join public.known_callers kc
    on kc.user_id = n.user_id
   and p_caller_number is not null
   and kc.phone_number = p_caller_number
  where n.ai_number = p_ai_number
    and n.status in ('pending_verification', 'active')
  limit 1;
$$;

revoke all on function public.get_call_start_context(text, text) from public, anon, authenticated;
grant execute on function public.get_call_start_context(text, text) to service_role;

-- ============================================================================
-- 11. Realtime Publication
-- ============================================================================
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'calls'
  ) then
    alter publication supabase_realtime add table public.calls;
  end if;

  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'numbers'
  ) then
    alter publication supabase_realtime add table public.numbers;
  end if;
end $$;

-- ============================================================================
-- 12. Scheduled Call Sync Helper (pg_cron + pg_net + Vault)
-- ============================================================================
create or replace function private.trigger_sync_calls()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_project_url text;
  v_cron_secret text;
begin
  select decrypted_secret into v_project_url
  from vault.decrypted_secrets
  where name = 'project_url'
  limit 1;

  select decrypted_secret into v_cron_secret
  from vault.decrypted_secrets
  where name = 'cron_secret'
  limit 1;

  if v_project_url is null or v_cron_secret is null then
    return;
  end if;

  perform net.http_post(
    url := rtrim(v_project_url, '/') || '/functions/v1/sync-calls',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'X-Cron-Secret', v_cron_secret
    ),
    body := jsonb_build_object('trigger', 'pg_cron', 'triggered_at', now())
  );
end;
$$;

revoke all on function private.trigger_sync_calls() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if exists (select 1 from cron.job where jobname = 'sync-sarvam-calls-15m') then
      perform cron.unschedule('sync-sarvam-calls-15m');
    end if;

    perform cron.schedule(
      'sync-sarvam-calls-15m',
      '*/15 * * * *',
      'select private.trigger_sync_calls();'
    );
  end if;
end $$;

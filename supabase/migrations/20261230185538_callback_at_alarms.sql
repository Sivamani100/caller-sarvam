-- Add structured callback_at timestamp column for 5-minute advance call alarms
alter table public.calls
  add column if not exists callback_at timestamptz;

create index if not exists calls_user_callback_at_idx
  on public.calls (user_id, callback_at)
  where callback_at is not null and is_called_back = false;

-- Allow authenticated users to set or adjust callback meeting times on their own calls (RLS enforces user_id = auth.uid())
grant update (callback_at, callback_time) on table public.calls to authenticated;

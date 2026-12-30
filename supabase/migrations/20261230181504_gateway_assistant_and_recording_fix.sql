-- Update default assistant persona to Gateway Software Solutions (Aparna)
-- and recover call recordings / clean literal "Unknown" caller names

alter table public.assistants
  alter column greeting_template set default 'Hello! Aparna here from Gateway Software Solutions. Who is this calling, please?',
  alter column preferred_language set default 'auto';

update public.assistants
set
  greeting_template = 'Hello! Aparna here from Gateway Software Solutions. Who is this calling, please?',
  preferred_language = 'auto'
where greeting_template like 'నమస్కారం! నేను%AI అసిస్టెంట్‌ని%'
   or greeting_template = '';

-- Heal any >= 1s call rows prematurely marked unavailable during post-call audio stitching
update public.calls
set recording_available = true
where duration_seconds >= 1
  and recording_available = false;

-- Clear literal "Unknown" placeholder so UI shows formatted caller phone number
update public.calls
set caller_name = null
where lower(trim(coalesce(caller_name, ''))) in ('unknown', 'none', 'n/a', 'null', 'anonymous');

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
    'Gateway Software Solutions'
  );

  insert into public.profiles (id, full_name, email)
  values (new.id, v_display_name, new.email)
  on conflict (id) do nothing;

  insert into public.assistants (user_id, owner_display_name, sarvam_app_id, preferred_language)
  values (new.id, v_display_name, 'Conversatio-136ac491-e406', 'auto')
  on conflict (user_id) do nothing;

  return new;
end;
$$;

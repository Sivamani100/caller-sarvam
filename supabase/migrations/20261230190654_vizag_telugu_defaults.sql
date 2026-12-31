-- Update assistant default greeting and language to natural Vizag spoken Telugu
-- while allowing users to customize in Settings -> AI Voice & Saved Callers.

alter table public.assistants
  alter column greeting_template set default 'హలో అండి! గేట్‌వే సాఫ్ట్‌వేర్ సొల్యూషన్స్ నుంచి అపర్ణ మాట్లాడుతున్నాను. మీరు ఎవరు మాట్లాడుతున్నారండి?',
  alter column preferred_language set default 'te-IN';

update public.assistants
set
  greeting_template = 'హలో అండి! గేట్‌వే సాఫ్ట్‌వేర్ సొల్యూషన్స్ నుంచి అపర్ణ మాట్లాడుతున్నాను. మీరు ఎవరు మాట్లాడుతున్నారండి?',
  preferred_language = 'te-IN'
where greeting_template like 'Hello! Aparna%Gateway Software Solutions%'
   or greeting_template like 'నమస్కారం! నేను%AI అసిస్టెంట్‌ని%'
   or trim(coalesce(greeting_template, '')) = '';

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
  values (new.id, v_display_name, 'Conversatio-136ac491-e406', 'te-IN')
  on conflict (user_id) do nothing;

  return new;
end;
$$;

-- Set default Sarvam Agent App ID on public.assistants so end users never enter it manually
alter table public.assistants
  alter column sarvam_app_id set default 'Conversatio-136ac491-e406';

update public.assistants
set sarvam_app_id = 'Conversatio-136ac491-e406'
where sarvam_app_id = '' or sarvam_app_id is null;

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

  insert into public.assistants (user_id, owner_display_name, sarvam_app_id)
  values (new.id, v_display_name, 'Conversatio-136ac491-e406')
  on conflict (user_id) do nothing;

  return new;
end;
$$;

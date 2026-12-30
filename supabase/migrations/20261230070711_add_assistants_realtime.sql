-- Add public.assistants to supabase_realtime publication so status/settings sync reactively
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'assistants'
  ) then
    alter publication supabase_realtime add table public.assistants;
  end if;
end $$;

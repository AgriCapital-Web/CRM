do $publication$
begin
  if not exists (
    select 1
      from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'acquisitions'
  ) then
    alter publication supabase_realtime add table public.acquisitions;
  end if;
end;
$publication$;

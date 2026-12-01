-- Publish remuneration rule changes so the public simulator refreshes immediately.
begin;
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname='supabase_realtime' and schemaname='public' and tablename='grille_remuneration'
  ) then
    alter publication supabase_realtime add table public.grille_remuneration;
  end if;
end $$;
commit;

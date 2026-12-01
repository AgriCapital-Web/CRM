-- Realtime subscribers need table-level SELECT; the anonymous RLS policy exposes only approved public remuneration codes.
grant select on table public.grille_remuneration to anon;

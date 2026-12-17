create or replace function public.workspace_list_meeting_collaborators()
returns table(id uuid, nom_complet text, email text, poste text, photo_url text)
language sql
stable
security definer
set search_path to 'public', 'pg_temp'
as $function$
  select p.id, p.nom_complet, p.email, p.poste, p.photo_url
  from public.profiles p
  where coalesce(p.actif, false) = true
    and p.user_id is not null
    and public.workspace_current_profile_id() is not null
  order by p.nom_complet;
$function$;
revoke all on function public.workspace_list_meeting_collaborators() from public, anon;
grant execute on function public.workspace_list_meeting_collaborators() to authenticated;

create or replace function public.activity_journal_recent(p_limit integer default 5)
returns table(
  id uuid,
  occurred_at timestamptz,
  actor_label text,
  module_label text,
  action_label text,
  summary text
)
language sql
stable
security definer
set search_path = public
as $function$
  select
    j.id,
    j.occurred_at,
    j.actor_label,
    j.module_label,
    j.action_label,
    j.action_label || ' — ' || j.module_label as summary
  from public.activity_journal j
  where auth.uid() is not null
    and exists (
      select 1 from public.profiles p
      where p.user_id = auth.uid()
        and p.type_compte = 'interne'
        and coalesce(p.actif,true)
    )
  order by j.occurred_at desc
  limit greatest(1,least(coalesce(p_limit,5),5));
$function$;
revoke all on function public.activity_journal_recent(integer) from public, anon;
grant execute on function public.activity_journal_recent(integer) to authenticated, service_role;

create or replace function public.crm_schema_overview()
returns jsonb language plpgsql stable security definer set search_path = ''
as $$
declare v jsonb;
begin
  if auth.uid() is null or not private.crm_has_role_permission('parametres.manage_system') then
    raise exception 'Accès refusé.' using errcode='42501';
  end if;
  select jsonb_build_object(
    'tables', coalesce((select jsonb_agg(t order by t->>'name') from (
      select jsonb_build_object(
        'name', c.relname,
        'rows', greatest(c.reltuples,0)::bigint,
        'columns', (select jsonb_agg(jsonb_build_object(
            'name', a.attname,
            'type', format_type(a.atttypid, a.atttypmod),
            'nullable', not a.attnotnull,
            'pk', exists(select 1 from pg_constraint k where k.conrelid=c.oid and k.contype='p' and a.attnum = any(k.conkey))
          ) order by a.attnum)
          from pg_attribute a where a.attrelid=c.oid and a.attnum>0 and not a.attisdropped)
      ) t
      from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relkind in ('r','p')
    ) x), '[]'::jsonb),
    'relations', coalesce((select jsonb_agg(jsonb_build_object(
        'from', s.relname, 'fromCol', (select a.attname from pg_attribute a where a.attrelid=k.conrelid and a.attnum=k.conkey[1]),
        'to', d.relname, 'toCol', (select a.attname from pg_attribute a where a.attrelid=k.confrelid and a.attnum=k.confkey[1])))
      from pg_constraint k
      join pg_class s on s.oid=k.conrelid join pg_namespace ns on ns.oid=s.relnamespace
      join pg_class d on d.oid=k.confrelid join pg_namespace nd on nd.oid=d.relnamespace
      where k.contype='f' and ns.nspname='public' and nd.nspname='public'), '[]'::jsonb)
  ) into v;
  return v;
end $$;
revoke all on function public.crm_schema_overview() from public, anon;
grant execute on function public.crm_schema_overview() to authenticated;

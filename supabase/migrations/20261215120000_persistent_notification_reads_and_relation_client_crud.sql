begin;

-- Lecture des notifications : l'état lu est conservé en base et ne peut plus redevenir non lu.
alter table public.notifications
  add column if not exists read_at timestamptz;

create or replace function private.keep_notification_read_state()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if tg_op = 'UPDATE' and coalesce(old.read, false) then
    new.read := true;
    new.read_at := coalesce(old.read_at, new.read_at, now());
  elsif coalesce(new.read, false) then
    new.read_at := coalesce(new.read_at, now());
  elsif tg_op = 'UPDATE' and coalesce(new.read, false) then
    new.read_at := coalesce(new.read_at, now());
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_keep_notification_read_state on public.notifications;
create trigger trg_keep_notification_read_state
before insert or update of read, read_at on public.notifications
for each row execute function private.keep_notification_read_state();

create or replace function public.mark_notification_read(p_notification_id uuid)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_updated integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Authentification requise.' using errcode = '42501';
  end if;

  update public.notifications
     set read = true,
         read_at = coalesce(read_at, now())
   where id = p_notification_id
     and user_id = auth.uid()
     and coalesce(read, false) is false;

  get diagnostics v_updated = row_count;
  return v_updated;
end;
$function$;

create or replace function public.mark_all_notifications_read()
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_updated integer := 0;
begin
  if auth.uid() is null then
    raise exception 'Authentification requise.' using errcode = '42501';
  end if;

  update public.notifications
     set read = true,
         read_at = coalesce(read_at, now())
   where user_id = auth.uid()
     and coalesce(read, false) is false;

  get diagnostics v_updated = row_count;
  return v_updated;
end;
$function$;

revoke all on function public.mark_notification_read(uuid) from public, anon;
revoke all on function public.mark_all_notifications_read() from public, anon;
grant execute on function public.mark_notification_read(uuid) to authenticated;
grant execute on function public.mark_all_notifications_read() to authenticated;

-- Droits de modification pour les équipes Relation Client.
-- Aucun droit de création de bénéficiaire n'est accordé.
insert into public.app_permissions(code, module, action, libelle, description, actif)
values (
  'clients.update_private_beneficiary',
  'clients',
  'update_private_beneficiary',
  'Modifier une fiche bénéficiaire particulier',
  'Autorise uniquement la modification des fiches bénéficiaires particuliers déjà enregistrées.',
  true
)
on conflict (code) do update
set module = excluded.module,
    action = excluded.action,
    libelle = excluded.libelle,
    description = excluded.description,
    actif = true;

insert into public.role_permissions(role_code, permission_code)
select roles.role_code, permissions.permission_code
from (values
  ('service_client'),
  ('responsable_relation_client')
) as roles(role_code)
cross join (values
  ('clients.view'),
  ('clients.update'),
  ('leads.view'),
  ('leads.update'),
  ('proprietaires.view'),
  ('proprietaires.update'),
  ('foncier.view'),
  ('foncier.manage_conventions'),
  ('beneficiaires.view'),
  ('beneficiaires.update'),
  ('clients.update_private_beneficiary')
) as permissions(permission_code)
join public.app_roles ar
  on ar.code = roles.role_code
 and ar.actif is true
join public.app_permissions ap
  on ap.code = permissions.permission_code
 and ap.actif is true
on conflict (role_code, permission_code) do nothing;

commit;

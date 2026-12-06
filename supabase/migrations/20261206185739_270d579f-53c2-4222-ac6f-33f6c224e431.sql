create or replace function private.crm_user_is_active(p_user_id uuid)
returns boolean language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.profiles p where p.user_id = p_user_id and p.actif is true);
$$;
revoke all on function private.crm_user_is_active(uuid) from public, anon;
grant execute on function private.crm_user_is_active(uuid) to authenticated, service_role;

create or replace function private.crm_has_role_permission(p_permission_code text)
 returns boolean language sql stable security definer set search_path to '' as $function$
  select case
    when (select auth.uid()) is null then false
    when not private.crm_user_is_active((select auth.uid())) then false
    when exists (select 1 from public.profiles p where p.user_id = (select auth.uid()) and p.password_change_required is true) then false
    when private.crm_is_global_admin((select auth.uid())) then true
    when exists (select 1 from public.user_permission_overrides uo where uo.user_id = (select auth.uid()) and uo.permission_code = p_permission_code and uo.effect = 'deny') then false
    when exists (select 1 from public.user_permission_overrides uo where uo.user_id = (select auth.uid()) and uo.permission_code = p_permission_code and uo.effect = 'allow') then true
    else exists (select 1 from public.user_roles ur join public.role_permissions rp on rp.role_code = ur.role join public.app_permissions ap on ap.code = rp.permission_code and ap.actif is true where ur.user_id = (select auth.uid()) and rp.permission_code = p_permission_code)
  end;
$function$;

create or replace function private.crm_user_has_role_permission(p_user_id uuid, p_permission_code text)
 returns boolean language sql stable security definer set search_path to '' as $function$
  select case
    when p_user_id is null then false
    when not private.crm_user_is_active(p_user_id) then false
    when private.crm_is_global_admin(p_user_id) then true
    when exists (select 1 from public.user_permission_overrides uo where uo.user_id = p_user_id and uo.permission_code = p_permission_code and uo.effect = 'deny') then false
    when exists (select 1 from public.user_permission_overrides uo where uo.user_id = p_user_id and uo.permission_code = p_permission_code and uo.effect = 'allow') then true
    else exists (select 1 from public.user_roles ur join public.role_permissions rp on rp.role_code = ur.role join public.app_permissions ap on ap.code = rp.permission_code and ap.actif is true where ur.user_id = p_user_id and rp.permission_code = p_permission_code)
  end;
$function$;

create or replace function private.has_role(_user_id uuid, _role text)
 returns boolean language sql stable security definer set search_path to '' as $function$
  select private.crm_user_is_active(_user_id)
     and exists (select 1 from public.user_roles where user_id = _user_id and role = _role)
$function$;

create or replace function public.is_admin(_user_id uuid)
 returns boolean language sql stable security definer set search_path to 'public' as $function$
  select private.crm_user_is_active(_user_id)
     and exists(select 1 from public.user_roles where user_id=_user_id and role in ('pdg','dg','responsable_operations'));
$function$;

-- Account linking: only accounts provisioned server-side by staff (app_metadata,
-- not user-editable) may be attached to a pre-existing internal profile.
create or replace function public.handle_new_user()
 returns trigger language plpgsql security definer set search_path to '' as $function$
declare
  v_username text;
  v_pending boolean;
  v_provisioned boolean;
  v_existing_profile uuid;
  v_meta_name text;
  v_meta_phone text;
  v_meta_whatsapp text;
  v_meta_piece text;
  v_previous_internal text;
begin
  v_username := lower(trim(coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1))));
  v_pending := nullif(new.raw_user_meta_data->>'pending_role', '') is not null;
  v_provisioned := coalesce(new.raw_app_meta_data->>'crm_provisioned', '') = 'true' and not v_pending;

  if v_provisioned then
    v_existing_profile := nullif(new.raw_app_meta_data->>'existing_profile_id','')::uuid;
    v_meta_name := lower(regexp_replace(trim(coalesce(new.raw_user_meta_data->>'nom_complet', new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', '')), '[[:space:]]+', ' ', 'g'));
    v_meta_phone := regexp_replace(coalesce(new.phone, new.raw_user_meta_data->>'telephone', ''), '[^0-9]', '', 'g');
    v_meta_whatsapp := regexp_replace(coalesce(new.raw_user_meta_data->>'whatsapp', ''), '[^0-9]', '', 'g');
    v_meta_piece := lower(trim(coalesce(new.raw_user_meta_data->>'numero_piece_identite', new.raw_user_meta_data->>'identity_document_number', '')));

    if v_existing_profile is null and new.email is not null then
      select p.id into v_existing_profile from public.profiles p
      where p.user_id is null and lower(trim(coalesce(p.email,''))) = lower(trim(new.email))
      order by p.created_at asc limit 1;
    end if;

    if v_existing_profile is null and v_meta_name <> '' then
      select p.id into v_existing_profile from public.profiles p
      where p.user_id is null
        and lower(regexp_replace(trim(coalesce(p.nom_complet,'')), '[[:space:]]+', ' ', 'g')) = v_meta_name
        and (
          (v_meta_phone <> '' and v_meta_phone in (regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'), regexp_replace(coalesce(p.whatsapp,''), '[^0-9]', '', 'g')))
          or (v_meta_whatsapp <> '' and v_meta_whatsapp in (regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'), regexp_replace(coalesce(p.whatsapp,''), '[^0-9]', '', 'g')))
          or (v_meta_piece <> '' and lower(trim(coalesce(p.numero_piece_identite,''))) = v_meta_piece)
        )
      order by p.created_at asc limit 1;
    end if;

    if v_existing_profile is not null
       and exists (select 1 from public.profiles where id = v_existing_profile and user_id is null) then
      v_previous_internal := current_setting('app.internal_account_link', true);
      perform set_config('app.internal_account_link', 'true', true);
      update public.profiles
         set user_id = new.id,
             email = coalesce(new.email, email),
             nom_complet = coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''), nom_complet),
             username = coalesce(nullif(v_username,''), username)
       where id = v_existing_profile and user_id is null;
      perform set_config('app.internal_account_link', coalesce(v_previous_internal, 'false'), true);
      return new;
    end if;
  end if;

  insert into public.profiles (id,user_id,email,nom_complet,username,actif)
  values (new.id, new.id, new.email,
    coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''), split_part(new.email,'@',1)),
    v_username, not v_pending)
  on conflict (id) do update
    set user_id = excluded.user_id, email = excluded.email, nom_complet = excluded.nom_complet,
        username = excluded.username,
        actif = case when v_pending then false else public.profiles.actif end;
  return new;
end;
$function$;

alter table public.portail_support_requests alter column client_id drop not null;
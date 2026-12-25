
-- Actions de messagerie : édition limitée à 10 minutes et suppression logique.
-- Les permissions UPDATE de portail_messages restent restreintes aux accusés de lecture.
alter table public.portail_messages add column if not exists edited_at timestamptz, add column if not exists deleted_at timestamptz;

create or replace function public.internal_edit_message(p_message_id uuid, p_body text)
returns boolean language plpgsql security definer set search_path = ''
as $function$
declare v_profile_id uuid := public.internal_current_profile_id(); v_updated_id uuid; v_body text := btrim(coalesce(p_body, ''));
begin
  if auth.uid() is null or v_profile_id is null then raise exception 'Authentification requise.' using errcode = '42501'; end if;
  if v_body = '' or char_length(v_body) > 4000 then raise exception 'Le message doit contenir entre 1 et 4 000 caractères.'; end if;
  update public.internal_messages m set body=v_body, edited_at=now()
   where m.id=p_message_id and m.sender_profile_id=v_profile_id and m.created_at>=now()-interval '10 minutes'
     and m.deleted_at is null and public.internal_is_conversation_member(m.conversation_id)
   returning m.id into v_updated_id;
  if v_updated_id is null then raise exception 'Modification refusée : message introuvable, non autorisé ou délai de 10 minutes dépassé.' using errcode='42501'; end if;
  return true;
end; $function$;

create or replace function public.internal_delete_message(p_message_id uuid)
returns boolean language plpgsql security definer set search_path = ''
as $function$
declare v_profile_id uuid := public.internal_current_profile_id(); v_updated_id uuid;
begin
  if auth.uid() is null or v_profile_id is null then raise exception 'Authentification requise.' using errcode='42501'; end if;
  update public.internal_messages m set deleted_at=now()
   where m.id=p_message_id and m.sender_profile_id=v_profile_id and m.deleted_at is null
     and public.internal_is_conversation_member(m.conversation_id)
   returning m.id into v_updated_id;
  if v_updated_id is null then raise exception 'Suppression refusée : message introuvable ou non autorisé.' using errcode='42501'; end if;
  return true;
end; $function$;

create or replace function public.edit_portal_staff_message(p_message_id uuid, p_body text)
returns boolean language plpgsql security definer set search_path = ''
as $function$
declare v_user_id uuid:=auth.uid(); v_updated_id uuid; v_body text:=btrim(coalesce(p_body,''));
begin
  if v_user_id is null then raise exception 'Authentification requise.' using errcode='42501'; end if;
  if v_body='' or char_length(v_body)>4000 then raise exception 'Le message doit contenir entre 1 et 4 000 caractères.'; end if;
  update public.portail_messages m set message=v_body, edited_at=now()
   where m.id=p_message_id and m.auteur_user_id=v_user_id and m.auteur_type='staff'
     and m.created_at>=now()-interval '10 minutes' and m.deleted_at is null
     and private.has_role_permission('messagerie.send') and private.can_access_client(v_user_id,m.client_id)
   returning m.id into v_updated_id;
  if v_updated_id is null then raise exception 'Modification refusée : message introuvable, non autorisé ou délai de 10 minutes dépassé.' using errcode='42501'; end if;
  return true;
end; $function$;

create or replace function public.delete_portal_staff_message(p_message_id uuid)
returns boolean language plpgsql security definer set search_path = ''
as $function$
declare v_user_id uuid:=auth.uid(); v_updated_id uuid;
begin
  if v_user_id is null then raise exception 'Authentification requise.' using errcode='42501'; end if;
  update public.portail_messages m set deleted_at=now()
   where m.id=p_message_id and m.auteur_user_id=v_user_id and m.auteur_type='staff' and m.deleted_at is null
     and private.has_role_permission('messagerie.delete') and private.can_access_client(v_user_id,m.client_id)
   returning m.id into v_updated_id;
  if v_updated_id is null then raise exception 'Suppression refusée : message introuvable ou non autorisé.' using errcode='42501'; end if;
  return true;
end; $function$;

revoke all on function public.internal_edit_message(uuid,text) from public,anon;
revoke all on function public.internal_delete_message(uuid) from public,anon;
revoke all on function public.edit_portal_staff_message(uuid,text) from public,anon;
revoke all on function public.delete_portal_staff_message(uuid) from public,anon;
grant execute on function public.internal_edit_message(uuid,text) to authenticated;
grant execute on function public.internal_delete_message(uuid) to authenticated;
grant execute on function public.edit_portal_staff_message(uuid,text) to authenticated;
grant execute on function public.delete_portal_staff_message(uuid) to authenticated;

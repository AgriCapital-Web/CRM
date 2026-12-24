-- Durcissement ciblé de la messagerie collaborative interne.
-- Les messages et fichiers existants ne sont ni supprimés ni modifiés.

create or replace function public.internal_mark_messages_read(
  p_conversation_id uuid,
  p_message_ids uuid[]
)
returns integer
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_profile_id uuid := public.internal_current_profile_id();
  v_now timestamptz := now();
  v_count integer := 0;
begin
  if v_profile_id is null then
    raise exception 'Profil utilisateur actif introuvable.' using errcode = '42501';
  end if;

  if not public.internal_is_conversation_member(p_conversation_id) then
    raise exception 'Accès à cette conversation refusé.' using errcode = '42501';
  end if;

  if coalesce(cardinality(p_message_ids), 0) = 0 then
    return 0;
  end if;

  if cardinality(p_message_ids) > 200 then
    raise exception 'Lot de messages trop important.';
  end if;

  insert into public.internal_message_receipts(message_id, profile_id, delivered_at, read_at)
  select m.id, v_profile_id, v_now, v_now
  from public.internal_messages m
  where m.id = any(p_message_ids)
    and m.conversation_id = p_conversation_id
    and m.sender_profile_id <> v_profile_id
  on conflict (message_id, profile_id) do update
    set delivered_at = coalesce(public.internal_message_receipts.delivered_at, excluded.delivered_at),
        read_at = coalesce(public.internal_message_receipts.read_at, excluded.read_at);

  get diagnostics v_count = row_count;

  update public.internal_conversation_members
  set last_read_at = greatest(coalesce(last_read_at, '-infinity'::timestamptz), v_now)
  where conversation_id = p_conversation_id
    and profile_id = v_profile_id;

  return v_count;
end;
$function$;

revoke all on function public.internal_mark_messages_read(uuid, uuid[]) from public, anon;
grant execute on function public.internal_mark_messages_read(uuid, uuid[]) to authenticated;

create or replace function public.internal_send_message(
  p_conversation_id uuid,
  p_body text,
  p_message_type text default 'text',
  p_attachments jsonb default '[]'::jsonb
)
returns table(id uuid, conversation_id uuid, sender_profile_id uuid, created_at timestamptz)
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_profile_id uuid := public.internal_current_profile_id();
  v_message_id uuid;
  v_body text := btrim(coalesce(p_body, ''));
  v_attachment jsonb;
  v_path text;
  v_file_name text;
  v_file_size bigint;
  v_attachment_count integer;
begin
  if v_profile_id is null then
    raise exception 'Profil utilisateur actif introuvable.' using errcode = '42501';
  end if;

  if not public.internal_is_conversation_member(p_conversation_id) then
    raise exception 'Accès à cette conversation refusé.' using errcode = '42501';
  end if;

  if v_body = '' or char_length(v_body) > 4000 then
    raise exception 'Le message doit contenir entre 1 et 4 000 caractères.';
  end if;

  if coalesce(p_message_type, 'text') not in ('text', 'file') then
    raise exception 'Type de message invalide.';
  end if;

  if jsonb_typeof(coalesce(p_attachments, '[]'::jsonb)) <> 'array' then
    raise exception 'Liste de pièces jointes invalide.';
  end if;

  v_attachment_count := jsonb_array_length(coalesce(p_attachments, '[]'::jsonb));
  if v_attachment_count > 10 then
    raise exception 'Dix pièces jointes maximum par message.';
  end if;

  if (v_attachment_count = 0 and coalesce(p_message_type, 'text') = 'file')
     or (v_attachment_count > 0 and coalesce(p_message_type, 'text') <> 'file') then
    raise exception 'Le type du message ne correspond pas aux pièces jointes.';
  end if;

  for v_attachment in select value from jsonb_array_elements(coalesce(p_attachments, '[]'::jsonb))
  loop
    v_path := coalesce(v_attachment->>'storage_path', '');
    v_file_name := btrim(coalesce(v_attachment->>'file_name', ''));
    if v_path = ''
       or left(v_path, char_length(v_profile_id::text || '/messages/')) <> (v_profile_id::text || '/messages/')
       or position('..' in v_path) > 0
       or position(chr(92) in v_path) > 0 then
      raise exception 'Chemin de pièce jointe non autorisé.';
    end if;
    if v_file_name = '' or char_length(v_file_name) > 255 then
      raise exception 'Nom de fichier invalide.';
    end if;
    if coalesce(v_attachment->>'file_size', '') !~ '^[0-9]+$' then
      raise exception 'Taille de fichier invalide.';
    end if;
    v_file_size := (v_attachment->>'file_size')::bigint;
    if v_file_size < 0 or v_file_size > 52428800 then
      raise exception 'Chaque fichier doit peser au maximum 50 Mo.';
    end if;
  end loop;

  insert into public.internal_messages(conversation_id, sender_profile_id, body, message_type)
  values (p_conversation_id, v_profile_id, v_body, coalesce(p_message_type, 'text'))
  returning internal_messages.id into v_message_id;

  for v_attachment in select value from jsonb_array_elements(coalesce(p_attachments, '[]'::jsonb))
  loop
    insert into public.internal_message_attachments(
      message_id, conversation_id, uploaded_by_profile_id, storage_path, file_name, mime_type, file_size
    )
    values (
      v_message_id,
      p_conversation_id,
      v_profile_id,
      v_attachment->>'storage_path',
      btrim(v_attachment->>'file_name'),
      nullif(v_attachment->>'mime_type', ''),
      (v_attachment->>'file_size')::bigint
    );
  end loop;

  return query
  select m.id, m.conversation_id, m.sender_profile_id, m.created_at
  from public.internal_messages m
  where m.id = v_message_id;
end;
$function$;

revoke all on function public.internal_send_message(uuid, text, text, jsonb) from public, anon;
grant execute on function public.internal_send_message(uuid, text, text, jsonb) to authenticated;

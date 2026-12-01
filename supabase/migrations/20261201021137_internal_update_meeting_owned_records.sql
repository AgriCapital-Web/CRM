create or replace function public.internal_update_meeting(
  p_meeting_id uuid,
  p_title text,
  p_description text,
  p_agenda text,
  p_starts_at timestamptz,
  p_ends_at timestamptz
)
returns public.internal_meetings
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
declare
  v_profile_id uuid := public.internal_current_profile_id();
  v_meeting public.internal_meetings%rowtype;
begin
  if auth.uid() is null or v_profile_id is null then
    raise exception 'Authentification requise.';
  end if;
  if nullif(trim(p_title), '') is null then
    raise exception 'Le titre de la réunion est obligatoire.';
  end if;
  if p_starts_at is null or p_ends_at is null or p_ends_at <= p_starts_at then
    raise exception 'Les horaires de la réunion sont invalides.';
  end if;
  select * into v_meeting from public.internal_meetings where id = p_meeting_id for update;
  if not found then raise exception 'Réunion introuvable.'; end if;
  if v_meeting.created_by_profile_id <> v_profile_id then
    raise exception 'Seul le créateur de la réunion peut la modifier.';
  end if;
  if v_meeting.status = 'cancelled' then raise exception 'Une réunion annulée ne peut pas être modifiée.'; end if;
  update public.internal_meetings
  set title = trim(p_title),
      description = nullif(trim(p_description), ''),
      agenda = nullif(trim(p_agenda), ''),
      starts_at = p_starts_at,
      ends_at = p_ends_at,
      updated_at = now()
  where id = p_meeting_id
  returning * into v_meeting;
  return v_meeting;
end;
$function$;
revoke all on function public.internal_update_meeting(uuid,text,text,text,timestamptz,timestamptz) from public;
revoke all on function public.internal_update_meeting(uuid,text,text,text,timestamptz,timestamptz) from anon;
grant execute on function public.internal_update_meeting(uuid,text,text,text,timestamptz,timestamptz) to authenticated;

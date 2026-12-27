-- Notifications compactes : titre court, expéditeur seul, sans préfixe de marque ni mention technique.
create or replace function public.compact_notification_text(p_type text, p_title text, p_message text, p_data jsonb)
returns table(title text, message text)
language plpgsql stable security definer set search_path = public as $$
declare
  v_title text := nullif(btrim(regexp_replace(coalesce(p_title,''), '^AgriCapital[^A-Za-zÀ-ÿ0-9]+', '', 'i')),'');
  v_msg text := nullif(btrim(regexp_replace(regexp_replace(coalesce(p_message,''), '^AgriCapital[^A-Za-zÀ-ÿ0-9]+', '', 'i'), '^Notification automatique[^A-Za-zÀ-ÿ0-9]*', '', 'i')),'');
  v_name text;
begin
  if p_type = 'mail_received' then
    v_name := nullif(btrim(regexp_replace(coalesce(p_data->>'sender', regexp_replace(coalesce(p_title,''), '^.*\mde\s+', '', 'i')), '\s*<[^>]*>\s*', '', 'g')), '');
    v_name := nullif(btrim(v_name, ' "'''), '');
    return query select 'Nouveau mail'::text, case when v_name is not null then 'De ' || v_name else null end;
  elsif p_type = 'internal_message' then
    v_name := nullif(btrim(coalesce(p_data->>'caller_name','')), '');
    return query select 'Nouveau message interne'::text, case when v_name is not null then 'De ' || v_name else v_msg end;
  elsif p_type = 'message_portail' then
    select nullif(btrim(c.nom_complet),'') into v_name from public.clients c where c.id = nullif(p_data->>'client_id','')::uuid;
    return query select 'Nouveau message client'::text, case when v_name is not null then 'De ' || v_name else v_msg end;
  else
    return query select v_title, v_msg;
  end if;
end $$;

create or replace function public.prepare_agricapital_notification()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_identity text;
  v_minute text;
  v_compact record;
begin
  if new.dedupe_key is null or btrim(new.dedupe_key) = '' then
    v_identity := coalesce(
      nullif(new.data->>'dedupe_key',''), nullif(new.data->>'payment_id',''), nullif(new.data->>'paiement_id',''),
      nullif(new.data->>'document_id',''), nullif(new.data->>'comment_id',''), nullif(new.data->>'intervention_id',''),
      nullif(new.data->>'visite_id',''), nullif(new.data->>'recolte_id',''), nullif(new.data->>'plantation_id',''),
      nullif(new.data->>'account_request_id',''), nullif(new.data->>'request_id',''), nullif(new.data->>'transaction_id',''),
      nullif(new.data->>'event_id',''), nullif(new.data->>'campaign_id',''), nullif(new.data->>'automation_id','')
    );
    if v_identity is null then
      v_minute := to_char(date_trunc('minute', now() at time zone 'UTC'), 'YYYYMMDDHH24MI');
      v_identity := 'minute:' || v_minute || ':' || md5(coalesce(new.title,'') || '|' || coalesce(new.message,''));
    end if;
    new.dedupe_key := left('agricapital:' || coalesce(new.user_id::text,'unknown') || ':' ||
      coalesce(new.type,'notification') || ':' || v_identity, 250);
  end if;

  select * into v_compact from public.compact_notification_text(new.type, new.title, new.message, coalesce(new.data,'{}'::jsonb));
  new.title := coalesce(v_compact.title, new.title);
  new.message := v_compact.message;

  if exists (select 1 from public.notifications n where n.dedupe_key = new.dedupe_key) then
    return null;
  end if;
  return new;
end
$function$;

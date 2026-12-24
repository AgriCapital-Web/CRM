create or replace function public.resolve_login_email(_identifier text)
returns text
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_key text;
  v_email text;
  v_count integer;
  v_row public.rate_limits%rowtype;
begin
  if _identifier is null
     or length(trim(_identifier)) < 2
     or length(trim(_identifier)) > 254
     or trim(_identifier) ~ '[[:cntrl:]]' then
    return null;
  end if;
  v_key := 'resolve_login:' || lower(trim(_identifier));
  select * into v_row from public.rate_limits
   where identifier = v_key and action = 'resolve_login' limit 1;
  if v_row.id is null then
    insert into public.rate_limits (identifier, action, attempts, first_attempt_at)
    values (v_key, 'resolve_login', 1, now());
  else
    if v_row.blocked_until is not null and v_row.blocked_until > now() then return null; end if;
    if v_row.first_attempt_at < now() - interval '1 hour' then
      update public.rate_limits set attempts = 1, first_attempt_at = now(), blocked_until = null where id = v_row.id;
    else
      update public.rate_limits
         set attempts = v_row.attempts + 1,
             blocked_until = case when v_row.attempts + 1 > 10 then now() + interval '1 hour' else null end
       where id = v_row.id;
      if v_row.attempts + 1 > 10 then return null; end if;
    end if;
  end if;
  select count(distinct p.id), max(coalesce(nullif(btrim(u.email), ''), nullif(btrim(p.email), '')))
    into v_count, v_email
    from public.profiles p
    left join auth.users u on u.id = p.user_id or (p.user_id is null and u.id = p.id)
   where coalesce(p.actif, true) = true
     and (lower(btrim(coalesce(p.username, ''))) = lower(trim(_identifier))
       or lower(btrim(coalesce(p.email, ''))) = lower(trim(_identifier))
       or lower(btrim(coalesce(p.adresse_mail_secondaire, ''))) = lower(trim(_identifier)));
  if v_count <> 1 then return null; end if;
  return v_email;
end;
$function$;
revoke all on function public.resolve_login_email(text) from public, anon, authenticated;
grant execute on function public.resolve_login_email(text) to service_role;
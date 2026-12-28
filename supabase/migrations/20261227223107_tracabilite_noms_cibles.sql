create or replace function private.journal_name(p_table text, p_id text)
returns text language plpgsql stable security definer set search_path = ''
as $$
declare v_id uuid; v_name text;
begin
  begin v_id := p_id::uuid; exception when others then return null; end;
  if p_table in ('clients','leads','prospects','proprietaires_terres','profiles') then
    execute format('select coalesce(nullif(nom_complet,''''), nullif(nom,'''')) from public.%I where id = $1', p_table) into v_name using v_id;
  elsif p_table in ('offres','promotions') then
    execute format('select nom from public.%I where id = $1', p_table) into v_name using v_id;
  elsif p_table = 'workspace_events' then
    select title into v_name from public.workspace_events where id = v_id;
  elsif p_table = 'internal_meetings' then
    select title into v_name from public.internal_meetings where id = v_id;
  elsif p_table = 'acquisitions' then
    select c.nom_complet into v_name from public.acquisitions a join public.clients c on c.id = a.client_id where a.id = v_id;
  elsif p_table = 'paiements' then
    select coalesce(c.nom_complet,'') || coalesce(' · ' || p.montant::text || ' F CFA','') into v_name from public.paiements p left join public.clients c on c.id = p.client_id where p.id = v_id;
  end if;
  return nullif(trim(coalesce(v_name,'')),'');
exception when others then return null;
end $$;
revoke all on function private.journal_name(text,text) from public, anon, authenticated;

create or replace function public.activity_journal_humanize()
returns trigger language plpgsql security definer set search_path = '' as $$
declare r record; v_cible text;
begin
  v_cible := new.detail->>'cible';
  if (v_cible is null or v_cible ~* '^[0-9a-f]{8}-[0-9a-f]{4}-') and new.detail->>'record_id' is not null then
    v_cible := coalesce(private.journal_name(new.detail->>'table_name', new.detail->>'record_id'), v_cible);
    if v_cible is not null and v_cible !~* '^[0-9a-f]{8}-[0-9a-f]{4}-' then
      new.detail := new.detail || jsonb_build_object('cible', v_cible);
    end if;
  end if;
  select * into r from private.journal_describe(new.detail->>'table_name', new.action_label, v_cible, new.detail->>'operation');
  new.summary := r.summary; new.module_label := r.module_label; new.est_technique := r.technique;
  return new;
end $$;
revoke all on function public.activity_journal_humanize() from public, anon, authenticated;

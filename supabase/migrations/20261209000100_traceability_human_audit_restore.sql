-- Traçabilité métier : exclure les événements sans acteur authentifié, exposer les différences lisibles
-- et sécuriser la restauration des anciennes versions de fiches clients.

insert into public.app_permissions (code, module, action, libelle, description, actif)
values (
  'parametres.restore_audit',
  'parametres',
  'restore_audit',
  'Restaurer une version antérieure',
  'Autorise la restauration contrôlée d’une ancienne version d’une fiche client depuis la traçabilité.',
  true
)
on conflict (code) do update
set module = excluded.module,
    action = excluded.action,
    libelle = excluded.libelle,
    description = excluded.description,
    actif = true;

create index if not exists activity_journal_actor_occurred_idx
  on public.activity_journal (actor_id, occurred_at desc)
  where actor_id is not null;
create index if not exists activity_journal_module_occurred_idx
  on public.activity_journal (module_label, occurred_at desc);

drop policy if exists activity_journal_audit_read on public.activity_journal;
create policy activity_journal_audit_read
  on public.activity_journal
  for select
  to authenticated
  using (
    (select private.crm_has_role_permission('parametres.view_audit'))
    or (
      (select private.crm_has_role_permission('clients.view'))
      and exists (
        select 1 from public.clients c
        where c.id::text = activity_journal.detail->>'client_id'
      )
      and (
        activity_journal.detail->>'table_name' = 'clients'
        or (
          coalesce(activity_journal.detail->'avant','{}'::jsonb) = '{}'::jsonb
          and coalesce(activity_journal.detail->'apres','{}'::jsonb) = '{}'::jsonb
        )
      )
    )
  );
grant select on public.activity_journal to authenticated;

-- Les snapshots bruts contiennent des valeurs internes. L'interface consulte
-- uniquement le journal métier filtré et expurgé.
drop policy if exists admin_audit_logs_read_by_audit_permission on public.admin_audit_logs;
revoke select on public.admin_audit_logs from authenticated, anon;

create or replace function public.audit_row_change()
returns trigger
language plpgsql
security definer
set search_path = 'public'
as $function$
declare
  v_old jsonb;
  v_new jsonb;
  v_id text;
  v_acteur uuid := auth.uid();
  v_nom text;
  v_libelle text;
  v_row jsonb;
begin
  -- Une écriture sans identité authentifiée est une opération système :
  -- elle ne doit pas être présentée comme une action métier d'un collaborateur.
  if v_acteur is null then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;

  if tg_op = 'DELETE' then
    v_row := to_jsonb(old);
    select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) into v_old
    from jsonb_each(v_row)
    where key not in ('created_by','updated_by','created_at','updated_at','password','password_hash','token','secret','ip_address','user_agent','numero_piece','type_piece','fichier_piece_url','fichier_piece_recto_url','fichier_piece_verso_url','photo_profil_url','numero_compte','nom_titulaire_compte','bank_account','iban','bic','metadata')
      and key !~* '(password|secret|token|api.?key|private.?key|cipher|(^|_)iv($|_)|(^|_)tag($|_)|iban|account|piece|document|file|url|ip_address|user_agent)';
    v_id := v_old->>'id';
  elsif tg_op = 'INSERT' then
    v_row := to_jsonb(new);
    select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) into v_new
    from jsonb_each(v_row)
    where key not in ('created_by','updated_by','created_at','updated_at','password','password_hash','token','secret','ip_address','user_agent','numero_piece','type_piece','fichier_piece_url','fichier_piece_recto_url','fichier_piece_verso_url','photo_profil_url','numero_compte','nom_titulaire_compte','bank_account','iban','bic','metadata')
      and key !~* '(password|secret|token|api.?key|private.?key|cipher|(^|_)iv($|_)|(^|_)tag($|_)|iban|account|piece|document|file|url|ip_address|user_agent)';
    v_id := v_new->>'id';
  else
    v_row := to_jsonb(old);
    select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) into v_old
    from jsonb_each(v_row)
    where key not in ('created_by','updated_by','created_at','updated_at','password','password_hash','token','secret','ip_address','user_agent','numero_piece','type_piece','fichier_piece_url','fichier_piece_recto_url','fichier_piece_verso_url','photo_profil_url','numero_compte','nom_titulaire_compte','bank_account','iban','bic','metadata')
      and key !~* '(password|secret|token|api.?key|private.?key|cipher|(^|_)iv($|_)|(^|_)tag($|_)|iban|account|piece|document|file|url|ip_address|user_agent)';
    v_row := to_jsonb(new);
    select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) into v_new
    from jsonb_each(v_row)
    where key not in ('created_by','updated_by','created_at','updated_at','password','password_hash','token','secret','ip_address','user_agent','numero_piece','type_piece','fichier_piece_url','fichier_piece_recto_url','fichier_piece_verso_url','photo_profil_url','numero_compte','nom_titulaire_compte','bank_account','iban','bic','metadata')
      and key !~* '(password|secret|token|api.?key|private.?key|cipher|(^|_)iv($|_)|(^|_)tag($|_)|iban|account|piece|document|file|url|ip_address|user_agent)';
    v_id := v_new->>'id';
    if v_old = v_new then return new; end if;
  end if;

  select nom_complet into v_nom from public.profiles where user_id = v_acteur limit 1;
  v_libelle := coalesce(
    coalesce(v_new,v_old)->>'nom_complet',
    coalesce(v_new,v_old)->>'nom',
    coalesce(v_new,v_old)->>'numero_client',
    coalesce(v_new,v_old)->>'reference',
    v_id
  );

  insert into public.admin_audit_logs (
    acteur_user_id, acteur_libelle, action, entite, entite_id,
    ancienne_valeur, nouvelle_valeur, cible_libelle, details, source
  ) values (
    v_acteur, v_nom, lower(tg_op), tg_table_name, v_id,
    v_old, v_new, v_libelle,
    case tg_op when 'INSERT' then 'Création' when 'UPDATE' then 'Modification' else 'Suppression' end
      || ' — ' || tg_table_name || ' ' || coalesce(v_libelle,''),
    'trigger'
  );

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$function$;

-- Étendre la couverture aux tables métier qui n'avaient pas encore de journal d'audit.
do $audit_triggers$
declare
  v_table text;
  v_tables text[] := array[
    'profiles','role_permissions','user_permission_overrides','activity_notes','acquisition_lots','acremap_lots','acremap_morcellements','acremap_partages','acremap_voies','beneficiaire_documents','independent_service_proformas',
    'finance_expense_requests','finance_expense_request_approvals','finance_payouts',
    'finance_associates','finance_personal_budget_allocations','finance_personal_budget_transfers',
    'finance_transaction_budget_allocations','commission_payment_allocations',
    'portefeuilles','portefeuille_versements','portefeuille_versement_lignes',
    'portefeuille_versement_paiements','remboursements','transferts_paiements',
    'paiement_acquisition_allocations','paiements_pi_psi',
    'independent_service_customers','independent_service_invoices',
    'independent_service_items','independent_service_payments',
    'client_contract_adjustment_credits','client_monnaie_mouvements',
    'crm_party_links','crm_party_relationships',
    'workspace_document_versions','workspace_leave_requests','workspace_objectives','workspace_reminders','workspace_reporting_lines','workspace_availability',
    'workspace_job_descriptions','strategic_plans','strategic_actions',
    'decision_approvals','decision_proposal_versions','decision_scenarios','decision_access_grants','decision_confidentiality_rules','decision_financing_sources','decision_center_settings',
    'department_budgets','grille_remuneration','configurations_systeme',
    'referentiels_systeme','districts','regions','departements','sous_prefectures',
    'campements','equipe_membres'
  ];
begin
  foreach v_table in array v_tables loop
    if to_regclass('public.' || quote_ident(v_table)) is not null
       and exists (
         select 1 from pg_constraint pc
         join pg_attribute a on a.attrelid=pc.conrelid and a.attnum=any(pc.conkey)
         where pc.conrelid=to_regclass('public.' || quote_ident(v_table))
           and pc.contype='p' and array_length(pc.conkey,1)=1 and a.attname='id'
       )
       and not exists (
         select 1 from pg_trigger t
         where t.tgrelid=to_regclass('public.' || quote_ident(v_table))
           and t.tgname='trg_audit_' || v_table
           and not t.tgisinternal
       ) then
      execute format(
        'create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_row_change()',
        'trg_audit_' || v_table, v_table
      );
    end if;
  end loop;
end;
$audit_triggers$;

create or replace function public.activity_journal_capture_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_module text;
  v_action text;
  v_actor text;
  v_target text;
  v_summary text;
  v_old jsonb := coalesce(new.ancienne_valeur, '{}'::jsonb);
  v_new jsonb := coalesce(new.nouvelle_valeur, '{}'::jsonb);
  v_before jsonb;
  v_after jsonb;
  v_sensitive text[] := array[
    'user_id','created_by','updated_by','created_at','updated_at',
    'numero_piece','type_piece','fichier_piece_url','fichier_piece_recto_url',
    'fichier_piece_verso_url','photo_profil_url','numero_compte',
    'nom_titulaire_compte','bank_account','iban','bic','password',
    'password_hash','token','secret','metadata','offre_snapshot',
    'paiement_personnalise','ip_address','user_agent','district_id','region_id','departement_id','sous_prefecture_id'
  ];
begin
  -- Les écritures sans identité utilisateur restent conservées dans admin_audit_logs,
  -- mais ne polluent pas le journal métier consulté par les équipes.
  if new.acteur_user_id is null then
    return new;
  end if;

  v_module := case
    when lower(coalesce(new.entite,'')) like '%client%' or lower(coalesce(new.entite,'')) like '%beneficiaire%' then 'Clients'
    when lower(coalesce(new.entite,'')) like '%crm_party%' then 'Identités CRM'
    when lower(coalesce(new.entite,'')) like '%decision_%' then 'Pilotage & décisions'
    when lower(coalesce(new.entite,'')) like '%strategic_%' then 'Pilotage & stratégie'
    when lower(coalesce(new.entite,'')) like '%independent_service%' then 'Prestations de services'
    when lower(coalesce(new.entite,'')) like '%acremap%' then 'Foncier & géomatique'
    when lower(coalesce(new.entite,'')) like '%district%' or lower(coalesce(new.entite,'')) like '%region%' or lower(coalesce(new.entite,'')) like '%departement%' or lower(coalesce(new.entite,'')) like '%sous_prefecture%' or lower(coalesce(new.entite,'')) like '%campement%' then 'Référentiel géographique'
    when lower(coalesce(new.entite,'')) like '%referentiel%' or lower(coalesce(new.entite,'')) like '%configuration%' then 'Administration'
    when lower(coalesce(new.entite,'')) like '%lead%' or lower(coalesce(new.entite,'')) like '%prospect%' then 'Prospection'
    when lower(coalesce(new.entite,'')) like '%plantation%' or lower(coalesce(new.entite,'')) like '%intervention%' then 'Plantations & suivi technique'
    when lower(coalesce(new.entite,'')) like '%parcelle%' or lower(coalesce(new.entite,'')) like '%proprietaire%' or lower(coalesce(new.entite,'')) like '%convention%' then 'Foncier'
    when lower(coalesce(new.entite,'')) like '%paiement%' or lower(coalesce(new.entite,'')) like '%finance%' or lower(coalesce(new.entite,'')) like '%commission%' or lower(coalesce(new.entite,'')) like '%expense%' then 'Finances'
    when lower(coalesce(new.entite,'')) like '%profile%' or lower(coalesce(new.entite,'')) like '%user%' or lower(coalesce(new.entite,'')) like '%role%' or lower(coalesce(new.entite,'')) like '%equipe%' then 'Administration'
    when lower(coalesce(new.entite,'')) like '%message%' or lower(coalesce(new.entite,'')) like '%mail%' then 'Messagerie'
    when lower(coalesce(new.entite,'')) like '%workspace%' or lower(coalesce(new.entite,'')) like '%document%' or lower(coalesce(new.entite,'')) like '%task%' then 'AgriCapital 360'
    else 'Autres opérations'
  end;

  v_action := case
    when lower(coalesce(new.action,'')) in ('insert','create') or lower(coalesce(new.action,'')) like '%creation%' then 'Création'
    when lower(coalesce(new.action,'')) in ('update','edit') or lower(coalesce(new.action,'')) like '%modification%' then 'Modification'
    when lower(coalesce(new.action,'')) in ('delete','remove') or lower(coalesce(new.action,'')) like '%suppression%' then 'Suppression'
    when lower(coalesce(new.action,'')) in ('restore','restauration') or lower(coalesce(new.action,'')) like '%restaur%' then 'Restauration'
    when lower(coalesce(new.action,'')) in ('approve','approved','validate','validated') or lower(coalesce(new.action,'')) like '%validation%' or lower(coalesce(new.action,'')) like '%approbation%' then 'Validation'
    when lower(coalesce(new.action,'')) in ('reject','rejected') or lower(coalesce(new.action,'')) like '%rejet%' then 'Rejet'
    when lower(coalesce(new.action,'')) in ('assign','assigned') then 'Affectation'
    when lower(coalesce(new.action,'')) in ('archive','archived') then 'Archivage'
    when lower(coalesce(new.action,'')) in ('pay','paid','payment') then 'Paiement'
    else initcap(replace(coalesce(new.action,'Action réalisée'),'_',' '))
  end;

  v_target := coalesce(
    nullif(v_new->>'nom_complet',''),
    nullif(v_new->>'nom',''),
    nullif(v_new->>'numero_client',''),
    nullif(v_new->>'reference',''),
    nullif(v_old->>'nom_complet',''),
    nullif(v_old->>'nom',''),
    nullif(v_old->>'numero_client',''),
    nullif(v_old->>'reference',''),
    nullif(new.cible_libelle,''),
    new.entite_id
  );
  select coalesce(nullif(p.nom_complet,''), nullif(new.acteur_libelle,''), 'Utilisateur')
    into v_actor
  from public.profiles p
  where p.user_id = new.acteur_user_id
  limit 1;
  v_actor := coalesce(v_actor, nullif(new.acteur_libelle,''), 'Utilisateur');

  with keys as (
    select jsonb_object_keys(v_old) as key
    union
    select jsonb_object_keys(v_new) as key
  )
  select
    coalesce(jsonb_object_agg(key, v_old->key) filter (where v_old->key is distinct from v_new->key), '{}'::jsonb),
    coalesce(jsonb_object_agg(key, v_new->key) filter (where v_old->key is distinct from v_new->key), '{}'::jsonb)
  into v_before, v_after
  from keys
  where not (key = any(v_sensitive))
    and key !~* '(password|secret|token|api.?key|private.?key|cipher|(^|_)iv($|_)|(^|_)tag($|_)|iban|account|piece|document|file|url|ip_address|user_agent)';

  -- Les anciennes/nouvelles valeurs détaillées ne sont exposées que pour les fiches clients.
  -- Les autres modules conservent leur événement, sans divulguer leurs champs sensibles aux lecteurs de l'historique client.
  if new.entite not in (
    'clients','leads','prospects','proprietaires_terres','parcelles','plantations',
    'interventions_techniques','rapports_visites_techniques','lots_hectares'
  ) then
    v_before := '{}'::jsonb;
    v_after := '{}'::jsonb;
  end if;

  v_summary := v_action || case when v_target is not null then ' : ' || left(v_target,100) else '' end;

  insert into public.activity_journal (
    actor_id, actor_label, module_label, action_label, summary, detail, occurred_at
  )
  values (
    new.acteur_user_id,
    v_actor,
    v_module,
    left(v_action,100),
    left(v_summary,220),
    jsonb_strip_nulls(jsonb_build_object(
      'description', nullif(new.details,''),
      'cible', v_target,
      'statut', nullif(new.statut,''),
      'source', nullif(new.source,''),
      'table_name', new.entite,
      'record_id', new.entite_id,
      'client_id', coalesce(nullif(v_new->>'client_id',''), nullif(v_old->>'client_id',''), case when new.entite = 'clients' then new.entite_id else null end),
      'operation', lower(coalesce(new.action,'')),
      'audit_log_id', new.id::text,
      'avant', v_before,
      'apres', v_after
    )),
    coalesce(new.created_at, now())
  );
  return new;
end;
$function$;

create or replace function public.activity_journal_recent(p_limit integer default 5)
returns table(id uuid, occurred_at timestamptz, actor_label text, module_label text, action_label text, summary text, detail jsonb)
language sql
stable
security definer
set search_path = ''
as $function$
  select j.id, j.occurred_at, j.actor_label, j.module_label, j.action_label,
         j.summary as summary,
         jsonb_strip_nulls(jsonb_build_object(
           'description', j.detail->>'description',
           'cible', j.detail->>'cible',
           'statut', j.detail->>'statut'
         )) as detail
  from public.activity_journal j
  where j.actor_id is not null
    and auth.uid() is not null
    and exists (
      select 1 from public.profiles p
      where p.user_id = auth.uid()
        and p.type_compte = 'interne'
        and coalesce(p.actif,true)
    )
  order by j.occurred_at desc
  limit greatest(1,least(coalesce(p_limit,5),5));
$function$;

create or replace function public.activity_journal_history(
  p_limit integer default 100,
  p_offset integer default 0
)
returns table(
  id uuid,
  occurred_at timestamptz,
  actor_label text,
  module_label text,
  action_label text,
  summary text,
  detail jsonb
)
language plpgsql
stable
security invoker
set search_path = ''
as $function$
begin
  if auth.uid() is null
     or not private.crm_has_role_permission('parametres.view_audit') then
    raise exception 'Accès refusé à la traçabilité.' using errcode='42501';
  end if;
  return query
  select j.id,j.occurred_at,j.actor_label,j.module_label,j.action_label,
         j.summary,
         jsonb_strip_nulls(jsonb_build_object(
           'description',j.detail->>'description',
           'cible',j.detail->>'cible',
           'statut',j.detail->>'statut'
         ))
  from public.activity_journal j
  where j.actor_id is not null
  order by j.occurred_at desc,j.id desc
  limit greatest(1,least(coalesce(p_limit,100),100))
  offset greatest(0,coalesce(p_offset,0));
end;
$function$;

create function public.activity_journal_history(
  p_limit integer,
  p_offset integer,
  p_search text,
  p_actor text,
  p_module text,
  p_from date,
  p_to date
)
returns table(
  id uuid,
  occurred_at timestamptz,
  actor_id uuid,
  actor_label text,
  module_label text,
  action_label text,
  summary text,
  detail jsonb,
  total_count bigint
)
language plpgsql
stable
security invoker
set search_path = ''
as $function$
begin
  if auth.uid() is null
     or not private.crm_has_role_permission('parametres.view_audit') then
    raise exception 'Accès refusé à la traçabilité.' using errcode='42501';
  end if;

  return query
  with filtered as materialized (
    select j.id, j.occurred_at, j.actor_id, j.actor_label,
           j.module_label, j.action_label, j.summary, j.detail
    from public.activity_journal j
    where j.actor_id is not null
      and (nullif(trim(p_search),'') is null or
        position(lower(trim(p_search)) in lower(concat_ws(' ', j.actor_label, j.module_label, j.action_label, j.summary, j.detail->>'cible', j.detail->>'description'))) > 0)
      and (nullif(trim(p_actor),'') is null or j.actor_label ilike '%' || trim(p_actor) || '%')
      and (nullif(trim(p_module),'') is null or j.module_label = p_module)
      and (p_from is null or j.occurred_at >= p_from::timestamptz)
      and (p_to is null or j.occurred_at < (p_to + 1)::timestamptz)
  )
  select f.id, f.occurred_at, f.actor_id, f.actor_label, f.module_label,
         f.action_label, f.summary, f.detail,
         (select count(*) from filtered)
  from filtered f
  order by f.occurred_at desc, f.id desc
  limit greatest(1,least(coalesce(p_limit,50),100))
  offset greatest(0,coalesce(p_offset,0));
end;
$function$;


create or replace function public.activity_journal_client_history(
  p_client_id uuid,
  p_limit integer default 50,
  p_offset integer default 0,
  p_search text default null,
  p_action text default null
)
returns table(
  id uuid,
  occurred_at timestamptz,
  actor_label text,
  module_label text,
  action_label text,
  summary text,
  detail jsonb,
  total_count bigint
)
language plpgsql
stable
security invoker
set search_path = ''
as $function$
begin
  if auth.uid() is null or not private.crm_has_role_permission('clients.view') then
    raise exception 'Accès refusé à l’historique du client.' using errcode='42501';
  end if;

  -- Le SELECT respecte les politiques RLS de clients : un utilisateur ne peut
  -- consulter l'historique que d'une fiche qu'il est autorisé à voir.
  if not exists (select 1 from public.clients c where c.id = p_client_id) then
    raise exception 'Fiche client introuvable ou non autorisée.' using errcode='P0002';
  end if;

  return query
  with filtered as materialized (
    select j.id, j.occurred_at, j.actor_label, j.module_label,
           j.action_label, j.summary, j.detail
    from public.activity_journal j
    where j.actor_id is not null
      and j.detail->>'client_id' = p_client_id::text
      and (nullif(trim(p_search),'') is null or position(lower(trim(p_search)) in lower(concat_ws(' ', j.actor_label, j.module_label, j.action_label, j.summary, j.detail->>'cible', j.detail->>'description'))) > 0)
      and (nullif(trim(p_action),'') is null or j.action_label = p_action)
  )
  select f.id, f.occurred_at, f.actor_label, f.module_label,
         f.action_label, f.summary, f.detail,
         (select count(*) from filtered)
  from filtered f
  order by f.occurred_at desc, f.id desc
  limit greatest(1,least(coalesce(p_limit,50),100))
  offset greatest(0,coalesce(p_offset,0));
end;
$function$;

update public.activity_journal j
set detail = j.detail || jsonb_build_object(
  'client_id',
  coalesce(
    nullif(a.nouvelle_valeur->>'client_id',''),
    nullif(a.ancienne_valeur->>'client_id',''),
    case when a.entite = 'clients' then a.entite_id else null end
  )
)
from public.admin_audit_logs a
where j.actor_id is not null
  and j.detail->>'audit_log_id' = a.id::text
  and j.detail->>'client_id' is null
  and (
    a.entite = 'clients'
    or a.nouvelle_valeur ? 'client_id'
    or a.ancienne_valeur ? 'client_id'
  );

create or replace function public.activity_journal_restore(p_journal_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_audit public.admin_audit_logs%rowtype;
  v_table text;
  v_allowed text[];
  v_current jsonb;
  v_before jsonb;
  v_after jsonb;
  v_new_record jsonb;
  v_actor_label text;
  v_key text;
  v_set_clause text;
  v_fields text[] := array[]::text[];
  v_id text;
begin
  if auth.uid() is null
     or not private.crm_user_has_role_permission(auth.uid(),'parametres.view_audit')
     or not private.crm_user_has_role_permission(auth.uid(),'parametres.restore_audit') then
    raise exception 'Vous ne disposez pas du droit de restauration.' using errcode='42501';
  end if;

  select a.* into v_audit
  from public.activity_journal j
  join public.admin_audit_logs a on a.id::text = j.detail->>'audit_log_id'
  where j.id = p_journal_id
    and j.actor_id is not null
    and j.action_label = 'Modification'
  limit 1;

  if not found or lower(coalesce(v_audit.action,'')) <> 'update' then
    raise exception 'Cette version ne peut pas être restaurée.' using errcode='22023';
  end if;

  v_table := v_audit.entite;
  v_id := v_audit.entite_id;
  v_before := coalesce(v_audit.ancienne_valeur, '{}'::jsonb);
  v_after := coalesce(v_audit.nouvelle_valeur, '{}'::jsonb);

  -- Liste blanche par entité : aucune donnée financière, pièce justificative,
  -- relation contractuelle ou autorisation d'accès n'est restaurée ici.
  case v_table
    when 'clients' then
      v_allowed := array[
        'civilite','prenoms','nom_complet','nom','date_naissance','lieu_naissance',
        'statut_marital','telephone','whatsapp','email','domicile','domicile_residence',
        'localite','nationalite','profession','nom_pere','nom_mere',
        'contact_urgence_nom','contact_urgence_telephone','telephone_indicatif',
        'telephone_local','whatsapp_indicatif','whatsapp_local','telephone_secondaire',
        'telephone_secondaire_indicatif','telephone_secondaire_local',
        'type_personne','denomination_sociale','nature_organisation_code',
        'forme_juridique_code','numero_enregistrement','nombre_membres',
        'responsable_legal_nom','responsable_legal_prenoms','responsable_legal_telephone'
      ];
    when 'leads' then
      v_allowed := array[
        'civilite','nom','prenoms','nom_complet','telephone','whatsapp','email',
        'region_residence','est_diaspora','pays_diaspora','dispose_terrain',
        'superficie_disponible_ha','superficie_a_valoriser_ha','superficie_souhaitee_ha',
        'delai_demarrage','date_contact_souhaitee','creneau_prefere','mode_contact_prefere',
        'commentaire','statut','source','prochaine_relance_at','campement_quartier',
        'type_lead','offre_code','formule_code','lieu_residence','localite',
        'telephone_secondaire','telephone_principal_whatsapp','telephone_secondaire_whatsapp',
        'telephone_secondaire_indicatif','telephone_secondaire_local','type_personne',
        'denomination_sociale','nature_organisation_code','forme_juridique_code',
        'numero_enregistrement','nombre_membres','responsable_legal_nom',
        'responsable_legal_prenoms','responsable_legal_telephone'
      ];
    when 'prospects' then
      v_allowed := array[
        'nom','prenoms','civilite','telephone','whatsapp','email','region_residence',
        'campement_quartier','type_lead','offre_code','formule_code','dispose_terrain',
        'superficie_disponible_ha','superficie_a_valoriser_ha','superficie_souhaitee_ha',
        'delai_demarrage','date_contact_souhaitee','creneau_prefere','mode_contact_prefere',
        'statut','source','commentaire','lieu_residence','localite','telephone_secondaire',
        'telephone_principal_whatsapp','telephone_secondaire_whatsapp',
        'telephone_secondaire_indicatif','telephone_secondaire_local','nom_complet',
        'type_personne','denomination_sociale','nature_organisation_code',
        'forme_juridique_code','numero_enregistrement','nombre_membres',
        'responsable_legal_nom','responsable_legal_prenoms','responsable_legal_telephone'
      ];
    when 'proprietaires_terres' then
      v_allowed := array[
        'civilite','nom','prenoms','nom_complet','date_naissance','lieu_naissance',
        'telephone','whatsapp','email','village','type_proprietaire','nom_pere',
        'nom_mere','denomination_sociale','numero_enregistrement','nombre_membres',
        'nom_representant','statut_foncier','reference_cadastrale','limites_nord',
        'limites_sud','limites_est','limites_ouest','servitudes','notes',
        'co_titulaire_nom','co_titulaire_lien','co_titulaire_telephone',
        'telephone_indicatif','telephone_local','whatsapp_indicatif','whatsapp_local',
        'lieu_residence','type_personne','nature_organisation_code',
        'forme_juridique_code','responsable_legal_nom','responsable_legal_prenoms',
        'responsable_legal_telephone'
      ];
    when 'parcelles' then
      v_allowed := array[
        'nom','village','localisation_gps_lat','localisation_gps_lng',
        'polygone_gps','statut','notes','code_parc','mode_surface','village_id'
      ];
    when 'plantations' then
      v_allowed := array[
        'nom','nom_plantation','densite_plants','date_plantation','date_activation',
        'variete','age_plants','statut','statut_global','derniere_visite',
        'prochaine_visite','notes','type_culture','densite_cible',
        'nombre_plants_prevus','nombre_plants_mis_en_terre','nombre_plants_remplaces',
        'taux_reussite','surface_reellement_plantee','village_nom','localite',
        'latitude','longitude','altitude'
      ];
    when 'interventions_techniques' then
      v_allowed := array[
        'type_intervention','date_intervention','observations','recommandations',
        'statut','nombre_plants_prevus','nombre_plants_realises',
        'nombre_plants_remplaces','densite_plants','contenu_client',
        'surface_reellement_plantee_ha'
      ];
    when 'rapports_visites_techniques' then
      v_allowed := array[
        'date_visite','type_visite','observations','recommandations','statut',
        'client_visible','constat','travaux_realises','etat_plantation',
        'prochaine_intervention','localisation_gps_lat','localisation_gps_lng',
        'contenu_client'
      ];
    when 'lots_hectares' then
      v_allowed := array[
        'reference','numero_h','statut','date_attribution','notes',
        'code_lot','part_type','type_morcellement'
      ];
    else
      raise exception 'La restauration n’est pas activée pour ce type de donnée.' using errcode='22023';
  end case;

  execute format('select to_jsonb(t) from public.%I t where t.id::text = $1 for update', v_table)
    into v_current using v_id;
  if v_current is null then
    raise exception 'L’élément concerné n’existe plus.' using errcode='P0002';
  end if;

  foreach v_key in array v_allowed loop
    if v_before ? v_key
       and v_after ? v_key
       and v_before->v_key is distinct from v_after->v_key then
      if v_current->v_key is distinct from v_after->v_key then
        raise exception 'Cet élément a été modifié depuis cette version. Actualisez l’historique avant de restaurer.' using errcode='40001';
      end if;
      v_fields := array_append(v_fields, v_key);
    end if;
  end loop;

  if cardinality(v_fields) = 0 then
    raise exception 'Aucun champ autorisé à restaurer dans cette version.' using errcode='22023';
  end if;

  select string_agg(
    format('%I = (jsonb_populate_record(NULL::public.%I, $1)).%I', f, v_table, f),
    ', '
  ) into v_set_clause
  from unnest(v_fields) as f;

  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name=v_table and column_name='updated_by'
  ) then
    v_set_clause := v_set_clause || ', updated_by = $2';
  end if;
  if exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name=v_table and column_name='updated_at'
  ) then
    v_set_clause := v_set_clause || ', updated_at = now()';
  end if;

  execute format('update public.%I set %s where id::text = $3', v_table, v_set_clause)
    using v_before, auth.uid(), v_id;

  execute format('select to_jsonb(t) from public.%I t where t.id::text = $1', v_table)
    into v_new_record using v_id;

  select coalesce(nullif(p.nom_complet,''), 'Utilisateur') into v_actor_label
  from public.profiles p where p.user_id = auth.uid() limit 1;
  v_actor_label := coalesce(v_actor_label, 'Utilisateur');

  insert into public.admin_audit_logs (
    acteur_user_id, acteur_libelle, action, entite, entite_id,
    ancienne_valeur, nouvelle_valeur, cible_libelle, details, source
  ) values (
    auth.uid(), v_actor_label, 'restore', v_table, v_id,
    v_current, v_new_record,
    coalesce(nullif(v_new_record->>'nom_complet',''), nullif(v_new_record->>'nom',''), nullif(v_new_record->>'reference',''), v_id),
    'Restauration d’une version antérieure',
    'app'
  );

  return jsonb_build_object(
    'success', true,
    'message', 'La version antérieure a été restaurée.',
    'entity', v_table,
    'record_id', v_id,
    'restored_fields', to_jsonb(v_fields)
  );
end;
$function$;

revoke execute on function public.sync_acquisition_changes_to_client() from public, anon, authenticated;
revoke execute on function public.sync_client_changes_to_acquisitions() from public, anon, authenticated;
revoke all on function public.activity_journal_recent(integer) from public, anon;
revoke all on function public.activity_journal_history(integer,integer) from public, anon;
revoke all on function public.activity_journal_history(integer,integer,text,text,text,date,date) from public, anon;
revoke all on function public.activity_journal_client_history(uuid,integer,integer,text,text) from public, anon;
revoke all on function public.activity_journal_restore(uuid) from public, anon;
grant execute on function public.activity_journal_recent(integer) to authenticated;
grant execute on function public.activity_journal_history(integer,integer) to authenticated;
grant execute on function public.activity_journal_history(integer,integer,text,text,text,date,date) to authenticated;
grant execute on function public.activity_journal_client_history(uuid,integer,integer,text,text) to authenticated;
grant execute on function public.activity_journal_restore(uuid) to authenticated;

notify pgrst, 'reload schema';

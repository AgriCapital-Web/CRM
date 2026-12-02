-- ARCHIVE HISTORIQUE CRM — sources récupérées depuis supabase_migrations.schema_migrations.
-- NE PAS EXÉCUTER : ces migrations ont déjà été enregistrées dans l'historique de production.

-- MIGRATION 20261022203149 | align_client_contract_document_permissions
-- The official client form allows client editors to upload/update the client's own contract.
-- Align these three RLS operations with the UI permission while keeping them scoped to the client.
drop policy if exists "CRM client editors insert client contract documents" on public.documents_acquisition;
create policy "CRM client editors insert client contract documents"
on public.documents_acquisition for insert to authenticated
with check (
  type_document = 'fiche_contrat'
  and client_id is not null
  and private.has_role_permission('clients.update')
  and private.can_access_client(auth.uid(), client_id)
);

drop policy if exists "CRM client editors read client contract documents" on public.documents_acquisition;
create policy "CRM client editors read client contract documents"
on public.documents_acquisition for select to authenticated
using (
  type_document = 'fiche_contrat'
  and client_id is not null
  and private.has_role_permission('clients.update')
  and private.can_access_client(auth.uid(), client_id)
);

drop policy if exists "CRM client editors update client contract documents" on public.documents_acquisition;
create policy "CRM client editors update client contract documents"
on public.documents_acquisition for update to authenticated
using (
  type_document = 'fiche_contrat'
  and client_id is not null
  and private.has_role_permission('clients.update')
  and private.can_access_client(auth.uid(), client_id)
)
with check (
  type_document = 'fiche_contrat'
  and client_id is not null
  and private.has_role_permission('clients.update')
  and private.can_access_client(auth.uid(), client_id)
);


-- MIGRATION 20261022205136 | daily_rate_from_selected_formula_monthly
-- All formula-driven daily rates derive from the configured monthly payment / 30.
-- Existing personalized and contractual snapshots are retained; this changes calculation rules only.
create or replace function public.trg_client_recompute()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_di numeric;
  v_total numeric;
  v_base_total numeric;
  v_duree int;
  v_taux numeric;
  v_mens numeric := 0;
  v_ha numeric;
  v_amount numeric;
  v_formula jsonb;
  v_offre public.offres%rowtype;
  v_use_shared boolean := false;
begin
  if coalesce(new.compte_actif, false) = true or new.offre_id is null then return new; end if;
  if tg_op = 'UPDATE'
     and new.offre_id is not distinct from old.offre_id
     and new.promotion_id is not distinct from old.promotion_id
     and new.total_hectares is not distinct from old.total_hectares
     and new.formule_code is not distinct from old.formule_code
     and new.mode_paiement is not distinct from old.mode_paiement then
    return new;
  end if;

  select * into v_offre from public.offres where id = new.offre_id;
  select item.value into v_formula
    from jsonb_array_elements(coalesce(v_offre.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = new.formule_code
   limit 1;

  if v_formula is null then
    raise exception 'Formule non configurée pour cette offre. Aucune tarification générique ne sera appliquée.'
      using errcode = '23514';
  end if;

  v_use_shared := coalesce((v_formula->>'utilise_tarif_commun')::boolean, false);
  v_ha := coalesce(new.total_hectares, 0);
  if v_ha <= 0 then return new; end if;
  new.mode_paiement := coalesce(new.mode_paiement, 'echeancier');

  v_di := coalesce(nullif(v_formula->>'montant_pi_par_ha', '')::numeric,
                   case when v_use_shared then coalesce(v_offre.montant_pi_par_ha, v_offre.paiement_signature_par_ha) end);
  v_base_total := coalesce(nullif(v_formula->>'montant_total_par_ha', '')::numeric,
                           nullif(v_formula->>'montant_cash_par_ha', '')::numeric,
                           case when v_use_shared then coalesce(v_offre.montant_total_par_ha, v_offre.montant_cash_par_ha) end);
  v_total := v_base_total;
  v_mens := coalesce(nullif(v_formula->>'mensualite_par_ha', '')::numeric,
                     case when v_use_shared then v_offre.mensualite_par_ha end);
  v_duree := coalesce(nullif(v_formula->>'duree_paiement_mois', '')::int,
                      case when v_use_shared then v_offre.duree_paiement_mois end);

  if new.mode_paiement = 'comptant' then
    v_di := coalesce(nullif(new.montant_total_contrat, 0) / v_ha, v_total);
    v_mens := 0;
    v_duree := 1;
  else
    if coalesce(new.montant_total_contrat, 0) > 0 then v_total := new.montant_total_contrat / v_ha; end if;
    if coalesce(new.paiement_initial_montant, 0) > 0 then v_di := new.paiement_initial_montant / v_ha; end if;
    if coalesce(new.mensualite_montant, 0) > 0 then v_mens := new.mensualite_montant / v_ha; end if;
  end if;

  if v_di is null or v_total is null or v_mens is null or v_duree is null or v_duree <= 0 then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', new.formule_code
      using errcode = '23514';
  end if;

  v_amount := v_di * v_ha;
  new.paiement_initial_montant := v_amount;
  new.montant_total_contrat := greatest(v_total, 0) * v_ha;
  new.mensualite_montant := greatest(v_mens, 0) * v_ha;
  new.jours_contrat_total := v_duree * 30;
  v_taux := case when v_ha > 0 then greatest(v_mens, 0) / 30 else 0 end;
  new.taux_journalier_ha := v_taux;
  new.montant_promo_applique := greatest(coalesce(v_base_total, 0) * v_ha - new.montant_total_contrat, 0);

  if v_amount <= 0 then
    update public.paiements
       set statut = 'annule', montant = 0, montant_paye = 0, montant_theorique = 0,
           cancelled_at = coalesce(cancelled_at, now()),
           notes = concat_ws(' — ', nullif(notes, ''), 'Paiement Initial annulé automatiquement : tarif à 0 F'),
           updated_at = now()
     where client_id = new.id and est_paiement_initial = true and statut = 'en_attente';
  else
    update public.paiements
       set montant = v_amount, montant_paye = 0, montant_theorique = v_amount, updated_at = now()
     where client_id = new.id and est_paiement_initial = true and statut = 'en_attente';
  end if;
  return new;
end
$function$;

create or replace function public.recalculer_parametres_financiers_client(_client_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  c record;
  o record;
  f jsonb;
  months integer;
  total numeric;
  initial numeric;
  monthly numeric;
  daily numeric;
  ha numeric;
  formula_total numeric;
  v_use_shared boolean := false;
begin
  select * into c from public.clients where id = _client_id;
  if not found then return; end if;
  select * into o from public.offres where id = c.offre_id;
  if o.id is null then return; end if;

  -- Personalized and legacy contract snapshots are authoritative; never recalculate them from offer defaults.
  if coalesce(c.paiement_personnalise, '{}'::jsonb) <> '{}'::jsonb
     or (coalesce(c.montant_total_contrat, 0) > 0
         and coalesce(c.paiement_initial_montant, 0) > 0
         and coalesce(c.formule_code, '') = '') then
    return;
  end if;

  ha := coalesce(c.total_hectares, 0);
  select item.value into f
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = c.formule_code limit 1;

  if f is null then
    if coalesce(c.montant_total_contrat, 0) > 0
       or coalesce(c.paiement_initial_montant, 0) > 0
       or coalesce(c.mensualite_montant, 0) > 0 then
      return;
    end if;
    raise exception 'Formule absente ou non configurée pour le client %. Aucun tarif générique ne sera utilisé.', _client_id
      using errcode = '23514';
  end if;
  if ha <= 0 then return; end if;

  v_use_shared := coalesce((f->>'utilise_tarif_commun')::boolean, false);
  months := coalesce(nullif(f->>'duree_paiement_mois', '')::integer,
                     case when v_use_shared then o.duree_paiement_mois end);
  formula_total := coalesce(nullif(f->>'montant_total_par_ha', '')::numeric,
                            nullif(f->>'montant_cash_par_ha', '')::numeric,
                            case when v_use_shared then coalesce(o.montant_total_par_ha, o.montant_cash_par_ha) end) * ha;
  if c.mode_paiement = 'comptant' then
    months := 1;
    total := coalesce(nullif(c.montant_total_contrat, 0), formula_total);
    initial := total;
    monthly := 0;
  else
    initial := coalesce(nullif(c.paiement_initial_montant, 0),
                        coalesce(nullif(f->>'montant_pi_par_ha', '')::numeric,
                                 case when v_use_shared then coalesce(o.montant_pi_par_ha, o.paiement_signature_par_ha) end) * ha);
    monthly := coalesce(nullif(c.mensualite_montant, 0),
                        coalesce(nullif(f->>'mensualite_par_ha', '')::numeric,
                                 case when v_use_shared then o.mensualite_par_ha end) * ha);
    total := case
      when coalesce(c.montant_promo_applique, 0) > 0 and coalesce(c.montant_total_contrat, 0) > 0 then c.montant_total_contrat
      else coalesce(nullif(c.montant_total_contrat, 0), formula_total)
    end;
  end if;

  if months is null or months <= 0 or total is null or initial is null or monthly is null then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', c.formule_code
      using errcode = '23514';
  end if;
  daily := case when ha > 0 then greatest(monthly, 0) / ha / 30 else 0 end;
  update public.clients
     set paiement_initial_montant = initial,
         mensualite_montant = monthly,
         montant_total_contrat = round(total, 2),
         taux_journalier_ha = round(daily, 6),
         jours_contrat_total = greatest(months, 1) * 30,
         updated_at = now()
   where id = _client_id;
end
$function$;

create or replace function public.recompute_contrat_totaux(_client_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  c record;
  o record;
  f jsonb;
  v_use_shared boolean := false;
  total numeric;
  pi numeric;
  days int;
  rate numeric;
  monthly numeric;
  ha numeric;
begin
  if auth.uid() is not null and not public.is_staff(auth.uid()) then
    raise exception 'Accès refusé';
  end if;
  select * into c from public.clients where id = _client_id;
  if not found or c.offre_id is null then return; end if;
  select * into o from public.offres where id = c.offre_id;
  ha := coalesce(c.total_hectares, 0);

  -- Existing contractual values, including negotiated prices, remain authoritative.
  if coalesce(c.paiement_personnalise, '{}'::jsonb) <> '{}'::jsonb
     or (coalesce(c.montant_total_contrat, 0) > 0 and coalesce(c.paiement_initial_montant, 0) > 0
         and coalesce(c.formule_code, '') = '') then
    return;
  end if;

  select item.value into f
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = c.formule_code limit 1;
  if f is null then
    if coalesce(c.montant_total_contrat, 0) > 0 or coalesce(c.paiement_initial_montant, 0) > 0 then return; end if;
    raise exception 'Formule absente ou non configurée. Aucun tarif générique ne sera utilisé.'
      using errcode = '23514';
  end if;
  if ha <= 0 then return; end if;

  v_use_shared := coalesce((f->>'utilise_tarif_commun')::boolean, false);
  days := coalesce(nullif(f->>'duree_paiement_mois', '')::int,
                   case when v_use_shared then o.duree_paiement_mois end) * 30;
  if c.mode_paiement = 'comptant' then
    total := coalesce(nullif(c.montant_total_contrat, 0),
      coalesce(nullif(f->>'montant_cash_par_ha', '')::numeric, nullif(f->>'montant_total_par_ha', '')::numeric,
               case when v_use_shared then coalesce(o.montant_cash_par_ha, o.montant_total_par_ha) end) * ha);
    pi := total;
    monthly := 0;
    days := 30;
  else
    pi := coalesce(nullif(c.paiement_initial_montant, 0),
                   coalesce(nullif(f->>'montant_pi_par_ha', '')::numeric,
                            case when v_use_shared then coalesce(o.montant_pi_par_ha, o.paiement_signature_par_ha) end) * ha);
    monthly := coalesce(nullif(c.mensualite_montant, 0),
                        coalesce(nullif(f->>'mensualite_par_ha', '')::numeric,
                                 case when v_use_shared then o.mensualite_par_ha end) * ha);
    total := case when coalesce(c.montant_promo_applique, 0) > 0 and coalesce(c.montant_total_contrat, 0) > 0
      then c.montant_total_contrat
      else coalesce(nullif(f->>'montant_total_par_ha', '')::numeric, nullif(f->>'montant_cash_par_ha', '')::numeric,
                    case when v_use_shared then coalesce(o.montant_total_par_ha, o.montant_cash_par_ha) end) * ha end;
  end if;

  if total is null or pi is null or monthly is null or days is null or days <= 0 then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', c.formule_code
      using errcode = '23514';
  end if;
  rate := case when ha > 0 then greatest(monthly, 0) / ha / 30 else 0 end;
  update public.clients
     set montant_total_contrat = total, mensualite_montant = monthly,
         jours_contrat_total = days, taux_journalier_ha = rate,
         paiement_initial_montant = pi, updated_at = now()
   where id = _client_id;
end
$function$;

create or replace function public.portal_client_daily_rate(_client_id uuid, _at_date date default current_date)
returns numeric
language plpgsql
stable
security definer
set search_path = public
as $function$
declare
  c public.clients%rowtype;
  o public.offres%rowtype;
  formula jsonb;
  custom jsonb;
  monthly jsonb;
  monthly_per_ha numeric := 0;
  use_shared boolean := false;
begin
  if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or not private.can_access_client(auth.uid(), _client_id)) then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;

  select * into c from public.clients where id = _client_id;
  if not found then return 0; end if;

  custom := coalesce(c.paiement_personnalise, '{}'::jsonb);
  if custom ? 'mensualite' then
    monthly := coalesce(custom->'mensualite', '{}'::jsonb);
    if not coalesce((monthly->>'active')::boolean, false) then return 0; end if;
    if coalesce((monthly->>'montant')::numeric, 0) <= 0 then return 0; end if;
    if nullif(monthly->>'date_debut','') is not null and _at_date < (monthly->>'date_debut')::date then return 0; end if;
    if nullif(monthly->>'date_debut','') is null
       and c.contrat_debut_at is not null
       and _at_date < (c.contrat_debut_at + (greatest(0,coalesce((monthly->>'decalage_mois')::integer,0)) || ' months')::interval)::date then
      return 0;
    end if;
    return greatest((monthly->>'montant')::numeric / coalesce(nullif(c.total_hectares,0),1) / 30, 0);
  end if;

  -- The saved contractual monthly amount is authoritative for existing clients.
  if coalesce(c.mensualite_montant,0) > 0 then
    return greatest(c.mensualite_montant / coalesce(nullif(c.total_hectares,0),1) / 30, 0);
  end if;

  select * into o from public.offres where id = c.offre_id;
  if not found then return greatest(coalesce(c.taux_journalier_ha,0),0); end if;

  if jsonb_typeof(o.formules_configuration) = 'array' then
    select value into formula from jsonb_array_elements(o.formules_configuration)
      where value->>'code' = c.formule_code limit 1;
  end if;
  if formula is null then
    -- Preserve only a stored historical daily-rate snapshot; never use offer defaults.
    return greatest(coalesce(c.taux_journalier_ha,0),0);
  end if;

  use_shared := coalesce((formula->>'utilise_tarif_commun')::boolean,false);
  monthly_per_ha := coalesce(
    nullif(formula->>'mensualite_par_ha','')::numeric,
    case when use_shared then o.mensualite_par_ha end,
    0
  );
  return greatest(monthly_per_ha / 30, 0);
end
$function$;


-- MIGRATION 20261022205339 | landowner_validation_workflow
-- Preserve the status of existing landowners, but submit all new registrations for validation.
alter table public.proprietaires_terres
  add column if not exists validation_statut text not null default 'valide',
  add column if not exists validated_by uuid references auth.users(id) on delete set null,
  add column if not exists validated_at timestamptz,
  add column if not exists validation_notes text;

alter table public.proprietaires_terres
  alter column validation_statut set default 'a_valider';

alter table public.proprietaires_terres
  drop constraint if exists proprietaires_terres_validation_statut_check;
alter table public.proprietaires_terres
  add constraint proprietaires_terres_validation_statut_check
  check (validation_statut in ('a_valider','valide','refuse'));

insert into public.app_permissions (code,module,action,libelle,description,actif)
values ('proprietaires.validate','proprietaires','validate','Valider les dossiers fonciers','Valider ou refuser les dossiers de propriétaires fonciers soumis par les équipes terrain.',true)
on conflict (code) do update set module=excluded.module, action=excluded.action, libelle=excluded.libelle, description=excluded.description, actif=true;

insert into public.role_permissions (role_code,permission_code)
select roles.role_code,'proprietaires.validate'
from (values ('pdg'),('service_client'),('chef_equipe_service_client')) as roles(role_code)
on conflict do nothing;

-- Keep the validation fields protected even for users who can edit owner contact details.
create or replace function public.guard_landowner_validation_fields()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
begin
  if tg_op = 'INSERT' then
    if new.validation_statut is null then new.validation_statut := 'a_valider'; end if;
    if new.validation_statut not in ('a_valider','valide','refuse') then
      raise exception 'Statut de validation foncière invalide.' using errcode='23514';
    end if;
    if new.validation_statut <> 'a_valider'
       and current_setting('request.jwt.claim.role',true) is distinct from 'service_role'
       and not private.has_role_permission('proprietaires.validate') then
      raise exception 'Seuls les validateurs autorisés peuvent valider un nouveau dossier foncier.' using errcode='42501';
    end if;
    if new.validation_statut = 'valide' then
      new.validated_by := auth.uid();
      new.validated_at := coalesce(new.validated_at,now());
    end if;
    return new;
  end if;

  if new.validation_statut is distinct from old.validation_statut then
    if current_setting('request.jwt.claim.role',true) is distinct from 'service_role'
       and not private.has_role_permission('proprietaires.validate') then
      raise exception 'Vous ne disposez pas du droit de validation foncière.' using errcode='42501';
    end if;
    if new.validation_statut not in ('a_valider','valide','refuse') then
      raise exception 'Statut de validation foncière invalide.' using errcode='23514';
    end if;
    if new.validation_statut in ('valide','refuse') then
      new.validated_by := auth.uid();
      new.validated_at := now();
    else
      new.validated_by := null;
      new.validated_at := null;
    end if;
  elsif new.validated_by is distinct from old.validated_by
     or new.validated_at is distinct from old.validated_at then
    if current_setting('request.jwt.claim.role',true) is distinct from 'service_role' then
      raise exception 'Les métadonnées de validation sont gérées automatiquement.' using errcode='42501';
    end if;
  end if;
  return new;
end
$function$;

drop trigger if exists trg_guard_landowner_validation_fields on public.proprietaires_terres;
create trigger trg_guard_landowner_validation_fields
before insert or update of validation_statut,validated_by,validated_at
on public.proprietaires_terres
for each row execute function public.guard_landowner_validation_fields();

revoke all on function public.guard_landowner_validation_fields() from public,anon,authenticated;
grant execute on function public.guard_landowner_validation_fields() to service_role;


-- MIGRATION 20261022205409 | validate_landowner_rpc
create or replace function public.validate_proprietaire_foncier(
  _proprietaire_id uuid,
  _decision text,
  _notes text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_owner public.proprietaires_terres%rowtype;
  v_parcelles integer := 0;
  v_conventions integer := 0;
begin
  if auth.uid() is null or not private.has_role_permission('proprietaires.validate') then
    raise exception 'Accès refusé : le rôle ne permet pas de valider un dossier foncier.' using errcode='42501';
  end if;
  if _decision not in ('valide','refuse') then
    raise exception 'Décision de validation invalide.' using errcode='22023';
  end if;

  select * into v_owner from public.proprietaires_terres
   where id = _proprietaire_id for update;
  if not found then raise exception 'Propriétaire foncier introuvable.' using errcode='P0002'; end if;
  if v_owner.validation_statut <> 'a_valider' then
    raise exception 'Ce dossier foncier a déjà été traité.' using errcode='23514';
  end if;

  update public.proprietaires_terres
     set validation_statut = _decision,
         validation_notes = nullif(btrim(coalesce(_notes,'')),''),
         updated_by = auth.uid(),
         updated_at = now()
   where id = _proprietaire_id;

  if _decision = 'valide' then
    update public.parcelles
       set statut = 'validee', updated_at = now()
     where proprietaire_id = _proprietaire_id and statut = 'a_valider';
    get diagnostics v_parcelles = row_count;

    update public.conventions_foncieres
       set statut = 'active', updated_at = now()
     where proprietaire_id = _proprietaire_id and statut = 'a_valider';
    get diagnostics v_conventions = row_count;
  else
    update public.parcelles
       set statut = 'refusee', updated_at = now()
     where proprietaire_id = _proprietaire_id and statut = 'a_valider';
    get diagnostics v_parcelles = row_count;

    update public.conventions_foncieres
       set statut = 'refusee', updated_at = now()
     where proprietaire_id = _proprietaire_id and statut = 'a_valider';
    get diagnostics v_conventions = row_count;
  end if;

  return jsonb_build_object(
    'proprietaire_id',_proprietaire_id,
    'validation_statut',_decision,
    'parcelles_traitees',v_parcelles,
    'conventions_traitees',v_conventions
  );
end
$function$;

revoke all on function public.validate_proprietaire_foncier(uuid,text,text) from public, anon;
grant execute on function public.validate_proprietaire_foncier(uuid,text,text) to authenticated;


-- MIGRATION 20261022205754 | unique_primary_role_per_user
create unique index if not exists user_roles_single_primary_per_user
on public.user_roles (user_id)
where is_primary is true;


-- MIGRATION 20261022210613 | preserve_client_contract_snapshots
-- Preserve all existing client pricing snapshots, including negotiated contracts with a configured formula code.
create or replace function public.recalculer_parametres_financiers_client(_client_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $function$
declare
  c record;
  o record;
  f jsonb;
  months integer;
  total numeric;
  initial numeric;
  monthly numeric;
  daily numeric;
  ha numeric;
  formula_total numeric;
  v_use_shared boolean := false;
begin
  select * into c from public.clients where id = _client_id;
  if not found then return; end if;
  select * into o from public.offres where id = c.offre_id;
  if o.id is null then return; end if;

  -- Personalized and legacy contract snapshots are authoritative; never recalculate them from offer defaults.
  -- Existing contractual snapshots and negotiated amounts are authoritative.
  -- Formula recalculation is performed by the BEFORE trigger only when the offer/formula is explicitly changed.
  if coalesce(c.paiement_personnalise, '{}'::jsonb) <> '{}'::jsonb
     or coalesce(c.montant_total_contrat, 0) > 0
     or coalesce(c.paiement_initial_montant, 0) > 0
     or coalesce(c.mensualite_montant, 0) > 0 then
    return;
  end if;

  ha := coalesce(c.total_hectares, 0);
  select item.value into f
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = c.formule_code limit 1;

  if f is null then
    if coalesce(c.montant_total_contrat, 0) > 0
       or coalesce(c.paiement_initial_montant, 0) > 0
       or coalesce(c.mensualite_montant, 0) > 0 then
      return;
    end if;
    raise exception 'Formule absente ou non configurée pour le client %. Aucun tarif générique ne sera utilisé.', _client_id
      using errcode = '23514';
  end if;
  if ha <= 0 then return; end if;

  v_use_shared := coalesce((f->>'utilise_tarif_commun')::boolean, false);
  months := coalesce(nullif(f->>'duree_paiement_mois', '')::integer,
                     case when v_use_shared then o.duree_paiement_mois end);
  formula_total := coalesce(nullif(f->>'montant_total_par_ha', '')::numeric,
                            nullif(f->>'montant_cash_par_ha', '')::numeric,
                            case when v_use_shared then coalesce(o.montant_total_par_ha, o.montant_cash_par_ha) end) * ha;
  if c.mode_paiement = 'comptant' then
    months := 1;
    total := coalesce(nullif(c.montant_total_contrat, 0), formula_total);
    initial := total;
    monthly := 0;
  else
    initial := coalesce(nullif(c.paiement_initial_montant, 0),
                        coalesce(nullif(f->>'montant_pi_par_ha', '')::numeric,
                                 case when v_use_shared then coalesce(o.montant_pi_par_ha, o.paiement_signature_par_ha) end) * ha);
    monthly := coalesce(nullif(c.mensualite_montant, 0),
                        coalesce(nullif(f->>'mensualite_par_ha', '')::numeric,
                                 case when v_use_shared then o.mensualite_par_ha end) * ha);
    total := case
      when coalesce(c.montant_promo_applique, 0) > 0 and coalesce(c.montant_total_contrat, 0) > 0 then c.montant_total_contrat
      else coalesce(nullif(c.montant_total_contrat, 0), formula_total)
    end;
  end if;

  if months is null or months <= 0 or total is null or initial is null or monthly is null then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', c.formule_code
      using errcode = '23514';
  end if;
  daily := case when ha > 0 and total > 0 then total / (greatest(months, 1) * 30 * ha) else 0 end;
  update public.clients
     set paiement_initial_montant = initial,
         mensualite_montant = monthly,
         montant_total_contrat = round(total, 2),
         taux_journalier_ha = round(daily, 6),
         jours_contrat_total = greatest(months, 1) * 30,
         updated_at = now()
   where id = _client_id;
end
$function$;

create or replace function public.recompute_contrat_totaux(_client_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  c record;
  o record;
  f jsonb;
  v_use_shared boolean := false;
  total numeric;
  pi numeric;
  days int;
  rate numeric;
  monthly numeric;
  ha numeric;
begin
  if auth.uid() is not null and not public.is_staff(auth.uid()) then
    raise exception 'Accès refusé';
  end if;
  select * into c from public.clients where id = _client_id;
  if not found or c.offre_id is null then return; end if;
  select * into o from public.offres where id = c.offre_id;
  ha := coalesce(c.total_hectares, 0);

  -- Existing contractual values, including negotiated prices, remain authoritative.
  -- Never replace an existing client contract snapshot with current offer pricing.
  if coalesce(c.paiement_personnalise, '{}'::jsonb) <> '{}'::jsonb
     or coalesce(c.montant_total_contrat, 0) > 0
     or coalesce(c.paiement_initial_montant, 0) > 0
     or coalesce(c.mensualite_montant, 0) > 0 then
    return;
  end if;

  select item.value into f
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) item(value)
   where item.value->>'code' = c.formule_code limit 1;
  if f is null then
    if coalesce(c.montant_total_contrat, 0) > 0 or coalesce(c.paiement_initial_montant, 0) > 0 then return; end if;
    raise exception 'Formule absente ou non configurée. Aucun tarif générique ne sera utilisé.'
      using errcode = '23514';
  end if;
  if ha <= 0 then return; end if;

  v_use_shared := coalesce((f->>'utilise_tarif_commun')::boolean, false);
  days := coalesce(nullif(f->>'duree_paiement_mois', '')::int,
                   case when v_use_shared then o.duree_paiement_mois end) * 30;
  if c.mode_paiement = 'comptant' then
    total := coalesce(nullif(c.montant_total_contrat, 0),
      coalesce(nullif(f->>'montant_cash_par_ha', '')::numeric, nullif(f->>'montant_total_par_ha', '')::numeric,
               case when v_use_shared then coalesce(o.montant_cash_par_ha, o.montant_total_par_ha) end) * ha);
    pi := total;
    monthly := 0;
    days := 30;
  else
    pi := coalesce(nullif(c.paiement_initial_montant, 0),
                   coalesce(nullif(f->>'montant_pi_par_ha', '')::numeric,
                            case when v_use_shared then coalesce(o.montant_pi_par_ha, o.paiement_signature_par_ha) end) * ha);
    monthly := coalesce(nullif(c.mensualite_montant, 0),
                        coalesce(nullif(f->>'mensualite_par_ha', '')::numeric,
                                 case when v_use_shared then o.mensualite_par_ha end) * ha);
    total := case when coalesce(c.montant_promo_applique, 0) > 0 and coalesce(c.montant_total_contrat, 0) > 0
      then c.montant_total_contrat
      else coalesce(nullif(f->>'montant_total_par_ha', '')::numeric, nullif(f->>'montant_cash_par_ha', '')::numeric,
                    case when v_use_shared then coalesce(o.montant_total_par_ha, o.montant_cash_par_ha) end) * ha end;
  end if;

  if total is null or pi is null or monthly is null or days is null or days <= 0 then
    raise exception 'Les paramètres financiers de la formule % sont incomplets.', c.formule_code
      using errcode = '23514';
  end if;
  rate := case when ha > 0 then total / days / ha else 0 end;
  update public.clients
     set montant_total_contrat = total, mensualite_montant = monthly,
         jours_contrat_total = days, taux_journalier_ha = rate,
         paiement_initial_montant = pi, updated_at = now()
   where id = _client_id;
end
$function$;


-- MIGRATION 20261022210841 | scope_client_identity_storage
-- Resolve staff access to client identity/profile objects by client ownership and permission.
create or replace function private.crm_client_storage_scope_ok(
  _uid uuid,
  _path text,
  _permission text
)
returns boolean
language plpgsql
stable
security definer
set search_path = public, private
as $function$
declare
  parts text[];
  v_client_id uuid;
begin
  if _uid is null then return false; end if;
  if private.is_global_admin(_uid) then return true; end if;
  if not private.has_role_permission(_permission) then return false; end if;

  parts := storage.foldername(_path);
  if coalesce(parts[2], '') = 'clients' and coalesce(parts[3], '') <> '' then
    begin
      v_client_id := parts[3]::uuid;
    exception when others then
      v_client_id := null;
    end;
  end if;

  if v_client_id is null then
    select c.id into v_client_id
      from public.clients c
     where _path = any(array[
       c.fichier_piece_url, c.fichier_piece_recto_url, c.fichier_piece_verso_url, c.photo_profil_url
     ])
     limit 1;
  end if;

  if v_client_id is null then
    select r.client_id into v_client_id
      from public.client_cotitulaires_mandataires r
     where _path = any(array[r.piece_recto_url, r.piece_verso_url, r.procuration_url, r.photo_profil_url])
     limit 1;
  end if;

  return v_client_id is not null and private.can_access_client(_uid, v_client_id);
end
$function$;

revoke all on function private.crm_client_storage_scope_ok(uuid,text,text) from public,anon;
grant execute on function private.crm_client_storage_scope_ok(uuid,text,text) to authenticated,service_role;

-- Client identity documents: exclude client folders from personal-ID policies.
drop policy if exists "Users read own id documents" on storage.objects;
create policy "Users read own id documents" on storage.objects for select to authenticated
using (bucket_id='pieces-identite'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and coalesce((storage.foldername(name))[2],'') <> 'clients');

drop policy if exists "Users update own id documents" on storage.objects;
create policy "Users update own id documents" on storage.objects for update to authenticated
using (bucket_id='pieces-identite'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and coalesce((storage.foldername(name))[2],'') <> 'clients')
with check (bucket_id='pieces-identite'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and coalesce((storage.foldername(name))[2],'') <> 'clients');

drop policy if exists "Users upload own id documents" on storage.objects;
create policy "Users upload own id documents" on storage.objects for insert to authenticated
with check (bucket_id='pieces-identite'
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and coalesce((storage.foldername(name))[2],'') <> 'clients');

-- General staff business-file policies no longer grant unrestricted access to identity files.
drop policy if exists "Staff read business files excluding profile photos" on storage.objects;
create policy "Staff read business files excluding profile photos" on storage.objects for select to authenticated
using (bucket_id=any(array['documents','documents-fonciers','photos-plantations','preuves-paiement'])
  and private.is_staff((select auth.uid())));

drop policy if exists "Staff upload business files excluding profile photos" on storage.objects;
create policy "Staff upload business files excluding profile photos" on storage.objects for insert to authenticated
with check (bucket_id=any(array['documents','documents-fonciers','photos-plantations','preuves-paiement'])
  and private.is_staff((select auth.uid())));

drop policy if exists "Staff update business files excluding profile photos" on storage.objects;
create policy "Staff update business files excluding profile photos" on storage.objects for update to authenticated
using (bucket_id=any(array['documents','documents-fonciers','photos-plantations','preuves-paiement'])
  and private.is_staff((select auth.uid())))
with check (bucket_id=any(array['documents','documents-fonciers','photos-plantations','preuves-paiement'])
  and private.is_staff((select auth.uid())));

drop policy if exists "Staff delete business files excluding profile photos" on storage.objects;
create policy "Staff delete business files excluding profile photos" on storage.objects for delete to authenticated
using (bucket_id=any(array['documents','documents-fonciers','photos-plantations','preuves-paiement'])
  and private.is_staff((select auth.uid())));

drop policy if exists "Staff read private identity docs" on storage.objects;
create policy "Staff read private identity docs" on storage.objects for select to authenticated
using (bucket_id='pieces-identite'
  and private.crm_client_storage_scope_ok(auth.uid(),name,'clients.view'));

drop policy if exists "Staff upload private identity docs" on storage.objects;
create policy "Staff upload private identity docs" on storage.objects for insert to authenticated
with check (bucket_id='pieces-identite'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.create')
       or private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')));

drop policy if exists "Staff update private identity docs" on storage.objects;
create policy "Staff update private identity docs" on storage.objects for update to authenticated
using (bucket_id='pieces-identite'
  and private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update'))
with check (bucket_id='pieces-identite'
  and private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update'));

drop policy if exists "Staff delete private identity docs" on storage.objects;
create policy "Staff delete private identity docs" on storage.objects for delete to authenticated
using (bucket_id='pieces-identite'
  and private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update'));

-- Profile-photo policies continue to work for personal profile images, but not client subfolders.
drop policy if exists "CRM users read profile photos" on storage.objects;
create policy "CRM users read profile photos" on storage.objects for select to authenticated
using (bucket_id='photos-profils'
  and coalesce((storage.foldername(name))[2],'') <> 'clients'
  and ((storage.foldername(name))[1]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))));

drop policy if exists "CRM users upload profile photos" on storage.objects;
create policy "CRM users upload profile photos" on storage.objects for insert to authenticated
with check (bucket_id='photos-profils'
  and coalesce((storage.foldername(name))[2],'') <> 'clients'
  and ((storage.foldername(name))[1]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))));

drop policy if exists "CRM users update profile photos" on storage.objects;
create policy "CRM users update profile photos" on storage.objects for update to authenticated
using (bucket_id='photos-profils'
  and coalesce((storage.foldername(name))[2],'') <> 'clients'
  and ((storage.foldername(name))[1]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))))
with check (bucket_id='photos-profils'
  and coalesce((storage.foldername(name))[2],'') <> 'clients'
  and ((storage.foldername(name))[1]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))));

drop policy if exists "CRM users delete profile photos" on storage.objects;
create policy "CRM users delete profile photos" on storage.objects for delete to authenticated
using (bucket_id='photos-profils'
  and coalesce((storage.foldername(name))[2],'') <> 'clients'
  and ((storage.foldername(name))[1]=(select auth.uid())::text or private.can_manage_user_profiles((select auth.uid()))));

-- Staff may upload/read/update/delete client profile photos only within clients they can access.
drop policy if exists "Staff read client profile photos" on storage.objects;
create policy "Staff read client profile photos" on storage.objects for select to authenticated
using (bucket_id='photos-profils' and private.crm_client_storage_scope_ok(auth.uid(),name,'clients.view'));

drop policy if exists "Staff upload client profile photos" on storage.objects;
create policy "Staff upload client profile photos" on storage.objects for insert to authenticated
with check (bucket_id='photos-profils'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.create')
       or private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')));

drop policy if exists "Staff update client profile photos" on storage.objects;
create policy "Staff update client profile photos" on storage.objects for update to authenticated
using (bucket_id='photos-profils' and private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update'))
with check (bucket_id='photos-profils' and private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update'));

drop policy if exists "Staff delete client profile photos" on storage.objects;
create policy "Staff delete client profile photos" on storage.objects for delete to authenticated
using (bucket_id='photos-profils' and private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update'));


-- MIGRATION 20261022211003 | scope_landowner_storage
create or replace function private.crm_owner_storage_scope_ok(
  _uid uuid,
  _path text,
  _permission text
)
returns boolean
language plpgsql
stable
security definer
set search_path = public, private
as $function$
declare
  parts text[];
  v_owner_id uuid;
  v_owner public.proprietaires_terres%rowtype;
  v_profile_region uuid;
begin
  if _uid is null then return false; end if;
  if private.is_global_admin(_uid) then return true; end if;
  if not private.has_role_permission(_permission) then return false; end if;

  parts := storage.foldername(_path);
  if coalesce(parts[1],'')='proprietaires' and coalesce(parts[2],'')<>'' then
    begin v_owner_id := parts[2]::uuid; exception when others then v_owner_id := null; end;
  elsif coalesce(parts[1],'')='conventions' and coalesce(parts[2],'')=_uid::text
        and _permission in ('proprietaires.create','documents.upload') then
    select p.id into v_owner_id from public.proprietaires_terres p
      where _path = any(array[p.photo_profil_url,p.fichier_piece_recto_url,p.fichier_piece_verso_url])
      limit 1;
    if v_owner_id is null then
      select d.proprietaire_id into v_owner_id from public.documents_convention d where d.fichier_url=_path limit 1;
    end if;
    if v_owner_id is null then return true; end if;
  end if;

  if v_owner_id is null then
    select p.id into v_owner_id
      from public.proprietaires_terres p
     where _path = any(array[p.photo_profil_url,p.fichier_piece_recto_url,p.fichier_piece_verso_url])
     limit 1;
  end if;
  if v_owner_id is null then
    select d.proprietaire_id into v_owner_id
      from public.documents_convention d
     where d.fichier_url=_path and d.proprietaire_id is not null
     limit 1;
  end if;

  if v_owner_id is null then
    -- During initial registration, temporary upload folders are owned by the registering user.
    if coalesce(parts[1],'')='proprietaires' and coalesce(parts[2],'')=_uid::text
       and _permission in ('proprietaires.create','documents.upload') then
      return true;
    end if;
    return false;
  end if;

  select * into v_owner from public.proprietaires_terres where id=v_owner_id;
  if not found then return false; end if;

  if private.has_role(_uid,'mobilisateur_foncier') then
    return v_owner.created_by=_uid;
  end if;
  if private.has_role(_uid,'superviseur_mobilisation_fonciere') then
    select p.region_id into v_profile_region from public.profiles p where p.user_id=_uid limit 1;
    return v_profile_region is not null and v_profile_region=v_owner.region_id;
  end if;
  -- Other roles must still have the requested permission, checked above.
  return true;
end
$function$;

revoke all on function private.crm_owner_storage_scope_ok(uuid,text,text) from public,anon;
grant execute on function private.crm_owner_storage_scope_ok(uuid,text,text) to authenticated,service_role;

-- Owner identity documents are governed by owner permissions and owner scope.
drop policy if exists "Staff read private identity docs" on storage.objects;
create policy "Staff read private identity docs" on storage.objects for select to authenticated
using (bucket_id='pieces-identite'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.view')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.view')));

drop policy if exists "Staff upload private identity docs" on storage.objects;
create policy "Staff upload private identity docs" on storage.objects for insert to authenticated
with check (bucket_id='pieces-identite'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.create')
       or private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.create')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.update')));

drop policy if exists "Staff update private identity docs" on storage.objects;
create policy "Staff update private identity docs" on storage.objects for update to authenticated
using (bucket_id='pieces-identite'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.update')))
with check (bucket_id='pieces-identite'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.update')));

drop policy if exists "Staff delete private identity docs" on storage.objects;
create policy "Staff delete private identity docs" on storage.objects for delete to authenticated
using (bucket_id='pieces-identite'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.update')));

-- Owner profile photos are similarly scoped; personal profile paths remain governed by personal-profile policies.
drop policy if exists "Staff read client profile photos" on storage.objects;
create policy "Staff read client profile photos" on storage.objects for select to authenticated
using (bucket_id='photos-profils'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.view')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.view')));

drop policy if exists "Staff upload client profile photos" on storage.objects;
create policy "Staff upload client profile photos" on storage.objects for insert to authenticated
with check (bucket_id='photos-profils'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.create')
       or private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.create')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.update')));

drop policy if exists "Staff update client profile photos" on storage.objects;
create policy "Staff update client profile photos" on storage.objects for update to authenticated
using (bucket_id='photos-profils'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.update')))
with check (bucket_id='photos-profils'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.update')));

drop policy if exists "Staff delete client profile photos" on storage.objects;
create policy "Staff delete client profile photos" on storage.objects for delete to authenticated
using (bucket_id='photos-profils'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.update')));

-- Landowner/convention documents must not be globally readable or writable by every staff role.
drop policy if exists "Staff read business files excluding profile photos" on storage.objects;
create policy "Staff read business files excluding profile photos" on storage.objects for select to authenticated
using (bucket_id=any(array['documents','photos-plantations','preuves-paiement'])
  and private.is_staff((select auth.uid())));

drop policy if exists "Staff upload business files excluding profile photos" on storage.objects;
create policy "Staff upload business files excluding profile photos" on storage.objects for insert to authenticated
with check (bucket_id=any(array['documents','photos-plantations','preuves-paiement'])
  and private.is_staff((select auth.uid())));

drop policy if exists "Staff update business files excluding profile photos" on storage.objects;
create policy "Staff update business files excluding profile photos" on storage.objects for update to authenticated
using (bucket_id=any(array['documents','photos-plantations','preuves-paiement'])
  and private.is_staff((select auth.uid())))
with check (bucket_id=any(array['documents','photos-plantations','preuves-paiement'])
  and private.is_staff((select auth.uid())));

drop policy if exists "Staff delete business files excluding profile photos" on storage.objects;
create policy "Staff delete business files excluding profile photos" on storage.objects for delete to authenticated
using (bucket_id=any(array['documents','photos-plantations','preuves-paiement'])
  and private.is_staff((select auth.uid())));

drop policy if exists "Staff read owner and convention files" on storage.objects;
create policy "Staff read owner and convention files" on storage.objects for select to authenticated
using (bucket_id='documents-fonciers'
  and (private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.view')
       or private.crm_client_storage_scope_ok(auth.uid(),name,'clients.view')));

drop policy if exists "Staff upload owner and convention files" on storage.objects;
create policy "Staff upload owner and convention files" on storage.objects for insert to authenticated
with check (bucket_id='documents-fonciers'
  and (private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.create')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.update')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'documents.upload')
       or private.crm_client_storage_scope_ok(auth.uid(),name,'clients.create')
       or private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')));

drop policy if exists "Staff update owner and convention files" on storage.objects;
create policy "Staff update owner and convention files" on storage.objects for update to authenticated
using (bucket_id='documents-fonciers'
  and (private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.update')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'documents.upload')
       or private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')))
with check (bucket_id='documents-fonciers'
  and (private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.update')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'documents.upload')
       or private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')));

drop policy if exists "Staff delete owner and convention files" on storage.objects;
create policy "Staff delete owner and convention files" on storage.objects for delete to authenticated
using (bucket_id='documents-fonciers'
  and (private.crm_owner_storage_scope_ok(auth.uid(),name,'proprietaires.update')
       or private.crm_owner_storage_scope_ok(auth.uid(),name,'documents.upload')
       or private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')));


-- MIGRATION 20261022211037 | allow_temporary_owner_upload_paths
create or replace function private.crm_owner_storage_scope_ok(
  _uid uuid,
  _path text,
  _permission text
)
returns boolean
language plpgsql
stable
security definer
set search_path = public, private
as $function$
declare
  parts text[];
  v_owner_id uuid;
  v_owner public.proprietaires_terres%rowtype;
  v_profile_region uuid;
begin
  if _uid is null then return false; end if;
  if private.is_global_admin(_uid) then return true; end if;
  if not private.has_role_permission(_permission) then return false; end if;

  parts := storage.foldername(_path);
  if coalesce(parts[1],'')='proprietaires'
     and coalesce(parts[2],'')=_uid::text
     and _permission in ('proprietaires.create','documents.upload')
     and not exists (select 1 from public.proprietaires_terres p where p.id=_uid) then
    return true;
  end if;
  if coalesce(parts[1],'')='proprietaires' and coalesce(parts[2],'')<>'' then
    begin v_owner_id := parts[2]::uuid; exception when others then v_owner_id := null; end;
  elsif coalesce(parts[1],'')='conventions' and coalesce(parts[2],'')=_uid::text
        and _permission in ('proprietaires.create','documents.upload') then
    select p.id into v_owner_id from public.proprietaires_terres p
      where _path = any(array[p.photo_profil_url,p.fichier_piece_recto_url,p.fichier_piece_verso_url])
      limit 1;
    if v_owner_id is null then
      select d.proprietaire_id into v_owner_id from public.documents_convention d where d.fichier_url=_path limit 1;
    end if;
    if v_owner_id is null then return true; end if;
  end if;

  if v_owner_id is null then
    select p.id into v_owner_id
      from public.proprietaires_terres p
     where _path = any(array[p.photo_profil_url,p.fichier_piece_recto_url,p.fichier_piece_verso_url])
     limit 1;
  end if;
  if v_owner_id is null then
    select d.proprietaire_id into v_owner_id
      from public.documents_convention d
     where d.fichier_url=_path and d.proprietaire_id is not null
     limit 1;
  end if;

  if v_owner_id is null then
    -- During initial registration, temporary upload folders are owned by the registering user.
    if coalesce(parts[1],'')='proprietaires' and coalesce(parts[2],'')=_uid::text
       and _permission in ('proprietaires.create','documents.upload') then
      return true;
    end if;
    return false;
  end if;

  select * into v_owner from public.proprietaires_terres where id=v_owner_id;
  if not found then return false; end if;

  if private.has_role(_uid,'mobilisateur_foncier') then
    return v_owner.created_by=_uid;
  end if;
  if private.has_role(_uid,'superviseur_mobilisation_fonciere') then
    select p.region_id into v_profile_region from public.profiles p where p.user_id=_uid limit 1;
    return v_profile_region is not null and v_profile_region=v_owner.region_id;
  end if;
  -- Other roles must still have the requested permission, checked above.
  return true;
end
$function$;


revoke all on function private.crm_owner_storage_scope_ok(uuid,text,text) from public,anon;
grant execute on function private.crm_owner_storage_scope_ok(uuid,text,text) to authenticated,service_role;


-- MIGRATION 20261022211055 | activate_owner_only_after_validation
create or replace function public.validate_proprietaire_foncier(
  _proprietaire_id uuid,
  _decision text,
  _notes text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_owner public.proprietaires_terres%rowtype;
  v_parcelles integer := 0;
  v_conventions integer := 0;
begin
  if auth.uid() is null or not private.has_role_permission('proprietaires.validate') then
    raise exception 'Accès refusé : le rôle ne permet pas de valider un dossier foncier.' using errcode='42501';
  end if;
  if _decision not in ('valide','refuse') then
    raise exception 'Décision de validation invalide.' using errcode='22023';
  end if;

  select * into v_owner from public.proprietaires_terres
   where id = _proprietaire_id for update;
  if not found then raise exception 'Propriétaire foncier introuvable.' using errcode='P0002'; end if;
  if v_owner.validation_statut <> 'a_valider' then
    raise exception 'Ce dossier foncier a déjà été traité.' using errcode='23514';
  end if;

  update public.proprietaires_terres
     set validation_statut = _decision,
         statut = case when _decision = 'valide' then 'actif' else 'refuse' end,
         validation_notes = nullif(btrim(coalesce(_notes,'')),''),
         updated_by = auth.uid(),
         updated_at = now()
   where id = _proprietaire_id;

  if _decision = 'valide' then
    update public.parcelles
       set statut = 'validee', updated_at = now()
     where proprietaire_id = _proprietaire_id and statut = 'a_valider';
    get diagnostics v_parcelles = row_count;

    update public.conventions_foncieres
       set statut = 'active', updated_at = now()
     where proprietaire_id = _proprietaire_id and statut = 'a_valider';
    get diagnostics v_conventions = row_count;
  else
    update public.parcelles
       set statut = 'refusee', updated_at = now()
     where proprietaire_id = _proprietaire_id and statut = 'a_valider';
    get diagnostics v_parcelles = row_count;

    update public.conventions_foncieres
       set statut = 'refusee', updated_at = now()
     where proprietaire_id = _proprietaire_id and statut = 'a_valider';
    get diagnostics v_conventions = row_count;
  end if;

  return jsonb_build_object(
    'proprietaire_id',_proprietaire_id,
    'validation_statut',_decision,
    'parcelles_traitees',v_parcelles,
    'conventions_traitees',v_conventions
  );
end
$function$;

revoke all on function public.validate_proprietaire_foncier(uuid,text,text) from public, anon;
grant execute on function public.validate_proprietaire_foncier(uuid,text,text) to authenticated;


-- MIGRATION 20261022211113 | enforce_landowner_activation_validation
create or replace function public.guard_landowner_validation_fields()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_service_role boolean := current_setting('request.jwt.claim.role',true) = 'service_role';
  v_can_validate boolean := private.has_role_permission('proprietaires.validate');
begin
  if tg_op = 'INSERT' then
    if new.validation_statut is null then new.validation_statut := 'a_valider'; end if;
    if new.validation_statut not in ('a_valider','valide','refuse') then
      raise exception 'Statut de validation foncière invalide.' using errcode='23514';
    end if;
    if new.validation_statut <> 'a_valider' and not v_service_role and not v_can_validate then
      raise exception 'Seuls les validateurs autorisés peuvent valider un nouveau dossier foncier.' using errcode='42501';
    end if;
    if new.validation_statut = 'valide' then
      new.statut := 'actif';
      new.validated_by := auth.uid();
      new.validated_at := coalesce(new.validated_at,now());
    elsif new.validation_statut = 'refuse' then
      new.statut := 'refuse';
      new.validated_by := auth.uid();
      new.validated_at := coalesce(new.validated_at,now());
    else
      new.statut := 'en_attente_validation';
      new.validated_by := null;
      new.validated_at := null;
    end if;
    return new;
  end if;

  if new.validation_statut is distinct from old.validation_statut then
    if not v_service_role and not v_can_validate then
      raise exception 'Vous ne disposez pas du droit de validation foncière.' using errcode='42501';
    end if;
    if new.validation_statut not in ('a_valider','valide','refuse') then
      raise exception 'Statut de validation foncière invalide.' using errcode='23514';
    end if;
    if new.validation_statut = 'valide' then
      new.statut := 'actif';
      new.validated_by := auth.uid();
      new.validated_at := now();
    elsif new.validation_statut = 'refuse' then
      new.statut := 'refuse';
      new.validated_by := auth.uid();
      new.validated_at := now();
    else
      new.statut := 'en_attente_validation';
      new.validated_by := null;
      new.validated_at := null;
    end if;
  elsif new.statut is distinct from old.statut
     and new.validation_statut <> 'valide'
     and new.statut = 'actif' then
    raise exception 'Un dossier foncier doit être validé avant son activation.' using errcode='42501';
  elsif (new.validated_by is distinct from old.validated_by
     or new.validated_at is distinct from old.validated_at)
     and not v_service_role then
    raise exception 'Les métadonnées de validation sont gérées automatiquement.' using errcode='42501';
  end if;
  return new;
end
$function$;

drop trigger if exists trg_guard_landowner_validation_fields on public.proprietaires_terres;
create trigger trg_guard_landowner_validation_fields
before insert or update of validation_statut,validated_by,validated_at,statut
on public.proprietaires_terres
for each row execute function public.guard_landowner_validation_fields();

revoke all on function public.guard_landowner_validation_fields() from public,anon,authenticated;
grant execute on function public.guard_landowner_validation_fields() to service_role;


-- MIGRATION 20261022211129 | resolve_temporary_owner_storage_references
create or replace function private.crm_owner_storage_scope_ok(
  _uid uuid,
  _path text,
  _permission text
)
returns boolean
language plpgsql
stable
security definer
set search_path = public, private
as $function$
declare
  parts text[];
  v_owner_id uuid;
  v_owner public.proprietaires_terres%rowtype;
  v_profile_region uuid;
begin
  if _uid is null then return false; end if;
  if private.is_global_admin(_uid) then return true; end if;
  if not private.has_role_permission(_permission) then return false; end if;

  parts := storage.foldername(_path);
  if coalesce(parts[1],'')='proprietaires'
     and coalesce(parts[2],'')=_uid::text
     and _permission in ('proprietaires.create','documents.upload')
     and not exists (select 1 from public.proprietaires_terres p where p.id=_uid) then
    return true;
  end if;
  if coalesce(parts[1],'')='proprietaires' and coalesce(parts[2],'')<>'' then
    begin v_owner_id := parts[2]::uuid; exception when others then v_owner_id := null; end;
  elsif coalesce(parts[1],'')='conventions' and coalesce(parts[2],'')=_uid::text
        and _permission in ('proprietaires.create','documents.upload') then
    select p.id into v_owner_id from public.proprietaires_terres p
      where _path = any(array[p.photo_profil_url,p.fichier_piece_recto_url,p.fichier_piece_verso_url])
      limit 1;
    if v_owner_id is null then
      select d.proprietaire_id into v_owner_id from public.documents_convention d where d.fichier_url=_path limit 1;
    end if;
    if v_owner_id is null then return true; end if;
  end if;

  if v_owner_id is not null and not exists (select 1 from public.proprietaires_terres p where p.id=v_owner_id) then
    v_owner_id := null;
  end if;

  if v_owner_id is null then
    select p.id into v_owner_id
      from public.proprietaires_terres p
     where _path = any(array[p.photo_profil_url,p.fichier_piece_recto_url,p.fichier_piece_verso_url])
     limit 1;
  end if;
  if v_owner_id is null then
    select d.proprietaire_id into v_owner_id
      from public.documents_convention d
     where d.fichier_url=_path and d.proprietaire_id is not null
     limit 1;
  end if;

  if v_owner_id is null then
    -- During initial registration, temporary upload folders are owned by the registering user.
    if coalesce(parts[1],'')='proprietaires' and coalesce(parts[2],'')=_uid::text
       and _permission in ('proprietaires.create','documents.upload') then
      return true;
    end if;
    return false;
  end if;

  select * into v_owner from public.proprietaires_terres where id=v_owner_id;
  if not found then return false; end if;

  if private.has_role(_uid,'mobilisateur_foncier') then
    return v_owner.created_by=_uid;
  end if;
  if private.has_role(_uid,'superviseur_mobilisation_fonciere') then
    select p.region_id into v_profile_region from public.profiles p where p.user_id=_uid limit 1;
    return v_profile_region is not null and v_profile_region=v_owner.region_id;
  end if;
  -- Other roles must still have the requested permission, checked above.
  return true;
end
$function$;



revoke all on function private.crm_owner_storage_scope_ok(uuid,text,text) from public,anon;
grant execute on function private.crm_owner_storage_scope_ok(uuid,text,text) to authenticated,service_role;


-- MIGRATION 20261022211234 | restrict_public_client_id_generation
-- ID generation is only required by authenticated client creation triggers; public callers cannot enumerate the next client ID.
revoke execute on function public.generate_client_id(text) from public, anon;
grant execute on function public.generate_client_id(text) to authenticated, service_role;


-- MIGRATION 20261022211308 | align_notification_media_permissions
-- Message senders must be able to upload and preview their own notification attachments.
-- Keep delete/cleanup restricted to administrators.
drop policy if exists "notification_media_messaging_upload" on storage.objects;
create policy "notification_media_messaging_upload"
on storage.objects for insert to authenticated
with check (bucket_id='notification-media' and private.has_role_permission('messagerie.send'));

drop policy if exists "notification_media_messaging_read" on storage.objects;
create policy "notification_media_messaging_read"
on storage.objects for select to authenticated
using (bucket_id='notification-media'
  and (private.has_role_permission('messagerie.view') or private.has_role_permission('messagerie.send')));


-- MIGRATION 20261022211418 | harden_landowner_validation_trigger
create or replace function public.guard_landowner_validation_fields()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_service_role boolean := coalesce(current_setting('request.jwt.claim.role',true) = 'service_role', false);
  v_can_validate boolean := private.has_role_permission('proprietaires.validate');
begin
  if tg_op = 'INSERT' then
    if new.validation_statut is null then new.validation_statut := 'a_valider'; end if;
    if new.validation_statut not in ('a_valider','valide','refuse') then
      raise exception 'Statut de validation foncière invalide.' using errcode='23514';
    end if;
    if new.validation_statut <> 'a_valider' and not v_service_role and not v_can_validate then
      raise exception 'Seuls les validateurs autorisés peuvent valider un nouveau dossier foncier.' using errcode='42501';
    end if;
    if new.validation_statut = 'valide' then
      new.statut := 'actif';
      new.validated_by := auth.uid();
      new.validated_at := coalesce(new.validated_at,now());
    elsif new.validation_statut = 'refuse' then
      new.statut := 'refuse';
      new.validated_by := auth.uid();
      new.validated_at := coalesce(new.validated_at,now());
    else
      new.statut := 'en_attente_validation';
      new.validated_by := null;
      new.validated_at := null;
    end if;
    return new;
  end if;

  if new.validation_statut is distinct from old.validation_statut then
    if not v_service_role and not v_can_validate then
      raise exception 'Vous ne disposez pas du droit de validation foncière.' using errcode='42501';
    end if;
    if new.validation_statut not in ('a_valider','valide','refuse') then
      raise exception 'Statut de validation foncière invalide.' using errcode='23514';
    end if;
    if new.validation_statut = 'valide' then
      new.statut := 'actif';
      new.validated_by := auth.uid();
      new.validated_at := now();
    elsif new.validation_statut = 'refuse' then
      new.statut := 'refuse';
      new.validated_by := auth.uid();
      new.validated_at := now();
    else
      new.statut := 'en_attente_validation';
      new.validated_by := null;
      new.validated_at := null;
    end if;
  elsif new.statut is distinct from old.statut
     and new.validation_statut <> 'valide'
     and new.statut = 'actif' then
    raise exception 'Un dossier foncier doit être validé avant son activation.' using errcode='42501';
  elsif (new.validated_by is distinct from old.validated_by
     or new.validated_at is distinct from old.validated_at)
     and not v_service_role then
    raise exception 'Les métadonnées de validation sont gérées automatiquement.' using errcode='42501';
  end if;
  return new;
end
$function$;

revoke all on function public.guard_landowner_validation_fields() from public,anon,authenticated;
grant execute on function public.guard_landowner_validation_fields() to service_role;


-- MIGRATION 20261022211719 | scope_portal_message_attachments
create or replace function private.crm_client_storage_scope_ok(
  _uid uuid,
  _path text,
  _permission text
)
returns boolean
language plpgsql
stable
security definer
set search_path = public, private
as $function$
declare
  parts text[];
  v_client_id uuid;
begin
  if _uid is null then return false; end if;
  if private.is_global_admin(_uid) then return true; end if;
  if not private.has_role_permission(_permission) then return false; end if;

  parts := storage.foldername(_path);
  if coalesce(parts[1], '') = 'clients' and coalesce(parts[2], '') <> '' then
    begin
      v_client_id := parts[2]::uuid;
    exception when others then
      v_client_id := null;
    end;
  elsif coalesce(parts[2], '') = 'clients' and coalesce(parts[3], '') <> '' then
    begin
      v_client_id := parts[3]::uuid;
    exception when others then
      v_client_id := null;
    end;
  end if;

  if v_client_id is null then
    select c.id into v_client_id
      from public.clients c
     where _path = any(array[
       c.fichier_piece_url, c.fichier_piece_recto_url, c.fichier_piece_verso_url, c.photo_profil_url
     ])
     limit 1;
  end if;

  if v_client_id is null then
    select r.client_id into v_client_id
      from public.client_cotitulaires_mandataires r
     where _path = any(array[r.piece_recto_url, r.piece_verso_url, r.procuration_url, r.photo_profil_url])
     limit 1;
  end if;

  return v_client_id is not null and private.can_access_client(_uid, v_client_id);
end
$function$;


revoke all on function private.crm_client_storage_scope_ok(uuid,text,text) from public,anon;
grant execute on function private.crm_client_storage_scope_ok(uuid,text,text) to authenticated,service_role;

-- Portal attachment paths are client-scoped. Staff access requires messaging permission and client scope.
drop policy if exists "Staff can read portal message attachments" on storage.objects;
create policy "Staff can read portal message attachments" on storage.objects for select to authenticated
using (bucket_id='portail-messages'
  and private.crm_client_storage_scope_ok(auth.uid(),name,'messagerie.view'));

drop policy if exists "Staff can upload portal message attachments" on storage.objects;
create policy "Staff can upload portal message attachments" on storage.objects for insert to authenticated
with check (bucket_id='portail-messages'
  and private.crm_client_storage_scope_ok(auth.uid(),name,'messagerie.send'));

drop policy if exists "Staff can delete portal message attachments" on storage.objects;
create policy "Staff can delete portal message attachments" on storage.objects for delete to authenticated
using (bucket_id='portail-messages'
  and private.crm_client_storage_scope_ok(auth.uid(),name,'messagerie.send'));


-- MIGRATION 20261022211811 | scope_technical_report_media
create or replace function private.crm_technical_media_can_view(_uid uuid,_path text)
returns boolean
language plpgsql
stable
security definer
set search_path = public, private
as $function$
declare
  parts text[];
  v_report_id uuid;
  v_report public.rapports_visites_techniques%rowtype;
  v_profile_id uuid;
begin
  if _uid is null then return false; end if;
  if private.is_global_admin(_uid) then return true; end if;
  if not private.has_role_permission('rapports.view_technique') then return false; end if;
  parts := storage.foldername(_path);
  if coalesce(parts[1],'') <> 'plantations' or coalesce(parts[3],'') <> 'rapports' then return false; end if;
  begin v_report_id := parts[4]::uuid; exception when others then return false; end;
  select * into v_report from public.rapports_visites_techniques where id=v_report_id;
  if not found then return false; end if;
  if v_report.client_id is not null then
    return private.can_access_client(_uid,v_report.client_id);
  end if;
  select p.id into v_profile_id from public.profiles p where p.user_id=_uid limit 1;
  return v_profile_id is not null
    and (v_report.agent_technique_id=v_profile_id or private.has_role_permission('rapports.manage_technique'));
end
$function$;

create or replace function private.crm_technical_media_can_edit(_uid uuid,_path text)
returns boolean
language plpgsql
stable
security definer
set search_path = public, private
as $function$
declare
  parts text[];
  v_report_id uuid;
  v_report public.rapports_visites_techniques%rowtype;
  v_profile_id uuid;
  v_manager boolean;
begin
  if _uid is null then return false; end if;
  if private.is_global_admin(_uid) then return true; end if;
  if not private.has_role_permission('rapports.view_technique') then return false; end if;
  v_manager := private.has_role_permission('rapports.manage_technique');
  parts := storage.foldername(_path);
  if coalesce(parts[1],'') <> 'plantations' or coalesce(parts[3],'') <> 'rapports' then return false; end if;
  begin v_report_id := parts[4]::uuid; exception when others then return false; end;
  select * into v_report from public.rapports_visites_techniques where id=v_report_id;
  if not found then return false; end if;
  select p.id into v_profile_id from public.profiles p where p.user_id=_uid limit 1;
  if not v_manager and (v_profile_id is null or v_report.agent_technique_id is distinct from v_profile_id) then return false; end if;
  if v_report.client_id is not null then
    return private.can_access_client(_uid,v_report.client_id);
  end if;
  return v_manager or v_report.agent_technique_id=v_profile_id;
end
$function$;

revoke all on function private.crm_technical_media_can_view(uuid,text) from public,anon;
revoke all on function private.crm_technical_media_can_edit(uuid,text) from public,anon;
grant execute on function private.crm_technical_media_can_view(uuid,text) to authenticated,service_role;
grant execute on function private.crm_technical_media_can_edit(uuid,text) to authenticated,service_role;

drop policy if exists "Staff read technical report media" on storage.objects;
create policy "Staff read technical report media" on storage.objects for select to authenticated
using (bucket_id='rapports-techniques' and private.crm_technical_media_can_view(auth.uid(),name));

drop policy if exists "Staff write technical report media" on storage.objects;
create policy "Staff write technical report media" on storage.objects for insert to authenticated
with check (bucket_id='rapports-techniques' and private.crm_technical_media_can_edit(auth.uid(),name));

drop policy if exists "Staff update technical report media" on storage.objects;
create policy "Staff update technical report media" on storage.objects for update to authenticated
using (bucket_id='rapports-techniques' and private.crm_technical_media_can_edit(auth.uid(),name))
with check (bucket_id='rapports-techniques' and private.crm_technical_media_can_edit(auth.uid(),name));

drop policy if exists "Staff delete technical report media" on storage.objects;
create policy "Staff delete technical report media" on storage.objects for delete to authenticated
using (bucket_id='rapports-techniques' and private.crm_technical_media_can_edit(auth.uid(),name));


-- MIGRATION 20261022211934 | scope_documents_plantations_and_payment_proofs
create or replace function private.crm_plantation_storage_scope_ok(_uid uuid,_path text,_permission text)
returns boolean
language plpgsql
stable
security definer
set search_path = public, private
as $function$
declare
  parts text[];
  v_plantation_id uuid;
  v_plantation public.plantations%rowtype;
begin
  if _uid is null then return false; end if;
  if private.is_global_admin(_uid) then return true; end if;
  if not private.has_role_permission(_permission) then return false; end if;
  parts := storage.foldername(_path);
  if coalesce(parts[1],'')='plantations' and coalesce(parts[2],'')<>'' then
    begin v_plantation_id:=parts[2]::uuid; exception when others then v_plantation_id:=null; end;
  elsif coalesce(parts[2],'')='plantations' and coalesce(parts[3],'')<>'' then
    begin v_plantation_id:=parts[3]::uuid; exception when others then v_plantation_id:=null; end;
  end if;
  if v_plantation_id is null then return false; end if;
  select * into v_plantation from public.plantations where id=v_plantation_id;
  if not found then return false; end if;
  if v_plantation.client_id is not null then
    return private.can_access_client(_uid,v_plantation.client_id);
  end if;
  return v_plantation.created_by=_uid or private.has_role_permission('plantations.update');
end
$function$;

create or replace function private.crm_payment_storage_scope_ok(_uid uuid,_path text,_permission text)
returns boolean
language plpgsql
stable
security definer
set search_path = public, private
as $function$
declare
  parts text[];
  v_client_id uuid;
  v_payment_id uuid;
begin
  if _uid is null then return false; end if;
  if private.is_global_admin(_uid) then return true; end if;
  if not private.has_role_permission(_permission)
     and not private.has_role_permission('finance.manage') then return false; end if;
  parts:=storage.foldername(_path);
  if coalesce(parts[1],'')<>'' then
    begin v_payment_id:=parts[1]::uuid; exception when others then v_payment_id:=null; end;
    if v_payment_id is not null then
      select c.id into v_client_id from public.clients c where c.id=v_payment_id;
      if v_client_id is null then
        select p.client_id into v_client_id from public.paiements p where p.id=v_payment_id;
      end if;
    end if;
  end if;
  if v_client_id is null and coalesce(parts[1],'')='clients' and coalesce(parts[2],'')<>'' then
    begin v_client_id:=parts[2]::uuid; exception when others then v_client_id:=null; end;
  end if;
  return v_client_id is not null and private.can_access_client(_uid,v_client_id);
end
$function$;

revoke all on function private.crm_plantation_storage_scope_ok(uuid,text,text) from public,anon;
revoke all on function private.crm_payment_storage_scope_ok(uuid,text,text) from public,anon;
grant execute on function private.crm_plantation_storage_scope_ok(uuid,text,text) to authenticated,service_role;
grant execute on function private.crm_payment_storage_scope_ok(uuid,text,text) to authenticated,service_role;

-- Personal documents remain in the user's own folder, but client subfolders use client-scoped policies.
drop policy if exists "Owner manage own documents folder" on storage.objects;
create policy "Owner manage own documents folder" on storage.objects for insert to authenticated
with check (bucket_id='documents'
  and auth.uid() is not null
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and coalesce((storage.foldername(name))[2],'') <> 'clients'
  and coalesce((storage.foldername(name))[1],'') <> 'account-requests');

drop policy if exists "Owner read own documents folder" on storage.objects;
create policy "Owner read own documents folder" on storage.objects for select to authenticated
using (bucket_id='documents'
  and auth.uid() is not null
  and (storage.foldername(name))[1]=(select auth.uid())::text
  and coalesce((storage.foldername(name))[2],'') <> 'clients'
  and coalesce((storage.foldername(name))[1],'') <> 'account-requests');

-- Remove old broad staff policies that bypass client/owner scope.
drop policy if exists "Staff manage documents bucket" on storage.objects;
drop policy if exists "Staff read private land docs" on storage.objects;
drop policy if exists "Staff update private land docs" on storage.objects;
drop policy if exists "Staff delete private land docs" on storage.objects;

drop policy if exists "Staff read plantation photos" on storage.objects;
create policy "Staff read plantation photos" on storage.objects for select to authenticated
using (bucket_id='photos-plantations'
  and (private.crm_plantation_storage_scope_ok(auth.uid(),name,'plantations.view')
       or private.crm_plantation_storage_scope_ok(auth.uid(),name,'plantations.update')));

drop policy if exists "Staff upload plantation photos" on storage.objects;
create policy "Staff upload plantation photos" on storage.objects for insert to authenticated
with check (bucket_id='photos-plantations'
  and (private.crm_plantation_storage_scope_ok(auth.uid(),name,'plantations.create')
       or private.crm_plantation_storage_scope_ok(auth.uid(),name,'plantations.update')));

drop policy if exists "Staff update plantation photos" on storage.objects;
create policy "Staff update plantation photos" on storage.objects for update to authenticated
using (bucket_id='photos-plantations' and private.crm_plantation_storage_scope_ok(auth.uid(),name,'plantations.update'))
with check (bucket_id='photos-plantations' and private.crm_plantation_storage_scope_ok(auth.uid(),name,'plantations.update'));

drop policy if exists "Staff delete plantation photos" on storage.objects;
create policy "Staff delete plantation photos" on storage.objects for delete to authenticated
using (bucket_id='photos-plantations' and private.crm_plantation_storage_scope_ok(auth.uid(),name,'plantations.delete'));

-- Client documents use client permissions and the existing client access scope.
drop policy if exists "Staff read client documents" on storage.objects;
create policy "Staff read client documents" on storage.objects for select to authenticated
using (bucket_id='documents' and private.crm_client_storage_scope_ok(auth.uid(),name,'clients.view'));

drop policy if exists "Staff upload client documents" on storage.objects;
create policy "Staff upload client documents" on storage.objects for insert to authenticated
with check (bucket_id='documents'
  and (private.crm_client_storage_scope_ok(auth.uid(),name,'clients.create')
       or private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update')));

drop policy if exists "Staff update client documents" on storage.objects;
create policy "Staff update client documents" on storage.objects for update to authenticated
using (bucket_id='documents' and private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update'))
with check (bucket_id='documents' and private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update'));

drop policy if exists "Staff delete client documents" on storage.objects;
create policy "Staff delete client documents" on storage.objects for delete to authenticated
using (bucket_id='documents' and private.crm_client_storage_scope_ok(auth.uid(),name,'clients.update'));

-- Payment proofs are private and available only to users with payment/finance permissions for that client.
drop policy if exists "Staff read business files excluding profile photos" on storage.objects;
create policy "Staff read business files excluding profile photos" on storage.objects for select to authenticated
using (bucket_id='preuves-paiement'
  and (private.crm_payment_storage_scope_ok(auth.uid(),name,'paiements.view')
       or private.crm_payment_storage_scope_ok(auth.uid(),name,'finance.manage')));

drop policy if exists "Staff upload business files excluding profile photos" on storage.objects;
create policy "Staff upload business files excluding profile photos" on storage.objects for insert to authenticated
with check (bucket_id='preuves-paiement'
  and (private.crm_payment_storage_scope_ok(auth.uid(),name,'paiements.create')
       or private.crm_payment_storage_scope_ok(auth.uid(),name,'paiements.record')
       or private.crm_payment_storage_scope_ok(auth.uid(),name,'finance.manage')));

drop policy if exists "Staff update business files excluding profile photos" on storage.objects;
create policy "Staff update business files excluding profile photos" on storage.objects for update to authenticated
using (bucket_id='preuves-paiement'
  and (private.crm_payment_storage_scope_ok(auth.uid(),name,'paiements.update')
       or private.crm_payment_storage_scope_ok(auth.uid(),name,'finance.manage')))
with check (bucket_id='preuves-paiement'
  and (private.crm_payment_storage_scope_ok(auth.uid(),name,'paiements.update')
       or private.crm_payment_storage_scope_ok(auth.uid(),name,'finance.manage')));

drop policy if exists "Staff delete business files excluding profile photos" on storage.objects;
create policy "Staff delete business files excluding profile photos" on storage.objects for delete to authenticated
using (bucket_id='preuves-paiement'
  and (private.crm_payment_storage_scope_ok(auth.uid(),name,'paiements.update')
       or private.crm_payment_storage_scope_ok(auth.uid(),name,'finance.manage')));


-- MIGRATION 20261022213442 | grant_landowner_validation_to_support_leads
insert into public.role_permissions (role_code, permission_code)
select 'chef_equipe_service_client', 'proprietaires.validate'
where exists (select 1 from public.app_roles where code='chef_equipe_service_client')
  and not exists (
    select 1 from public.role_permissions
    where role_code='chef_equipe_service_client' and permission_code='proprietaires.validate'
  );

-- MIGRATION 20261022213912 | remove_duplicate_primary_role_indexes
-- Keep one canonical partial unique index enforcing at most one primary role per user.
-- The two redundant indexes have identical predicates and add write overhead without improving enforcement.
drop index if exists public.user_roles_one_primary_per_user_idx;
drop index if exists public.user_roles_single_primary_per_user;


-- MIGRATION 20261022214126 | allow_shared_workspace_attachment_storage
create or replace function private.crm_workspace_storage_access(_path text, _permission text)
returns boolean
language plpgsql
stable
security definer
set search_path = public, private, storage
as $function$
declare
  parts text[];
  v_document_id uuid;
begin
  if auth.uid() is null then return false; end if;
  parts := storage.foldername(_path);
  if coalesce(parts[2],'') <> 'workspace' or coalesce(parts[3],'') = '' then return false; end if;
  begin
    v_document_id := parts[3]::uuid;
  exception when others then
    return false;
  end;
  if _permission = 'view' then
    return private.workspace_can_read_document(v_document_id);
  elsif _permission = 'edit' then
    return private.workspace_can_edit_document(v_document_id);
  end if;
  return false;
end
$function$;

revoke all on function private.crm_workspace_storage_access(text,text) from public,anon;
grant execute on function private.crm_workspace_storage_access(text,text) to authenticated,service_role;

-- Shared workspace attachments are stored under the uploader's user folder.
-- The document membership, not the uploader folder, governs shared access.
drop policy if exists "Workspace members read shared attachments" on storage.objects;
create policy "Workspace members read shared attachments"
on storage.objects for select to authenticated
using (bucket_id='documents'
  and (storage.foldername(name))[2]='workspace'
  and private.crm_workspace_storage_access(name,'view'));

drop policy if exists "Workspace editors upload shared attachments" on storage.objects;
create policy "Workspace editors upload shared attachments"
on storage.objects for insert to authenticated
with check (bucket_id='documents'
  and (storage.foldername(name))[2]='workspace'
  and private.crm_workspace_storage_access(name,'edit'));

drop policy if exists "Workspace editors update shared attachments" on storage.objects;
create policy "Workspace editors update shared attachments"
on storage.objects for update to authenticated
using (bucket_id='documents'
  and (storage.foldername(name))[2]='workspace'
  and private.crm_workspace_storage_access(name,'edit'))
with check (bucket_id='documents'
  and (storage.foldername(name))[2]='workspace'
  and private.crm_workspace_storage_access(name,'edit'));

drop policy if exists "Workspace editors delete shared attachments" on storage.objects;
create policy "Workspace editors delete shared attachments"
on storage.objects for delete to authenticated
using (bucket_id='documents'
  and (storage.foldername(name))[2]='workspace'
  and private.crm_workspace_storage_access(name,'edit'));


-- MIGRATION 20261022214336 | fix_workspace_attachment_storage_access
-- Correct the workspace Storage helper to call the existing public membership checks.
-- Run as invoker: the public helpers enforce owner/member access for the current session.
create or replace function private.crm_workspace_storage_access(_path text, _permission text)
returns boolean
language plpgsql
stable
security invoker
set search_path = public, private, storage
as $function$
declare
  parts text[];
  v_document_id uuid;
begin
  if auth.uid() is null then return false; end if;
  parts := storage.foldername(_path);
  if coalesce(parts[2],'') <> 'workspace' or coalesce(parts[3],'') = '' then return false; end if;
  begin
    v_document_id := parts[3]::uuid;
  exception when others then
    return false;
  end;
  if _permission = 'view' then
    return public.workspace_can_read_document(v_document_id);
  elsif _permission = 'edit' then
    return public.workspace_can_edit_document(v_document_id);
  end if;
  return false;
end
$function$;

revoke all on function private.crm_workspace_storage_access(text,text) from public,anon;
grant execute on function private.crm_workspace_storage_access(text,text) to authenticated,service_role;


-- MIGRATION 20261022215135 | restrict_internal_reconciliation_and_trigger_rpcs
-- Global lead/prospect reconciliation mutates relationships across many records.
-- It is an internal maintenance operation, not a user-facing RPC.
revoke all on function public.reconcile_lead_prospect_client_links() from public, anon, authenticated;
grant execute on function public.reconcile_lead_prospect_client_links() to service_role;

-- Trigger handlers are invoked by their table triggers, never as direct RPCs.
revoke all on function public.compute_commission_foncier_client() from public, anon, authenticated;
grant execute on function public.compute_commission_foncier_client() to service_role;

revoke all on function public.sync_lead_to_prospect_record() from public, anon, authenticated;
grant execute on function public.sync_lead_to_prospect_record() to service_role;

revoke all on function public.sync_equipe_responsable_membership() from public, anon, authenticated;
grant execute on function public.sync_equipe_responsable_membership() to service_role;


-- MIGRATION 20261022215331 | restrict_personnel_card_verification_to_staff
create or replace function public.verifier_carte(_code text)
returns table(
  matricule text,
  nom_complet text,
  poste text,
  type_contrat text,
  date_expiration date,
  statut text,
  valide boolean
)
language sql
stable
security definer
set search_path = public
as $function$
  select c.matricule,
         p.nom_complet,
         coalesce(c.poste, p.poste),
         c.type_contrat,
         c.date_expiration,
         c.statut,
         (c.statut = 'active' and c.date_expiration >= current_date) as valide
  from public.cartes_personnel c
  join public.profiles p on p.id = c.profile_id
  where length(_code) between 6 and 64
    and lower(c.code_verification) = lower(_code)
    and private.is_staff(auth.uid())
  limit 1
$function$;


-- MIGRATION 20261022215528 | revoke_remaining_trigger_rpc_access
-- These functions are trigger handlers and must not be exposed as direct RPCs.
revoke all on function public.enforce_technical_visit_media_limit() from public, anon, authenticated;
grant execute on function public.enforce_technical_visit_media_limit() to service_role;

revoke all on function public.trg_notification_client_created() from public, anon, authenticated;
grant execute on function public.trg_notification_client_created() to service_role;

revoke all on function public.trg_notification_document_validated() from public, anon, authenticated;
grant execute on function public.trg_notification_document_validated() to service_role;

revoke all on function public.trg_notification_technical_intervention() from public, anon, authenticated;
grant execute on function public.trg_notification_technical_intervention() to service_role;

revoke all on function public.trg_notification_technical_visit() from public, anon, authenticated;
grant execute on function public.trg_notification_technical_visit() to service_role;

revoke all on function public.validate_client_acquisition_foncier() from public, anon, authenticated;
grant execute on function public.validate_client_acquisition_foncier() to service_role;


-- MIGRATION 20261022223220 | allow_all_roles_to_create_leads_and_prospects
-- Every defined CRM role may create its own leads and prospects.
-- Existing RLS still restricts assignment, visibility, updates and deletion by scope.
insert into public.role_permissions (role_code, permission_code)
select r.code, p.permission_code
from public.app_roles r
cross join (values ('leads.create'::text), ('leads.view'::text)) as p(permission_code)
where not exists (
  select 1 from public.role_permissions rp
  where rp.role_code = r.code and rp.permission_code = p.permission_code
);


-- MIGRATION 20261022225828 | grant_lead_prospect_crud_to_all_active_roles
-- CRM-wide policy: every active application role can create, view and update
-- leads/prospects. RLS still restricts each user's visible/editable records to
-- their own assignments, supervisory scope, or explicitly granted global scope.
insert into public.role_permissions (role_code, permission_code)
select r.code, p.permission_code
from public.app_roles r
cross join (values ('leads.create'),('leads.view'),('leads.update')) as p(permission_code)
where r.actif = true
  and not exists (
    select 1 from public.role_permissions rp
    where rp.role_code = r.code and rp.permission_code = p.permission_code
  );

-- Remove role-name allowlists from the legacy v2 policies; the permission
-- catalogue and the existing scoped policies remain the source of truth.
drop policy if exists "CRM support global leads read v2" on public.leads;
drop policy if exists "CRM support global leads update v2" on public.leads;
drop policy if exists "CRM support global prospects insert v2" on public.prospects;
drop policy if exists "CRM support global prospects read v2" on public.prospects;
drop policy if exists "CRM support global prospects update v2" on public.prospects;


-- MIGRATION 20261022225948 | normalize_phone_inputs_for_crm_forms
create or replace function public.normalize_leads_phone_fields()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_phone text;
  v_whatsapp text;
begin
  if TG_OP='INSERT' or NEW.telephone is distinct from OLD.telephone then
    v_phone := nullif(regexp_replace(btrim(coalesce(NEW.telephone,'')), '[[:space:]().-]', '', 'g'), '');
    if v_phone is not null then
      if v_phone ~ '^225[0-9]{10}$' then
        v_phone := '+' || v_phone;
      elsif v_phone ~ '^0[0-9]{9}$' then
        v_phone := '+225' || substring(v_phone from 2);
      elsif v_phone ~ '^[0-9]{10}$' then
        v_phone := '+225' || v_phone;
      end if;
    end if;
    NEW.telephone := public.assert_agricapital_phone(v_phone, 'Téléphone');
  end if;

  if TG_OP='INSERT' or NEW.whatsapp is distinct from OLD.whatsapp then
    v_whatsapp := nullif(regexp_replace(btrim(coalesce(NEW.whatsapp,'')), '[[:space:]().-]', '', 'g'), '');
    if v_whatsapp is not null then
      if v_whatsapp ~ '^225[0-9]{10}$' then
        v_whatsapp := '+' || v_whatsapp;
      elsif v_whatsapp ~ '^0[0-9]{9}$' then
        v_whatsapp := '+225' || substring(v_whatsapp from 2);
      elsif v_whatsapp ~ '^[0-9]{10}$' then
        v_whatsapp := '+225' || v_whatsapp;
      end if;
    end if;
    NEW.whatsapp := public.assert_agricapital_phone(v_whatsapp, 'WhatsApp');
  end if;
  return NEW;
end;
$function$;

-- Apply the same canonical phone handling to prospects, whose form shares the same phone input.
create or replace function public.normalize_prospects_phone_fields()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_phone text;
  v_whatsapp text;
begin
  if TG_OP='INSERT' or NEW.telephone is distinct from OLD.telephone then
    v_phone := nullif(regexp_replace(btrim(coalesce(NEW.telephone,'')), '[[:space:]().-]', '', 'g'), '');
    if v_phone is not null then
      if v_phone ~ '^225[0-9]{10}$' then v_phone := '+' || v_phone;
      elsif v_phone ~ '^0[0-9]{9}$' then v_phone := '+225' || substring(v_phone from 2);
      elsif v_phone ~ '^[0-9]{10}$' then v_phone := '+225' || v_phone;
      end if;
    end if;
    NEW.telephone := public.assert_agricapital_phone(v_phone, 'Téléphone');
  end if;
  if TG_OP='INSERT' or NEW.whatsapp is distinct from OLD.whatsapp then
    v_whatsapp := nullif(regexp_replace(btrim(coalesce(NEW.whatsapp,'')), '[[:space:]().-]', '', 'g'), '');
    if v_whatsapp is not null then
      if v_whatsapp ~ '^225[0-9]{10}$' then v_whatsapp := '+' || v_whatsapp;
      elsif v_whatsapp ~ '^0[0-9]{9}$' then v_whatsapp := '+225' || substring(v_whatsapp from 2);
      elsif v_whatsapp ~ '^[0-9]{10}$' then v_whatsapp := '+225' || v_whatsapp;
      end if;
    end if;
    NEW.whatsapp := public.assert_agricapital_phone(v_whatsapp, 'WhatsApp');
  end if;
  return NEW;
end;
$function$;

drop trigger if exists trg_normalize_prospects_phone_fields on public.prospects;
create trigger trg_normalize_prospects_phone_fields
before insert or update of telephone, whatsapp on public.prospects
for each row execute function public.normalize_prospects_phone_fields();


-- MIGRATION 20261022230751 | sync_database_permission_catalogue
-- Keep the database permission catalogue aligned with every permission actually assigned to roles.
-- The catalogue had only one row while role_permissions referenced 97 distinct codes,
-- which left the role-management UI without the complete permission list.
insert into public.app_permissions (code,module,action,libelle,description,actif)
select distinct
  rp.permission_code,
  split_part(rp.permission_code,'.',1),
  coalesce(nullif(split_part(rp.permission_code,'.',2),''),'manage'),
  initcap(replace(replace(rp.permission_code,'.',' — '),'_',' ')),
  'Permission CRM : ' || rp.permission_code,
  true
from public.role_permissions rp
where nullif(btrim(rp.permission_code),'') is not null
on conflict (code) do update
set module=excluded.module,
    action=excluded.action,
    libelle=case when coalesce(btrim(public.app_permissions.libelle),'')='' then excluded.libelle else public.app_permissions.libelle end,
    description=case when coalesce(btrim(public.app_permissions.description),'')='' then excluded.description else public.app_permissions.description end,
    actif=true,
    updated_at=now();

-- Ensure permission catalogue entries are not accidentally disabled while still assigned.
update public.app_permissions ap
set actif=true, updated_at=now()
where exists(select 1 from public.role_permissions rp where rp.permission_code=ap.code)
  and ap.actif is distinct from true;


-- MIGRATION 20261022230909 | index_unindexed_business_foreign_keys
-- Index foreign-key columns used by CRM list joins, ownership checks and cleanup paths.
-- Existing PK/unique indexes and managed Supabase auth/storage indexes are left untouched.
create index if not exists idx_acquisitions_validation_par on public.acquisitions(validation_par);
create index if not exists idx_clients_validation_par on public.clients(validation_par);
create index if not exists idx_finance_historical_import_batches_created_by_profile_id on public.finance_historical_import_batches(created_by_profile_id);
create index if not exists idx_finance_historical_ledger_associate_id on public.finance_historical_ledger(associate_id);
create index if not exists idx_finance_historical_ledger_created_by_profile_id on public.finance_historical_ledger(created_by_profile_id);
create index if not exists idx_finance_historical_ledger_matched_transaction_id on public.finance_historical_ledger(matched_transaction_id);
create index if not exists idx_internal_conversations_created_by_profile_id on public.internal_conversations(created_by_profile_id);
create index if not exists idx_internal_meeting_provider_config_updated_by_profile_id on public.internal_meeting_provider_config(updated_by_profile_id);
create index if not exists idx_internal_meetings_created_by_profile_id on public.internal_meetings(created_by_profile_id);
create index if not exists idx_internal_message_reactions_profile_id on public.internal_message_reactions(profile_id);
create index if not exists idx_internal_message_receipts_profile_id on public.internal_message_receipts(profile_id);
create index if not exists idx_internal_messages_reply_to_id on public.internal_messages(reply_to_id);
create index if not exists idx_internal_messages_sender_profile_id on public.internal_messages(sender_profile_id);
create index if not exists idx_portefeuille_versement_paiements_created_by on public.portefeuille_versement_paiements(created_by);
create index if not exists idx_proprietaires_terres_validated_by on public.proprietaires_terres(validated_by);
create index if not exists idx_workspace_document_comments_author_profile_id on public.workspace_document_comments(author_profile_id);
create index if not exists idx_workspace_document_members_created_by_profile_id on public.workspace_document_members(created_by_profile_id);
create index if not exists idx_workspace_document_versions_changed_by_profile_id on public.workspace_document_versions(changed_by_profile_id);


-- MIGRATION 20261022231104 | fix_internal_conversation_creator_profile
CREATE OR REPLACE FUNCTION public.internal_set_conversation_creator_profile()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
  v_profile_id uuid;
BEGIN
  v_profile_id := public.internal_current_profile_id();
  IF v_profile_id IS NULL THEN
    RAISE EXCEPTION 'Aucun profil actif associé à la session authentifiée.' USING ERRCODE = '42501';
  END IF;
  IF NEW.created_by_profile_id IS NOT NULL AND NEW.created_by_profile_id <> v_profile_id THEN
    RAISE EXCEPTION 'Le créateur de la conversation doit être le profil de la session courante.' USING ERRCODE = '42501';
  END IF;
  NEW.created_by_profile_id := v_profile_id;
  RETURN NEW;
END;
$function$;
DROP TRIGGER IF EXISTS internal_conversations_set_creator_profile ON public.internal_conversations;
CREATE TRIGGER internal_conversations_set_creator_profile
BEFORE INSERT ON public.internal_conversations
FOR EACH ROW EXECUTE FUNCTION public.internal_set_conversation_creator_profile();

-- MIGRATION 20261022232803 | allow_support_landowner_validation
CREATE OR REPLACE FUNCTION public.validate_proprietaire_foncier(
  _proprietaire_id uuid,
  _decision text,
  _notes text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_owner public.proprietaires_terres%rowtype;
  v_parcelles integer := 0;
  v_conventions integer := 0;
  v_user uuid := auth.uid();
BEGIN
  IF v_user IS NULL OR NOT (
    private.has_role_permission('proprietaires.validate')
    OR EXISTS (
      SELECT 1 FROM public.user_roles ur
      WHERE ur.user_id = v_user
        AND ur.role IN ('pdg', 'service_client', 'chef_equipe_service_client')
    )
  ) THEN
    RAISE EXCEPTION 'Accès refusé : le rôle ne permet pas de valider un dossier foncier.' USING errcode='42501';
  END IF;
  IF _decision NOT IN ('valide', 'refuse') THEN
    RAISE EXCEPTION 'Décision de validation invalide.' USING errcode='22023';
  END IF;
  SELECT * INTO v_owner FROM public.proprietaires_terres WHERE id = _proprietaire_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Propriétaire foncier introuvable.' USING errcode='P0002'; END IF;
  IF v_owner.validation_statut <> 'a_valider' THEN
    RAISE EXCEPTION 'Ce dossier foncier a déjà été traité.' USING errcode='23514';
  END IF;
  UPDATE public.proprietaires_terres
  SET validation_statut = _decision,
      statut = CASE WHEN _decision = 'valide' THEN 'actif' ELSE 'refuse' END,
      validation_notes = NULLIF(BTRIM(COALESCE(_notes,'')),''),
      updated_by = v_user, updated_at = now()
  WHERE id = _proprietaire_id;
  IF _decision = 'valide' THEN
    UPDATE public.parcelles SET statut = 'validee', updated_at = now()
    WHERE proprietaire_id = _proprietaire_id AND statut = 'a_valider';
    GET DIAGNOSTICS v_parcelles = ROW_COUNT;
    UPDATE public.conventions_foncieres SET statut = 'active', updated_at = now()
    WHERE proprietaire_id = _proprietaire_id AND statut = 'a_valider';
    GET DIAGNOSTICS v_conventions = ROW_COUNT;
  ELSE
    UPDATE public.parcelles SET statut = 'refusee', updated_at = now()
    WHERE proprietaire_id = _proprietaire_id AND statut = 'a_valider';
    GET DIAGNOSTICS v_parcelles = ROW_COUNT;
    UPDATE public.conventions_foncieres SET statut = 'refusee', updated_at = now()
    WHERE proprietaire_id = _proprietaire_id AND statut = 'a_valider';
    GET DIAGNOSTICS v_conventions = ROW_COUNT;
  END IF;
  RETURN jsonb_build_object('proprietaire_id',_proprietaire_id,'validation_statut',_decision,'parcelles_traitees',v_parcelles,'conventions_traitees',v_conventions);
END
$function$;
GRANT EXECUTE ON FUNCTION public.validate_proprietaire_foncier(uuid, text, text) TO authenticated;

-- MIGRATION 20261022232957 | correct_personnel_card_contract_classification
-- Do not invent employment or contract classifications for staff cards.
-- PDG is the founder/owner, not an employee or contractor, and has indefinite card validity.
ALTER TABLE public.cartes_personnel ALTER COLUMN type_contrat DROP NOT NULL;
ALTER TABLE public.cartes_personnel ALTER COLUMN type_contrat DROP DEFAULT;
ALTER TABLE public.cartes_personnel ALTER COLUMN statut_agent DROP NOT NULL;
ALTER TABLE public.cartes_personnel ALTER COLUMN statut_agent DROP DEFAULT;
ALTER TABLE public.cartes_personnel ALTER COLUMN date_expiration DROP NOT NULL;
ALTER TABLE public.cartes_personnel ALTER COLUMN date_expiration DROP DEFAULT;
UPDATE public.cartes_personnel
SET type_contrat = NULL,
    statut_agent = NULL,
    date_expiration = CASE WHEN lower(coalesce(role_code, '')) = 'pdg' THEN NULL ELSE date_expiration END,
    updated_at = now()
WHERE type_contrat IS NOT NULL
   OR statut_agent IS NOT NULL
   OR (lower(coalesce(role_code, '')) = 'pdg' AND date_expiration IS NOT NULL);

-- MIGRATION 20261022233014 | correct_personnel_card_classification
UPDATE public.cartes_personnel
SET type_contrat = NULL, statut_agent = NULL, date_expiration = NULL, updated_at = now()
WHERE lower(coalesce(role_code, '')) = 'pdg'
   OR profile_id IN (
      SELECT p.id FROM public.profiles p
      JOIN public.user_roles ur ON ur.user_id = p.user_id
      WHERE lower(ur.role) = 'pdg'
   );

UPDATE public.cartes_personnel
SET type_contrat = CASE WHEN lower(coalesce(type_contrat,'')) = 'cdi' THEN NULL ELSE type_contrat END,
    statut_agent = CASE WHEN lower(coalesce(statut_agent,'')) = 'employe' THEN NULL ELSE statut_agent END,
    updated_at = now()
WHERE lower(coalesce(type_contrat,'')) = 'cdi'
   OR lower(coalesce(statut_agent,'')) = 'employe';

-- MIGRATION 20261022233137 | owner_validation_workflow
CREATE OR REPLACE FUNCTION public.review_proprietaire_validation(
  p_proprietaire_id uuid,
  p_action text,
  p_comment text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
  v_user uuid := auth.uid();
  v_owner public.proprietaires_terres%rowtype;
BEGIN
  IF v_user IS NULL OR NOT (
    private.has_role_permission('proprietaires.validate')
    OR EXISTS (
      SELECT 1 FROM public.user_roles
      WHERE user_id = v_user
        AND role IN ('pdg','dg','service_client','chef_equipe_service_client')
    )
  ) THEN
    RAISE EXCEPTION 'Vous n’êtes pas autorisé à valider les dossiers fonciers.'
      USING errcode = '42501';
  END IF;

  IF p_action NOT IN ('valider','demander_modification') THEN
    RAISE EXCEPTION 'Action de validation inconnue.';
  END IF;

  IF p_action = 'demander_modification' AND NULLIF(TRIM(COALESCE(p_comment,'')), '') IS NULL THEN
    RAISE EXCEPTION 'Indiquez les corrections à effectuer.';
  END IF;

  SELECT * INTO v_owner
  FROM public.proprietaires_terres
  WHERE id = p_proprietaire_id
  FOR UPDATE;

  IF v_owner.id IS NULL THEN
    RAISE EXCEPTION 'Dossier propriétaire foncier introuvable.';
  END IF;

  UPDATE public.proprietaires_terres
  SET validation_statut = CASE WHEN p_action = 'valider' THEN 'valide' ELSE 'modification_demandee' END,
      validation_notes = CASE WHEN p_action = 'valider' THEN NULL ELSE TRIM(p_comment) END,
      validated_by = v_user,
      validated_at = CASE WHEN p_action = 'valider' THEN now() ELSE NULL END,
      updated_by = v_user,
      updated_at = now()
  WHERE id = p_proprietaire_id;

  RETURN jsonb_build_object(
    'proprietaire_id', p_proprietaire_id,
    'validation_statut', CASE WHEN p_action = 'valider' THEN 'valide' ELSE 'modification_demandee' END
  );
END;
$$;

REVOKE ALL ON FUNCTION public.review_proprietaire_validation(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.review_proprietaire_validation(uuid,text,text) TO authenticated;


-- MIGRATION 20261022234049 | align_lead_source_values_with_reference_data
-- Keep the database source constraint synchronized with active source values shown by the CRM.
-- Legacy values remain accepted so historical/imported records are not invalidated.
alter table public.leads drop constraint if exists leads_source_check;
alter table public.leads add constraint leads_source_check
check (source = any (array[
  'formulaire_public',
  'reseaux_sociaux',
  'site_web',
  'commercial_terrain',
  'reference',
  'autre',
  'recommandation',
  'salon_evenement',
  'appel_entrant'
]::text[]));


-- MIGRATION 20261023073418 | hr_role_42_month_offers_and_unified_recovery
insert into public.app_roles (code, nom, court, description, niveau, niveau_label, actif)
values ('ressources_humaines','Responsable des Ressources Humaines','RH','Gestion des dossiers du personnel, cartes, contrats et informations RH',3,'Management',true)
on conflict (code) do update set nom=excluded.nom, court=excluded.court, description=excluded.description, niveau=excluded.niveau, niveau_label=excluded.niveau_label, actif=true, updated_at=now();

insert into public.app_permissions (code,module,action,libelle,description,actif)
values
 ('ressources_humaines.view','ressources_humaines','view','Consulter les dossiers du personnel','Consulter les cartes et dossiers RH',true),
 ('ressources_humaines.manage_cards','ressources_humaines','manage_cards','Gérer les cartes du personnel et les contrats','Créer et mettre à jour les cartes du personnel et leurs contrats',true),
 ('ressources_humaines.manage_contracts','ressources_humaines','manage_contracts','Gérer les types de contrat et leur durée','Gérer les types et durées contractuelles',true),
 ('ressources_humaines.manage_payroll','ressources_humaines','manage_payroll','Gérer les éléments RH liés à la paie','Accès aux éléments RH nécessaires à la paie',true)
on conflict (code) do update set module=excluded.module, action=excluded.action, libelle=excluded.libelle, description=excluded.description, actif=true;

insert into public.role_permissions (role_code, permission_code)
select 'ressources_humaines', p.code
from public.app_permissions p
where p.code in ('ressources_humaines.view','ressources_humaines.manage_cards','ressources_humaines.manage_contracts','ressources_humaines.manage_payroll','utilisateurs.view','utilisateurs.create','utilisateurs.update','finance.view','finance.payroll','parametres.view')
on conflict (role_code, permission_code) do nothing;

update public.grille_remuneration set taux_pourcentage=2.5, actif=true, annee_application=1, description='PalmInvest / TerraPalm — commission unique de recouvrement de 2,5 % sur chaque mensualité', updated_at=now() where code_regle='COMMERCIAL_REC_PARTENAIRE_AN1';
update public.grille_remuneration set taux_pourcentage=2.5, actif=true, annee_application=2, description='Compatibilité moteur historique — taux commun de recouvrement 2,5 %', updated_at=now() where code_regle='COMMERCIAL_REC_PARTENAIRE_AN2';
update public.grille_remuneration set taux_pourcentage=2.5, actif=true, annee_application=3, description='Compatibilité moteur historique — taux commun de recouvrement 2,5 %', updated_at=now() where code_regle='COMMERCIAL_REC_PARTENAIRE_AN3';

do $$
declare o record; form jsonb; fm jsonb; pi numeric; monthly numeric; tranches jsonb; newforms jsonb;
begin
 for o in select * from public.offres loop
   newforms := '[]'::jsonb;
   if jsonb_typeof(coalesce(o.formules_configuration,'[]'::jsonb))='array' then
     for form in select value from jsonb_array_elements(coalesce(o.formules_configuration,'[]'::jsonb)) loop
       pi := coalesce((form->>'montant_pi_par_ha')::numeric, o.montant_pi_par_ha, 0);
       monthly := coalesce((form->>'mensualite_par_ha')::numeric, o.mensualite_par_ha, 0);
       tranches := jsonb_build_array(jsonb_build_object('annee',1,'mois_debut',1,'mois_fin',42,'mois',42,'type','mensualite_unique','mensualite_par_ha',monthly,'total_periode_par_ha',monthly*42));
       fm := jsonb_set(form,'{duree_paiement_mois}','42'::jsonb,true);
       fm := jsonb_set(fm,'{tranches_paiement}',tranches,true);
       fm := jsonb_set(fm,'{montant_total_par_ha}',to_jsonb(pi+monthly*42),true);
       fm := jsonb_set(fm,'{montant_cash_par_ha}',to_jsonb(pi+monthly*42),true);
       newforms := newforms || jsonb_build_array(fm);
     end loop;
   end if;
   pi := coalesce(o.montant_pi_par_ha,0);
   monthly := coalesce(o.mensualite_par_ha,0);
   tranches := jsonb_build_array(jsonb_build_object('annee',1,'mois_debut',1,'mois_fin',42,'mois',42,'type','mensualite_unique','mensualite_par_ha',monthly,'total_periode_par_ha',monthly*42));
   update public.offres set
     duree_paiement_mois=42,
     tranches_paiement=tranches,
     formules_configuration=case when jsonb_typeof(coalesce(o.formules_configuration,'[]'::jsonb))='array' and jsonb_array_length(coalesce(o.formules_configuration,'[]'::jsonb))>0 then newforms else coalesce(o.formules_configuration,'[]'::jsonb) end,
     montant_total_par_ha=pi+monthly*42,
     montant_cash_par_ha=pi+monthly*42,
     updated_at=now()
   where id=o.id;
 end loop;
end $$;


-- MIGRATION 20261023073652 | unify_offer_commissions_and_freeze_snapshots
-- Align every named offer to a single sale commission and 2.5% monthly recovery.
update public.grille_remuneration
set montant=10000, taux_pourcentage=null, annee_application=1,
    description='PalmTerroir — formule essentielle, commission de vente unique',
    actif=true, updated_at=now()
where code_regle='COMMERCIAL_ACQUISITION_ESSENTIEL';

update public.grille_remuneration
set montant=10000, taux_pourcentage=null, annee_application=1,
    description='PalmTerroir — formule flexible, commission de vente unique',
    actif=true, updated_at=now()
where code_regle='COMMERCIAL_ACQUISITION_FLEXIBLE';

insert into public.grille_remuneration(role_cible,type_remuneration,montant,taux_pourcentage,annee_application,description,actif,code_regle)
select 'commercial','recouvrement_mensuel',null,2.5,1,'PalmTerroir — formule essentielle, 2,5 % sur chaque mensualité',true,'COMMERCIAL_REC_ESSENTIEL'
where not exists(select 1 from public.grille_remuneration where code_regle='COMMERCIAL_REC_ESSENTIEL');

update public.grille_remuneration set montant=null,taux_pourcentage=2.5,annee_application=1,description='PalmTerroir — formule essentielle, 2,5 % sur chaque mensualité',actif=true,updated_at=now()
where code_regle='COMMERCIAL_REC_ESSENTIEL';

update public.grille_remuneration set montant=10000,taux_pourcentage=null,actif=true,updated_at=now()
where code_regle='COMMERCIAL_ACQUISITION_PARTENAIRE';

-- Current commission rows are immutable snapshots of the rule used when they were created.
-- Existing rows are deliberately never recalculated by this function when payment events repeat.
create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  p record;
  c record;
  pid uuid;
  amount numeric := 0;
  base_amount numeric := 0;
  rate numeric := 0;
  offer text;
  kind text;
  existing_id uuid;
  yr integer := 1;
  rule_key text;
begin
  select * into p from public.paiements where id = p_paiement_id;
  if not found or lower(coalesce(p.statut,'')) <> 'valide' then return; end if;

  select id, commercial_id, formule_code, famille_offre, formule_nom,
         montant_total_contrat, contrat_debut_at
  into c
  from public.clients where id = p.client_id;
  if not found or c.commercial_id is null then return; end if;

  select id into pid from public.profiles where user_id = c.commercial_id and actif = true limit 1;
  if pid is null or not private.is_commercial_assignable(c.commercial_id) then return; end if;

  offer := upper(concat_ws(' ', c.formule_code, c.famille_offre, c.formule_nom));
  if offer like '%FLEXIBLE%' then
    kind := 'flexible';
  elsif offer like '%ESSENTIEL%' or offer like '%PALMTERROIR%' then
    kind := 'essentiel';
  elsif offer like '%PALMINVEST%' or offer like '%TERRAPALM%' or offer like '%TERRA PALM%' then
    kind := 'partenaire';
  else
    kind := 'inconnu';
  end if;

  if coalesce(p.est_paiement_initial,false)
     or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
    select id into existing_id
    from public.commissions
    where client_id = c.id and type_commission = 'acquisition'
    limit 1;

    -- Do not recalculate an existing sale commission; its original amount is a historical snapshot.
    if existing_id is not null then
      perform public.recalculer_portefeuilles_commissions();
      return;
    end if;

    base_amount := coalesce(c.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
    rule_key := case kind
      when 'flexible' then 'COMMERCIAL_ACQUISITION_FLEXIBLE'
      when 'essentiel' then 'COMMERCIAL_ACQUISITION_ESSENTIEL'
      when 'partenaire' then 'COMMERCIAL_ACQUISITION_PARTENAIRE'
      else null
    end;
    if rule_key is not null then
      select montant into amount from public.grille_remuneration
      where code_regle = rule_key and actif order by updated_at desc limit 1;
    end if;
    amount := coalesce(amount,0);
    if amount > 0 then
      insert into public.commissions
        (profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,
         periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
      values
        (pid,p.plantation_id,'acquisition',base_amount,0,amount,
         coalesce(p.date_paiement::date,current_date),'validee',
         coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,c.id,0,1)
      on conflict (client_id) where type_commission='acquisition' and client_id is not null do nothing;
    end if;
    perform public.recalculer_portefeuilles_commissions();
    return;
  end if;

  if upper(coalesce(p.type_paiement,'')) <> 'MENSUALITE' or kind = 'inconnu' then return; end if;
  select id into existing_id
  from public.commissions
  where paiement_id = p.id and type_commission = 'recouvrement_mensuel'
  limit 1;

  -- Do not recalculate an existing monthly commission; keep the original rate and amount.
  if existing_id is not null then
    perform public.recalculer_portefeuilles_commissions();
    return;
  end if;

  if kind = 'partenaire' then
    if coalesce(p.numero_echeance,0) > 0 then
      yr := ceil(p.numero_echeance::numeric / 12.0)::integer;
    elsif c.contrat_debut_at is not null then
      yr := greatest(1, extract(year from age(coalesce(p.date_paiement::date,current_date),c.contrat_debut_at))::integer + 1);
    else
      yr := 1;
    end if;
    yr := greatest(1,least(4,yr));
    rule_key := case when yr <= 3 then 'COMMERCIAL_REC_PARTENAIRE_AN' || yr::text else 'COMMERCIAL_REC_PARTENAIRE_AN3' end;
  elsif kind = 'flexible' then
    rule_key := 'COMMERCIAL_REC_FLEXIBLE';
    yr := 1;
  else
    rule_key := 'COMMERCIAL_REC_ESSENTIEL';
    yr := 1;
  end if;

  select coalesce(taux_pourcentage,0) into rate
  from public.grille_remuneration
  where code_regle = rule_key and actif order by updated_at desc limit 1;
  base_amount := coalesce(p.montant_paye,p.montant,0);
  amount := round(base_amount * coalesce(rate,0) / 100.0,2);

  if amount > 0 then
    insert into public.commissions
      (profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,
       periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
    values
      (pid,p.plantation_id,'recouvrement_mensuel',base_amount,rate,amount,
       coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,c.id,rate,yr)
    on conflict (paiement_id) where type_commission='recouvrement_mensuel' and paiement_id is not null do nothing;
  end if;
  perform public.recalculer_portefeuilles_commissions();
end;
$function$;


-- MIGRATION 20261023073723 | fix_commission_payment_unique_conflict_target
CREATE OR REPLACE FUNCTION public.compute_commission_for_paiement(p_paiement_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  p record;
  c record;
  pid uuid;
  amount numeric := 0;
  base_amount numeric := 0;
  rate numeric := 0;
  offer text;
  kind text;
  existing_id uuid;
  yr integer := 1;
  rule_key text;
begin
  select * into p from public.paiements where id = p_paiement_id;
  if not found or lower(coalesce(p.statut,'')) <> 'valide' then return; end if;

  select id, commercial_id, formule_code, famille_offre, formule_nom,
         montant_total_contrat, contrat_debut_at
  into c
  from public.clients where id = p.client_id;
  if not found or c.commercial_id is null then return; end if;

  select id into pid from public.profiles where user_id = c.commercial_id and actif = true limit 1;
  if pid is null or not private.is_commercial_assignable(c.commercial_id) then return; end if;

  offer := upper(concat_ws(' ', c.formule_code, c.famille_offre, c.formule_nom));
  if offer like '%FLEXIBLE%' then
    kind := 'flexible';
  elsif offer like '%ESSENTIEL%' or offer like '%PALMTERROIR%' then
    kind := 'essentiel';
  elsif offer like '%PALMINVEST%' or offer like '%TERRAPALM%' or offer like '%TERRA PALM%' then
    kind := 'partenaire';
  else
    kind := 'inconnu';
  end if;

  if coalesce(p.est_paiement_initial,false)
     or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
    select id into existing_id
    from public.commissions
    where client_id = c.id and type_commission = 'acquisition'
    limit 1;

    -- Do not recalculate an existing sale commission; its original amount is a historical snapshot.
    if existing_id is not null then
      perform public.recalculer_portefeuilles_commissions();
      return;
    end if;

    base_amount := coalesce(c.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
    rule_key := case kind
      when 'flexible' then 'COMMERCIAL_ACQUISITION_FLEXIBLE'
      when 'essentiel' then 'COMMERCIAL_ACQUISITION_ESSENTIEL'
      when 'partenaire' then 'COMMERCIAL_ACQUISITION_PARTENAIRE'
      else null
    end;
    if rule_key is not null then
      select montant into amount from public.grille_remuneration
      where code_regle = rule_key and actif order by updated_at desc limit 1;
    end if;
    amount := coalesce(amount,0);
    if amount > 0 then
      insert into public.commissions
        (profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,
         periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
      values
        (pid,p.plantation_id,'acquisition',base_amount,0,amount,
         coalesce(p.date_paiement::date,current_date),'validee',
         coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,c.id,0,1)
      on conflict (client_id) where type_commission='acquisition' and client_id is not null do nothing;
    end if;
    perform public.recalculer_portefeuilles_commissions();
    return;
  end if;

  if upper(coalesce(p.type_paiement,'')) <> 'MENSUALITE' or kind = 'inconnu' then return; end if;
  select id into existing_id
  from public.commissions
  where paiement_id = p.id and type_commission = 'recouvrement_mensuel'
  limit 1;

  -- Do not recalculate an existing monthly commission; keep the original rate and amount.
  if existing_id is not null then
    perform public.recalculer_portefeuilles_commissions();
    return;
  end if;

  if kind = 'partenaire' then
    if coalesce(p.numero_echeance,0) > 0 then
      yr := ceil(p.numero_echeance::numeric / 12.0)::integer;
    elsif c.contrat_debut_at is not null then
      yr := greatest(1, extract(year from age(coalesce(p.date_paiement::date,current_date),c.contrat_debut_at))::integer + 1);
    else
      yr := 1;
    end if;
    yr := greatest(1,least(4,yr));
    rule_key := case when yr <= 3 then 'COMMERCIAL_REC_PARTENAIRE_AN' || yr::text else 'COMMERCIAL_REC_PARTENAIRE_AN3' end;
  elsif kind = 'flexible' then
    rule_key := 'COMMERCIAL_REC_FLEXIBLE';
    yr := 1;
  else
    rule_key := 'COMMERCIAL_REC_ESSENTIEL';
    yr := 1;
  end if;

  select coalesce(taux_pourcentage,0) into rate
  from public.grille_remuneration
  where code_regle = rule_key and actif order by updated_at desc limit 1;
  base_amount := coalesce(p.montant_paye,p.montant,0);
  amount := round(base_amount * coalesce(rate,0) / 100.0,2);

  if amount > 0 then
    insert into public.commissions
      (profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,
       periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
    values
      (pid,p.plantation_id,'recouvrement_mensuel',base_amount,rate,amount,
       coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,c.id,rate,yr)
    on conflict (paiement_id) where paiement_id is not null do nothing;
  end if;
  perform public.recalculer_portefeuilles_commissions();
end;
$function$


-- MIGRATION 20261023075931 | set_palmterroir_formulas_to_36_months

update public.offres o
set
  montant_pi_par_ha = coalesce((o.formules_configuration->0->>'montant_pi_par_ha')::numeric, o.montant_pi_par_ha, 0),
  mensualite_par_ha = coalesce((o.formules_configuration->0->>'mensualite_par_ha')::numeric, o.mensualite_par_ha, 0),
  duree_paiement_mois = 36,
  montant_cash_par_ha = coalesce((o.formules_configuration->0->>'montant_pi_par_ha')::numeric, o.montant_pi_par_ha, 0) + coalesce((o.formules_configuration->0->>'mensualite_par_ha')::numeric, o.mensualite_par_ha, 0) * 36,
  montant_total_par_ha = coalesce((o.formules_configuration->0->>'montant_pi_par_ha')::numeric, o.montant_pi_par_ha, 0) + coalesce((o.formules_configuration->0->>'mensualite_par_ha')::numeric, o.mensualite_par_ha, 0) * 36,
  tranches_paiement = jsonb_build_array(jsonb_build_object(
    'annee', 1, 'mois_debut', 1, 'mois_fin', 36, 'mois', 36, 'type', 'mensualite_unique',
    'mensualite_par_ha', coalesce((o.formules_configuration->0->>'mensualite_par_ha')::numeric, o.mensualite_par_ha, 0),
    'total_periode_par_ha', coalesce((o.formules_configuration->0->>'mensualite_par_ha')::numeric, o.mensualite_par_ha, 0) * 36
  )),
  formules_configuration = coalesce((
    select jsonb_agg(
      f.value || jsonb_build_object(
        'duree_paiement_mois', 36,
        'tranches_paiement', jsonb_build_array(jsonb_build_object(
          'annee', 1, 'mois_debut', 1, 'mois_fin', 36, 'mois', 36,
          'type', 'mensualite_unique',
          'mensualite_par_ha', coalesce((f.value->>'mensualite_par_ha')::numeric, 0),
          'total_periode_par_ha', coalesce((f.value->>'mensualite_par_ha')::numeric, 0) * 36
        )),
        'montant_cash_par_ha', coalesce((f.value->>'montant_pi_par_ha')::numeric, 0) + coalesce((f.value->>'mensualite_par_ha')::numeric, 0) * 36,
        'montant_total_par_ha', coalesce((f.value->>'montant_pi_par_ha')::numeric, 0) + coalesce((f.value->>'mensualite_par_ha')::numeric, 0) * 36
      ) order by f.ordinality
    )
    from jsonb_array_elements(coalesce(o.formules_configuration, '[]'::jsonb)) with ordinality f(value, ordinality)
  ), '[]'::jsonb),
  updated_at = now()
where upper(coalesce(o.famille_offre, '')) = 'PALMTERROIR';


-- MIGRATION 20261023174428 | fix_internal_collaboration_rls_and_attachments
create or replace function public.internal_is_conversation_creator(p_conversation_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp as $$
 select exists(select 1 from public.internal_conversations c where c.id=p_conversation_id and c.created_by_profile_id=public.internal_current_profile_id());
$$;
drop policy if exists internal_members_insert on public.internal_conversation_members;
create policy internal_members_insert on public.internal_conversation_members for insert to authenticated
with check (public.internal_is_conversation_creator(conversation_id) and exists(select 1 from public.profiles p where p.id=internal_conversation_members.profile_id and coalesce(p.actif,false)=true and p.user_id is not null));
drop policy if exists internal_members_delete on public.internal_conversation_members;
create policy internal_members_delete on public.internal_conversation_members for delete to authenticated using (public.internal_is_conversation_creator(conversation_id));
create or replace function public.workspace_list_collaborators()
returns table(id uuid, nom_complet text, email text, poste text) language sql stable security definer set search_path=public,pg_temp as $$
 select p.id,p.nom_complet,p.email,p.poste from public.profiles p where coalesce(p.actif,false)=true and p.user_id is not null and public.workspace_current_profile_id() is not null order by p.nom_complet;
$$;
create or replace function public.workspace_list_roles()
returns table(code text, nom text, court text) language sql stable security definer set search_path=public,pg_temp as $$
 select r.code,r.nom,r.court from public.app_roles r where coalesce(r.actif,true)=true and public.workspace_current_profile_id() is not null order by r.niveau nulls last,r.nom;
$$;
create or replace function public.workspace_list_collaborators_with_roles()
returns table(id uuid, nom_complet text, email text, poste text, role_codes text[], role_names text[]) language sql stable security definer set search_path=public,pg_temp as $$
 select p.id,p.nom_complet,p.email,p.poste,
 coalesce(array_agg(distinct ur.role) filter(where ur.role is not null),'{}'::text[]),
 coalesce(array_agg(distinct ar.nom) filter(where ar.nom is not null),'{}'::text[])
 from public.profiles p left join public.user_roles ur on ur.user_id=p.user_id
 left join public.app_roles ar on lower(ar.code)=lower(ur.role)
 where coalesce(p.actif,false)=true and p.user_id is not null and public.workspace_current_profile_id() is not null
 group by p.id,p.nom_complet,p.email,p.poste order by p.nom_complet;
$$;
create or replace function public.internal_create_conversation(p_conversation_type text,p_title text,p_member_profile_ids uuid[])
returns table(id uuid,conversation_type text,title text,last_message_at timestamptz,created_by_profile_id uuid)
language plpgsql security definer set search_path=public,pg_temp as $$
declare v_profile_id uuid:=public.internal_current_profile_id(); v_conversation_id uuid; v_targets uuid[]; v_member_count integer;
begin
 if v_profile_id is null then raise exception 'Profil utilisateur actif introuvable.'; end if;
 if p_conversation_type not in ('direct','group','channel') then raise exception 'Type de conversation invalide.'; end if;
 select array_agg(distinct target_id) into v_targets from unnest(coalesce(p_member_profile_ids,'{}'::uuid[])||array[v_profile_id]) as u(target_id);
 v_member_count:=coalesce(array_length(v_targets,1),0);
 if p_conversation_type='direct' and v_member_count<>2 then raise exception 'Une conversation privée doit contenir deux utilisateurs.'; end if;
 if p_conversation_type in ('group','channel') and v_member_count<2 then raise exception 'Ajoutez au moins un autre utilisateur.'; end if;
 if exists(select 1 from unnest(v_targets) as u(target_id) where not exists(select 1 from public.profiles p where p.id=u.target_id and coalesce(p.actif,false)=true and p.user_id is not null)) then raise exception 'Un participant sélectionné est inactif ou indisponible.'; end if;
 insert into public.internal_conversations(conversation_type,title,created_by_profile_id) values(p_conversation_type,nullif(trim(p_title),''),v_profile_id) returning internal_conversations.id into v_conversation_id;
 insert into public.internal_conversation_members(conversation_id,profile_id,member_role) select v_conversation_id,u.target_id,case when u.target_id=v_profile_id then 'owner' else 'member' end from unnest(v_targets) as u(target_id);
 return query select c.id,c.conversation_type,c.title,c.last_message_at,c.created_by_profile_id from public.internal_conversations c where c.id=v_conversation_id;
end; $$;
create table if not exists public.internal_message_attachments(id uuid primary key default gen_random_uuid(),message_id uuid not null references public.internal_messages(id) on delete cascade,conversation_id uuid not null references public.internal_conversations(id) on delete cascade,uploaded_by_profile_id uuid not null references public.profiles(id),storage_path text not null,file_name text not null,mime_type text,file_size bigint not null default 0 check(file_size>=0),created_at timestamptz not null default now());
alter table public.internal_message_attachments enable row level security;
drop policy if exists internal_message_attachments_read on public.internal_message_attachments;
create policy internal_message_attachments_read on public.internal_message_attachments for select to authenticated using(public.internal_is_conversation_member(conversation_id));
drop policy if exists internal_message_attachments_insert on public.internal_message_attachments;
create policy internal_message_attachments_insert on public.internal_message_attachments for insert to authenticated with check(uploaded_by_profile_id=public.internal_current_profile_id() and public.internal_is_conversation_member(conversation_id) and exists(select 1 from public.internal_messages m where m.id=message_id and m.conversation_id=internal_message_attachments.conversation_id and m.sender_profile_id=public.internal_current_profile_id()));
create table if not exists public.internal_meeting_attachments(id uuid primary key default gen_random_uuid(),meeting_id uuid not null references public.internal_meetings(id) on delete cascade,uploaded_by_profile_id uuid not null references public.profiles(id),storage_path text not null,file_name text not null,mime_type text,file_size bigint not null default 0 check(file_size>=0),created_at timestamptz not null default now());
alter table public.internal_meeting_attachments enable row level security;
drop policy if exists internal_meeting_attachments_read on public.internal_meeting_attachments;
create policy internal_meeting_attachments_read on public.internal_meeting_attachments for select to authenticated using(public.internal_can_read_meeting(meeting_id));
drop policy if exists internal_meeting_attachments_insert on public.internal_meeting_attachments;
create policy internal_meeting_attachments_insert on public.internal_meeting_attachments for insert to authenticated with check(uploaded_by_profile_id=public.internal_current_profile_id() and exists(select 1 from public.internal_meetings m where m.id=meeting_id and m.created_by_profile_id=public.internal_current_profile_id()));
grant execute on function public.internal_is_conversation_creator(uuid) to authenticated;
grant execute on function public.workspace_list_collaborators() to authenticated;
grant execute on function public.workspace_list_roles() to authenticated;
grant execute on function public.workspace_list_collaborators_with_roles() to authenticated;
grant execute on function public.internal_create_conversation(text,text,uuid[]) to authenticated;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('workspace-attachments','workspace-attachments',false,52428800,array['application/pdf','image/jpeg','image/png','image/webp','text/plain','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.ms-powerpoint','application/vnd.openxmlformats-officedocument.presentationml.presentation','application/zip']) on conflict(id) do update set public=false,file_size_limit=52428800,allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists workspace_attachments_read on storage.objects;
create policy workspace_attachments_read on storage.objects for select to authenticated using(bucket_id='workspace-attachments' and ((exists(select 1 from public.internal_message_attachments a where a.storage_path=name and public.internal_is_conversation_member(a.conversation_id)) or exists(select 1 from public.internal_meeting_attachments a where a.storage_path=name and public.internal_can_read_meeting(a.meeting_id)))));
drop policy if exists workspace_attachments_insert on storage.objects;
create policy workspace_attachments_insert on storage.objects for insert to authenticated with check(bucket_id='workspace-attachments' and (storage.foldername(name))[1]=public.internal_current_profile_id()::text);

-- MIGRATION 20261023174601 | finance_all_staff_picker
create or replace function public.workspace_list_finance_users()
returns table(id uuid, nom_complet text, email text, poste text, relation_rh text, actif boolean, salaire_base numeric, role_codes text[], role_names text[])
language sql stable security definer set search_path=public,pg_temp as $$
 select p.id,p.nom_complet,p.email,p.poste,p.relation_rh,p.actif,p.salaire_base,
 coalesce(array_agg(distinct ur.role) filter(where ur.role is not null),'{}'::text[]),
 coalesce(array_agg(distinct ar.nom) filter(where ar.nom is not null),'{}'::text[])
 from public.profiles p left join public.user_roles ur on ur.user_id=p.user_id
 left join public.app_roles ar on lower(ar.code)=lower(ur.role)
 where p.user_id is not null and public.workspace_current_profile_id() is not null
 group by p.id,p.nom_complet,p.email,p.poste,p.relation_rh,p.actif,p.salaire_base
 order by p.nom_complet;
$$;
grant execute on function public.workspace_list_finance_users() to authenticated;

-- MIGRATION 20261023174716 | workspace_finance_communication_fixes
create or replace function public.finance_list_active_profiles()
returns table(id uuid, nom_complet text, email text, poste text, relation_rh text, actif boolean, salaire_base numeric)
language sql stable security definer set search_path = public, pg_temp
as $$
 select p.id,p.nom_complet,p.email,p.poste,p.relation_rh,p.actif,p.salaire_base
 from public.profiles p where coalesce(p.actif,false)=true and p.user_id is not null
 and (exists(select 1 from public.user_roles ur where ur.user_id=auth.uid() and lower(ur.role) in ('pdg','dg','admin','super_admin','finance','comptabilite','comptable','rh','responsable_rh'))
      or public.workspace_current_profile_id() is not null)
 order by p.nom_complet
$$;
revoke all on function public.finance_list_active_profiles() from public, anon;
grant execute on function public.finance_list_active_profiles() to authenticated;

create or replace function public.internal_can_manage_conversation_members(p_conversation_id uuid)
returns boolean language sql stable security definer set search_path = public, pg_temp
as $$ select exists(select 1 from public.internal_conversations c where c.id=p_conversation_id and c.created_by_profile_id=public.internal_current_profile_id()) $$;
revoke all on function public.internal_can_manage_conversation_members(uuid) from public, anon;
grant execute on function public.internal_can_manage_conversation_members(uuid) to authenticated;

drop policy if exists internal_members_insert on public.internal_conversation_members;
create policy internal_members_insert on public.internal_conversation_members for insert to authenticated
with check (public.internal_can_manage_conversation_members(conversation_id) and exists(select 1 from public.profiles p where p.id=profile_id and coalesce(p.actif,false)=true and p.user_id is not null));
drop policy if exists internal_members_delete on public.internal_conversation_members;
create policy internal_members_delete on public.internal_conversation_members for delete to authenticated using (public.internal_can_manage_conversation_members(conversation_id));

drop policy if exists internal_message_attachments_insert on public.internal_message_attachments;
create policy internal_message_attachments_insert on public.internal_message_attachments for insert to authenticated
with check (uploaded_by_profile_id=public.internal_current_profile_id() and public.internal_is_conversation_member(conversation_id)
 and exists(select 1 from public.internal_messages m where m.id=message_id and m.conversation_id=internal_message_attachments.conversation_id and m.sender_profile_id=public.internal_current_profile_id()));
drop policy if exists internal_message_attachments_read on public.internal_message_attachments;
create policy internal_message_attachments_read on public.internal_message_attachments for select to authenticated using (public.internal_is_conversation_member(conversation_id));

insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('internal-message-attachments','internal-message-attachments',false,26214400,array['application/pdf','image/jpeg','image/png','image/webp','text/plain','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document','application/vnd.ms-excel','application/vnd.openxmlformats-officedocument.spreadsheetml.sheet','application/vnd.ms-powerpoint','application/vnd.openxmlformats-officedocument.presentationml.presentation','application/zip'])
on conflict (id) do update set public=false,file_size_limit=26214400;
drop policy if exists internal_message_files_read on storage.objects;
create policy internal_message_files_read on storage.objects for select to authenticated using (bucket_id='internal-message-attachments' and exists(select 1 from public.internal_message_attachments a where a.storage_path=storage.objects.name and public.internal_is_conversation_member(a.conversation_id)));
drop policy if exists internal_message_files_insert on storage.objects;
create policy internal_message_files_insert on storage.objects for insert to authenticated with check (bucket_id='internal-message-attachments' and (storage.foldername(name))[1]=public.internal_current_profile_id()::text);


-- MIGRATION 20261023175019 | workspace_meeting_attachment_access
drop policy if exists internal_workspace_files_read on storage.objects;
create policy internal_workspace_files_read on storage.objects for select to authenticated
using (
 bucket_id='internal-message-attachments'
 and (
   exists(select 1 from public.internal_message_attachments a where a.storage_path=storage.objects.name and public.internal_is_conversation_member(a.conversation_id))
   or exists(select 1 from public.internal_meeting_attachments a where a.storage_path=storage.objects.name and public.internal_can_read_meeting(a.meeting_id))
 )
);

-- MIGRATION 20261023175341 | workspace_team_invites
create or replace function public.workspace_list_teams_with_members()
returns table(id uuid, nom text, member_profile_ids uuid[])
language sql stable security definer set search_path=public,pg_temp
as $$
 select e.id,e.nom,coalesce(array_agg(distinct em.profile_id) filter(where em.profile_id is not null),'{}'::uuid[])
 from public.equipes e left join public.equipe_membres em on em.equipe_id=e.id
 where coalesce(e.actif,true)=true and public.workspace_current_profile_id() is not null
 group by e.id,e.nom order by e.nom
$$;
revoke all on function public.workspace_list_teams_with_members() from public,anon;
grant execute on function public.workspace_list_teams_with_members() to authenticated;


-- MIGRATION 20261023175512 | internal_meetings_atomic_creation
create or replace function public.internal_create_meeting(
  p_title text,
  p_description text,
  p_agenda text,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_provider_room_id text,
  p_join_url text,
  p_participant_profile_ids uuid[]
)
returns table(id uuid,title text,description text,agenda text,starts_at timestamptz,ends_at timestamptz,status text,provider text,join_url text,created_by_profile_id uuid)
language plpgsql security definer set search_path=public,pg_temp
as $$
declare v_profile_id uuid:=public.internal_current_profile_id(); v_meeting_id uuid; v_targets uuid[];
begin
 if v_profile_id is null then raise exception 'Profil utilisateur actif introuvable.'; end if;
 if nullif(trim(p_title),'') is null then raise exception 'Le titre de la réunion est obligatoire.'; end if;
 if p_starts_at is null or p_ends_at is null or p_ends_at<=p_starts_at then raise exception 'Les horaires de la réunion sont invalides.'; end if;
 select array_agg(distinct target_id) into v_targets from unnest(coalesce(p_participant_profile_ids,'{}'::uuid[])||array[v_profile_id]) as u(target_id);
 if exists(select 1 from unnest(v_targets) as u(target_id) where not exists(select 1 from public.profiles p where p.id=u.target_id and coalesce(p.actif,false)=true and p.user_id is not null)) then
   raise exception 'Un participant sélectionné est inactif ou indisponible.';
 end if;
 insert into public.internal_meetings(title,description,agenda,starts_at,ends_at,provider,provider_room_id,join_url,created_by_profile_id)
 values(trim(p_title),nullif(trim(p_description),''),nullif(trim(p_agenda),''),p_starts_at,p_ends_at,'external',nullif(p_provider_room_id,''),nullif(p_join_url,''),v_profile_id)
 returning internal_meetings.id into v_meeting_id;
 insert into public.internal_meeting_participants(meeting_id,profile_id,participant_role,response)
 select v_meeting_id,u.target_id,case when u.target_id=v_profile_id then 'host' else 'participant' end,case when u.target_id=v_profile_id then 'accepted' else 'pending' end
 from unnest(v_targets) as u(target_id);
 return query select m.id,m.title,m.description,m.agenda,m.starts_at,m.ends_at,m.status,m.provider,m.join_url,m.created_by_profile_id from public.internal_meetings m where m.id=v_meeting_id;
end; $$;
revoke all on function public.internal_create_meeting(text,text,text,timestamptz,timestamptz,text,text,uuid[]) from public,anon;
grant execute on function public.internal_create_meeting(text,text,text,timestamptz,timestamptz,text,text,uuid[]) to authenticated;

-- MIGRATION 20261023185940 | workspace_collaborator_role_arrays_fix
drop function if exists public.workspace_list_collaborators_with_roles();
create function public.workspace_list_collaborators_with_roles()
returns table(id uuid, nom_complet text, email text, poste text, role_codes text[], role_names text[])
language sql stable security definer set search_path=public,pg_temp
as $$
 select p.id,p.nom_complet,p.email,p.poste,
        coalesce(array_agg(distinct ur.role) filter(where ur.role is not null),'{}'::text[]) as role_codes,
        coalesce(array_agg(distinct ar.nom) filter(where ar.nom is not null),'{}'::text[]) as role_names
 from public.profiles p
 left join public.user_roles ur on ur.user_id=p.user_id
 left join public.app_roles ar on lower(ar.code)=lower(ur.role)
 where coalesce(p.actif,false)=true and p.user_id is not null
   and public.workspace_current_profile_id() is not null
 group by p.id,p.nom_complet,p.email,p.poste
 order by p.nom_complet
$$;
revoke all on function public.workspace_list_collaborators_with_roles() from public,anon;
grant execute on function public.workspace_list_collaborators_with_roles() to authenticated;

-- MIGRATION 20261023185951 | workspace_collaborator_role_arrays_alignment
drop function if exists public.workspace_list_collaborators_with_roles();
create function public.workspace_list_collaborators_with_roles()
returns table(id uuid, nom_complet text, email text, poste text, role_codes text[], role_names text[])
language sql stable security definer set search_path=public,pg_temp
as $$
 select p.id,p.nom_complet,p.email,p.poste,
        coalesce(r.role_codes,'{}'::text[]),coalesce(r.role_names,'{}'::text[])
 from public.profiles p
 left join lateral (
   select array_agg(ur.role order by ur.role) as role_codes,
          array_agg(coalesce(ar.nom,ur.role) order by ur.role) as role_names
   from public.user_roles ur
   left join public.app_roles ar on lower(ar.code)=lower(ur.role)
   where ur.user_id=p.user_id
 ) r on true
 where coalesce(p.actif,false)=true and p.user_id is not null
   and public.workspace_current_profile_id() is not null
 order by p.nom_complet
$$;
revoke all on function public.workspace_list_collaborators_with_roles() from public,anon;
grant execute on function public.workspace_list_collaborators_with_roles() to authenticated;

-- MIGRATION 20261023191004 | public_card_verification_photo
-- Public card verification is served only by the verifier-carte Edge Function.
-- Keep the RPC restricted to service_role and return only the fields required by the public verification card.
DROP FUNCTION IF EXISTS public.verifier_carte(text);

CREATE FUNCTION public.verifier_carte(_code text)
RETURNS TABLE(
  matricule text,
  nom_complet text,
  poste text,
  type_contrat text,
  date_expiration date,
  statut text,
  valide boolean,
  role_code text,
  date_delivrance date,
  photo_url text,
  photo_bucket text
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  SELECT
    c.matricule,
    p.nom_complet,
    COALESCE(c.poste, p.poste),
    c.type_contrat,
    c.date_expiration,
    c.statut,
    (
      c.statut = 'active'
      AND (
        lower(COALESCE(c.role_code, '')) = 'pdg'
        OR c.date_expiration IS NULL
        OR c.date_expiration >= current_date
      )
    ) AS valide,
    c.role_code,
    c.date_delivrance,
    COALESCE(NULLIF(c.photo_url, ''), NULLIF(p.photo_url, '')) AS photo_url,
    CASE
      WHEN NULLIF(c.photo_url, '') IS NOT NULL THEN 'cartes-personnel'
      WHEN NULLIF(p.photo_url, '') IS NOT NULL THEN 'photos-profils'
      ELSE NULL
    END AS photo_bucket
  FROM public.cartes_personnel AS c
  JOIN public.profiles AS p ON p.id = c.profile_id
  WHERE length(_code) BETWEEN 6 AND 64
    AND lower(c.code_verification) = lower(_code)
  LIMIT 1;
$function$;

REVOKE ALL ON FUNCTION public.verifier_carte(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.verifier_carte(text) FROM anon;
REVOKE ALL ON FUNCTION public.verifier_carte(text) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.verifier_carte(text) TO service_role;

-- MIGRATION 20261023210557 | reconcile_parcel_availability_with_active_plantings
-- Reconcile parcel availability with validated active plantation records.
WITH planted AS (
  SELECT p.parcelle_id,
         LEAST(GREATEST(0::numeric, COALESCE(pa.surface_totale_ha, 0)),
           SUM(GREATEST(0::numeric, COALESCE(p.surface_reellement_plantee, p.superficie_activee, p.superficie_ha, 0)))) AS planted_ha,
         GREATEST(0::numeric, COALESCE(pa.surface_totale_ha, 0)) AS total_ha
  FROM public.plantations p
  JOIN public.parcelles pa ON pa.id = p.parcelle_id
  JOIN public.clients c ON c.id = p.client_id
  WHERE LOWER(COALESCE(p.statut_global, '')) IN ('actif','active','plantee','plantée','en_cours')
    AND LOWER(COALESCE(c.validation_statut, c.statut, '')) IN ('valide','validee','validé','validée','actif','active')
  GROUP BY p.parcelle_id, pa.surface_totale_ha
)
UPDATE public.parcelles pa
SET surface_disponible_ha = GREATEST(0::numeric, planted.total_ha - planted.planted_ha),
    statut = CASE WHEN planted.planted_ha >= planted.total_ha AND planted.total_ha > 0 THEN 'saturee'
                  WHEN planted.planted_ha > 0 THEN 'partiellement_attribuee'
                  ELSE pa.statut END,
    updated_at = NOW()
FROM planted
WHERE pa.id = planted.parcelle_id
  AND (pa.surface_disponible_ha IS DISTINCT FROM GREATEST(0::numeric, planted.total_ha - planted.planted_ha)
       OR (planted.planted_ha >= planted.total_ha AND planted.total_ha > 0 AND pa.statut <> 'saturee'));

-- MIGRATION 20261023231841 | consolider_ventes_dans_clients
begin;

-- Consolidate the authoritative sale/offer data onto the one client record.
alter table public.clients
  add column if not exists offre_code text,
  add column if not exists offre_nom text,
  add column if not exists gestion_type text,
  add column if not exists necessite_foncier_client boolean,
  add column if not exists superficie_ha numeric,
  add column if not exists lot_id uuid,
  add column if not exists montant_pi_par_ha numeric,
  add column if not exists montant_pi_total numeric,
  add column if not exists montant_total_par_ha numeric,
  add column if not exists mensualite_par_ha numeric,
  add column if not exists duree_paiement_mois integer,
  add column if not exists echeancier jsonb,
  add column if not exists statut_technique text,
  add column if not exists notes text,
  add column if not exists metadata jsonb;

update public.clients c
set offre_id = coalesce(c.offre_id, a.offre_id),
    offre_code = coalesce(c.offre_code, a.offre_code),
    offre_nom = coalesce(c.offre_nom, a.offre_nom),
    famille_offre = coalesce(c.famille_offre, a.famille_offre),
    formule_code = coalesce(c.formule_code, a.formule_code),
    formule_nom = coalesce(c.formule_nom, a.formule_nom),
    gestion_type = coalesce(c.gestion_type, a.gestion_type),
    necessite_foncier_client = coalesce(c.necessite_foncier_client, a.necessite_foncier_client),
    superficie_ha = coalesce(c.superficie_ha, a.superficie_ha),
    parcelle_id = coalesce(c.parcelle_id, a.parcelle_id),
    lot_id = coalesce(c.lot_id, a.lot_id),
    mode_paiement = coalesce(c.mode_paiement, a.mode_paiement),
    montant_pi_par_ha = coalesce(c.montant_pi_par_ha, a.montant_pi_par_ha),
    montant_pi_total = coalesce(c.montant_pi_total, a.montant_pi_total),
    montant_total_par_ha = coalesce(c.montant_total_par_ha, a.montant_total_par_ha),
    montant_total_contrat = coalesce(c.montant_total_contrat, a.montant_total_contrat),
    mensualite_par_ha = coalesce(c.mensualite_par_ha, a.mensualite_par_ha),
    mensualite_montant = coalesce(c.mensualite_montant, a.mensualite_montant),
    duree_paiement_mois = coalesce(c.duree_paiement_mois, a.duree_paiement_mois),
    echeancier = coalesce(c.echeancier, a.echeancier),
    promotion_id = coalesce(c.promotion_id, a.promotion_id),
    montant_promo_applique = coalesce(c.montant_promo_applique, a.montant_promo_applique),
    statut = coalesce(nullif(c.statut,''), a.statut),
    statut_technique = coalesce(c.statut_technique, a.statut_technique),
    notes = coalesce(c.notes, a.notes),
    metadata = coalesce(c.metadata, a.metadata),
    created_by = coalesce(c.created_by, a.created_by),
    validation_statut = coalesce(c.validation_statut, a.validation_statut),
    validation_commentaire = coalesce(c.validation_commentaire, a.validation_commentaire),
    validation_demande_at = coalesce(c.validation_demande_at, a.validation_demande_at),
    validation_par = coalesce(c.validation_par, a.validation_par),
    validation_at = coalesce(c.validation_at, a.validation_at),
    updated_at = greatest(c.updated_at, a.updated_at)
from public.acquisitions a
where c.id = a.client_id;

-- Make client_id the durable relationship for records that currently reference an acquisition.
update public.acquisition_lots x set client_id = a.client_id
from public.acquisitions a where x.acquisition_id = a.id and (x.client_id is null or x.client_id <> a.client_id);
update public.interventions_techniques x set client_id = a.client_id
from public.acquisitions a where x.acquisition_id = a.id and (x.client_id is null or x.client_id <> a.client_id);
update public.lots_hectares x set client_id = a.client_id
from public.acquisitions a where x.acquisition_id = a.id and (x.client_id is null or x.client_id <> a.client_id);
update public.paiements x set client_id = a.client_id
from public.acquisitions a where x.acquisition_id = a.id and (x.client_id is null or x.client_id <> a.client_id);
update public.plantations x set client_id = a.client_id
from public.acquisitions a where x.acquisition_id = a.id and (x.client_id is null or x.client_id <> a.client_id);

commit;

-- MIGRATION 20261023231931 | canonical_client_records_and_local_drafts
BEGIN;

-- Les acquisitions issues du parcours client sont des attributs du dossier client,
-- pas une seconde fiche personne. Conserver tous les champs utiles sur clients.
UPDATE public.clients c
SET
  offre_id = COALESCE(c.offre_id, a.offre_id),
  offre_code = COALESCE(c.offre_code, a.offre_code),
  offre_nom = COALESCE(c.offre_nom, a.offre_nom),
  famille_offre = COALESCE(c.famille_offre, a.famille_offre),
  formule_code = COALESCE(c.formule_code, a.formule_code),
  formule_nom = COALESCE(c.formule_nom, a.formule_nom),
  gestion_type = COALESCE(c.gestion_type, a.gestion_type),
  necessite_foncier_client = COALESCE(c.necessite_foncier_client, a.necessite_foncier_client),
  superficie_ha = COALESCE(c.superficie_ha, a.superficie_ha),
  total_hectares = COALESCE(c.total_hectares, a.superficie_ha),
  parcelle_id = COALESCE(c.parcelle_id, a.parcelle_id),
  lot_id = COALESCE(c.lot_id, a.lot_id),
  mode_paiement = COALESCE(c.mode_paiement, a.mode_paiement),
  montant_pi_par_ha = COALESCE(c.montant_pi_par_ha, a.montant_pi_par_ha),
  montant_pi_total = COALESCE(c.montant_pi_total, a.montant_pi_total),
  montant_total_par_ha = COALESCE(c.montant_total_par_ha, a.montant_total_par_ha),
  montant_total_contrat = COALESCE(c.montant_total_contrat, a.montant_total_contrat),
  mensualite_par_ha = COALESCE(c.mensualite_par_ha, a.mensualite_par_ha),
  mensualite_montant = COALESCE(c.mensualite_montant, a.mensualite_montant),
  duree_paiement_mois = COALESCE(c.duree_paiement_mois, a.duree_paiement_mois),
  echeancier = COALESCE(c.echeancier, a.echeancier),
  promotion_id = COALESCE(c.promotion_id, a.promotion_id),
  montant_promo_applique = COALESCE(c.montant_promo_applique, a.montant_promo_applique),
  statut_technique = COALESCE(c.statut_technique, a.statut_technique),
  notes = COALESCE(c.notes, a.notes),
  metadata = COALESCE(c.metadata, '{}'::jsonb) || COALESCE(a.metadata, '{}'::jsonb),
  validation_statut = COALESCE(c.validation_statut, a.validation_statut),
  validation_commentaire = COALESCE(c.validation_commentaire, a.validation_commentaire),
  validation_demande_at = COALESCE(c.validation_demande_at, a.validation_demande_at),
  validation_par = COALESCE(c.validation_par, a.validation_par),
  validation_at = COALESCE(c.validation_at, a.validation_at),
  updated_at = GREATEST(c.updated_at, a.updated_at)
FROM public.acquisitions a
WHERE a.client_id = c.id;

-- Les brouillons ne sont plus persistés côté serveur. Le formulaire les conserve
-- désormais dans le stockage local de l'appareil.
DROP TABLE IF EXISTS public.acquisitions_brouillon;

COMMIT;

-- MIGRATION 20261024122257 | correct_initial_commission_and_plantation_snapshots
update public.paiements set montant=1000,montant_paye=1000,notes='Montant contractuel corrigé à 1 000 FCFA selon confirmation de la Direction; paiement intégral.' where client_id=(select id from public.clients where id_unique='AC_C000005' and upper(nom_complet)='KOUAKOU KONAN DONALD') and statut='valide' and type_paiement='PI';
update public.acquisitions set montant_pi_par_ha=1000,montant_pi_total=1000,montant_total_par_ha=1000,montant_total_contrat=1000,mensualite_par_ha=0,mensualite_montant=0,echeancier='[]'::jsonb,updated_at=now() where client_id=(select id from public.clients where id_unique='AC_C000005' and upper(nom_complet)='KOUAKOU KONAN DONALD');
update public.clients set montant_pi_par_ha=1000,montant_pi_total=1000,montant_total_par_ha=1000,montant_total_contrat=1000,paiement_initial_montant=1000,mensualite_montant=0,contrat_solde_at=coalesce(contrat_solde_at,now()),updated_at=now() where id_unique='AC_C000005' and upper(nom_complet)='KOUAKOU KONAN DONALD';
update public.plantations p set surface_reellement_plantee=coalesce(nullif(p.surface_reellement_plantee,0),p.superficie_ha),nombre_plants_mis_en_terre=coalesce(nullif(p.nombre_plants_mis_en_terre,0),round(coalesce(p.superficie_ha,0)*143)::integer),date_plantation=coalesce(p.date_plantation,p.date_activation),statut=case when p.statut in ('en_attente','brouillon','a_valider') then 'actif' else p.statut end,statut_global=case when p.statut_global in ('en_attente','brouillon','a_valider') then 'actif' else coalesce(p.statut_global,p.statut,'actif') end,updated_at=now() from public.clients c where c.id=p.client_id and c.id_unique <> 'AC_C000001' and coalesce(c.nom_complet,'') not ilike '%BERTIN%';
update public.plantations p set acquisition_id=a.id,updated_at=now() from public.acquisitions a where a.client_id=p.client_id and p.acquisition_id is distinct from a.id;
update public.commissions set montant_commission=10000,date_calcul=now() where lower(coalesce(type_commission,''))='acquisition' and client_id is not null and lower(coalesce(statut,'')) <> 'annule';
select public.recalculer_portefeuilles_commissions();

-- MIGRATION 20261024122625 | finance_entry_proofs_and_technical_ticket_treatment
alter table public.finance_transactions add column if not exists proof_path text;
alter table public.finance_transactions add column if not exists proof_name text;
alter table public.tickets_techniques add column if not exists traite_par uuid references public.profiles(id) on delete set null;
alter table public.tickets_techniques add column if not exists traite_at timestamptz;
create index if not exists idx_tickets_techniques_traite_at on public.tickets_techniques(traite_at desc);


-- MIGRATION 20261024122737 | fix_agricapital_unceded_surface_calculation
-- Recalculer la part AgriCapital à partir du mode foncier, pas de valeurs historiques périmées.
create or replace function public.calculate_parcelle_surfaces()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
begin
  if coalesce(new.mode_surface,'foncier')='actif_agricole' then
    new.surface_proprietaire_ha:=new.surface_totale_ha;
    new.surface_agricapital_ha:=new.surface_totale_ha;
    new.surface_disponible_ha:=greatest(new.surface_agricapital_ha-coalesce(new.surface_attribuee_ha,0),0);
  elsif lower(coalesce(new.mode_surface,'')) in ('propriete_client','propriete','client') then
    new.surface_proprietaire_ha:=new.surface_totale_ha;
    new.surface_agricapital_ha:=0;
    new.surface_attribuee_ha:=least(coalesce(new.surface_attribuee_ha,0),new.surface_totale_ha);
    new.surface_disponible_ha:=0;
  elsif lower(coalesce(new.mode_surface,'')) in ('plante_partage','achat') then
    new.surface_proprietaire_ha:=greatest(coalesce(new.surface_proprietaire_ha,0),0);
    new.surface_agricapital_ha:=greatest(coalesce(new.surface_agricapital_ha,0),0);
    new.surface_attribuee_ha:=least(coalesce(new.surface_attribuee_ha,0),new.surface_agricapital_ha);
    new.surface_disponible_ha:=greatest(new.surface_agricapital_ha-new.surface_attribuee_ha,0);
  else
    new.surface_proprietaire_ha:=new.surface_totale_ha/2;
    new.surface_agricapital_ha:=new.surface_totale_ha/2;
    new.surface_disponible_ha:=greatest(0,new.surface_agricapital_ha-coalesce(new.surface_attribuee_ha,0));
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_parcelles_calculate_surfaces on public.parcelles;
create trigger trg_parcelles_calculate_surfaces
before insert or update of surface_totale_ha,surface_attribuee_ha,mode_surface,surface_agricapital_ha,surface_proprietaire_ha
on public.parcelles for each row execute function public.calculate_parcelle_surfaces();

-- Réappliquer la règle aux enregistrements existants.
update public.parcelles set surface_totale_ha=surface_totale_ha;


-- MIGRATION 20261024122857 | freeze_historical_commissions_after_initial_reconciliation
create or replace function public.recalculer_commissions_depuis_grille()
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $function$
begin
  if not (
    private.is_global_admin(auth.uid())
    or private.has_role(auth.uid(),'pdg')
    or private.has_role(auth.uid(),'dg')
  ) then
    raise exception 'Accès réservé à la direction pour recalculer la rémunération.';
  end if;

  -- Les commissions enregistrées sont des instantanés historiques.
  -- La grille s'applique aux nouvelles ventes, nouveaux paiements et nouvelles interventions.
  -- Cette fonction ne réécrit donc plus aucun montant historique.
  perform public.recalculer_portefeuilles_commissions();
  return jsonb_build_object(
    'ok',true,
    'historique_modifie',false,
    'message','Les commissions historiques sont conservées; les nouvelles opérations utilisent la grille actuelle.'
  );
end;
$function$;
revoke all on function public.recalculer_commissions_depuis_grille() from public, anon;
grant execute on function public.recalculer_commissions_depuis_grille() to authenticated;

-- MIGRATION 20261024123110 | sync_technical_ticket_treatment_from_reports
create or replace function public.sync_technical_ticket_treatment_from_report()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
begin
  if new.ticket_id is not null and lower(coalesce(new.statut,'')) in ('soumis','valide') then
    update public.tickets_techniques
    set statut='resolue',
        date_resolution=coalesce(date_resolution,now()),
        traite_at=coalesce(traite_at,now()),
        traite_par=coalesce(traite_par,new.agent_technique_id),
        resolution_note=coalesce(nullif(concat_ws(E'\n\n',new.travaux_realises,new.constat,new.observations,new.recommandations),''),resolution_note),
        updated_at=now()
    where id=new.ticket_id;
  end if;
  return new;
end;
$function$;
drop trigger if exists trg_sync_technical_ticket_treatment_from_report on public.rapports_visites_techniques;
create trigger trg_sync_technical_ticket_treatment_from_report after insert or update of statut,ticket_id on public.rapports_visites_techniques for each row execute function public.sync_technical_ticket_treatment_from_report();

-- MIGRATION 20261024145912 | correct_custom_client_pricing_and_three_available_lots
update public.offres
set formules_configuration = formules_configuration || jsonb_build_array(
  jsonb_build_object(
    'code','PALMTERROIR_PERSONNALISEE',
    'nom','Personnalisée',
    'mensualite_par_ha',3500,
    'montant_pi_par_ha',230000,
    'duree_paiement_mois',36,
    'montant_cash_par_ha',356000,
    'montant_total_par_ha',356000,
    'utilise_tarif_commun',false,
    'tranches_paiement',jsonb_build_array(jsonb_build_object('mois',36,'type','mensualite_personnalisee','annee',1,'mois_debut',1,'mois_fin',36,'mensualite_par_ha',3500,'total_periode_par_ha',126000))
  )
), updated_at=now()
where code='PALMTERROIR'
and not exists (select 1 from jsonb_array_elements(formules_configuration) f where f->>'code'='PALMTERROIR_PERSONNALISEE');

update public.clients set montant_total_contrat=356000, updated_at=now() where id_unique='AC_C000001';
update public.clients set montant_total_contrat=416000, mensualite_montant=3500, formule_code='PALMTERROIR_PERSONNALISEE', formule_nom='Personnalisée',
  paiement_personnalise=jsonb_build_object('actif',true,'motif','Formule personnalisée confirmée : mensualité de 3 500 F CFA.','offre_reference','PALMTERROIR','mensualite',jsonb_build_object('active',true,'nombre',33,'montant',3500,'date_debut','2026-12-16','date_fin','2029-08-16','decalage_mois',3),'paiement_initial',jsonb_build_object('montant_officiel',290000,'montant_verse',100000,'solde',190000)), updated_at=now()
where id_unique='AC_C000002';
update public.clients set montant_total_contrat=200000, paiement_initial_montant=200000, montant_pi_total=200000, mensualite_montant=0, mensualite_par_ha=0,
  formule_code='PALMTERROIR_PERSONNALISEE', formule_nom='Personnalisée',
  paiement_personnalise=jsonb_build_object('actif',true,'offre_reference','PALMTERROIR','motif','Montant total confirmé à 200 000 F CFA; paiement initial de 100 000 F CFA déjà validé; solde de 100 000 F CFA.','paiement_initial',jsonb_build_object('montant_officiel',200000,'montant_verse',100000,'solde',100000),'mensualite',jsonb_build_object('active',false,'nombre',0,'montant',0)), updated_at=now()
where id_unique='AC_C000003';
update public.clients set montant_total_contrat=317000, mensualite_montant=7000, mensualite_par_ha=7000,
  formule_code='PALMTERROIR_PERSONNALISEE', formule_nom='Personnalisée',
  paiement_personnalise=jsonb_build_object('actif',true,'offre_reference','PALMTERROIR','motif','Formule personnalisée confirmée : paiement initial de 65 000 F CFA et mensualité de 7 000 F CFA.','mensualite',jsonb_build_object('active',true,'nombre',36,'montant',7000,'date_debut','2026-11-01','date_fin','2029-10-01','decalage_mois',1,'regle_speciale',true)), updated_at=now()
where id_unique='AC_C000004';
update public.clients set montant_total_contrat=100000, paiement_initial_montant=100000, montant_pi_total=100000, mensualite_montant=0,
  paiement_personnalise=jsonb_build_object('mode','comptant','montant_total',100000,'offre_declaree','Personnalisée','paiement_complet',true,'motif','Montant total confirmé par la direction : 100 000 F CFA, intégralement réglé.'), updated_at=now()
where id_unique='AC_C000005';
update public.clients set montant_total_contrat=518600, mensualite_montant=12600, updated_at=now() where id_unique='AC_C000006';
update public.paiements set montant=100000, montant_paye=100000,
  notes=concat_ws(E'\n',notes,'Montant corrigé à 100 000 F CFA sur instruction explicite de la direction le 24/10/2026.'),
  updated_at=now()
where id='dc1f93b3-54f1-457d-9744-c2ba776f4784';

insert into public.lots_hectares(parcelle_id,numero_h,surface_ha,statut,reference,notes)
select 'ac75c9cd-5d8c-437b-b8b6-664d4299a40e'::uuid, n, 1, 'disponible',
       'PAR-000008-L'||lpad(n::text,2,'0'),
       'Lot AgriCapital disponible issu des 3 ha non cédés de la parcelle ZONGO BOUKARY — GONATÉ.'
from generate_series(1,3) n
where not exists (
  select 1 from public.lots_hectares l
  where l.parcelle_id='ac75c9cd-5d8c-437b-b8b6-664d4299a40e'::uuid and l.numero_h=n
);

-- MIGRATION 20261024162942 | correct_palmterroir_flexible_sales_commissions
begin;
update public.commissions cm
set montant_commission = 5000
from public.clients c
where c.id = cm.client_id
  and c.id_unique in ('AC_C000004','AC_C000006')
  and cm.type_commission = 'acquisition'
  and cm.montant_commission = 10000;
select public.recalculer_portefeuilles_commissions();
commit;

-- MIGRATION 20261024163316 | separate_client_portal_profiles_from_staff
update public.profiles p
set relation_rh = 'Client portail',
    poste = coalesce(nullif(btrim(p.poste), ''), 'Accès portail client'),
    updated_at = now()
from auth.users u
where u.id = p.user_id
  and u.email like '%@clients.agricapital.ci'
  and coalesce(p.relation_rh,'') <> 'Client portail'
  and not exists (select 1 from public.user_roles ur where ur.user_id = p.user_id);

-- MIGRATION 20261024163415 | classify_client_portal_accounts
alter table public.profiles
  add column if not exists type_compte text not null default 'interne';

update public.profiles p
set type_compte = 'client_portail'
from auth.users u
where u.id = p.user_id
  and u.email like '%@clients.agricapital.ci'
  and not exists (select 1 from public.user_roles ur where ur.user_id = p.user_id);

-- MIGRATION 20261024163543 | scope_planting_workflows_and_exempt_custom_technical_commissions
create or replace function public.sync_planting_to_acquisition()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if lower(coalesce(new.type_intervention,'')) <> 'mise_en_terre'
     or lower(coalesce(new.statut,'')) not in ('realisee','valide','validee','terminee','completed') then
    return new;
  end if;

  -- Une souscription supplémentaire doit faire évoluer uniquement sa propre acquisition.
  if new.acquisition_id is not null then
    update public.acquisitions
       set statut_technique='mise_en_terre_realisee',
           validation_statut='valide',
           updated_at=now()
     where id=new.acquisition_id and client_id=new.client_id;

    update public.plantations
       set statut='actif',
           statut_global='actif',
           date_plantation=coalesce(date_plantation,new.date_intervention),
           nombre_plants_mis_en_terre=coalesce(new.nombre_plants_realises,nombre_plants_mis_en_terre,nombre_plants),
           updated_at=now()
     where acquisition_id=new.acquisition_id;
  elsif new.plantation_id is not null then
    update public.plantations
       set statut='actif',
           statut_global='actif',
           date_plantation=coalesce(date_plantation,new.date_intervention),
           nombre_plants_mis_en_terre=coalesce(new.nombre_plants_realises,nombre_plants_mis_en_terre,nombre_plants),
           updated_at=now()
     where id=new.plantation_id and client_id=new.client_id;
  else
    -- Anciennes interventions sans acquisition : ne jamais valider toutes les souscriptions du client.
    update public.plantations
       set statut='actif',
           statut_global='actif',
           date_plantation=coalesce(date_plantation,new.date_intervention),
           nombre_plants_mis_en_terre=coalesce(new.nombre_plants_realises,nombre_plants_mis_en_terre,nombre_plants),
           updated_at=now()
     where client_id=new.client_id
       and (new.parcelle_id is null or parcelle_id=new.parcelle_id)
       and acquisition_id is null;
  end if;
  return new;
end;
$function$;

create or replace function public.generer_commission_technique_mise_en_terre()
returns trigger
language plpgsql
set search_path to 'public'
as $function$
declare
  v_client_id uuid;
  v_plantation_id uuid;
  v_profile_id uuid;
  v_montant numeric;
  v_exoneree boolean := false;
begin
  if new.statut <> 'realisee' or new.type_intervention <> 'mise_en_terre' then
    return new;
  end if;

  v_client_id := new.client_id;
  v_profile_id := new.agent_technique_id;
  if v_profile_id is null or v_client_id is null then
    return new;
  end if;

  if new.acquisition_id is not null then
    select coalesce((metadata->>'commission_technique_exoneree')::boolean,false)
      into v_exoneree
      from public.acquisitions
     where id=new.acquisition_id and client_id=new.client_id;
    if coalesce(v_exoneree,false) then
      return new;
    end if;
    select id into v_plantation_id
      from public.plantations
     where acquisition_id=new.acquisition_id
     order by created_at desc
     limit 1;
  end if;

  v_plantation_id := coalesce(v_plantation_id,new.plantation_id);
  if v_plantation_id is null then
    select p.id into v_plantation_id
      from public.plantations p
     where p.client_id=v_client_id
       and (new.parcelle_id is null or p.parcelle_id=new.parcelle_id)
       and p.acquisition_id is null
     order by p.date_plantation desc nulls last,p.created_at desc
     limit 1;
  end if;

  select gr.montant into v_montant
    from public.grille_remuneration gr
   where gr.code_regle='TECHNIQUE_MISE_EN_TERRE' and gr.actif
   order by gr.updated_at desc
   limit 1;
  if coalesce(v_montant,0)<=0 then
    return new;
  end if;

  if not exists (
    select 1 from public.commissions c
     where c.profile_id=v_profile_id
       and c.client_id=v_client_id
       and c.type_commission='technique'
       and c.plantation_id is not distinct from v_plantation_id
       and c.statut <> 'annule'
  ) then
    insert into public.commissions(
      profile_id,plantation_id,client_id,type_commission,montant_base,
      taux_commission,montant_commission,periode,date_calcul,statut
    ) values (
      v_profile_id,v_plantation_id,v_client_id,'technique',v_montant,
      0,v_montant,coalesce(new.date_intervention,current_date),now(),'validee'
    );
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_commission_technique_mise_en_terre on public.interventions_techniques;
create trigger trg_z_commission_technique_mise_en_terre
after insert or update of statut, type_intervention, plantation_id, agent_technique_id
on public.interventions_techniques
for each row execute function public.generer_commission_technique_mise_en_terre();

-- MIGRATION 20261024163627 | allow_defrichage_in_palmterroir_prerequisites
do $$
declare
  v_definition text;
  v_updated text;
begin
  select pg_get_functiondef('public.validate_formula_technical_intervention()'::regprocedure)
    into v_definition;
  v_updated := replace(
    v_definition,
    'and new.type_intervention not in (''validation_parcelle'',''piquetage'',''trouaison'',''mise_en_terre'',''autre'')',
    'and new.type_intervention not in (''validation_parcelle'',''defrichage'',''piquetage'',''trouaison'',''mise_en_terre'',''autre'')'
  );
  if v_updated = v_definition then
    raise exception 'La règle de validation des interventions PalmTerroir a changé : correction automatique annulée.';
  end if;
  execute v_updated;
end $$;

-- MIGRATION 20261024163727 | honor_technical_commission_exemption_on_plantation_creation
do $$
declare
  v_definition text;
  v_updated text;
begin
  select pg_get_functiondef('public.generer_commission_technique_a_la_creation_plantation()'::regprocedure)
    into v_definition;
  v_updated := replace(
    v_definition,
    'v_client_id:=new.client_id; if v_client_id is null then return new; end if;',
    'v_client_id:=new.client_id; if v_client_id is null then return new; end if; if new.acquisition_id is not null and exists(select 1 from public.acquisitions a where a.id=new.acquisition_id and coalesce((a.metadata->>''commission_technique_exoneree'')::boolean,false)) then return new; end if;'
  );
  if v_updated = v_definition then
    raise exception 'La règle de commission à la création de plantation a changé : correction automatique annulée.';
  end if;
  execute v_updated;
end $$;

-- MIGRATION 20261024163840 | scope_palm_invest_activation_to_acquisition_formula
do $$
declare
  v_definition text;
  v_updated text;
begin
  select pg_get_functiondef('public.sync_palminvest_lot_activation()'::regprocedure)
    into v_definition;
  v_updated := replace(
    v_definition,
    $find$v_formula:=upper(coalesce(v_client.formule_code,''));$find$,
    $replace$if new.acquisition_id is not null then
    select upper(coalesce(a.formule_code,'')) into v_formula
      from public.acquisitions a where a.id=new.acquisition_id;
  else
    v_formula:=upper(coalesce(v_client.formule_code,''));
  end if;$replace$
  );
  if v_updated = v_definition then
    raise exception 'La règle d’activation PalmInvest a changé : correction automatique annulée.';
  end if;
  execute v_updated;
end $$;

-- MIGRATION 20261024163905 | create_emmanuel_custom_plantation_subscription
do $$
declare
  v_client public.clients%rowtype;
  v_offer public.offres%rowtype;
  v_base_parcelle public.parcelles%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_acquisition_id uuid;
  v_payment_id uuid;
  v_jean_marie_id uuid;
  v_monthly_per_ha numeric := 5600 / 0.43;
  v_pi_per_ha numeric := 20000 / 0.43;
  v_total_per_ha numeric := 87200 / 0.43;
  v_schedule jsonb;
  v_stage text;
begin
  select * into v_client from public.clients where id_unique='AC_B000001' for update;
  if v_client.id is null then raise exception 'Le dossier bénéficiaire AC_B000001 est introuvable.'; end if;
  if exists(select 1 from public.acquisitions a where a.client_id=v_client.id and a.metadata->>'source_personnalisation'='emmanuel_camp_bethel_20261024') then
    raise exception 'La souscription personnalisée d’Emmanuel existe déjà; aucune duplication créée.';
  end if;
  select * into v_offer from public.offres where code='PALMTERROIR' and actif=true limit 1;
  if v_offer.id is null then raise exception 'L’offre PalmTerroir active est introuvable.'; end if;
  if not exists(select 1 from jsonb_array_elements(coalesce(v_offer.formules_configuration,'[]'::jsonb)) f where f.value->>'code'='PALMTERROIR_PERSONNALISEE') then
    raise exception 'La formule PalmTerroir personnalisée n’est pas configurée dans les offres.';
  end if;
  select * into v_base_parcelle from public.parcelles where id_unique='PAR-000005' limit 1;
  if v_base_parcelle.id is null then raise exception 'La parcelle de référence de Kouassikankro est introuvable.'; end if;
  select id into v_jean_marie_id from public.profiles where upper(nom_complet)='YAO KONAN JEAN-MARIE' and actif=true limit 1;
  if v_jean_marie_id is null then raise exception 'Le profil technique de Yao Konan Jean-Marie est introuvable.'; end if;

  select * into v_parcelle from public.parcelles where nom='Plantation YAO KONAN EMMANUEL — Kouassikankro Camp Bethel' and mode_surface='propriete_client' limit 1;
  if v_parcelle.id is null then
    insert into public.parcelles(
      nom,surface_totale_ha,surface_proprietaire_ha,surface_agricapital_ha,surface_attribuee_ha,surface_disponible_ha,
      district_id,region_id,departement_id,sous_prefecture_id,village,mode_surface,plantation_surface_cible_ha,
      plantation_densite_plants,plantation_type_culture,statut,notes,created_by,updated_by
    ) values (
      'Plantation YAO KONAN EMMANUEL — Kouassikankro Camp Bethel',
      0.43,0.43,0,0,0,
      v_base_parcelle.district_id,v_base_parcelle.region_id,v_base_parcelle.departement_id,v_base_parcelle.sous_prefecture_id,
      'Kouassikankro — Camp Bethel','propriete_client',0.43,135,'Palmier à huile','saturee',
      'Parcelle client dédiée à la souscription personnalisée de 0,43 ha. Coordonnées GPS à compléter; site indiqué à environ 1 km de la plantation de Ferdinand.',
      v_client.created_by,v_client.created_by
    ) returning * into v_parcelle;
  else
    update public.parcelles set surface_totale_ha=0.43,surface_proprietaire_ha=0.43,surface_agricapital_ha=0,
      plantation_surface_cible_ha=0.43,plantation_densite_plants=135,plantation_type_culture='Palmier à huile',
      village='Kouassikankro — Camp Bethel',statut='saturee',updated_by=v_client.created_by,updated_at=now()
    where id=v_parcelle.id returning * into v_parcelle;
  end if;

  v_schedule:=jsonb_build_array(jsonb_build_object(
    'type','mensualite_unique','mois_debut',1,'mois_fin',12,'mois',12,
    'mensualite_par_ha',v_monthly_per_ha,'mensualite_par_ha_effective',v_monthly_per_ha,
    'total_periode_par_ha',v_monthly_per_ha*12,'total_periode_par_ha_effectif',v_monthly_per_ha*12,
    'montant_mensualite',5600,'nombre_mensualites',12
  ));

  insert into public.acquisitions(
    client_id,offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,gestion_type,
    necessite_foncier_client,superficie_ha,parcelle_id,lot_id,mode_paiement,
    montant_pi_par_ha,montant_pi_total,montant_total_par_ha,montant_total_contrat,
    mensualite_par_ha,mensualite_montant,duree_paiement_mois,echeancier,promotion_id,montant_promo_applique,
    statut,statut_technique,notes,created_by,validation_statut,validation_at,validation_par,metadata
  ) values (
    v_client.id,v_offer.id,v_offer.code,v_offer.nom,v_offer.famille_offre,'PALMTERROIR_PERSONNALISEE','Personnalisée',
    v_offer.gestion_type,true,0.43,v_parcelle.id,null,'echeancier',
    v_pi_per_ha,20000,v_total_per_ha,87200,v_monthly_per_ha,5600,12,v_schedule,null,0,
    'en_attente_activation','en_attente_intervention',
    'Souscription personnalisée additionnelle : 0,43 ha à Kouassikankro — Camp Bethel; paiement initial 20 000 F CFA puis 5 600 F CFA × 12 mois. Mise en terre déjà réalisée par Yao Konan Jean-Marie. Aucune commission technique sur cette souscription.',
    v_client.created_by,'valide',now(),v_client.created_by,
    jsonb_build_object('source_personnalisation','emmanuel_camp_bethel_20261024','commission_technique_exoneree',true,
      'personnalisation',jsonb_build_object('superficie_ha',0.43,'plants_prevus',58,'paiement_initial',20000,
      'mensualite',5600,'nombre_mensualites',12,'montant_total_contrat',87200,
      'lieu','Kouassikankro — Camp Bethel','intervention_par','YAO KONAN JEAN-MARIE'))
  ) returning id into v_acquisition_id;

  insert into public.paiements(
    client_id,acquisition_id,type_paiement,montant,montant_paye,montant_theorique,statut,mode_paiement,parcours,
    est_paiement_initial,phase,date_echeance,date_paiement,date_validation,valide_par,reference,notes,metadata,created_by,aggregateur_paiement
  ) values (
    v_client.id,v_acquisition_id,'PI',20000,20000,20000,'valide','Kkiapay','PALMTERROIR',
    true,'paiement_initial',current_date,now(),now(),v_client.created_by,'AGRICAPITAL-PI-AC_B000001-20261024',
    'Paiement initial de 20 000 F CFA déclaré payé le 24/10/2026 par la direction. Référence de transaction Kkiapay à rapprocher.',
    jsonb_build_object('source','souscription_personnalisee_direction','acquisition_id',v_acquisition_id,
      'offre_id',v_offer.id,'offre_code',v_offer.code,'formule_code','PALMTERROIR_PERSONNALISEE',
      'superficie_ha',0.43,'montant_total_contrat',87200,'commission_technique_exoneree',true),
    v_client.created_by,'kkiapay'
  ) returning id into v_payment_id;

  foreach v_stage in array array['validation_parcelle','defrichage','piquetage','trouaison','mise_en_terre']
  loop
    insert into public.interventions_techniques(
      client_id,parcelle_id,acquisition_id,agent_technique_id,type_intervention,date_intervention,
      observations,recommandations,statut,nombre_plants_prevus,nombre_plants_realises,densite_plants,contenu_client
    ) values (
      v_client.id,v_parcelle.id,v_acquisition_id,v_jean_marie_id,v_stage,current_date,
      'Étape déjà réalisée avant l’enregistrement de la souscription; régularisation confirmée par la direction. Lieu: Kouassikankro — Camp Bethel.',
      'Aucune action restante pour cette étape; conserver le rapport comme trace technique.',
      'realisee',58,case when v_stage='mise_en_terre' then 58 else null end,135,
      'Intervention réalisée par Yao Konan Jean-Marie. Commission technique exonérée sur cette souscription personnalisée.'
    );
  end loop;

  update public.plantations
     set nom='Plantation YAO KONAN EMMANUEL — Plantation 2',
         nom_plantation='Plantation YAO KONAN EMMANUEL — Plantation 2',
         superficie_ha=0.43,superficie_activee=0.43,surface_reellement_plantee=0.43,
         nombre_plants=58,nombre_plants_prevus=58,nombre_plants_mis_en_terre=58,
         densite_plants=135,densite_cible=135,date_plantation=current_date,date_activation=current_date,
         statut='actif',statut_global='actif',localite='Kouassikankro — Camp Bethel',
         village='Kouassikankro — Camp Bethel',village_nom='Kouassikankro — Camp Bethel',
         notes='0,43 ha; 58 plants mis en terre le 24/10/2026. Coordonnées GPS à compléter; environ 1 km de la plantation de Ferdinand. Souscription personnalisée sans commission technique.',
         updated_by=v_client.created_by,updated_at=now()
   where acquisition_id=v_acquisition_id;

  update public.clients set montant_total_contrat=87200,paiement_initial_montant=20000,montant_pi_total=20000,
    mensualite_montant=5600,duree_paiement_mois=12,montant_total_par_ha=v_total_per_ha,
    montant_pi_par_ha=v_pi_per_ha,mensualite_par_ha=v_monthly_per_ha,updated_by=v_client.created_by,updated_at=now()
  where id=v_client.id;

  if not exists(select 1 from public.plantations where acquisition_id=v_acquisition_id) then
    raise exception 'La plantation n’a pas été créée par le workflow technique.';
  end if;
  if exists(select 1 from public.commissions where client_id=v_client.id and plantation_id in (select id from public.plantations where acquisition_id=v_acquisition_id) and type_commission='technique' and statut<>'annule') then
    raise exception 'Une commission technique a été créée malgré l’exonération demandée.';
  end if;
end $$;

-- MIGRATION 20261024163939 | sync_parcel_coordinates_to_plantations
create or replace function public.sync_parcelle_coordinates_to_plantations()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  update public.plantations
     set localisation_gps_lat=new.localisation_gps_lat,
         localisation_gps_lng=new.localisation_gps_lng,
         latitude=new.localisation_gps_lat,
         longitude=new.localisation_gps_lng,
         polygone_gps=new.polygone_gps,
         updated_at=now()
   where parcelle_id=new.id
     and (
       localisation_gps_lat is distinct from new.localisation_gps_lat
       or localisation_gps_lng is distinct from new.localisation_gps_lng
       or polygone_gps is distinct from new.polygone_gps
     );
  return new;
end;
$function$;

drop trigger if exists trg_sync_parcelle_coordinates_to_plantations on public.parcelles;
create trigger trg_sync_parcelle_coordinates_to_plantations
after update of localisation_gps_lat, localisation_gps_lng, polygone_gps
on public.parcelles
for each row execute function public.sync_parcelle_coordinates_to_plantations();

-- MIGRATION 20261024164348 | restrict_plantation_transfer_to_pdg_and_client_relations
do $$
declare
  v_definition text;
  v_updated text;
begin
  select pg_get_functiondef('public.transfer_agricapital_plantation(uuid,uuid)'::regprocedure)
    into v_definition;
  v_updated := replace(
    v_definition,
    $find$ur.role in ('pdg','dg','admin','super_admin','responsable_operations','responsable_technique_agronomique','directeur_tc','technicien','chef_equipe_technique')$find$,
    $replace$ur.role in ('pdg','service_client','chef_equipe_service_client')$replace$
  );
  if v_updated = v_definition then
    raise exception 'La règle d’accès au transfert a changé : correction automatique annulée.';
  end if;
  execute v_updated;
end $$;

-- MIGRATION 20261024164652 | synchronize_palmterroir_custom_contracts_and_monthly_amounts
begin;
update public.clients c set offre_id=o.id,offre_code=o.code,offre_nom=o.nom,famille_offre='PALMTERROIR',formule_code='PALMTERROIR_ESSENTIELLE',formule_nom='Essentielle',montant_total_contrat=356000,paiement_initial_montant=230000,montant_pi_total=230000,mensualite_montant=3500,mensualite_par_ha=3500,duree_paiement_mois=36,updated_at=now() from public.offres o where c.id_unique='AC_C000001' and o.code='PALMTERROIR';
update public.clients c set offre_id=o.id,offre_code=o.code,offre_nom=o.nom,famille_offre='PALMTERROIR',formule_code='PALMTERROIR_PERSONNALISEE',formule_nom='Personnalisée',montant_total_contrat=416000,paiement_initial_montant=290000,montant_pi_total=290000,montant_pi_par_ha=290000,montant_total_par_ha=416000,mensualite_montant=3500,mensualite_par_ha=3500,duree_paiement_mois=36,updated_at=now() from public.offres o where c.id_unique='AC_C000002' and o.code='PALMTERROIR';
update public.clients c set offre_code='PALMTERROIR',offre_nom='PalmTerroir',famille_offre='PALMTERROIR',formule_code='PALMTERROIR_PERSONNALISEE',formule_nom='Personnalisée',montant_total_contrat=200000,paiement_initial_montant=200000,montant_pi_total=200000,montant_pi_par_ha=200000,montant_total_par_ha=200000,mensualite_montant=0,mensualite_par_ha=0,duree_paiement_mois=0,updated_at=now() where id_unique='AC_C000003';
update public.clients c set offre_code='PALMTERROIR',offre_nom='PalmTerroir',famille_offre='PALMTERROIR',formule_code='PALMTERROIR_PERSONNALISEE',formule_nom='Personnalisée',montant_total_contrat=317000,paiement_initial_montant=65000,montant_pi_total=65000,montant_pi_par_ha=65000,montant_total_par_ha=317000,mensualite_montant=7000,mensualite_par_ha=7000,duree_paiement_mois=36,updated_at=now() where id_unique='AC_C000004';
update public.clients c set offre_code='PALMTERROIR',offre_nom='PalmTerroir',famille_offre='PALMTERROIR',formule_code='PALMTERROIR_PERSONNALISEE',formule_nom='Personnalisée',montant_total_contrat=100000,paiement_initial_montant=100000,montant_pi_total=100000,montant_pi_par_ha=100000,montant_total_par_ha=100000,mensualite_montant=0,mensualite_par_ha=0,duree_paiement_mois=0,updated_at=now() where id_unique='AC_C000005';
update public.clients c set offre_code='PALMTERROIR',offre_nom='PalmTerroir',famille_offre='PALMTERROIR',formule_code='PALMTERROIR_FLEXIBLE_PLUS',formule_nom='Flexible (+)',montant_total_contrat=518600,paiement_initial_montant=65000,montant_pi_total=65000,montant_pi_par_ha=65000,montant_total_par_ha=518600,mensualite_montant=12600,mensualite_par_ha=12600,duree_paiement_mois=36,updated_at=now() where id_unique='AC_C000006';
update public.acquisitions a set formule_code='PALMTERROIR_PERSONNALISEE',formule_nom='Personnalisée',montant_pi_par_ha=200000,montant_pi_total=200000,montant_total_par_ha=200000,montant_total_contrat=200000,mensualite_par_ha=0,mensualite_montant=0,duree_paiement_mois=0,echeancier='[]'::jsonb,notes=concat_ws(E'\n',a.notes,'Tarif personnalisé confirmé par la direction : 200 000 F CFA au total, 100 000 F CFA déjà réglés, aucun paiement mensuel.'),updated_at=now() from public.clients c where c.id=a.client_id and c.id_unique='AC_C000003';
update public.acquisitions a set formule_code='PALMTERROIR_PERSONNALISEE',formule_nom='Personnalisée',montant_pi_par_ha=65000,montant_pi_total=65000,montant_total_par_ha=317000,montant_total_contrat=317000,mensualite_par_ha=7000,mensualite_montant=7000,duree_paiement_mois=36,echeancier=jsonb_build_array(jsonb_build_object('mois',12,'annee',1,'mois_debut',1,'mois_fin',12,'mensualite_par_ha',7000,'total_periode_par_ha',84000),jsonb_build_object('mois',12,'annee',2,'mois_debut',13,'mois_fin',24,'mensualite_par_ha',7000,'total_periode_par_ha',84000),jsonb_build_object('mois',12,'annee',3,'mois_debut',25,'mois_fin',36,'mensualite_par_ha',7000,'total_periode_par_ha',84000)),notes=concat_ws(E'\n',a.notes,'Tarif personnalisé confirmé par la direction : PI 65 000 F CFA puis 7 000 F CFA par mois pendant 36 mois.'),updated_at=now() from public.clients c where c.id=a.client_id and c.id_unique='AC_C000004';
update public.acquisitions a set formule_code='PALMTERROIR_PERSONNALISEE',formule_nom='Personnalisée',montant_pi_par_ha=100000,montant_pi_total=100000,montant_total_par_ha=100000,montant_total_contrat=100000,mensualite_par_ha=0,mensualite_montant=0,duree_paiement_mois=0,echeancier='[]'::jsonb,notes=concat_ws(E'\n',a.notes,'Contrat corrigé à 100 000 F CFA, intégralement payé; aucun solde ni mensualité.'),updated_at=now() from public.clients c where c.id=a.client_id and c.id_unique='AC_C000005';
update public.acquisitions a set formule_nom='Flexible (+)',montant_pi_par_ha=65000,montant_pi_total=65000,montant_total_par_ha=518600,montant_total_contrat=518600,mensualite_par_ha=12600,mensualite_montant=12600,duree_paiement_mois=36,updated_at=now() from public.clients c where c.id=a.client_id and c.id_unique='AC_C000006';
commit;

-- MIGRATION 20261024164859 | remove_obsolete_annual_schedule_labels
begin;
update public.offres o
set formules_configuration = (
  select coalesce(jsonb_agg(
    case
      when jsonb_typeof(f.value->'tranches_paiement')='array' then
        jsonb_set(
          f.value - 'annee',
          '{tranches_paiement}',
          (select coalesce(jsonb_agg(t.value - 'annee' order by t.ord),'[]'::jsonb)
             from jsonb_array_elements(f.value->'tranches_paiement') with ordinality t(value,ord)),
          true
        )
      else f.value - 'annee'
    end order by f.ord
  ),'[]'::jsonb)
  from jsonb_array_elements(o.formules_configuration) with ordinality f(value,ord)
)
where jsonb_typeof(o.formules_configuration)='array';

update public.offres o
set tranches_paiement = (
  select coalesce(jsonb_agg(t.value - 'annee' order by t.ord),'[]'::jsonb)
  from jsonb_array_elements(o.tranches_paiement) with ordinality t(value,ord)
)
where jsonb_typeof(o.tranches_paiement)='array';

update public.acquisitions a
set echeancier = (
  select coalesce(jsonb_agg(t.value - 'annee' order by t.ord),'[]'::jsonb)
  from jsonb_array_elements(a.echeancier) with ordinality t(value,ord)
)
where jsonb_typeof(a.echeancier)='array';
commit;

-- MIGRATION 20261024165031 | link_contract_documents_to_acquisitions
alter table public.documents_acquisition
  add column if not exists acquisition_id uuid references public.acquisitions(id) on delete set null;
create index if not exists idx_documents_acquisition_acquisition_id
  on public.documents_acquisition(acquisition_id);

-- MIGRATION 20261024165436 | support_multiple_consecutive_lots_for_palminvest
do $$
declare
  v_definition text;
  v_updated text;
  v_find text;
  v_replace text;
begin
  select pg_get_functiondef('public.create_client_acquisition(uuid,uuid,text,numeric,text,uuid,uuid,text)'::regprocedure)
    into v_definition;
  v_updated := replace(v_definition,
    $find$v_land_required boolean;$find$,
    $replace$v_land_required boolean;
  v_required_lots integer;
  v_available_lot_ids uuid[];
  v_available_lot_count integer := 0;
  v_first_lot_number integer;
  v_last_lot_number integer;$replace$);

  v_find := $find$  else
    if p_lot_id is null then raise exception 'Cette offre nécessite de sélectionner un lot disponible sur une parcelle partenaire.'; end if;
    select * into v_lot from public.lots_hectares where id=p_lot_id for update;
    if v_lot.id is null then raise exception 'Lot introuvable'; end if;
    if v_lot.client_id is not null or lower(coalesce(v_lot.statut,'')) not in ('disponible','libre') or v_lot.acquisition_id is not null then
      raise exception 'Ce lot n’est plus disponible. Actualisez la liste et choisissez un autre lot.';
    end if;
    if v_lot.parcelle_id is null then raise exception 'Le lot doit être rattaché à une parcelle.'; end if;
    if abs(coalesce(v_lot.surface_ha,0)-v_surface) > 0.0001 then
      raise exception 'La superficie demandée doit correspondre à la superficie du lot sélectionné.';
    end if;
    select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
    if v_parcelle.id is null or v_parcelle.proprietaire_id is null then
      raise exception 'Le lot doit appartenir à une parcelle partenaire dont le propriétaire est enregistré.';
    end if;
    if p_parcelle_id is not null and p_parcelle_id is distinct from v_parcelle.id then
      raise exception 'Le lot choisi ne correspond pas à la parcelle sélectionnée.';
    end if;
    p_parcelle_id := v_parcelle.id;
  end if;$find$;
  v_replace := $replace$  else
    if p_lot_id is null then raise exception 'Cette offre nécessite de sélectionner le lot de départ sur une parcelle partenaire.'; end if;
    select * into v_lot from public.lots_hectares where id=p_lot_id for update;
    if v_lot.id is null then raise exception 'Lot introuvable'; end if;
    if v_lot.client_id is not null or lower(coalesce(v_lot.statut,'')) not in ('disponible','libre') or v_lot.acquisition_id is not null then
      raise exception 'Ce lot n’est plus disponible. Actualisez la liste et choisissez un autre lot.';
    end if;
    if v_lot.parcelle_id is null then raise exception 'Le lot doit être rattaché à une parcelle.'; end if;
    select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
    if v_parcelle.id is null or v_parcelle.proprietaire_id is null then
      raise exception 'Le lot doit appartenir à une parcelle partenaire dont le propriétaire est enregistré.';
    end if;
    if p_parcelle_id is not null and p_parcelle_id is distinct from v_parcelle.id then
      raise exception 'Le lot choisi ne correspond pas à la parcelle sélectionnée.';
    end if;
    if upper(coalesce(v_offer.famille_offre,v_offer.code,''))='PALMINVEST' then
      if abs(v_surface-round(v_surface))>0.0001 or v_surface<1 then
        raise exception 'PalmInvest doit être attribué par lots entiers de 1 hectare.';
      end if;
      v_required_lots:=round(v_surface)::integer;
      select array_agg(x.id order by x.numero_h),count(*)::integer,min(x.numero_h),max(x.numero_h)
        into v_available_lot_ids,v_available_lot_count,v_first_lot_number,v_last_lot_number
        from (
          select l.id,l.numero_h
            from public.lots_hectares l
           where l.parcelle_id=v_parcelle.id
             and l.client_id is null
             and lower(coalesce(l.statut,'')) in ('disponible','libre')
             and l.acquisition_id is null
             and l.numero_h>=v_lot.numero_h
           order by l.numero_h
           limit v_required_lots
           for update
        ) x;
      if coalesce(v_available_lot_count,0)<>v_required_lots
         or v_first_lot_number is distinct from v_lot.numero_h
         or v_last_lot_number-v_first_lot_number+1<>v_required_lots
         or v_available_lot_ids[1] is distinct from p_lot_id then
        raise exception 'Il faut sélectionner un début de série disposant de % lots contigus de 1 ha. Aucun lot ne sera attribué tant que la série complète n’est pas disponible.',v_required_lots;
      end if;
    else
      if abs(coalesce(v_lot.surface_ha,0)-v_surface)>0.0001 then
        raise exception 'La superficie demandée doit correspondre à la superficie du lot sélectionné.';
      end if;
      v_available_lot_ids:=array[p_lot_id]::uuid[];
      v_available_lot_count:=1;
      v_first_lot_number:=v_lot.numero_h;
      v_last_lot_number:=v_lot.numero_h;
    end if;
    p_parcelle_id:=v_parcelle.id;
  end if;$replace$;
  v_updated := replace(v_updated,v_find,v_replace);
  if v_updated = v_definition then raise exception 'Le bloc de validation des lots a changé; migration annulée.'; end if;

  v_find := $find$      'montant_total_base',v_total_base*v_surface,'montant_pi_base',v_pi_base*v_surface)$find$;
  v_replace := $replace$      'montant_total_base',v_total_base*v_surface,'montant_pi_base',v_pi_base*v_surface,
      'lot_ids',to_jsonb(coalesce(v_available_lot_ids,array[]::uuid[])),
      'lot_references',(select coalesce(jsonb_agg(v_parcelle.id_unique||'-L'||lpad(l.numero_h::text,2,'0') order by l.numero_h),'[]'::jsonb) from public.lots_hectares l where l.id=any(coalesce(v_available_lot_ids,array[]::uuid[]))),
      'lot_reference_group',case when coalesce(v_available_lot_count,0)>1 then v_parcelle.id_unique||'-L'||lpad(v_first_lot_number::text,2,'0')||'-'||lpad(v_last_lot_number::text,2,'0') else null end)$replace$;
  v_updated := replace(v_updated,v_find,v_replace);
  if v_updated = v_definition then raise exception 'Le bloc de métadonnées des lots a changé; migration annulée.'; end if;

  v_find := $find$  if p_lot_id is not null then
    update public.lots_hectares set client_id=v_client.id,statut='attribue',
      date_attribution=coalesce(date_attribution,current_date),acquisition_id=v_acquisition_id,updated_at=now()
    where id=p_lot_id;
    update public.acquisition_lots set acquisition_id=v_acquisition_id
    where client_id=v_client.id and lot_id=p_lot_id;
  end if;$find$;
  v_replace := $replace$  if p_lot_id is not null then
    if v_available_lot_ids is null then
      v_available_lot_ids:=array[p_lot_id]::uuid[];
      v_available_lot_count:=1;
      v_first_lot_number:=v_lot.numero_h;
      v_last_lot_number:=v_lot.numero_h;
    end if;
    update public.lots_hectares set client_id=v_client.id,statut='attribue',
      date_attribution=coalesce(date_attribution,current_date),acquisition_id=v_acquisition_id,updated_at=now()
    where id=any(v_available_lot_ids);
    insert into public.acquisition_lots(client_id,lot_id,surface_ha,notes,created_by,acquisition_id)
    select v_client.id,l.id,coalesce(l.surface_ha,1),'Attribution de lot(s) à la souscription '||v_acquisition_id::text,v_user,v_acquisition_id
      from public.lots_hectares l where l.id=any(v_available_lot_ids)
    on conflict (client_id,lot_id) do update
      set acquisition_id=excluded.acquisition_id,surface_ha=excluded.surface_ha,notes=excluded.notes;
  end if;$replace$;
  v_updated := replace(v_updated,v_find,v_replace);
  if v_updated = v_definition then raise exception 'Le bloc d’attribution des lots a changé; migration annulée.'; end if;
  execute v_updated;
end $$;

-- MIGRATION 20261024165753 | normalize_shared_parcel_lots_to_one_hectare
begin;
alter table public.lots_hectares add column if not exists part_type text not null default 'agricapital';
alter table public.plantations add column if not exists lot_reference_group text;
do $$ begin
  if not exists(select 1 from pg_constraint where conrelid='public.lots_hectares'::regclass and conname='lots_hectares_part_type_check') then
    alter table public.lots_hectares add constraint lots_hectares_part_type_check check (part_type in ('agricapital','proprietaire'));
  end if;
end $$;
do $$
declare
  v_parcelle_id uuid; v_emmanuel_id uuid; v_zagble_id uuid; v_emmanuel_creator uuid; v_zagble_creator uuid;
  v_l01 uuid; v_l02 uuid; v_l03 uuid; v_l04 uuid;
begin
  select id into v_parcelle_id from public.parcelles where id_unique='PAR-000001';
  select id,created_by into v_emmanuel_id,v_emmanuel_creator from public.clients where id_unique='AC_B000001';
  select id,created_by into v_zagble_id,v_zagble_creator from public.clients where id_unique='AC_B000002';
  if v_parcelle_id is null or v_emmanuel_id is null or v_zagble_id is null then raise exception 'Les dossiers bénéficiaires ou la parcelle PAR-000001 sont introuvables.'; end if;
  select id into v_l01 from public.lots_hectares where parcelle_id=v_parcelle_id and reference='PAR-000001-L01';
  select id into v_l02 from public.lots_hectares where parcelle_id=v_parcelle_id and reference='PAR-000001-L02';
  if v_l01 is null or v_l02 is null then raise exception 'Les lots L01 et L02 de PAR-000001 sont introuvables.'; end if;

  delete from public.acquisition_lots where lot_id=v_l02 and client_id=v_zagble_id;
  update public.lots_hectares set client_id=v_emmanuel_id,part_type='agricapital',statut='attribue',
    notes='Lot AgriCapital de 1 ha attribué à YAO KONAN EMMANUEL; référence groupée PAR-000001-L01-02 pour ses 2 ha.',
    acquisition_id=null,updated_at=now() where id in (v_l01,v_l02);

  insert into public.lots_hectares(reference,parcelle_id,numero_h,surface_ha,statut,client_id,date_attribution,part_type,notes,created_by,updated_at)
  select 'PAR-000001-L03',v_parcelle_id,3,1,'attribue',v_zagble_id,current_date,'proprietaire',
    'Lot de 1 ha de la quote-part propriétaire de ZAGBLE BOLOU JEAN-JACQUES.',v_zagble_creator,now()
  where not exists(select 1 from public.lots_hectares where parcelle_id=v_parcelle_id and reference='PAR-000001-L03')
  returning id into v_l03;
  if v_l03 is null then select id into v_l03 from public.lots_hectares where parcelle_id=v_parcelle_id and reference='PAR-000001-L03'; end if;

  insert into public.lots_hectares(reference,parcelle_id,numero_h,surface_ha,statut,client_id,date_attribution,part_type,notes,created_by,updated_at)
  select 'PAR-000001-L04',v_parcelle_id,4,1,'attribue',v_zagble_id,current_date,'proprietaire',
    'Lot de 1 ha de la quote-part propriétaire de ZAGBLE BOLOU JEAN-JACQUES.',v_zagble_creator,now()
  where not exists(select 1 from public.lots_hectares where parcelle_id=v_parcelle_id and reference='PAR-000001-L04')
  returning id into v_l04;
  if v_l04 is null then select id into v_l04 from public.lots_hectares where parcelle_id=v_parcelle_id and reference='PAR-000001-L04'; end if;

  update public.lots_hectares set part_type='proprietaire',client_id=v_zagble_id,statut='attribue',
    date_attribution=coalesce(date_attribution,current_date),acquisition_id=null,updated_at=now()
  where id in (v_l03,v_l04);

  insert into public.acquisition_lots(client_id,lot_id,surface_ha,notes,created_by,acquisition_id)
  select v_zagble_id,l.id,1,'Lot de la quote-part propriétaire; hors inventaire de lots AgriCapital.',v_zagble_creator,null
  from public.lots_hectares l where l.id in (v_l03,v_l04)
  on conflict (client_id,lot_id) do update set surface_ha=excluded.surface_ha,notes=excluded.notes,acquisition_id=null;

  update public.plantations set lot_id=v_l01,lot_reference_group='PAR-000001-L01-02',updated_at=now()
  where client_id=v_emmanuel_id and parcelle_id=v_parcelle_id and acquisition_id is null;
  update public.plantations set lot_id=v_l03,lot_reference_group='PAR-000001-L03-04',updated_at=now()
  where client_id=v_zagble_id and parcelle_id=v_parcelle_id and acquisition_id is null;
  update public.parcelles set surface_attribuee_ha=2,surface_disponible_ha=0,statut='saturee',updated_at=now() where id=v_parcelle_id;
end $$;
commit;

-- MIGRATION 20261024165819 | exclude_owner_share_lots_from_palminvest_inventory
do $$
declare
  v_definition text;
  v_updated text;
begin
  select pg_get_functiondef('public.create_client_acquisition(uuid,uuid,text,numeric,text,uuid,uuid,text)'::regprocedure)
    into v_definition;
  v_updated := replace(
    v_definition,
    $find$where l.parcelle_id=v_parcelle.id
             and l.client_id is null$find$,
    $replace$where l.parcelle_id=v_parcelle.id
             and coalesce(l.part_type,'agricapital')='agricapital'
             and l.client_id is null$replace$
  );
  if v_updated = v_definition then
    raise exception 'Le filtre des lots PalmInvest a changé; migration annulée.';
  end if;
  execute v_updated;
end $$;

-- MIGRATION 20261024170308 | allocate_global_portal_payments_to_acquisitions
begin;
create table if not exists public.paiement_acquisition_allocations (
  id uuid primary key default gen_random_uuid(),
  paiement_id uuid not null references public.paiements(id) on delete cascade,
  acquisition_id uuid not null references public.acquisitions(id) on delete cascade,
  type_paiement text not null check (type_paiement in ('PI','MENSUALITE')),
  montant numeric(14,2) not null check (montant >= 0),
  created_at timestamptz not null default now(),
  unique (paiement_id,acquisition_id,type_paiement)
);
alter table public.paiement_acquisition_allocations enable row level security;
create index if not exists idx_paiement_acquisition_allocations_acquisition
  on public.paiement_acquisition_allocations(acquisition_id,type_paiement);
create index if not exists idx_paiement_acquisition_allocations_paiement
  on public.paiement_acquisition_allocations(paiement_id);

update public.paiements p
set acquisition_id = a.id,
    metadata = coalesce(p.metadata,'{}'::jsonb) || jsonb_build_object('allocation_backfill','single_acquisition_client')
from public.acquisitions a
where p.client_id=a.client_id
  and p.acquisition_id is null
  and p.statut='valide'
  and exists(select 1 from public.acquisitions a2 where a2.client_id=p.client_id group by a2.client_id having count(*)=1);

do $$
declare
  v_definition text;
  v_updated text;
begin
  select pg_get_functiondef('public.acquisition_current_payment_state(uuid)'::regprocedure)
    into v_definition;
  v_updated := replace(
    v_definition,
    $find$  select coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0)
    into v_pi_paid from public.paiements p
    where p.acquisition_id=s.id and p.statut='valide' and coalesce(p.est_paiement_initial,false)=true;$find$,
    $replace$  select
      coalesce((select sum(greatest(coalesce(p.montant_paye,p.montant,0),0))
        from public.paiements p
        where p.acquisition_id=s.id and p.statut='valide' and coalesce(p.est_paiement_initial,false)=true),0)
      + coalesce((select sum(greatest(coalesce(al.montant,0),0))
        from public.paiement_acquisition_allocations al
        join public.paiements p on p.id=al.paiement_id
        where al.acquisition_id=s.id and al.type_paiement='PI' and p.statut='valide'),0)
    into v_pi_paid;$replace$
  );
  if v_updated=v_definition then raise exception 'Le calcul du paiement initial par acquisition a changé.'; end if;
  v_definition:=v_updated;
  v_updated := replace(
    v_definition,
    $find$  select coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0)
    into v_monthly_paid from public.paiements p
    where p.acquisition_id=s.id and p.statut='valide' and p.type_paiement='MENSUALITE';$find$,
    $replace$  select
      coalesce((select sum(greatest(coalesce(p.montant_paye,p.montant,0),0))
        from public.paiements p
        where p.acquisition_id=s.id and p.statut='valide' and p.type_paiement='MENSUALITE'),0)
      + coalesce((select sum(greatest(coalesce(al.montant,0),0))
        from public.paiement_acquisition_allocations al
        join public.paiements p on p.id=al.paiement_id
        where al.acquisition_id=s.id and al.type_paiement='MENSUALITE' and p.statut='valide'),0)
    into v_monthly_paid;$replace$
  );
  if v_updated=v_definition then raise exception 'Le calcul des mensualités par acquisition a changé.'; end if;
  execute v_updated;
end $$;
commit;

-- MIGRATION 20261024170347 | aggregate_portal_finances_across_subscriptions
create or replace function public.portal_current_payment_state(_client_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  c public.clients%rowtype;
  v_acquisition record;
  v_acquisition_count integer := 0;
  v_state jsonb;
  active_ha numeric := 0;
  pi_official numeric := 0;
  pi_paid numeric := 0;
  pi_balance numeric := 0;
  monthly_amount numeric := 0;
  current_monthly_due numeric := 0;
  arrears_days integer := 0;
  arrears_amount numeric := 0;
  total_paid numeric := 0;
  daily_rate numeric := 0;
  monthly_start date;
  elapsed_days integer := 0;
  paid_days integer := 0;
  custom jsonb;
  monthly jsonb;
  selected_formula jsonb;
  selected_offer public.offres%rowtype;
  use_shared boolean := false;
  formula_monthly numeric;
begin
  if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or not private.can_access_client(auth.uid(), _client_id)) then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;

  select * into c from public.clients where id = _client_id;
  if not found then raise exception 'Client introuvable'; end if;

  select count(*)::integer into v_acquisition_count
    from public.acquisitions a
   where a.client_id=_client_id
     and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé');

  if v_acquisition_count > 0 then
    for v_acquisition in
      select a.id
        from public.acquisitions a
       where a.client_id=_client_id
         and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
       order by a.created_at,a.id
    loop
      v_state := public.acquisition_current_payment_state(v_acquisition.id);
      pi_official := pi_official + greatest(0,coalesce((v_state#>>'{paiement_initial,montant_officiel}')::numeric,0));
      pi_paid := pi_paid + greatest(0,coalesce((v_state#>>'{paiement_initial,deja_paye}')::numeric,0));
      pi_balance := pi_balance + greatest(0,coalesce((v_state#>>'{paiement_initial,solde}')::numeric,0));
      monthly_amount := monthly_amount + greatest(0,coalesce((v_state#>>'{mensualite,montant}')::numeric,0));
      current_monthly_due := current_monthly_due + greatest(0,coalesce((v_state#>>'{mensualite,montant_a_payer}')::numeric,0));
      arrears_days := greatest(arrears_days,coalesce((v_state#>>'{mensualite,mensualites_arrivees}')::integer,0));
    end loop;

    select coalesce(sum(greatest(coalesce(p.superficie_activee,0),0)),0)
      into active_ha from public.plantations p where p.client_id=_client_id;
    arrears_amount := greatest(0,current_monthly_due);
    select coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0)
      into total_paid from public.paiements p where p.client_id=_client_id and p.statut='valide';

    return jsonb_build_object(
      'paiement_initial',jsonb_build_object(
        'montant_officiel',round(pi_official,2),
        'deja_paye',round(pi_paid,2),
        'solde',round(pi_balance,2),
        'disponible',pi_balance>0
      ),
      'mensualite',jsonb_build_object(
        'montant',round(monthly_amount,2),
        'montant_a_payer',round(current_monthly_due,2),
        'disponible',current_monthly_due>0,
        'jours_retard',arrears_days,
        'montant_arriere',round(arrears_amount,2),
        'hectares_actifs',round(active_ha,4)
      ),
      'total_paye',round(total_paid,2),
      'souscriptions_actives',v_acquisition_count
    );
  end if;

  select coalesce(sum(greatest(coalesce(p.superficie_activee, 0), 0)), 0)
    into active_ha from public.plantations p
   where p.client_id = _client_id and p.acquisition_id is null;

  pi_official := greatest(coalesce(public.get_client_effective_pi(_client_id), 0), 0)
    * greatest(coalesce(c.total_hectares, 0), active_ha,
      coalesce((select sum(greatest(coalesce(p.superficie_ha, 0), 0))
        from public.plantations p where p.client_id = _client_id and p.acquisition_id is null), 0));

  select coalesce(sum(greatest(coalesce(p.montant_paye, p.montant, 0), 0)), 0)
    into pi_paid from public.paiements p
   where p.client_id = _client_id and p.acquisition_id is null
     and p.statut = 'valide' and coalesce(p.est_paiement_initial, false) = true;

  pi_balance := greatest(0, pi_official - pi_paid);
  custom := coalesce(c.paiement_personnalise, '{}'::jsonb);
  monthly := coalesce(custom->'mensualite', '{}'::jsonb);

  if coalesce((monthly->>'active')::boolean, false)
     and coalesce((monthly->>'montant')::numeric, 0) > 0 then
    monthly_amount := greatest(0, (monthly->>'montant')::numeric);
    monthly_start := coalesce(nullif(monthly->>'date_debut', '')::date,
      case when coalesce((monthly->>'decalage_mois')::integer, 0) > 0
        then (coalesce(c.contrat_debut_at, current_date)
          + (coalesce((monthly->>'decalage_mois')::integer, 0) || ' months')::interval)::date
        else c.contrat_debut_at end);
  elsif coalesce(c.mensualite_montant, 0) > 0 then
    monthly_amount := greatest(0, c.mensualite_montant);
    monthly_start := c.contrat_debut_at;
  elsif c.offre_id is not null then
    select * into selected_offer from public.offres where id = c.offre_id;
    if jsonb_typeof(selected_offer.formules_configuration) = 'array' then
      select value into selected_formula
        from jsonb_array_elements(selected_offer.formules_configuration)
       where value->>'code' = c.formule_code limit 1;
    end if;
    if selected_formula is not null then
      use_shared := coalesce((selected_formula->>'utilise_tarif_commun')::boolean, false);
      formula_monthly := coalesce(
        nullif(selected_formula->>'mensualite_par_ha', '')::numeric,
        case when use_shared then selected_offer.mensualite_par_ha end,
        0
      );
      monthly_amount := greatest(0, formula_monthly) * greatest(active_ha, coalesce(c.total_hectares, 0));
    else
      monthly_amount := 0;
    end if;
    monthly_start := c.contrat_debut_at;
  end if;

  if monthly_start is not null and current_date >= monthly_start and monthly_amount > 0 then
    elapsed_days := greatest(0, current_date - monthly_start);
    paid_days := greatest(0, coalesce(c.jours_payes, 0));
    daily_rate := monthly_amount / 30;
    arrears_days := greatest(0, elapsed_days - paid_days);
    arrears_amount := round(arrears_days * daily_rate, 2);
    current_monthly_due := case when arrears_amount > 0 then arrears_amount else monthly_amount end;
  else
    current_monthly_due := 0;
  end if;

  select coalesce(sum(greatest(coalesce(p.montant_paye, p.montant, 0), 0)), 0)
    into total_paid from public.paiements p
   where p.client_id=_client_id and p.statut='valide';

  return jsonb_build_object(
    'paiement_initial', jsonb_build_object('montant_officiel', round(pi_official, 2),
      'deja_paye', round(pi_paid, 2), 'solde', round(pi_balance, 2), 'disponible', pi_balance > 0),
    'mensualite', jsonb_build_object('montant', round(monthly_amount, 2),
      'montant_a_payer', round(current_monthly_due, 2), 'disponible', current_monthly_due > 0,
      'jours_retard', arrears_days, 'montant_arriere', round(arrears_amount, 2),
      'hectares_actifs', round(active_ha, 4)),
    'total_paye', round(total_paid, 2),
    'souscriptions_actives',0
  );
end;
$function$;

create or replace function public.portal_plantation_payment_state(_client_id uuid,_plantation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  p public.plantations%rowtype;
  v_acquisition_count integer:=0;
begin
  if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or not private.can_access_client(auth.uid(),_client_id)) then
    raise exception 'Accès refusé' using errcode='42501';
  end if;
  select * into p from public.plantations where id=_plantation_id and client_id=_client_id;
  if not found then raise exception 'Plantation introuvable'; end if;
  if p.acquisition_id is not null then
    return public.acquisition_current_payment_state(p.acquisition_id);
  end if;
  select count(*)::integer into v_acquisition_count from public.acquisitions a
   where a.client_id=_client_id
     and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé');
  if v_acquisition_count=0 then
    return public.portal_current_payment_state(_client_id);
  end if;
  return jsonb_build_object(
    'paiement_initial',jsonb_build_object('montant_officiel',0,'deja_paye',0,'solde',0,'disponible',false),
    'mensualite',jsonb_build_object('montant',0,'montant_a_payer',0,'disponible',false,'jours_retard',0,'montant_arriere',0,'hectares_actifs',coalesce(p.superficie_activee,0)),
    'total_paye',0,'souscriptions_actives',0,'sans_contrat_financier',true
  );
end;
$function$;

-- MIGRATION 20261024170437 | recalculate_client_account_totals_from_subscriptions
do $$
declare
  v_definition text;
  v_updated text;
  v_find text;
  v_replace text;
begin
  select pg_get_functiondef('public.create_client_acquisition(uuid,uuid,text,numeric,text,uuid,uuid,text)'::regprocedure)
    into v_definition;
  v_find := $find$  return jsonb_build_object(
    'acquisition_id',v_acquisition_id,'paiement_initial_id',v_payment_id,$find$;
  v_replace := $replace$  update public.clients c
     set montant_total_contrat=coalesce((select sum(a.montant_total_contrat) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         paiement_initial_montant=coalesce((select sum(a.montant_pi_total) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         montant_pi_total=coalesce((select sum(a.montant_pi_total) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         mensualite_montant=coalesce((select sum(a.mensualite_montant) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         duree_paiement_mois=coalesce((select max(a.duree_paiement_mois) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         updated_at=now()
   where c.id=v_client.id;

  return jsonb_build_object(
    'acquisition_id',v_acquisition_id,'paiement_initial_id',v_payment_id,$replace$;
  v_updated:=replace(v_definition,v_find,v_replace);
  if v_updated=v_definition then raise exception 'Le point de synchronisation des totaux client a changé; migration annulée.'; end if;
  execute v_updated;
end $$;

update public.clients c
set montant_total_contrat=coalesce(x.total,0),
    paiement_initial_montant=coalesce(x.pi,0),
    montant_pi_total=coalesce(x.pi,0),
    mensualite_montant=coalesce(x.monthly,0),
    duree_paiement_mois=coalesce(x.duration,0),
    updated_at=now()
from (
  select a.client_id,
    sum(a.montant_total_contrat) as total,
    sum(a.montant_pi_total) as pi,
    sum(a.mensualite_montant) as monthly,
    max(a.duree_paiement_mois) as duration
  from public.acquisitions a
  where lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')
  group by a.client_id
) x
where x.client_id=c.id;

-- MIGRATION 20261024170627 | expose_independent_monthly_schedules_for_portal
do $$
declare
  v_def text;
  v_new text;
begin
  select pg_get_functiondef('public.portal_current_payment_state(uuid)'::regprocedure) into v_def;
  v_new:=replace(v_def,
    $find$  arrears_amount numeric := 0;
  total_paid numeric := 0;$find$,
    $replace$  arrears_amount numeric := 0;
  total_paid numeric := 0;
  monthly_schedules jsonb := '[]'::jsonb;
  v_months_elapsed integer := 0;
  v_months_remaining integer := 0;$replace$);
  v_new:=replace(v_new,
    $find$      select a.id from public.acquisitions a where a.client_id=_client_id$find$,
    $replace$      select a.id,a.offre_nom,a.formule_nom,a.mensualite_montant,a.duree_paiement_mois,a.superficie_ha
        from public.acquisitions a where a.client_id=_client_id$replace$);
  v_new:=replace(v_new,
    $find$      arrears_days := greatest(arrears_days,coalesce((v_state#>>'{mensualite,mensualites_arrivees}')::integer,0));
    end loop;$find$,
    $replace$      arrears_days := greatest(arrears_days,coalesce((v_state#>>'{mensualite,mensualites_arrivees}')::integer,0));
      v_months_elapsed:=greatest(0,coalesce((v_state#>>'{mensualite,mensualites_arrivees}')::integer,0));
      v_months_remaining:=greatest(0,coalesce(v_acquisition.duree_paiement_mois,0)-v_months_elapsed);
      monthly_schedules:=monthly_schedules || jsonb_build_array(jsonb_build_object(
        'acquisition_id',v_acquisition.id,
        'offre_nom',v_acquisition.offre_nom,
        'formule_nom',v_acquisition.formule_nom,
        'montant_mensuel',greatest(0,coalesce((v_state#>>'{mensualite,montant}')::numeric,v_acquisition.mensualite_montant,0)),
        'mois_restants',v_months_remaining,
        'superficie_ha',coalesce(v_acquisition.superficie_ha,0)
      ));
    end loop;$replace$);
  v_new:=replace(v_new,
    $find$'montant_arriere',round(arrears_amount,2),'hectares_actifs',round(active_ha,4)$find$,
    $replace$'montant_arriere',round(arrears_amount,2),'hectares_actifs',round(active_ha,4),'echeancier_souscriptions',monthly_schedules$replace$);
  if v_new=v_def then raise exception 'La structure du calcul financier global a changé; migration annulée.'; end if;
  execute v_new;
end $$;

create or replace function public.portal_plantation_payment_state(_client_id uuid,_plantation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  p public.plantations%rowtype;
  a public.acquisitions%rowtype;
  v_acquisition_count integer:=0;
  v_state jsonb;
  v_months_elapsed integer:=0;
  v_months_remaining integer:=0;
begin
  if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or not private.can_access_client(auth.uid(),_client_id)) then
    raise exception 'Accès refusé' using errcode='42501';
  end if;
  select * into p from public.plantations where id=_plantation_id and client_id=_client_id;
  if not found then raise exception 'Plantation introuvable'; end if;
  if p.acquisition_id is not null then
    select * into a from public.acquisitions where id=p.acquisition_id and client_id=_client_id;
    if not found then raise exception 'Souscription de la plantation introuvable'; end if;
    v_state:=public.acquisition_current_payment_state(a.id);
    v_months_elapsed:=greatest(0,coalesce((v_state#>>'{mensualite,mensualites_arrivees}')::integer,0));
    v_months_remaining:=greatest(0,coalesce(a.duree_paiement_mois,0)-v_months_elapsed);
    return jsonb_set(v_state,'{mensualite,echeancier_souscriptions}',jsonb_build_array(jsonb_build_object(
      'acquisition_id',a.id,'offre_nom',a.offre_nom,'formule_nom',a.formule_nom,
      'montant_mensuel',greatest(0,coalesce((v_state#>>'{mensualite,montant}')::numeric,a.mensualite_montant,0)),
      'mois_restants',v_months_remaining,'superficie_ha',coalesce(a.superficie_ha,0)
    )),true);
  end if;
  select count(*)::integer into v_acquisition_count from public.acquisitions a
    where a.client_id=_client_id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé');
  if v_acquisition_count=0 then return public.portal_current_payment_state(_client_id); end if;
  return jsonb_build_object(
    'paiement_initial',jsonb_build_object('montant_officiel',0,'deja_paye',0,'solde',0,'disponible',false),
    'mensualite',jsonb_build_object('montant',0,'montant_a_payer',0,'disponible',false,'jours_retard',0,'montant_arriere',0,'hectares_actifs',coalesce(p.superficie_activee,0),'echeancier_souscriptions','[]'::jsonb),
    'total_paye',0,'souscriptions_actives',0,'sans_contrat_financier',true
  );
end;
$function$;

-- MIGRATION 20261024175236 | separate_client_portal_accounts_from_staff_roles
delete from public.user_roles ur
using public.profiles p
where p.user_id=ur.user_id and p.type_compte='client_portail';
update public.profiles
set relation_rh=null,departement=null,poste=null,equipe_id=null,updated_at=now()
where type_compte='client_portail'
  and (relation_rh is not null or departement is not null or poste is not null or equipe_id is not null);

-- MIGRATION 20261024175348 | clear_staff_fields_from_client_portal_profiles
begin;
set local app.internal_account_link = 'true';
update public.profiles
set relation_rh=null,departement=null,poste=null,equipe_id=null,updated_at=now()
where type_compte='client_portail'
  and (relation_rh is not null or departement is not null or poste is not null or equipe_id is not null);
commit;

-- MIGRATION 20261024180812 | unify_promotion_selection_across_client_flows
-- Use the same monetary-value promotion selection across client acquisition, client PI, and offer schedules.
CREATE OR REPLACE FUNCTION public.create_client_acquisition(p_client_id uuid, p_offre_id uuid, p_formule_code text, p_superficie_ha numeric, p_mode_paiement text DEFAULT 'echeancier'::text, p_parcelle_id uuid DEFAULT NULL::uuid, p_lot_id uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_user uuid := auth.uid();
  v_client public.clients%rowtype;
  v_offer public.offres%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_formula jsonb := '{}'::jsonb;
  v_tranches jsonb := '[]'::jsonb;
  v_schedule jsonb := '[]'::jsonb;
  v_tranche jsonb;
  v_tranche_type text;
  v_promo record;
  v_promo_id uuid;
  v_promo_name text;
  v_promo_target text;
  v_pct numeric := 0;
  v_fixed numeric := 0;
  v_pi_base numeric := 0;
    v_total_base numeric := 0;
  v_monthly_base numeric := 0;
  v_pi_effective numeric := 0;
  v_total_effective numeric := 0;
  v_monthly_effective numeric := 0;
  v_ratio numeric := 1;
  v_first_monthly numeric := 0;
  v_duration integer := 0;
  v_surface numeric := greatest(coalesce(p_superficie_ha,0),0);
  v_mode text := 'echeancier';
  v_total_pi numeric := 0;
  v_total_contract numeric := 0;
  v_promo_amount numeric := 0;
  v_acquisition_id uuid;
  v_payment_id uuid;
  v_land_required boolean;
  v_required_lots integer;
  v_available_lot_ids uuid[];
  v_available_lot_count integer := 0;
  v_first_lot_number integer;
  v_last_lot_number integer;
begin
  if v_user is null or not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital' using errcode='42501';
  end if;
  if v_surface <= 0 then raise exception 'La superficie doit être supérieure à zéro'; end if;
  if lower(coalesce(p_mode_paiement,'echeancier')) <> 'echeancier' then raise exception 'Seul l’échéancier contractuel est autorisé'; end if;

  select * into v_client from public.clients where id=p_client_id for update;
  if v_client.id is null then raise exception 'Client introuvable'; end if;
  select * into v_offer from public.offres where id=p_offre_id and actif=true;
  if v_offer.id is null then raise exception 'L’offre choisie n’est plus active'; end if;

  if jsonb_typeof(coalesce(v_offer.formules_configuration,'[]'::jsonb))='array'
     and jsonb_array_length(coalesce(v_offer.formules_configuration,'[]'::jsonb)) > 0 then
    select f.value into v_formula
    from jsonb_array_elements(v_offer.formules_configuration) f(value)
    where f.value->>'code'=p_formule_code
    limit 1;
    if v_formula is null then raise exception 'La formule choisie ne correspond pas à cette offre'; end if;
  else
    if coalesce(p_formule_code,'') not in (coalesce(v_offer.formule_code,''),v_offer.code) then
      raise exception 'La formule choisie ne correspond pas à cette offre';
    end if;
    v_formula := jsonb_build_object(
      'code',coalesce(v_offer.formule_code,v_offer.code),
      'nom',coalesce(v_offer.formule_nom,v_offer.nom),
      'gestion_type',v_offer.gestion_type
    );
  end if;

  v_land_required := coalesce(v_offer.necessite_foncier_client,false);
  if v_land_required then
    if p_lot_id is not null then raise exception 'Cette offre utilise le terrain du client : aucun lot partenaire ne doit être attribué.'; end if;
    if p_parcelle_id is not null then
      select * into v_parcelle from public.parcelles where id=p_parcelle_id;
      if v_parcelle.id is null then raise exception 'Parcelle introuvable'; end if;
      if v_parcelle.proprietaire_id is not null then
        if v_client.proprietaire_id is null or v_parcelle.proprietaire_id is distinct from v_client.proprietaire_id then
          raise exception 'La parcelle choisie appartient à un propriétaire partenaire différent du client.';
        end if;
      elsif lower(coalesce(v_parcelle.mode_surface,'')) not in ('foncier','propriete_client')
        and v_client.parcelle_id is distinct from v_parcelle.id then
        raise exception 'La parcelle choisie doit être identifiée comme propriété du client.';
      end if;
    elsif v_client.parcelle_id is not null then
      select * into v_parcelle from public.parcelles where id=v_client.parcelle_id;
      if v_parcelle.id is not null and (
        (v_client.proprietaire_id is not null and v_parcelle.proprietaire_id=v_client.proprietaire_id)
        or (v_parcelle.proprietaire_id is null and lower(coalesce(v_parcelle.mode_surface,'')) in ('foncier','propriete_client'))
      ) then
        p_parcelle_id:=v_parcelle.id;
      end if;
    end if;
  else
    if p_lot_id is null then raise exception 'Cette offre nécessite de sélectionner le lot de départ sur une parcelle partenaire.'; end if;
    select * into v_lot from public.lots_hectares where id=p_lot_id for update;
    if v_lot.id is null then raise exception 'Lot introuvable'; end if;
    if v_lot.client_id is not null or lower(coalesce(v_lot.statut,'')) not in ('disponible','libre') or v_lot.acquisition_id is not null then
      raise exception 'Ce lot n’est plus disponible. Actualisez la liste et choisissez un autre lot.';
    end if;
    if v_lot.parcelle_id is null then raise exception 'Le lot doit être rattaché à une parcelle.'; end if;
    select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
    if v_parcelle.id is null or v_parcelle.proprietaire_id is null then
      raise exception 'Le lot doit appartenir à une parcelle partenaire dont le propriétaire est enregistré.';
    end if;
    if p_parcelle_id is not null and p_parcelle_id is distinct from v_parcelle.id then
      raise exception 'Le lot choisi ne correspond pas à la parcelle sélectionnée.';
    end if;
    if upper(coalesce(v_offer.famille_offre,v_offer.code,''))='PALMINVEST' then
      if abs(v_surface-round(v_surface))>0.0001 or v_surface<1 then
        raise exception 'PalmInvest doit être attribué par lots entiers de 1 hectare.';
      end if;
      v_required_lots:=round(v_surface)::integer;
      select array_agg(x.id order by x.numero_h),count(*)::integer,min(x.numero_h),max(x.numero_h)
        into v_available_lot_ids,v_available_lot_count,v_first_lot_number,v_last_lot_number
        from (
          select l.id,l.numero_h
            from public.lots_hectares l
           where l.parcelle_id=v_parcelle.id
             and coalesce(l.part_type,'agricapital')='agricapital'
             and l.client_id is null
             and lower(coalesce(l.statut,'')) in ('disponible','libre')
             and l.acquisition_id is null
             and l.numero_h>=v_lot.numero_h
           order by l.numero_h
           limit v_required_lots
           for update
        ) x;
      if coalesce(v_available_lot_count,0)<>v_required_lots
         or v_first_lot_number is distinct from v_lot.numero_h
         or v_last_lot_number-v_first_lot_number+1<>v_required_lots
         or v_available_lot_ids[1] is distinct from p_lot_id then
        raise exception 'Il faut sélectionner un début de série disposant de % lots contigus de 1 ha. Aucun lot ne sera attribué tant que la série complète n’est pas disponible.',v_required_lots;
      end if;
    else
      if abs(coalesce(v_lot.surface_ha,0)-v_surface)>0.0001 then
        raise exception 'La superficie demandée doit correspondre à la superficie du lot sélectionné.';
      end if;
      v_available_lot_ids:=array[p_lot_id]::uuid[];
      v_available_lot_count:=1;
      v_first_lot_number:=v_lot.numero_h;
      v_last_lot_number:=v_lot.numero_h;
    end if;
    p_parcelle_id:=v_parcelle.id;
  end if;

  v_pi_base := greatest(0,coalesce(nullif(v_formula->>'montant_pi_par_ha','')::numeric,v_offer.montant_pi_par_ha,0));
  v_total_base := greatest(0,coalesce(nullif(v_formula->>'montant_total_par_ha','')::numeric,v_offer.montant_total_par_ha,0));
  v_monthly_base := greatest(0,coalesce(nullif(v_formula->>'mensualite_par_ha','')::numeric,v_offer.mensualite_par_ha,0));
  v_duration := greatest(0,coalesce(nullif(v_formula->>'duree_paiement_mois','')::integer,v_offer.duree_paiement_mois,0));
  if jsonb_typeof(v_formula->'tranches_paiement')='array' then
    v_tranches := v_formula->'tranches_paiement';
  else
    v_tranches := coalesce(v_offer.tranches_paiement,'[]'::jsonb);
  end if;

  select p.* into v_promo
  from public.promotions p
  where p.active=true and p.date_debut<=now() and p.date_fin>=now()
    and (coalesce(p.applique_toutes_offres,false)
      or exists (
        select 1 from jsonb_array_elements_text(coalesce(p.offre_ids,'[]'::jsonb)) x(value)
        where x.value in (v_offer.id::text,v_offer.code)
      ))
  order by
    case
      when lower(coalesce(p.cible,p.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special')
      then least(v_total_base,greatest(0,v_total_base)*greatest(0,least(100,coalesce(p.pourcentage_reduction,0)))/100.0+greatest(0,coalesce(p.montant_fixe_reduction,0)))
      else least(v_pi_base,greatest(0,v_pi_base)*greatest(0,least(100,coalesce(p.pourcentage_reduction,0)))/100.0+greatest(0,coalesce(p.montant_fixe_reduction,0)))
    end desc,
    coalesce(p.pourcentage_reduction,0) desc,
    coalesce(p.montant_fixe_reduction,0) desc,
    p.created_at desc
  limit 1;

  if found then
    v_promo_id := v_promo.id;
    v_promo_name := v_promo.nom;
    v_pct := greatest(0,coalesce(v_promo.pourcentage_reduction,0));
    v_fixed := greatest(0,coalesce(v_promo.montant_fixe_reduction,0));
    v_promo_target := case
      when lower(coalesce(v_promo.cible,v_promo.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special') then 'cout_global'
      else 'paiement_initial' end;
  end if;

  v_total_effective := v_total_base;
  v_pi_effective := v_pi_base;
  if v_promo_id is not null and v_promo_target='cout_global' then
    v_total_effective := greatest(v_total_base*(1-v_pct/100)-v_fixed,0);
    v_pi_effective := least(v_pi_base,v_total_effective);
  elsif v_promo_id is not null then
    v_pi_effective := greatest(v_pi_base*(1-v_pct/100)-v_fixed,0);
    v_total_effective := greatest(v_total_base-(v_pi_base-v_pi_effective),0);
  end if;

  if v_mode='echeancier' and v_total_base>v_pi_base then
    v_ratio := greatest(v_total_effective-least(v_pi_effective,v_total_effective),0)/greatest(v_total_base-v_pi_base,0);
  end if;
  for v_tranche in select value from jsonb_array_elements(v_tranches) as t(value)
      order by coalesce((value->>'mois_debut')::integer,999999)
    loop
      v_tranche_type := lower(coalesce(v_tranche->>'type',''));
      if coalesce(nullif(v_tranche->>'mensualite_par_ha','')::numeric,0)>0
         and v_tranche_type not in ('paiement_initial','apres_trouaison','paiement_apres_trouaison') then
        v_monthly_effective := coalesce(nullif(v_tranche->>'mensualite_par_ha','')::numeric,0)
          * case when v_promo_target='cout_global' and v_promo_id is not null then v_ratio else 1 end;
        if v_first_monthly=0 then v_first_monthly:=v_monthly_effective; end if;
        v_tranche := jsonb_set(v_tranche,'{mensualite_par_ha_effective}',to_jsonb(v_monthly_effective),true);
        v_tranche := jsonb_set(v_tranche,'{total_periode_par_ha_effectif}',to_jsonb(
          v_monthly_effective*coalesce(nullif(v_tranche->>'mois','')::numeric,
            greatest(0,coalesce(nullif(v_tranche->>'mois_fin','')::numeric,0)-coalesce(nullif(v_tranche->>'mois_debut','')::numeric,1)+1))
        ),true);
      end if;
      v_schedule := v_schedule || jsonb_build_array(v_tranche);
    end loop;

  v_total_pi := round(v_pi_effective*v_surface,2);
  v_total_contract := round(v_total_effective*v_surface,2);
  v_promo_amount := greatest(0,round((v_total_base-v_total_effective)*v_surface,2));

  insert into public.acquisitions(
    client_id,offre_id,offre_code,offre_nom,famille_offre,formule_code,formule_nom,gestion_type,
    necessite_foncier_client,superficie_ha,parcelle_id,lot_id,mode_paiement,
    montant_pi_par_ha,montant_pi_total,montant_total_par_ha,montant_total_contrat,
    mensualite_par_ha,mensualite_montant,duree_paiement_mois,echeancier,promotion_id,montant_promo_applique,
    statut,statut_technique,notes,created_by,metadata
  ) values (
    v_client.id,v_offer.id,v_offer.code,v_offer.nom,v_offer.famille_offre,
    coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    coalesce(v_formula->>'nom',v_offer.formule_nom,v_offer.nom),
    coalesce(v_formula->>'gestion_type',v_offer.gestion_type),
    v_land_required,v_surface,p_parcelle_id,p_lot_id,v_mode,
    v_pi_effective,v_total_pi,v_total_effective,v_total_contract,
    v_first_monthly,v_first_monthly*v_surface,v_duration,v_schedule,v_promo_id,v_promo_amount,
    'en_attente_activation','en_attente_intervention',nullif(trim(coalesce(p_notes,'')),''),v_user,
    jsonb_build_object('promotion_nom',v_promo_name,'promotion_cible',v_promo_target,'reduction_pct',v_pct,
      'montant_total_base',v_total_base*v_surface,'montant_pi_base',v_pi_base*v_surface,
      'lot_ids',to_jsonb(coalesce(v_available_lot_ids,array[]::uuid[])),
      'lot_references',(select coalesce(jsonb_agg(v_parcelle.id_unique||'-L'||lpad(l.numero_h::text,2,'0') order by l.numero_h),'[]'::jsonb) from public.lots_hectares l where l.id=any(coalesce(v_available_lot_ids,array[]::uuid[]))),
      'lot_reference_group',case when coalesce(v_available_lot_count,0)>1 then v_parcelle.id_unique||'-L'||lpad(v_first_lot_number::text,2,'0')||'-'||lpad(v_last_lot_number::text,2,'0') else null end)
  ) returning id into v_acquisition_id;

  if p_lot_id is not null then
    if v_available_lot_ids is null then
      v_available_lot_ids:=array[p_lot_id]::uuid[];
      v_available_lot_count:=1;
      v_first_lot_number:=v_lot.numero_h;
      v_last_lot_number:=v_lot.numero_h;
    end if;
    update public.lots_hectares set client_id=v_client.id,statut='attribue',
      date_attribution=coalesce(date_attribution,current_date),acquisition_id=v_acquisition_id,updated_at=now()
    where id=any(v_available_lot_ids);
    insert into public.acquisition_lots(client_id,lot_id,surface_ha,notes,created_by,acquisition_id)
    select v_client.id,l.id,coalesce(l.surface_ha,1),'Attribution de lot(s) à la souscription '||v_acquisition_id::text,v_user,v_acquisition_id
      from public.lots_hectares l where l.id=any(v_available_lot_ids)
    on conflict (client_id,lot_id) do update
      set acquisition_id=excluded.acquisition_id,surface_ha=excluded.surface_ha,notes=excluded.notes;
  end if;

  if v_total_pi>0 then
    insert into public.paiements(
      client_id,acquisition_id,type_paiement,montant,montant_paye,montant_theorique,
      statut,mode_paiement,parcours,est_paiement_initial,phase,date_echeance,metadata,created_by
    ) values (
      v_client.id,v_acquisition_id,'PI',v_total_pi,0,v_total_pi,'en_attente',
      v_mode,coalesce(v_offer.famille_offre,v_offer.code),true,'paiement_initial',current_date,
      jsonb_build_object('source','acquisition_supplementaire','acquisition_id',v_acquisition_id,
        'offre_id',v_offer.id,'offre_code',v_offer.code,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
        'superficie_ha',v_surface,'montant_total_contrat',v_total_contract),v_user
    ) returning id into v_payment_id;
  end if;

  update public.clients c
     set montant_total_contrat=coalesce((select sum(a.montant_total_contrat) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         paiement_initial_montant=coalesce((select sum(a.montant_pi_total) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         montant_pi_total=coalesce((select sum(a.montant_pi_total) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         mensualite_montant=coalesce((select sum(a.mensualite_montant) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         duree_paiement_mois=coalesce((select max(a.duree_paiement_mois) from public.acquisitions a
           where a.client_id=c.id and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé')),0),
         updated_at=now()
   where c.id=v_client.id;

  return jsonb_build_object(
    'acquisition_id',v_acquisition_id,'paiement_initial_id',v_payment_id,
    'client_id',v_client.id,'offre_id',v_offer.id,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    'superficie_ha',v_surface,'montant_pi_total',v_total_pi,'montant_total_contrat',v_total_contract,
    'mensualite_montant',v_first_monthly*v_surface,'mode_paiement',v_mode,
    'parcelle_id',p_parcelle_id,'lot_id',p_lot_id,'statut_technique','en_attente_intervention'
  );
end;
$function$
;

CREATE OR REPLACE FUNCTION public.get_client_effective_pi(_client_id uuid)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  c public.clients%rowtype;
  o public.offres%rowtype;
  formula jsonb;
  base_pi numeric;
  base_total numeric;
  effective_pi numeric;
  promo record;
  use_shared boolean := false;
begin
  select * into c from public.clients where id = _client_id;
  if not found then return 0; end if;

  if auth.role() is distinct from 'service_role'
     and not public.is_staff(auth.uid())
     and c.user_id is distinct from auth.uid() then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;

  -- Existing client snapshots remain authoritative, including personalized contracts.
  if coalesce(c.paiement_initial_montant, 0) > 0 then
    return greatest(c.paiement_initial_montant, 0) / greatest(coalesce(c.total_hectares, 0), 1);
  end if;

  select * into o from public.offres where id = c.offre_id;
  if not found then return 0; end if;

  if jsonb_typeof(o.formules_configuration) = 'array' then
    select value into formula
      from jsonb_array_elements(o.formules_configuration)
     where value->>'code' = c.formule_code
     limit 1;
  end if;
  if formula is null then
    -- No silent fallback to the offer-level tariff.
    return 0;
  end if;

  use_shared := coalesce((formula->>'utilise_tarif_commun')::boolean, false);
  base_pi := greatest(0, coalesce(
    nullif(formula->>'montant_pi_par_ha', '')::numeric,
    case when use_shared then coalesce(o.montant_pi_par_ha, o.paiement_signature_par_ha) end,
    0
  ));
  base_total := greatest(base_pi, coalesce(
    nullif(formula->>'montant_total_par_ha', '')::numeric,
    nullif(formula->>'montant_cash_par_ha', '')::numeric,
    case when use_shared then coalesce(o.montant_total_par_ha, o.montant_cash_par_ha) end,
    base_pi
  ));

  select p.id,
    case when lower(coalesce(p.cible, p.type_promotion, 'paiement_initial'))
      in ('cout_global','coût_global','total_contrat','cg','special')
      then 'cout_global' else 'paiement_initial' end as cible,
    coalesce(p.pourcentage_reduction, 0) as pct,
    coalesce(p.montant_fixe_reduction, 0) as fixe
  into promo
  from public.promotions p
  where p.active = true
    and (p.date_debut is null or p.date_debut <= now())
    and (p.date_fin is null or p.date_fin >= now())
    and (p.applique_toutes_offres = true or exists (
      select 1 from jsonb_array_elements_text(coalesce(p.offre_ids, '[]'::jsonb)) x
      where x = o.id::text or x = o.code
    ))
  order by
    case
      when lower(coalesce(p.cible,p.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special')
      then least(base_total,greatest(0,base_total)*greatest(0,least(100,coalesce(p.pourcentage_reduction,0)))/100.0+greatest(0,coalesce(p.montant_fixe_reduction,0)))
      else least(base_pi,greatest(0,base_pi)*greatest(0,least(100,coalesce(p.pourcentage_reduction,0)))/100.0+greatest(0,coalesce(p.montant_fixe_reduction,0)))
    end desc,
    coalesce(p.pourcentage_reduction, 0) desc,
    coalesce(p.montant_fixe_reduction, 0) desc,
    p.created_at desc
  limit 1;

  if promo.id is null then return base_pi; end if;
  if promo.cible = 'cout_global' then
    effective_pi := least(base_pi, greatest(base_total * (1 - promo.pct / 100.0) - promo.fixe, 0));
  else
    effective_pi := greatest(base_pi * (1 - promo.pct / 100.0) - promo.fixe, 0);
  end if;
  return greatest(0, least(base_total, effective_pi));
end
$function$
;

CREATE OR REPLACE FUNCTION public.offre_echeancier_effectif(_offre_id uuid)
 RETURNS TABLE(annee integer, mois_debut integer, mois_fin integer, mois integer, mensualite_par_ha numeric, total_periode_par_ha numeric)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
with o as(select * from public.offres where id=_offre_id and actif=true),
p as(select p.id,case when lower(coalesce(p.cible,p.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special') then 'cout_global' else 'paiement_initial' end cible,coalesce(p.pourcentage_reduction,0) pct,coalesce(p.montant_fixe_reduction,0) fixe from public.promotions p,o where p.active=true and (p.date_debut is null or p.date_debut<=now()) and (p.date_fin is null or p.date_fin>=now()) and (p.applique_toutes_offres=true or p.offre_ids ? o.id::text or p.offre_ids ? o.code) order by case
when lower(coalesce(p.cible,p.type_promotion,'paiement_initial')) in ('cout_global','coût_global','total_contrat','cg','special')
then least(greatest(coalesce(o.montant_total_par_ha,0),0),greatest(coalesce(o.montant_total_par_ha,0),0)*greatest(0,least(100,coalesce(p.pourcentage_reduction,0)))/100.0+greatest(0,coalesce(p.montant_fixe_reduction,0)))
else least(greatest(coalesce(o.montant_pi_par_ha,0),0),greatest(coalesce(o.montant_pi_par_ha,0),0)*greatest(0,least(100,coalesce(p.pourcentage_reduction,0)))/100.0+greatest(0,coalesce(p.montant_fixe_reduction,0)))
end desc,coalesce(p.pourcentage_reduction,0) desc,coalesce(p.montant_fixe_reduction,0) desc,p.created_at desc limit 1),
c as(select o.*,p.cible,p.pct,p.fixe,case when p.id is null then coalesce(o.montant_total_par_ha,0) when p.cible='cout_global' then greatest(coalesce(o.montant_total_par_ha,0)*(1-p.pct/100.0)-p.fixe,0) else greatest(coalesce(o.montant_total_par_ha,0)-(coalesce(o.montant_pi_par_ha,0)-greatest(coalesce(o.montant_pi_par_ha,0)*(1-p.pct/100.0)-p.fixe,0)),0) end total_eff,case when p.id is null then coalesce(o.montant_pi_par_ha,0) when p.cible='paiement_initial' then greatest(coalesce(o.montant_pi_par_ha,0)*(1-p.pct/100.0)-p.fixe,0) else least(coalesce(o.montant_pi_par_ha,0),greatest(coalesce(o.montant_total_par_ha,0)*(1-p.pct/100.0)-p.fixe,0)) end pi_eff from o left join p on true),
r as(select c.*,case when greatest(coalesce(montant_total_par_ha,0)-coalesce(montant_pi_par_ha,0),0)>0 then greatest(total_eff-least(pi_eff,total_eff),0)/greatest(coalesce(montant_total_par_ha,0)-coalesce(montant_pi_par_ha,0),0) else 1 end ratio from c)
select coalesce((t->>'annee')::int,1),coalesce((t->>'mois_debut')::int,1),coalesce((t->>'mois_fin')::int,(t->>'mois')::int),coalesce((t->>'mois')::int,0),
case when r.cible='cout_global' then coalesce((t->>'mensualite_par_ha')::numeric,0)*r.ratio else coalesce((t->>'mensualite_par_ha')::numeric,0) end,
case when r.cible='cout_global' then coalesce((t->>'mensualite_par_ha')::numeric,0)*r.ratio*coalesce((t->>'mois')::int,0) else coalesce((t->>'mensualite_par_ha')::numeric,0)*coalesce((t->>'mois')::int,0) end
from r cross join lateral jsonb_array_elements(r.tranches_paiement) t
where coalesce(t->>'type','') not in ('paiement_initial','apres_trouaison','paiement_apres_trouaison') and coalesce((t->>'mensualite_par_ha')::numeric,0)>0 and coalesce((t->>'mois')::int,0)>0
order by coalesce((t->>'mois_debut')::int,999999);
$function$
;


-- MIGRATION 20261024222153 | fix_portal_finance_acquisition_record_scope_20261024
DO $migration$
DECLARE
  v_definition text;
  v_old text := 'select a.id
        from public.acquisitions a';
  v_new text := 'select a.id, a.duree_paiement_mois, a.offre_nom, a.formule_nom, a.superficie_ha, a.mensualite_montant
        from public.acquisitions a';
BEGIN
  SELECT pg_get_functiondef('public.portal_current_payment_state(uuid)'::regprocedure)
    INTO v_definition;
  IF position(v_old IN v_definition) = 0 THEN
    RAISE EXCEPTION 'Correction interrompue : bloc de sélection attendu introuvable dans portal_current_payment_state.';
  END IF;
  v_definition := replace(v_definition, v_old, v_new);
  EXECUTE v_definition;
END
$migration$;

-- MIGRATION 20261024222215 | fix_team_performance_include_subscribed_sales
create or replace view public.v_performance_equipes as select e.id, e.nom, e.type_equipe, e.region_id, case when lower(coalesce(e.type_equipe,'')) like '%commercial%' then (select count(distinct c.id) from public.clients c join public.profiles p on p.user_id = coalesce(c.commercial_id, c.created_by) where (p.equipe_id=e.id or exists(select 1 from public.equipe_membres em where em.profile_id=p.id and em.equipe_id=e.id)) and coalesce(c.is_internal,false)=false and lower(coalesce(c.type_client,'')) <> 'proprietaire_foncier' and lower(coalesce(c.nom_complet,'')) not like '%agricapital%') else 0 end as clients, case when lower(coalesce(e.type_equipe,'')) like '%commercial%' then coalesce((select sum(greatest(coalesce(a.superficie_ha,0),0)) from public.acquisitions a join public.clients c on c.id=a.client_id join public.profiles p on p.user_id=coalesce(c.commercial_id,a.created_by,c.created_by) where (p.equipe_id=e.id or exists(select 1 from public.equipe_membres em where em.profile_id=p.id and em.equipe_id=e.id)) and lower(coalesce(a.statut,'')) not in ('annule','annulee','annulée','cancelled','supprime','supprimee','supprimé','refuse','refusee','refusé') and coalesce(c.is_internal,false)=false and lower(coalesce(c.type_client,'')) <> 'proprietaire_foncier' and lower(coalesce(c.nom_complet,'')) not like '%agricapital%'),0) else 0 end as hectares, case when lower(coalesce(e.type_equipe,'')) like '%technique%' then (select count(*) from public.interventions_techniques i join public.profiles p on p.id=i.agent_technique_id where p.equipe_id=e.id or exists(select 1 from public.equipe_membres em where em.profile_id=p.id and em.equipe_id=e.id)) else 0 end as interventions from public.equipes e where e.actif=true and private.can_view_team_performance(auth.uid(),e.id,e.type_equipe);

-- MIGRATION 20261024222949 | allow_staff_to_read_portal_payment_state
DO $migration$
DECLARE
  v_def text;
  v_old text := $old$if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or not private.can_access_client(auth.uid(), _client_id)) then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;$old$;
  v_new text := $new$if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or (not public.is_staff(auth.uid()) and not private.can_access_client(auth.uid(), _client_id))) then
    raise exception 'Accès refusé' using errcode = '42501';
  end if;$new$;
BEGIN
  v_def := pg_get_functiondef('public.portal_current_payment_state(uuid)'::regprocedure);
  IF strpos(v_def, v_new) > 0 THEN
    RETURN;
  END IF;
  IF strpos(v_def, v_old) = 0 THEN
    RAISE EXCEPTION 'Contrôle d’accès attendu introuvable dans portal_current_payment_state; migration annulée sans modification.';
  END IF;
  v_def := replace(v_def, v_old, v_new);
  EXECUTE v_def;
END;
$migration$;

-- MIGRATION 20261024234329 | agricapital_360_workspace_calendar_tasks_projects_notifications_external_invites
-- AgriCapital 360 workspace: calendar, availability, tasks, projects, notifications and secure external meeting invites.
-- Existing internal messaging and meetings are preserved and extended rather than duplicated.
create table if not exists public.workspace_events (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) between 1 and 200),
  description text,
  event_type text not null default 'occupation' check (event_type in ('appointment','field_visit','task','training','travel','leave','absence','meeting','occupation','other')),
  visibility text not null default 'private' check (visibility in ('private','team','participants')),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  all_day boolean not null default false,
  timezone text not null default 'Africa/Abidjan',
  location text,
  status text not null default 'scheduled' check (status in ('scheduled','cancelled','completed')),
  created_by_profile_id uuid not null references public.profiles(id) on delete restrict,
  linked_meeting_id uuid references public.internal_meetings(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint workspace_events_valid_range check (ends_at > starts_at)
);
create table if not exists public.workspace_event_participants (
  event_id uuid not null references public.workspace_events(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  response text not null default 'pending' check (response in ('pending','accepted','declined','tentative')),
  created_at timestamptz not null default now(),
  primary key (event_id, profile_id)
);
create table if not exists public.workspace_availability (
  id uuid primary key default gen_random_uuid(),
  profile_id uuid not null references public.profiles(id) on delete cascade,
  availability_type text not null check (availability_type in ('available','busy','absent','remote','travel','unavailable')),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  note text,
  visibility text not null default 'busy' check (visibility in ('busy','details')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint workspace_availability_valid_range check (ends_at > starts_at)
);
create table if not exists public.workspace_tasks (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(trim(title)) between 1 and 200),
  description text,
  status text not null default 'todo' check (status in ('todo','in_progress','blocked','done','cancelled')),
  priority text not null default 'normal' check (priority in ('low','normal','high','urgent')),
  due_at timestamptz,
  created_by_profile_id uuid not null references public.profiles(id) on delete restrict,
  assigned_to_profile_id uuid references public.profiles(id) on delete set null,
  linked_event_id uuid references public.workspace_events(id) on delete set null,
  linked_client_id uuid references public.clients(id) on delete set null,
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists public.workspace_projects (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 1 and 160),
  description text,
  status text not null default 'active' check (status in ('planned','active','on_hold','completed','cancelled')),
  owner_profile_id uuid not null references public.profiles(id) on delete restrict,
  starts_on date,
  due_on date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint workspace_projects_valid_dates check (due_on is null or starts_on is null or due_on >= starts_on)
);
create table if not exists public.workspace_project_members (
  project_id uuid not null references public.workspace_projects(id) on delete cascade,
  profile_id uuid not null references public.profiles(id) on delete cascade,
  member_role text not null default 'member' check (member_role in ('owner','manager','member','viewer')),
  created_at timestamptz not null default now(),
  primary key (project_id, profile_id)
);
create table if not exists public.workspace_notifications (
  id uuid primary key default gen_random_uuid(),
  recipient_profile_id uuid not null references public.profiles(id) on delete cascade,
  actor_profile_id uuid references public.profiles(id) on delete set null,
  notification_type text not null,
  title text not null,
  body text,
  target_path text,
  entity_type text,
  entity_id uuid,
  read_at timestamptz,
  created_at timestamptz not null default now()
);
-- Store only token hashes. Plain invite tokens are never persisted in the database.
create table if not exists public.internal_external_meeting_invites (
  id uuid primary key default gen_random_uuid(),
  meeting_id uuid not null references public.internal_meetings(id) on delete cascade,
  token_hash text not null unique,
  invitee_email text,
  invitee_name text,
  expires_at timestamptz not null,
  max_uses integer not null default 1 check (max_uses between 1 and 100),
  use_count integer not null default 0 check (use_count >= 0),
  revoked_at timestamptz,
  created_by_profile_id uuid not null references public.profiles(id) on delete restrict,
  created_at timestamptz not null default now(),
  constraint invite_expiry_future check (expires_at > created_at)
);
create index if not exists workspace_events_creator_time_idx on public.workspace_events(created_by_profile_id, starts_at);
create index if not exists workspace_events_time_idx on public.workspace_events(starts_at, ends_at) where status = 'scheduled';
create index if not exists workspace_event_participants_profile_idx on public.workspace_event_participants(profile_id, event_id);
create index if not exists workspace_availability_profile_time_idx on public.workspace_availability(profile_id, starts_at, ends_at);
create index if not exists workspace_tasks_assignee_status_due_idx on public.workspace_tasks(assigned_to_profile_id, status, due_at);
create index if not exists workspace_tasks_creator_idx on public.workspace_tasks(created_by_profile_id, created_at desc);
create index if not exists workspace_projects_owner_status_idx on public.workspace_projects(owner_profile_id, status);
create index if not exists workspace_project_members_profile_idx on public.workspace_project_members(profile_id, project_id);
create index if not exists workspace_notifications_recipient_unread_idx on public.workspace_notifications(recipient_profile_id, created_at desc) where read_at is null;
create index if not exists internal_external_meeting_invites_meeting_idx on public.internal_external_meeting_invites(meeting_id, expires_at) where revoked_at is null;
do $$
declare t text;
begin
 foreach t in array array['workspace_events','workspace_event_participants','workspace_availability','workspace_tasks','workspace_projects','workspace_project_members','workspace_notifications','internal_external_meeting_invites'] loop
   execute format('alter table public.%I enable row level security',t);
 end loop;
end $$;
drop policy if exists workspace_events_read on public.workspace_events;
create policy workspace_events_read on public.workspace_events for select to authenticated
using (created_by_profile_id=public.internal_current_profile_id()
 or (visibility='team' and public.internal_current_profile_id() is not null)
 or exists(select 1 from public.workspace_event_participants ep where ep.event_id=id and ep.profile_id=public.internal_current_profile_id()));
drop policy if exists workspace_events_insert on public.workspace_events;
create policy workspace_events_insert on public.workspace_events for insert to authenticated
with check (created_by_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_events_update on public.workspace_events;
create policy workspace_events_update on public.workspace_events for update to authenticated
using (created_by_profile_id=public.internal_current_profile_id())
with check (created_by_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_events_delete on public.workspace_events;
create policy workspace_events_delete on public.workspace_events for delete to authenticated using (created_by_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_event_participants_read on public.workspace_event_participants;
create policy workspace_event_participants_read on public.workspace_event_participants for select to authenticated
using (profile_id=public.internal_current_profile_id() or exists(select 1 from public.workspace_events e where e.id=event_id and e.created_by_profile_id=public.internal_current_profile_id()));
drop policy if exists workspace_event_participants_manage on public.workspace_event_participants;
create policy workspace_event_participants_manage on public.workspace_event_participants for all to authenticated
using (exists(select 1 from public.workspace_events e where e.id=event_id and e.created_by_profile_id=public.internal_current_profile_id()))
with check (exists(select 1 from public.workspace_events e where e.id=event_id and e.created_by_profile_id=public.internal_current_profile_id()));
drop policy if exists workspace_availability_read on public.workspace_availability;
create policy workspace_availability_read on public.workspace_availability for select to authenticated
using (profile_id=public.internal_current_profile_id() or (visibility='busy' and public.internal_current_profile_id() is not null));
drop policy if exists workspace_availability_insert on public.workspace_availability;
create policy workspace_availability_insert on public.workspace_availability for insert to authenticated with check (profile_id=public.internal_current_profile_id());
drop policy if exists workspace_availability_update on public.workspace_availability;
create policy workspace_availability_update on public.workspace_availability for update to authenticated using (profile_id=public.internal_current_profile_id()) with check (profile_id=public.internal_current_profile_id());
drop policy if exists workspace_availability_delete on public.workspace_availability;
create policy workspace_availability_delete on public.workspace_availability for delete to authenticated using (profile_id=public.internal_current_profile_id());
drop policy if exists workspace_tasks_read on public.workspace_tasks;
create policy workspace_tasks_read on public.workspace_tasks for select to authenticated using (created_by_profile_id=public.internal_current_profile_id() or assigned_to_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_tasks_insert on public.workspace_tasks;
create policy workspace_tasks_insert on public.workspace_tasks for insert to authenticated with check (created_by_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_tasks_update on public.workspace_tasks;
create policy workspace_tasks_update on public.workspace_tasks for update to authenticated using (created_by_profile_id=public.internal_current_profile_id() or assigned_to_profile_id=public.internal_current_profile_id()) with check (created_by_profile_id=public.internal_current_profile_id() or assigned_to_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_tasks_delete on public.workspace_tasks;
create policy workspace_tasks_delete on public.workspace_tasks for delete to authenticated using (created_by_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_projects_read on public.workspace_projects;
create policy workspace_projects_read on public.workspace_projects for select to authenticated using (owner_profile_id=public.internal_current_profile_id() or exists(select 1 from public.workspace_project_members pm where pm.project_id=id and pm.profile_id=public.internal_current_profile_id()));
drop policy if exists workspace_projects_insert on public.workspace_projects;
create policy workspace_projects_insert on public.workspace_projects for insert to authenticated with check (owner_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_projects_update on public.workspace_projects;
create policy workspace_projects_update on public.workspace_projects for update to authenticated using (owner_profile_id=public.internal_current_profile_id()) with check (owner_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_projects_delete on public.workspace_projects;
create policy workspace_projects_delete on public.workspace_projects for delete to authenticated using (owner_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_project_members_read on public.workspace_project_members;
create policy workspace_project_members_read on public.workspace_project_members for select to authenticated using (profile_id=public.internal_current_profile_id() or exists(select 1 from public.workspace_projects p where p.id=project_id and p.owner_profile_id=public.internal_current_profile_id()));
drop policy if exists workspace_project_members_manage on public.workspace_project_members;
create policy workspace_project_members_manage on public.workspace_project_members for all to authenticated using (exists(select 1 from public.workspace_projects p where p.id=project_id and p.owner_profile_id=public.internal_current_profile_id())) with check (exists(select 1 from public.workspace_projects p where p.id=project_id and p.owner_profile_id=public.internal_current_profile_id()));
drop policy if exists workspace_notifications_read on public.workspace_notifications;
create policy workspace_notifications_read on public.workspace_notifications for select to authenticated using (recipient_profile_id=public.internal_current_profile_id());
drop policy if exists workspace_notifications_update on public.workspace_notifications;
create policy workspace_notifications_update on public.workspace_notifications for update to authenticated using (recipient_profile_id=public.internal_current_profile_id()) with check (recipient_profile_id=public.internal_current_profile_id());
drop policy if exists internal_external_invites_read on public.internal_external_meeting_invites;
create policy internal_external_invites_read on public.internal_external_meeting_invites for select to authenticated using (created_by_profile_id=public.internal_current_profile_id() or exists(select 1 from public.internal_meetings m where m.id=meeting_id and m.created_by_profile_id=public.internal_current_profile_id()));
drop policy if exists internal_external_invites_manage on public.internal_external_meeting_invites;
create policy internal_external_invites_manage on public.internal_external_meeting_invites for all to authenticated using (exists(select 1 from public.internal_meetings m where m.id=meeting_id and m.created_by_profile_id=public.internal_current_profile_id())) with check (created_by_profile_id=public.internal_current_profile_id() and exists(select 1 from public.internal_meetings m where m.id=meeting_id and m.created_by_profile_id=public.internal_current_profile_id()));
grant select, insert, update, delete on public.workspace_events, public.workspace_event_participants, public.workspace_availability, public.workspace_tasks, public.workspace_projects, public.workspace_project_members, public.workspace_notifications, public.internal_external_meeting_invites to authenticated;
revoke all on public.workspace_events, public.workspace_event_participants, public.workspace_availability, public.workspace_tasks, public.workspace_projects, public.workspace_project_members, public.workspace_notifications, public.internal_external_meeting_invites from anon;
do $$
declare t text;
begin
 foreach t in array array['workspace_events','workspace_event_participants','workspace_availability','workspace_tasks','workspace_projects','workspace_project_members','workspace_notifications'] loop
   if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
     execute format('alter publication supabase_realtime add table public.%I',t);
   end if;
 end loop;
end $$;


-- MIGRATION 20261024234611 | agricapital_360_hr_job_descriptions_reporting_lines
-- RH and organizational governance for AgriCapital 360 workspace.
create table if not exists public.workspace_job_descriptions (
 id uuid primary key default gen_random_uuid(),
 title text not null check(length(trim(title)) between 2 and 160),
 department text,
 purpose text not null,
 responsibilities jsonb not null default '[]'::jsonb check(jsonb_typeof(responsibilities)='array'),
 required_skills jsonb not null default '[]'::jsonb check(jsonb_typeof(required_skills)='array'),
 objectives jsonb not null default '[]'::jsonb check(jsonb_typeof(objectives)='array'),
 reports_to_role text,
 access_profile text not null default 'private' check(access_profile in ('private','employee','manager','hr')),
 status text not null default 'draft' check(status in ('draft','published','archived')),
 version integer not null default 1 check(version>0),
 created_by_profile_id uuid not null references public.profiles(id) on delete restrict,
 updated_by_profile_id uuid references public.profiles(id) on delete set null,
 published_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create table if not exists public.workspace_job_assignments (
 id uuid primary key default gen_random_uuid(),
 profile_id uuid not null references public.profiles(id) on delete cascade,
 job_description_id uuid not null references public.workspace_job_descriptions(id) on delete restrict,
 effective_from date not null default current_date,
 effective_to date,
 assigned_by_profile_id uuid not null references public.profiles(id) on delete restrict,
 acknowledgement text not null default 'pending' check(acknowledgement in ('pending','acknowledged','questions')),
 acknowledged_at timestamptz,
 notes text,
 created_at timestamptz not null default now(),
 check(effective_to is null or effective_to>=effective_from)
);
create unique index if not exists workspace_job_assignments_active_unique on public.workspace_job_assignments(profile_id) where effective_to is null;
create index if not exists workspace_job_assignments_job_idx on public.workspace_job_assignments(job_description_id,profile_id);
create table if not exists public.workspace_reporting_lines (
 id uuid primary key default gen_random_uuid(),
 profile_id uuid not null references public.profiles(id) on delete cascade,
 manager_profile_id uuid references public.profiles(id) on delete set null,
 department text,
 team_id uuid references public.equipes(id) on delete set null,
 valid_from date not null default current_date,
 valid_to date,
 assigned_by_profile_id uuid not null references public.profiles(id) on delete restrict,
 created_at timestamptz not null default now(),
 check(profile_id<>manager_profile_id),
 check(valid_to is null or valid_to>=valid_from)
);
create unique index if not exists workspace_reporting_lines_active_unique on public.workspace_reporting_lines(profile_id) where valid_to is null;
create index if not exists workspace_reporting_lines_manager_idx on public.workspace_reporting_lines(manager_profile_id) where valid_to is null;
alter table public.workspace_job_descriptions enable row level security;
alter table public.workspace_job_assignments enable row level security;
alter table public.workspace_reporting_lines enable row level security;
-- RH/administrators may manage all job profiles and reporting lines; collaborators see their own assigned job profile.
drop policy if exists workspace_job_descriptions_read on public.workspace_job_descriptions;
create policy workspace_job_descriptions_read on public.workspace_job_descriptions for select to authenticated using(
 status='published' and access_profile='employee'
 or created_by_profile_id=public.internal_current_profile_id()
 or exists(select 1 from public.workspace_job_assignments a where a.job_description_id=id and a.profile_id=public.internal_current_profile_id())
 or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','admin','administrateur','pdg','dg','directeur_general','directeur général'))
);
drop policy if exists workspace_job_descriptions_manage on public.workspace_job_descriptions;
create policy workspace_job_descriptions_manage on public.workspace_job_descriptions for all to authenticated using(
 exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','admin','administrateur','pdg','dg','directeur_general','directeur général'))
) with check(
 exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','admin','administrateur','pdg','dg','directeur_general','directeur général'))
);
drop policy if exists workspace_job_assignments_read on public.workspace_job_assignments;
create policy workspace_job_assignments_read on public.workspace_job_assignments for select to authenticated using(
 profile_id=public.internal_current_profile_id()
 or exists(select 1 from public.workspace_reporting_lines rl where rl.profile_id=workspace_job_assignments.profile_id and rl.manager_profile_id=public.internal_current_profile_id() and rl.valid_to is null)
 or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','admin','administrateur','pdg','dg','directeur_general','directeur général'))
);
drop policy if exists workspace_job_assignments_manage on public.workspace_job_assignments;
create policy workspace_job_assignments_manage on public.workspace_job_assignments for all to authenticated using(
 exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','admin','administrateur','pdg','dg','directeur_general','directeur général'))
) with check(
 assigned_by_profile_id=public.internal_current_profile_id() and exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','admin','administrateur','pdg','dg','directeur_general','directeur général'))
);
drop policy if exists workspace_reporting_lines_read on public.workspace_reporting_lines;
create policy workspace_reporting_lines_read on public.workspace_reporting_lines for select to authenticated using(
 profile_id=public.internal_current_profile_id() or manager_profile_id=public.internal_current_profile_id()
 or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','admin','administrateur','pdg','dg','directeur_general','directeur général'))
);
drop policy if exists workspace_reporting_lines_manage on public.workspace_reporting_lines;
create policy workspace_reporting_lines_manage on public.workspace_reporting_lines for all to authenticated using(
 exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','admin','administrateur','pdg','dg','directeur_general','directeur général'))
) with check(
 assigned_by_profile_id=public.internal_current_profile_id() and exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','admin','administrateur','pdg','dg','directeur_general','directeur général'))
);
grant select,insert,update,delete on public.workspace_job_descriptions,public.workspace_job_assignments,public.workspace_reporting_lines to authenticated;
revoke all on public.workspace_job_descriptions,public.workspace_job_assignments,public.workspace_reporting_lines from anon;


-- MIGRATION 20261024234835 | agricapital_360_authorize_official_hr_role
drop policy if exists workspace_job_descriptions_read on public.workspace_job_descriptions;
create policy workspace_job_descriptions_read on public.workspace_job_descriptions for select to authenticated using(status='published' and access_profile='employee' or created_by_profile_id=public.internal_current_profile_id() or exists(select 1 from public.workspace_job_assignments a where a.job_description_id=id and a.profile_id=public.internal_current_profile_id()) or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
drop policy if exists workspace_job_descriptions_manage on public.workspace_job_descriptions;
create policy workspace_job_descriptions_manage on public.workspace_job_descriptions for all to authenticated using(exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général'))) with check(exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
drop policy if exists workspace_job_assignments_read on public.workspace_job_assignments;
create policy workspace_job_assignments_read on public.workspace_job_assignments for select to authenticated using(profile_id=public.internal_current_profile_id() or exists(select 1 from public.workspace_reporting_lines rl where rl.profile_id=workspace_job_assignments.profile_id and rl.manager_profile_id=public.internal_current_profile_id() and rl.valid_to is null) or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
drop policy if exists workspace_job_assignments_manage on public.workspace_job_assignments;
create policy workspace_job_assignments_manage on public.workspace_job_assignments for all to authenticated using(exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général'))) with check(assigned_by_profile_id=public.internal_current_profile_id() and exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
drop policy if exists workspace_reporting_lines_read on public.workspace_reporting_lines;
create policy workspace_reporting_lines_read on public.workspace_reporting_lines for select to authenticated using(profile_id=public.internal_current_profile_id() or manager_profile_id=public.internal_current_profile_id() or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
drop policy if exists workspace_reporting_lines_manage on public.workspace_reporting_lines;
create policy workspace_reporting_lines_manage on public.workspace_reporting_lines for all to authenticated using(exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général'))) with check(assigned_by_profile_id=public.internal_current_profile_id() and exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));


-- MIGRATION 20261024235319 | agricapital_360_leave_objectives_audit
create table if not exists public.workspace_leave_requests (
 id uuid primary key default gen_random_uuid(), profile_id uuid not null references public.profiles(id) on delete cascade,
 leave_type text not null check (leave_type in ('annual','sick','family','unpaid','permission','other')), starts_on date not null, ends_on date not null, reason text,
 status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled')),
 reviewed_by_profile_id uuid references public.profiles(id) on delete set null, reviewed_at timestamptz, review_comment text,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), check (ends_on >= starts_on));
create index if not exists workspace_leave_profile_dates_idx on public.workspace_leave_requests(profile_id, starts_on desc);
create index if not exists workspace_leave_status_dates_idx on public.workspace_leave_requests(status, starts_on);
create table if not exists public.workspace_objectives (
 id uuid primary key default gen_random_uuid(), profile_id uuid not null references public.profiles(id) on delete cascade,
 title text not null check(length(trim(title)) between 1 and 200), description text, metric text, target_value numeric, current_value numeric, unit text,
 starts_on date, due_on date, status text not null default 'active' check(status in ('draft','active','at_risk','completed','cancelled')),
 created_by_profile_id uuid not null references public.profiles(id), updated_by_profile_id uuid references public.profiles(id),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), check (due_on is null or starts_on is null or due_on >= starts_on));
create index if not exists workspace_objectives_profile_idx on public.workspace_objectives(profile_id,status,due_on);
create table if not exists public.workspace_performance_reviews (
 id uuid primary key default gen_random_uuid(), profile_id uuid not null references public.profiles(id) on delete cascade,
 reviewer_profile_id uuid not null references public.profiles(id), period_start date not null, period_end date not null,
 rating numeric check(rating between 0 and 5), strengths text, improvements text, next_steps text,
 status text not null default 'draft' check(status in ('draft','submitted','acknowledged')), acknowledged_at timestamptz,
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), check(period_end >= period_start));
create index if not exists workspace_reviews_profile_period_idx on public.workspace_performance_reviews(profile_id,period_end desc);
create table if not exists public.workspace_decision_audit (
 id bigint generated always as identity primary key, actor_profile_id uuid references public.profiles(id) on delete set null,
 action text not null, entity_type text not null, entity_id text, summary text not null, metadata jsonb not null default '{}'::jsonb, created_at timestamptz not null default now());
create index if not exists workspace_decision_audit_created_idx on public.workspace_decision_audit(created_at desc);
create index if not exists workspace_decision_audit_entity_idx on public.workspace_decision_audit(entity_type,entity_id,created_at desc);
alter table public.workspace_leave_requests enable row level security;
alter table public.workspace_objectives enable row level security;
alter table public.workspace_performance_reviews enable row level security;
alter table public.workspace_decision_audit enable row level security;
create policy workspace_leave_read on public.workspace_leave_requests for select to authenticated using(profile_id=public.internal_current_profile_id() or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
create policy workspace_leave_insert_own on public.workspace_leave_requests for insert to authenticated with check(profile_id=public.internal_current_profile_id() and status='pending' and reviewed_by_profile_id is null);
create policy workspace_leave_update on public.workspace_leave_requests for update to authenticated using((profile_id=public.internal_current_profile_id() and status='pending') or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général'))) with check((profile_id=public.internal_current_profile_id() and status in ('pending','cancelled')) or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
create policy workspace_objectives_read on public.workspace_objectives for select to authenticated using(profile_id=public.internal_current_profile_id() or created_by_profile_id=public.internal_current_profile_id() or exists(select 1 from public.workspace_reporting_lines rl where rl.profile_id=workspace_objectives.profile_id and rl.manager_profile_id=public.internal_current_profile_id() and rl.valid_to is null) or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
create policy workspace_objectives_manage on public.workspace_objectives for all to authenticated using(created_by_profile_id=public.internal_current_profile_id() or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général'))) with check(created_by_profile_id=public.internal_current_profile_id() or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
create policy workspace_reviews_read on public.workspace_performance_reviews for select to authenticated using(profile_id=public.internal_current_profile_id() or reviewer_profile_id=public.internal_current_profile_id() or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
create policy workspace_reviews_manage on public.workspace_performance_reviews for all to authenticated using(reviewer_profile_id=public.internal_current_profile_id() or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général'))) with check(reviewer_profile_id=public.internal_current_profile_id() or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
create policy workspace_audit_read on public.workspace_decision_audit for select to authenticated using(exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
revoke all on public.workspace_decision_audit from anon, authenticated; grant select on public.workspace_decision_audit to authenticated;
grant select,insert,update,delete on public.workspace_leave_requests,public.workspace_objectives,public.workspace_performance_reviews to authenticated;
revoke all on public.workspace_leave_requests,public.workspace_objectives,public.workspace_performance_reviews from anon;


-- MIGRATION 20261024235425 | agricapital_360_audit_insert_and_objective_scope
drop policy if exists workspace_objectives_manage on public.workspace_objectives;
create policy workspace_objectives_manage on public.workspace_objectives for all to authenticated
using ((profile_id=public.internal_current_profile_id() and created_by_profile_id=public.internal_current_profile_id()) or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')))
with check ((profile_id=public.internal_current_profile_id() and created_by_profile_id=public.internal_current_profile_id()) or exists(select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where p.id=public.internal_current_profile_id() and lower(ur.role) in ('rh','responsable_rh','ressources_humaines','admin','administrateur','pdg','dg','directeur_general','directeur général')));
grant insert on public.workspace_decision_audit to authenticated;
drop policy if exists workspace_audit_insert_own on public.workspace_decision_audit;
create policy workspace_audit_insert_own on public.workspace_decision_audit for insert to authenticated with check(actor_profile_id=public.internal_current_profile_id());

-- MIGRATION 20261025001519 | strategic_planning_department_budget_control
-- AgriCapital 360: annual action planning and departmental budget control.
create table if not exists public.strategic_plans (
  id uuid primary key default gen_random_uuid(),
  fiscal_year integer not null check (fiscal_year between 2000 and 2200),
  title text not null check (length(trim(title)) between 3 and 180),
  strategic_objective text,
  status text not null default 'draft' check (status in ('draft','submitted','approved','active','closed','rejected')),
  assumptions text,
  created_by uuid not null default auth.uid() references auth.users(id),
  approved_by uuid references auth.users(id),
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(fiscal_year,title)
);
create table if not exists public.strategic_actions (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.strategic_plans(id) on delete cascade,
  department text not null,
  team_id uuid references public.equipes(id) on delete set null,
  title text not null check (length(trim(title)) between 3 and 200),
  description text,
  owner_profile_id uuid references public.profiles(id) on delete set null,
  starts_on date,
  due_on date,
  indicator text,
  target_value numeric(18,2),
  current_value numeric(18,2) not null default 0,
  unit text,
  status text not null default 'planned' check (status in ('planned','in_progress','at_risk','completed','cancelled')),
  progress_percent numeric(5,2) not null default 0 check (progress_percent between 0 and 100),
  created_by uuid not null default auth.uid() references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (due_on is null or starts_on is null or due_on >= starts_on)
);
create table if not exists public.department_budgets (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.strategic_plans(id) on delete cascade,
  department text not null,
  category text not null,
  description text,
  budget_initial numeric(18,2) not null default 0 check (budget_initial >= 0),
  budget_revised numeric(18,2) not null default 0 check (budget_revised >= 0),
  committed_amount numeric(18,2) not null default 0 check (committed_amount >= 0),
  actual_amount numeric(18,2) not null default 0 check (actual_amount >= 0),
  revenue_forecast numeric(18,2) not null default 0 check (revenue_forecast >= 0),
  actual_revenue numeric(18,2) not null default 0 check (actual_revenue >= 0),
  status text not null default 'draft' check (status in ('draft','submitted','approved','locked')),
  justification text,
  created_by uuid not null default auth.uid() references auth.users(id),
  approved_by uuid references auth.users(id),
  approved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(plan_id,department,category)
);
create table if not exists public.strategic_plan_audit (
  id bigint generated always as identity primary key,
  plan_id uuid references public.strategic_plans(id) on delete set null,
  entity_type text not null,
  entity_id uuid,
  action text not null,
  before_data jsonb,
  after_data jsonb,
  actor_id uuid default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists strategic_plans_year_status_idx on public.strategic_plans(fiscal_year,status);
create index if not exists strategic_actions_plan_department_idx on public.strategic_actions(plan_id,department,status);
create index if not exists department_budgets_plan_department_idx on public.department_budgets(plan_id,department,status);
create index if not exists strategic_plan_audit_plan_created_idx on public.strategic_plan_audit(plan_id,created_at desc);
alter table public.strategic_plans enable row level security;
alter table public.strategic_actions enable row level security;
alter table public.department_budgets enable row level security;
alter table public.strategic_plan_audit enable row level security;
drop policy if exists strategic_plans_finance_read on public.strategic_plans;
create policy strategic_plans_finance_read on public.strategic_plans for select to authenticated using (public.finance_can_view());
drop policy if exists strategic_plans_finance_insert on public.strategic_plans;
create policy strategic_plans_finance_insert on public.strategic_plans for insert to authenticated with check (public.finance_can_manage() and created_by = auth.uid());
drop policy if exists strategic_plans_finance_update on public.strategic_plans;
create policy strategic_plans_finance_update on public.strategic_plans for update to authenticated using (public.finance_can_manage()) with check (public.finance_can_manage());
drop policy if exists strategic_actions_finance_read on public.strategic_actions;
create policy strategic_actions_finance_read on public.strategic_actions for select to authenticated using (public.finance_can_view());
drop policy if exists strategic_actions_finance_insert on public.strategic_actions;
create policy strategic_actions_finance_insert on public.strategic_actions for insert to authenticated with check (public.finance_can_manage() and created_by = auth.uid());
drop policy if exists strategic_actions_finance_update on public.strategic_actions;
create policy strategic_actions_finance_update on public.strategic_actions for update to authenticated using (public.finance_can_manage()) with check (public.finance_can_manage());
drop policy if exists strategic_actions_finance_delete on public.strategic_actions;
create policy strategic_actions_finance_delete on public.strategic_actions for delete to authenticated using (public.finance_can_manage());
drop policy if exists department_budgets_finance_read on public.department_budgets;
create policy department_budgets_finance_read on public.department_budgets for select to authenticated using (public.finance_can_view());
drop policy if exists department_budgets_finance_insert on public.department_budgets;
create policy department_budgets_finance_insert on public.department_budgets for insert to authenticated with check (public.finance_can_manage() and created_by = auth.uid());
drop policy if exists department_budgets_finance_update on public.department_budgets;
create policy department_budgets_finance_update on public.department_budgets for update to authenticated using (public.finance_can_manage()) with check (public.finance_can_manage());
drop policy if exists department_budgets_finance_delete on public.department_budgets;
create policy department_budgets_finance_delete on public.department_budgets for delete to authenticated using (public.finance_can_manage());
drop policy if exists strategic_plan_audit_finance_read on public.strategic_plan_audit;
create policy strategic_plan_audit_finance_read on public.strategic_plan_audit for select to authenticated using (public.finance_can_manage());
drop policy if exists strategic_plan_audit_finance_insert on public.strategic_plan_audit;
create policy strategic_plan_audit_finance_insert on public.strategic_plan_audit for insert to authenticated with check (public.finance_can_manage() and actor_id = auth.uid());
grant select, insert, update, delete on public.strategic_plans, public.strategic_actions, public.department_budgets to authenticated;
grant select, insert on public.strategic_plan_audit to authenticated;
grant usage, select on sequence public.strategic_plan_audit_id_seq to authenticated;


-- MIGRATION 20261025001609 | strategic_planning_department_budget_control
-- AgriCapital 360: annual action planning and departmental budget control.
create table if not exists public.strategic_plans (
 id uuid primary key default gen_random_uuid(), fiscal_year integer not null check(fiscal_year between 2000 and 2200),
 title text not null check(length(trim(title)) between 3 and 180), strategic_objective text,
 status text not null default 'draft' check(status in ('draft','submitted','approved','active','closed','rejected')),
 assumptions text, created_by uuid not null default auth.uid() references auth.users(id),
 approved_by uuid references auth.users(id), approved_at timestamptz, created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(), unique(fiscal_year,title));
create table if not exists public.strategic_actions (
 id uuid primary key default gen_random_uuid(), plan_id uuid not null references public.strategic_plans(id) on delete cascade,
 department text not null, team_id uuid references public.equipes(id) on delete set null,
 title text not null check(length(trim(title)) between 3 and 200), description text,
 owner_profile_id uuid references public.profiles(id) on delete set null, starts_on date, due_on date,
 indicator text, target_value numeric(18,2), current_value numeric(18,2) not null default 0, unit text,
 status text not null default 'planned' check(status in ('planned','in_progress','at_risk','completed','cancelled')),
 progress_percent numeric(5,2) not null default 0 check(progress_percent between 0 and 100),
 created_by uuid not null default auth.uid() references auth.users(id), created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(), check(due_on is null or starts_on is null or due_on >= starts_on));
create table if not exists public.department_budgets (
 id uuid primary key default gen_random_uuid(), plan_id uuid not null references public.strategic_plans(id) on delete cascade,
 department text not null, category text not null, description text,
 budget_initial numeric(18,2) not null default 0 check(budget_initial>=0),
 budget_revised numeric(18,2) not null default 0 check(budget_revised>=0),
 committed_amount numeric(18,2) not null default 0 check(committed_amount>=0),
 actual_amount numeric(18,2) not null default 0 check(actual_amount>=0),
 revenue_forecast numeric(18,2) not null default 0 check(revenue_forecast>=0),
 actual_revenue numeric(18,2) not null default 0 check(actual_revenue>=0),
 status text not null default 'draft' check(status in ('draft','submitted','approved','locked')), justification text,
 created_by uuid not null default auth.uid() references auth.users(id), approved_by uuid references auth.users(id),
 approved_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
 unique(plan_id,department,category));
create table if not exists public.strategic_plan_audit (
 id bigint generated always as identity primary key, plan_id uuid references public.strategic_plans(id) on delete set null,
 entity_type text not null, entity_id uuid, action text not null, before_data jsonb, after_data jsonb,
 actor_id uuid default auth.uid(), created_at timestamptz not null default now());
create index if not exists strategic_plans_year_status_idx on public.strategic_plans(fiscal_year,status);
create index if not exists strategic_actions_plan_department_idx on public.strategic_actions(plan_id,department,status);
create index if not exists department_budgets_plan_department_idx on public.department_budgets(plan_id,department,status);
create index if not exists strategic_plan_audit_plan_created_idx on public.strategic_plan_audit(plan_id,created_at desc);
alter table public.strategic_plans enable row level security;
alter table public.strategic_actions enable row level security;
alter table public.department_budgets enable row level security;
alter table public.strategic_plan_audit enable row level security;
drop policy if exists strategic_plans_finance_read on public.strategic_plans;
create policy strategic_plans_finance_read on public.strategic_plans for select to authenticated using(public.finance_can_view());
drop policy if exists strategic_plans_finance_insert on public.strategic_plans;
create policy strategic_plans_finance_insert on public.strategic_plans for insert to authenticated with check(public.finance_can_manage() and created_by=auth.uid());
drop policy if exists strategic_plans_finance_update on public.strategic_plans;
create policy strategic_plans_finance_update on public.strategic_plans for update to authenticated using(public.finance_can_manage()) with check(public.finance_can_manage());
drop policy if exists strategic_actions_finance_read on public.strategic_actions;
create policy strategic_actions_finance_read on public.strategic_actions for select to authenticated using(public.finance_can_view());
drop policy if exists strategic_actions_finance_insert on public.strategic_actions;
create policy strategic_actions_finance_insert on public.strategic_actions for insert to authenticated with check(public.finance_can_manage() and created_by=auth.uid());
drop policy if exists strategic_actions_finance_update on public.strategic_actions;
create policy strategic_actions_finance_update on public.strategic_actions for update to authenticated using(public.finance_can_manage()) with check(public.finance_can_manage());
drop policy if exists strategic_actions_finance_delete on public.strategic_actions;
create policy strategic_actions_finance_delete on public.strategic_actions for delete to authenticated using(public.finance_can_manage());
drop policy if exists department_budgets_finance_read on public.department_budgets;
create policy department_budgets_finance_read on public.department_budgets for select to authenticated using(public.finance_can_view());
drop policy if exists department_budgets_finance_insert on public.department_budgets;
create policy department_budgets_finance_insert on public.department_budgets for insert to authenticated with check(public.finance_can_manage() and created_by=auth.uid());
drop policy if exists department_budgets_finance_update on public.department_budgets;
create policy department_budgets_finance_update on public.department_budgets for update to authenticated using(public.finance_can_manage()) with check(public.finance_can_manage());
drop policy if exists department_budgets_finance_delete on public.department_budgets;
create policy department_budgets_finance_delete on public.department_budgets for delete to authenticated using(public.finance_can_manage());
drop policy if exists strategic_plan_audit_finance_read on public.strategic_plan_audit;
create policy strategic_plan_audit_finance_read on public.strategic_plan_audit for select to authenticated using(public.finance_can_manage());
drop policy if exists strategic_plan_audit_finance_insert on public.strategic_plan_audit;
create policy strategic_plan_audit_finance_insert on public.strategic_plan_audit for insert to authenticated with check(public.finance_can_manage() and actor_id=auth.uid());
grant select,insert,update,delete on public.strategic_plans,public.strategic_actions,public.department_budgets to authenticated;
grant select,insert on public.strategic_plan_audit to authenticated;
grant usage,select on sequence public.strategic_plan_audit_id_seq to authenticated;

-- MIGRATION 20261025001647 | strategic_planning_audit_and_updated_at_triggers
create or replace function public.set_strategic_updated_at()
returns trigger language plpgsql set search_path = public as $$
begin new.updated_at = now(); return new; end; $$;
create or replace function public.audit_strategic_plan_change()
returns trigger language plpgsql set search_path = public as $$
declare v_plan_id uuid; v_entity_id uuid; v_before jsonb; v_after jsonb; v_action text;
begin
 if TG_OP = 'DELETE' then v_entity_id := OLD.id; v_before := to_jsonb(OLD); v_after := null; v_action := 'delete';
 else v_entity_id := NEW.id; v_after := to_jsonb(NEW); v_before := case when TG_OP='UPDATE' then to_jsonb(OLD) else null end; v_action := lower(TG_OP); end if;
 if TG_TABLE_NAME='strategic_plans' then v_plan_id := v_entity_id;
 elsif TG_OP='DELETE' then v_plan_id := OLD.plan_id;
 else v_plan_id := NEW.plan_id; end if;
 insert into public.strategic_plan_audit(plan_id,entity_type,entity_id,action,before_data,after_data,actor_id)
 values(v_plan_id,TG_TABLE_NAME,v_entity_id,v_action,v_before,v_after,auth.uid());
 if TG_OP='DELETE' then return OLD; else return NEW; end if;
end; $$;
drop trigger if exists strategic_plans_updated_at on public.strategic_plans;
create trigger strategic_plans_updated_at before update on public.strategic_plans for each row execute function public.set_strategic_updated_at();
drop trigger if exists strategic_actions_updated_at on public.strategic_actions;
create trigger strategic_actions_updated_at before update on public.strategic_actions for each row execute function public.set_strategic_updated_at();
drop trigger if exists department_budgets_updated_at on public.department_budgets;
create trigger department_budgets_updated_at before update on public.department_budgets for each row execute function public.set_strategic_updated_at();
drop trigger if exists strategic_plans_audit on public.strategic_plans;
create trigger strategic_plans_audit after insert or update or delete on public.strategic_plans for each row execute function public.audit_strategic_plan_change();
drop trigger if exists strategic_actions_audit on public.strategic_actions;
create trigger strategic_actions_audit after insert or update or delete on public.strategic_actions for each row execute function public.audit_strategic_plan_change();
drop trigger if exists department_budgets_audit on public.department_budgets;
create trigger department_budgets_audit after insert or update or delete on public.department_budgets for each row execute function public.audit_strategic_plan_change();

-- MIGRATION 20261025002017 | fix_workspace_events_rls_infinite_recursion
create or replace function public.workspace_event_has_participant(p_event_id uuid, p_profile_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.workspace_event_participants ep
    where ep.event_id = p_event_id and ep.profile_id = p_profile_id
  );
$$;
revoke all on function public.workspace_event_has_participant(uuid,uuid) from public;
grant execute on function public.workspace_event_has_participant(uuid,uuid) to authenticated;
drop policy if exists workspace_events_read on public.workspace_events;
create policy workspace_events_read on public.workspace_events
for select to authenticated
using (
  created_by_profile_id = public.internal_current_profile_id()
  or (visibility = 'team' and public.internal_current_profile_id() is not null)
  or public.workspace_event_has_participant(id, public.internal_current_profile_id())
);
drop policy if exists workspace_event_participants_read on public.workspace_event_participants;
create policy workspace_event_participants_read on public.workspace_event_participants
for select to authenticated
using (
  profile_id = public.internal_current_profile_id()
  or exists (
    select 1 from public.workspace_events e
    where e.id = workspace_event_participants.event_id
      and e.created_by_profile_id = public.internal_current_profile_id()
  )
);

-- MIGRATION 20261025002130 | fix_workspace_event_participant_rls_recursion
-- Break the RLS cycle between workspace_events and workspace_event_participants.
create or replace function public.workspace_event_is_owner(p_event_id uuid,p_profile_id uuid)
returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.workspace_events e where e.id=p_event_id and e.created_by_profile_id=p_profile_id);
$$;
revoke all on function public.workspace_event_is_owner(uuid,uuid) from public;
grant execute on function public.workspace_event_is_owner(uuid,uuid) to authenticated;
drop policy if exists workspace_event_participants_manage on public.workspace_event_participants;
create policy workspace_event_participants_manage on public.workspace_event_participants for all to authenticated
using(public.workspace_event_is_owner(event_id,public.internal_current_profile_id()))
with check(public.workspace_event_is_owner(event_id,public.internal_current_profile_id()));
drop policy if exists workspace_event_participants_read on public.workspace_event_participants;
create policy workspace_event_participants_read on public.workspace_event_participants for select to authenticated
using(profile_id=public.internal_current_profile_id() or public.workspace_event_is_owner(event_id,public.internal_current_profile_id()));

-- MIGRATION 20261025002654 | notification_audience_all_leads
create or replace function public.notification_resolve_recipients(_criteres jsonb default '{}'::jsonb)
returns table(source_type text,source_id uuid,user_id uuid,nom_complet text,email text,telephone text,role_code text,offre_id uuid,offre_code text,offre_nom text)
language sql stable security definer set search_path=public as $function$
with contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) as (
 select 'equipe',p.id,p.user_id,p.nom_complet,p.email,coalesce(p.telephone,p.whatsapp),ur.role,null::uuid,null::text,null::text
 from public.profiles p
 left join lateral (select r.role from public.user_roles r where r.user_id=p.user_id order by r.created_at limit 1) ur on true
 where coalesce(p.actif,true) and public.is_staff(p.user_id)
 union all
 select case when c.proprietaire_id is not null and c.type_client='beneficiaire_particulier' then 'proprietaire_foncier+beneficiaire_particulier'
 when c.proprietaire_id is not null then 'proprietaire_foncier' when c.type_client='beneficiaire_particulier' then 'beneficiaire_particulier' else 'client' end,
 c.id,c.user_id,coalesce(nullif(c.nom_complet,''),concat_ws(' ',c.prenoms,c.nom_famille)),c.email,coalesce(c.telephone,c.whatsapp),null::text,c.offre_id,o.code,o.nom
 from public.clients c left join public.offres o on o.id=c.offre_id
 where coalesce(c.statut_global,'actif') not in ('archive','supprime') and coalesce(c.compte_actif,true)
 union all
 select 'prospect',l.id,null::uuid,concat_ws(' ',nullif(l.prenoms,''),nullif(l.nom,'')),l.email,coalesce(nullif(l.whatsapp,''),l.telephone),null::text,o.id,l.offre_code,o.nom
 from public.leads l left join public.offres o on lower(o.code)=lower(l.offre_code)
 where l.etape_pipeline='prospect' and coalesce(l.statut,'') not in ('converti','converti_client','archive','supprime') and l.client_id is null
 union all
 select 'lead',l.id,null::uuid,concat_ws(' ',nullif(l.prenoms,''),nullif(l.nom,'')),l.email,coalesce(nullif(l.whatsapp,''),l.telephone),null::text,o.id,l.offre_code,o.nom
 from public.leads l left join public.offres o on lower(o.code)=lower(l.offre_code)
 where coalesce(l.etape_pipeline,'lead') <> 'prospect'
 and coalesce(l.statut,'') not in ('converti','converti_client','archive','supprime')
 and l.client_id is null
)
select c.* from contacts c
where (
 coalesce(_criteres->>'audience','tous') in ('tous','all')
 or (coalesce(_criteres->>'audience','') in ('clients','client') and c.source_type='client')
 or (coalesce(_criteres->>'audience','') in ('leads','lead') and c.source_type='lead')
 or (coalesce(_criteres->>'audience','') in ('prospects','prospect') and c.source_type='prospect')
 or (coalesce(_criteres->>'audience','') in ('proprietaires_fonciers','proprietaire_foncier','owners') and c.source_type like 'proprietaire_foncier%')
 or (coalesce(_criteres->>'audience','') in ('beneficiaires_particuliers','beneficiaire_particulier','beneficiaries') and c.source_type like '%beneficiaire_particulier%')
 or (coalesce(_criteres->>'audience','') in ('equipe','equipe_interne','staff','team') and c.source_type='equipe')
 or (coalesce(_criteres->>'audience','')='commerciaux' and c.role_code in ('commercial','responsable_commercial','chef_equipe_commercial'))
 or (coalesce(_criteres->>'audience','')='palminvest' and lower(coalesce(c.offre_code,''))='palm-invest')
 or (coalesce(_criteres->>'audience','')='terrapalm' and lower(coalesce(c.offre_code,''))='terra-palm')
 or (coalesce(_criteres->>'audience','')='palmterroir' and lower(coalesce(c.offre_code,''))='palmterroir')
)
and (nullif(_criteres->>'offer_code','') is null or lower(coalesce(c.offre_code,''))=lower(_criteres->>'offer_code'))
and (nullif(_criteres->>'role_code','') is null or c.role_code=_criteres->>'role_code')
and (nullif(_criteres->>'has_email','') is null or case when (_criteres->>'has_email')::boolean then nullif(trim(c.email),'') is not null else nullif(trim(c.email),'') is null end)
and (nullif(_criteres->>'has_phone','') is null or case when (_criteres->>'has_phone')::boolean then nullif(trim(c.telephone),'') is not null else nullif(trim(c.telephone),'') is null end);
$function$;

-- MIGRATION 20261025054549 | 20261025_agricapital_360_advanced_planning_budget

alter table public.strategic_plans
  add column if not exists planning_horizon text not null default 'annual',
  add column if not exists period_start date,
  add column if not exists period_end date,
  add column if not exists scenario_name text not null default 'Base',
  add column if not exists version_number integer not null default 1,
  add column if not exists submitted_at timestamptz,
  add column if not exists closed_at timestamptz,
  add column if not exists review_notes text,
  add column if not exists currency_code text not null default 'XOF';
alter table public.department_budgets
  add column if not exists team_id uuid,
  add column if not exists project_name text,
  add column if not exists activity_name text,
  add column if not exists period_start date,
  add column if not exists period_end date,
  add column if not exists scenario_name text not null default 'Base',
  add column if not exists forecast_amount numeric not null default 0,
  add column if not exists variance_reason text,
  add column if not exists risk_level text not null default 'normal',
  add column if not exists last_reviewed_at timestamptz;
alter table public.strategic_actions
  add column if not exists project_name text,
  add column if not exists priority text not null default 'normal',
  add column if not exists risk_description text,
  add column if not exists milestone_name text,
  add column if not exists dependency_notes text,
  add column if not exists corrective_action text,
  add column if not exists last_reviewed_at timestamptz;

do $$ begin
  if not exists (select 1 from pg_constraint where conname='strategic_plans_horizon_check') then
    alter table public.strategic_plans add constraint strategic_plans_horizon_check check (planning_horizon in ('annual','multi_year','quarterly','operational'));
  end if;
  if not exists (select 1 from pg_constraint where conname='strategic_plans_version_positive_check') then
    alter table public.strategic_plans add constraint strategic_plans_version_positive_check check (version_number > 0);
  end if;
  if not exists (select 1 from pg_constraint where conname='department_budgets_risk_level_check') then
    alter table public.department_budgets add constraint department_budgets_risk_level_check check (risk_level in ('low','normal','high','critical'));
  end if;
  if not exists (select 1 from pg_constraint where conname='strategic_actions_priority_check') then
    alter table public.strategic_actions add constraint strategic_actions_priority_check check (priority in ('low','normal','high','critical'));
  end if;
end $$;

create index if not exists idx_strategic_plans_year_status on public.strategic_plans(fiscal_year, status);
create index if not exists idx_department_budgets_plan_department on public.department_budgets(plan_id, department);
create index if not exists idx_department_budgets_period on public.department_budgets(period_start, period_end);
create index if not exists idx_strategic_actions_plan_status_due on public.strategic_actions(plan_id, status, due_on);
create index if not exists idx_strategic_actions_team_due on public.strategic_actions(team_id, due_on);

create or replace function public.touch_planning_updated_at()
returns trigger language plpgsql set search_path = public as $$
begin
  new.updated_at = now();
  return new;
end $$;
drop trigger if exists trg_strategic_plans_updated_at on public.strategic_plans;
create trigger trg_strategic_plans_updated_at before update on public.strategic_plans
for each row execute function public.touch_planning_updated_at();
drop trigger if exists trg_department_budgets_updated_at on public.department_budgets;
create trigger trg_department_budgets_updated_at before update on public.department_budgets
for each row execute function public.touch_planning_updated_at();
drop trigger if exists trg_strategic_actions_updated_at on public.strategic_actions;
create trigger trg_strategic_actions_updated_at before update on public.strategic_actions
for each row execute function public.touch_planning_updated_at();

create or replace view public.v_planning_budget_control
with (security_invoker = true) as
select
  b.id as budget_id, b.plan_id, p.fiscal_year, p.title as plan_title, p.status as plan_status,
  b.department, b.team_id, b.category, b.project_name, b.activity_name,
  b.budget_initial, b.budget_revised, b.committed_amount, b.actual_amount,
  b.forecast_amount, b.revenue_forecast, b.actual_revenue,
  (b.budget_revised - b.committed_amount) as uncommitted_budget,
  (b.budget_revised - b.actual_amount) as remaining_budget,
  (b.actual_amount - b.budget_revised) as overspend_amount,
  case when b.budget_revised = 0 then 0 else round((b.actual_amount / b.budget_revised) * 100, 2) end as execution_percent,
  (b.actual_revenue - b.revenue_forecast) as revenue_variance,
  b.risk_level, b.status as budget_status, b.variance_reason, b.last_reviewed_at
from public.department_budgets b
join public.strategic_plans p on p.id = b.plan_id;


-- MIGRATION 20261025062212 | persist_imported_contacts_and_lead_conversion
create table if not exists public.imported_phone_contacts (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id) on delete cascade,
 contact_key text not null,
 first_name text,
 last_name text,
 phone text,
 secondary_phone text,
 email text,
 whatsapp_primary boolean not null default false,
 whatsapp_secondary boolean not null default false,
 selected boolean not null default false,
 source text not null default 'import',
 status text not null default 'pending' check (status in ('pending','created','duplicate','invalid')),
 lead_id uuid,
 last_error text,
 imported_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(user_id, contact_key)
);
alter table public.imported_phone_contacts enable row level security;
drop policy if exists "Users manage own imported phone contacts" on public.imported_phone_contacts;
create policy "Users manage own imported phone contacts" on public.imported_phone_contacts for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
grant select, insert, update, delete on public.imported_phone_contacts to authenticated;

-- MIGRATION 20261025063535 | 20261025_finance_budget_reconciliation_allocations
create table if not exists public.finance_transaction_budget_allocations (
  id uuid primary key default gen_random_uuid(),
  transaction_id uuid not null references public.finance_transactions(id) on delete cascade,
  budget_id uuid not null references public.department_budgets(id) on delete cascade,
  allocated_amount numeric(14,2) not null check (allocated_amount > 0),
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  unique(transaction_id,budget_id)
);
create index if not exists finance_tx_budget_alloc_tx_idx on public.finance_transaction_budget_allocations(transaction_id);
create index if not exists finance_tx_budget_alloc_budget_idx on public.finance_transaction_budget_allocations(budget_id);
alter table public.finance_transaction_budget_allocations enable row level security;
drop policy if exists finance_tx_budget_alloc_read on public.finance_transaction_budget_allocations;
create policy finance_tx_budget_alloc_read on public.finance_transaction_budget_allocations for select using (public.finance_can_view());
drop policy if exists finance_tx_budget_alloc_insert on public.finance_transaction_budget_allocations;
create policy finance_tx_budget_alloc_insert on public.finance_transaction_budget_allocations for insert with check (public.finance_can_manage() and created_by = auth.uid());
drop policy if exists finance_tx_budget_alloc_update on public.finance_transaction_budget_allocations;
create policy finance_tx_budget_alloc_update on public.finance_transaction_budget_allocations for update using (public.finance_can_manage()) with check (public.finance_can_manage());
drop policy if exists finance_tx_budget_alloc_delete on public.finance_transaction_budget_allocations;
create policy finance_tx_budget_alloc_delete on public.finance_transaction_budget_allocations for delete using (public.finance_can_manage());
create or replace view public.v_planning_budget_reconciliation with (security_invoker=true) as
select b.id as budget_id, b.plan_id, b.department, b.category, b.project_name, b.activity_name, b.period_start, b.period_end,
  coalesce(sum(case when t.direction in ('out','expense','sortie','debit') and t.status in ('paid','completed','validated','approved','confirmed') then a.allocated_amount else 0 end),0) as linked_actual_expenses,
  coalesce(sum(case when t.direction in ('in','income','entree','credit','revenue') and t.status in ('paid','completed','validated','approved','confirmed') then a.allocated_amount else 0 end),0) as linked_actual_revenue,
  count(distinct t.id) filter (where t.status in ('paid','completed','validated','approved','confirmed')) as linked_transactions,
  b.actual_amount as manually_entered_actual_amount,
  b.actual_revenue as manually_entered_actual_revenue,
  coalesce(sum(a.allocated_amount),0) as total_allocated
from public.department_budgets b
left join public.finance_transaction_budget_allocations a on a.budget_id=b.id
left join public.finance_transactions t on t.id=a.transaction_id
group by b.id,b.plan_id,b.department,b.category,b.project_name,b.activity_name,b.period_start,b.period_end,b.actual_amount,b.actual_revenue;


-- MIGRATION 20261025070554 | fix_planning_horizon_and_finance_reconciliation
-- Correct planning form constraints and align reconciliation with the live finance journal vocabulary.
alter table public.strategic_plans drop constraint if exists strategic_plans_horizon_check;
alter table public.strategic_plans add constraint strategic_plans_horizon_check
  check (planning_horizon in ('annual','multi_year','quarterly','monthly','operational'));

create or replace view public.v_planning_budget_reconciliation
with (security_invoker=true) as
select
  b.id as budget_id,
  b.plan_id,
  b.department,
  b.category,
  b.project_name,
  b.activity_name,
  b.period_start,
  b.period_end,
  coalesce(sum(case
    when lower(coalesce(t.direction,'')) in ('sortie','out','expense','debit')
     and lower(coalesce(t.status,'')) in ('valide','paid','completed','validated','approved','confirmed')
    then a.allocated_amount else 0 end),0) as linked_actual_expenses,
  coalesce(sum(case
    when lower(coalesce(t.direction,'')) in ('entree','in','income','credit','revenue')
     and lower(coalesce(t.status,'')) in ('valide','paid','completed','validated','approved','confirmed')
    then a.allocated_amount else 0 end),0) as linked_actual_revenue,
  count(distinct t.id) filter (
    where lower(coalesce(t.status,'')) in ('valide','paid','completed','validated','approved','confirmed')
  ) as linked_transactions,
  b.actual_amount as manually_entered_actual_amount,
  b.actual_revenue as manually_entered_actual_revenue,
  coalesce(sum(a.allocated_amount),0) as total_allocated
from public.department_budgets b
left join public.finance_transaction_budget_allocations a on a.budget_id=b.id
left join public.finance_transactions t on t.id=a.transaction_id
group by b.id,b.plan_id,b.department,b.category,b.project_name,b.activity_name,
  b.period_start,b.period_end,b.actual_amount,b.actual_revenue;

-- Explicit SQL privileges are required in addition to row-level security policies.
grant select, insert, update, delete on public.finance_transaction_budget_allocations to authenticated;
grant select on public.v_planning_budget_reconciliation to authenticated;

-- MIGRATION 20261025070639 | reconcile_shared_plantation_yao_zagble_20261025
begin;
-- Restore the documented shared-plantation relationship: 4 ha total, 2 ha attributed to each beneficiary.
update public.parcelles
set nom = 'Plantation partagée YAO KONAN EMMANUEL — ZAGBLE BOLOU JEAN-JACQUES',
    updated_at = now()
where id = '6d00d15d-f7aa-4b31-ad6f-2b7d4a14c9e4'
  and surface_totale_ha = 4
  and proprietaire_id = '2702d6e0-3860-45a2-aa55-b1b2d3dbfabc';

update public.plantations
set parcelle_id = '6d00d15d-f7aa-4b31-ad6f-2b7d4a14c9e4',
    updated_at = now()
where id = 'e8b99368-9415-418d-8399-4e0dbfb6df2c'
  and client_id = '06b2d0c3-940a-45e5-981a-f7534e5553c0'
  and superficie_ha = 2
  and surface_reellement_plantee = 2
  and parcelle_id is null;
commit;


-- ARCHIVE HISTORIQUE CRM — sources récupérées depuis supabase_migrations.schema_migrations.
-- NE PAS EXÉCUTER : ces migrations ont déjà été enregistrées dans l'historique de production.

-- MIGRATION 20261011231311 | fix_team_member_assignment_rls

CREATE OR REPLACE FUNCTION public.assign_profile_to_equipe(p_profile_id uuid, p_equipe_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT private.has_role_permission('parametres.manage_teams') THEN
    RAISE EXCEPTION 'Permission refusée pour gérer les membres des équipes'
      USING ERRCODE = '42501';
  END IF;

  IF p_equipe_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.equipes WHERE id = p_equipe_id
  ) THEN
    RAISE EXCEPTION 'Équipe introuvable' USING ERRCODE = '22023';
  END IF;

  UPDATE public.profiles
     SET equipe_id = p_equipe_id,
         updated_at = now()
   WHERE id = p_profile_id
     AND actif = true;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Profil introuvable ou inactif' USING ERRCODE = 'P0002';
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.assign_profile_to_equipe(uuid, uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.assign_profile_to_equipe(uuid, uuid) TO authenticated;


-- MIGRATION 20261012094200 | add_hr_base_salary_and_pdg_draft_payroll_delete
alter table public.profiles add column if not exists salaire_base numeric(14,2) null;

create or replace function public.pdg_delete_payroll_draft(p_run_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null or not exists (
    select 1 from public.user_roles ur
    where ur.user_id = auth.uid() and ur.role in ('pdg','super_admin')
  ) then
    raise exception 'Seul le PDG peut supprimer un brouillon de paie' using errcode = '42501';
  end if;

  if not exists (
    select 1 from public.finance_payroll_runs r
    where r.id = p_run_id and r.status = 'brouillon'
  ) then
    raise exception 'Seuls les brouillons de paie peuvent être supprimés' using errcode = '22023';
  end if;

  delete from public.finance_payroll_items where payroll_run_id = p_run_id;
  delete from public.finance_payroll_runs where id = p_run_id and status = 'brouillon';
end;
$$;
revoke all on function public.pdg_delete_payroll_draft(uuid) from public, anon;
grant execute on function public.pdg_delete_payroll_draft(uuid) to authenticated;

-- MIGRATION 20261012094804 | backfill_hr_salary_from_existing_payroll_profiles
update public.profiles p set salaire_base = s.base_salary from public.finance_salary_profiles s where s.profile_id = p.id and p.salaire_base is null and s.active = true and s.base_salary > 0;

-- MIGRATION 20261012102631 | add_lead_campement_quartier_and_owner_update_access
alter table public.leads add column if not exists campement_quartier text;

drop policy if exists "Scoped staff update leads" on public.leads;
create policy "Scoped staff update leads"
on public.leads
for update
to authenticated
using (
  private.is_global_admin((select auth.uid()))
  or (
    private.has_role_permission('leads.update')
    and (
      assigned_to = (select auth.uid())
      or created_by = (select auth.uid())
    )
  )
)
with check (
  private.is_global_admin((select auth.uid()))
  or (
    private.has_role_permission('leads.update')
    and (
      (assigned_to = (select auth.uid()) or created_by = (select auth.uid()))
      and (
        assigned_to is null
        or assigned_to = (select auth.uid())
        or private.can_assign_lead_to((select auth.uid()), assigned_to)
      )
    )
  )
);

-- MIGRATION 20261012102658 | allow_lead_creators_to_update_owned_leads
drop policy if exists "Scoped staff update leads" on public.leads;
create policy "Scoped staff update leads"
on public.leads
for update
to authenticated
using (
  private.is_global_admin((select auth.uid()))
  or (
    (private.has_role_permission('leads.update') or private.has_role_permission('leads.create'))
    and (assigned_to = (select auth.uid()) or created_by = (select auth.uid()))
  )
)
with check (
  private.is_global_admin((select auth.uid()))
  or (
    (private.has_role_permission('leads.update') or private.has_role_permission('leads.create'))
    and (assigned_to = (select auth.uid()) or created_by = (select auth.uid()))
    and (
      assigned_to is null
      or assigned_to = (select auth.uid())
      or private.can_assign_lead_to((select auth.uid()), assigned_to)
    )
  )
);

-- MIGRATION 20261012114729 | add_campement_residence_to_leads_clients_owners
ALTER TABLE public.leads ADD COLUMN IF NOT EXISTS campement_id uuid; ALTER TABLE public.clients ADD COLUMN IF NOT EXISTS campement_id uuid; ALTER TABLE public.proprietaires_terres ADD COLUMN IF NOT EXISTS campement_id uuid; DO $$ BEGIN IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'leads_campement_id_fkey') THEN ALTER TABLE public.leads ADD CONSTRAINT leads_campement_id_fkey FOREIGN KEY (campement_id) REFERENCES public.campements(id) ON UPDATE CASCADE ON DELETE SET NULL; END IF; IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'clients_campement_id_fkey') THEN ALTER TABLE public.clients ADD CONSTRAINT clients_campement_id_fkey FOREIGN KEY (campement_id) REFERENCES public.campements(id) ON UPDATE CASCADE ON DELETE SET NULL; END IF; IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'proprietaires_terres_campement_id_fkey') THEN ALTER TABLE public.proprietaires_terres ADD CONSTRAINT proprietaires_terres_campement_id_fkey FOREIGN KEY (campement_id) REFERENCES public.campements(id) ON UPDATE CASCADE ON DELETE SET NULL; END IF; END $$; CREATE INDEX IF NOT EXISTS idx_leads_campement_id ON public.leads(campement_id); CREATE INDEX IF NOT EXISTS idx_clients_campement_id ON public.clients(campement_id); CREATE INDEX IF NOT EXISTS idx_proprietaires_terres_campement_id ON public.proprietaires_terres(campement_id);

-- MIGRATION 20261012114806 | add_owner_lieu_residence
ALTER TABLE public.proprietaires_terres ADD COLUMN IF NOT EXISTS lieu_residence text;

-- MIGRATION 20261012200811 | fix_profile_org_scope_and_team_assignment
CREATE OR REPLACE FUNCTION public.normalize_profile_org_scope()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE v_type text;
BEGIN
  IF NEW.relation_rh IN ('PDG','DG','Associé / Actionnaire') THEN
    NEW.departement=NULL;
    NEW.equipe_id=NULL;
    NEW.district_id=NULL;
    NEW.region_id=NULL;
    NEW.taux_commission=NULL;
    RETURN NEW;
  END IF;

  IF NEW.equipe_id IS NOT NULL AND COALESCE(NEW.departement,'') = '' THEN
    SELECT type_equipe INTO v_type FROM public.equipes WHERE id = NEW.equipe_id;
    IF v_type IS NOT NULL THEN
      NEW.departement := CASE lower(v_type)
        WHEN 'commercial' THEN 'Commercial'
        WHEN 'technique' THEN 'Technique'
        WHEN 'service_client' THEN 'Service client'
        ELSE initcap(replace(v_type,'_',' ')) END;
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.assign_profile_to_equipe(p_profile_id uuid, p_equipe_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT (private.has_role_permission('parametres.manage_teams') OR private.is_global_admin(auth.uid())) THEN
    RAISE EXCEPTION 'Permission refusée pour gérer les membres des équipes'
      USING ERRCODE = '42501';
  END IF;

  IF p_equipe_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.equipes WHERE id = p_equipe_id
  ) THEN
    RAISE EXCEPTION 'Équipe introuvable' USING ERRCODE = '22023';
  END IF;

  PERFORM set_config('app.internal_coverage_sync', 'true', true);
  UPDATE public.profiles
     SET equipe_id = p_equipe_id,
         updated_at = now()
   WHERE id = p_profile_id
     AND actif = true;
  IF NOT FOUND THEN
    PERFORM set_config('app.internal_coverage_sync', 'false', true);
    RAISE EXCEPTION 'Profil introuvable ou inactif' USING ERRCODE = 'P0002';
  END IF;
  PERFORM set_config('app.internal_coverage_sync', 'false', true);

  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_profile_id AND equipe_id IS NOT DISTINCT FROM p_equipe_id) THEN
    RAISE EXCEPTION 'Affectation refusée par une règle du profil' USING ERRCODE = '42501';
  END IF;
END;
$function$;

-- MIGRATION 20261012223304 | senndo_secure_provider_foundation
-- Senndo integration foundation: additive and backwards-compatible.
create schema if not exists private;

create table if not exists public.notification_provider_webhook_receipts (
  id uuid primary key default gen_random_uuid(),
  fournisseur text not null,
  event_id text not null,
  event_type text not null,
  provider_message_id text,
  payload jsonb not null default '{}'::jsonb,
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  processing_error text,
  constraint notification_provider_webhook_receipts_provider_event_unique unique (fournisseur, event_id)
);

alter table public.notification_provider_webhook_receipts enable row level security;
revoke all on public.notification_provider_webhook_receipts from anon, authenticated;
grant all on public.notification_provider_webhook_receipts to service_role;

alter table public.notification_deliveries drop constraint if exists notification_deliveries_canal_check;
alter table public.notification_deliveries add constraint notification_deliveries_canal_check
  check (canal = any (array['app','email','sms','whatsapp','voice']::text[]));

alter table public.notification_automations drop constraint if exists notification_automations_canal_check;
alter table public.notification_automations add constraint notification_automations_canal_check
  check (canal = any (array['app','email','sms','whatsapp','auto','email_sms','voice']::text[]));

-- Vault-backed secret store. Only service_role may call these RPCs; no client role receives execute.
create or replace function private.senndo_store_secret(p_name text, p_value text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, vault, private
as $$
declare v_id uuid;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_name not in ('senndo_api_key','senndo_webhook_secret') then
    raise exception 'invalid secret name' using errcode = '22023';
  end if;
  if p_value is null or length(trim(p_value)) < 8 or length(p_value) > 4096 then
    raise exception 'invalid secret value' using errcode = '22023';
  end if;
  select id into v_id from vault.secrets where name = p_name limit 1;
  if v_id is null then
    perform vault.create_secret(p_value, p_name, 'AgriCapital Senndo integration secret', null);
  else
    perform vault.update_secret(v_id, p_value, p_name, 'AgriCapital Senndo integration secret', null);
  end if;
end;
$$;

create or replace function private.senndo_get_secret(p_name text)
returns text
language plpgsql
security definer
set search_path = pg_catalog, vault, private
as $$
declare v_value text;
begin
  if coalesce(auth.role(), '') <> 'service_role' then
    raise exception 'forbidden' using errcode = '42501';
  end if;
  if p_name not in ('senndo_api_key','senndo_webhook_secret') then
    raise exception 'invalid secret name' using errcode = '22023';
  end if;
  select decrypted_secret into v_value from vault.decrypted_secrets where name = p_name limit 1;
  return v_value;
end;
$$;

revoke all on function private.senndo_store_secret(text,text) from public, anon, authenticated;
revoke all on function private.senndo_get_secret(text) from public, anon, authenticated;
grant execute on function private.senndo_store_secret(text,text) to service_role;
grant execute on function private.senndo_get_secret(text) to service_role;


-- MIGRATION 20261012223330 | senndo_secret_rpc_service_role_wrappers
create or replace function public.senndo_store_secret(p_name text, p_value text)
returns void language sql security definer set search_path=pg_catalog,private
as $$ select private.senndo_store_secret(p_name,p_value); $$;
create or replace function public.senndo_get_secret(p_name text)
returns text language sql security definer set search_path=pg_catalog,private
as $$ select private.senndo_get_secret(p_name); $$;
revoke all on function public.senndo_store_secret(text,text) from public, anon, authenticated;
revoke all on function public.senndo_get_secret(text) from public, anon, authenticated;
grant execute on function public.senndo_store_secret(text,text) to service_role;
grant execute on function public.senndo_get_secret(text) to service_role;

-- MIGRATION 20261012223523 | add_foncier_mobilizer_roles_and_lead_classification
-- Add two territorial roles without changing existing roles or CRUD behavior.
insert into public.app_roles (code,nom,court,description,niveau,niveau_label,actif)
values
 ('mobilisateur_foncier','Mobilisateur foncier','MF','Prospection foncière, création de leads et enregistrement de propriétaires/parcelles dans son périmètre personnel.',5,'Opérationnel',true),
 ('superviseur_mobilisation_fonciere','Superviseur de zone foncière','SZF','Supervision des mobilisateurs fonciers et des dossiers fonciers de sa région.',3,'Management',true)
on conflict (code) do update set nom=excluded.nom,court=excluded.court,description=excluded.description,niveau=excluded.niveau,niveau_label=excluded.niveau_label,actif=true,updated_at=now();

insert into public.role_permissions(role_code,permission_code)
select r.role_code,p.permission_code
from (values
 ('mobilisateur_foncier'),('superviseur_mobilisation_fonciere')
) r(role_code)
cross join (values
 ('dashboard.view'),('leads.view'),('leads.create'),('leads.update'),
 ('proprietaires.view'),('proprietaires.create'),('proprietaires.update'),
 ('parcelles.view'),('parcelles.create'),('commissions.view'),('portefeuilles.view')
) p(permission_code)
on conflict (role_code,permission_code) do nothing;

alter table public.leads add column if not exists type_lead text not null default 'client';
alter table public.leads add column if not exists offre_code text;
alter table public.leads add column if not exists formule_code text;
alter table public.leads drop constraint if exists leads_type_lead_check;
alter table public.leads add constraint leads_type_lead_check check (type_lead in ('client','proprietaire_foncier'));

-- Keep the public lead intake restrictions, while allowing the two new staff account request roles.
drop policy if exists "Public can submit pending account requests" on public.account_requests;
create policy "Public can submit pending account requests" on public.account_requests
for insert to anon, authenticated
with check (
 statut='en_attente' and traite_par is null and traite_le is null and motif_rejet is null
 and nom_complet is not null and length(btrim(nom_complet)) between 2 and 120
 and email is not null and email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$'
 and telephone is not null and length(btrim(telephone))>=8
 and role_souhaite = any(array['commercial','technicien','agent_terrain','user','mobilisateur_foncier','superviseur_mobilisation_fonciere']::text[])
 and (photo_url is null or photo_url like '%/storage/v1/object/%/documents/account-requests/%')
 and (cv_url is null or cv_url like '%/storage/v1/object/%/documents/account-requests/%')
);

-- Owner records are scoped only for the new roles; all pre-existing roles retain their current permissions.
drop policy if exists "Authorized users can view proprietaires" on public.proprietaires_terres;
create policy "Authorized users can view proprietaires" on public.proprietaires_terres
for select to authenticated
using (
 private.has_role_permission('proprietaires.view') and (
   not exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('mobilisateur_foncier','superviseur_mobilisation_fonciere'))
   or exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role='mobilisateur_foncier' and created_by=auth.uid())
   or exists (select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where ur.user_id=auth.uid() and ur.role='superviseur_mobilisation_fonciere' and p.region_id=proprietaires_terres.region_id)
 )
);

drop policy if exists "Authorized users can insert proprietaires" on public.proprietaires_terres;
create policy "Authorized users can insert proprietaires" on public.proprietaires_terres
for insert to authenticated
with check (
 private.has_role_permission('proprietaires.create') and (
   not exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('mobilisateur_foncier','superviseur_mobilisation_fonciere'))
   or (created_by=auth.uid() and exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role='mobilisateur_foncier'))
   or exists (select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where ur.user_id=auth.uid() and ur.role='superviseur_mobilisation_fonciere' and p.region_id=proprietaires_terres.region_id)
 )
);

drop policy if exists "Authorized users can update proprietaires" on public.proprietaires_terres;
create policy "Authorized users can update proprietaires" on public.proprietaires_terres
for update to authenticated
using (
 private.has_role_permission('proprietaires.update') and (
   not exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('mobilisateur_foncier','superviseur_mobilisation_fonciere'))
   or exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role='mobilisateur_foncier' and created_by=auth.uid())
   or exists (select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where ur.user_id=auth.uid() and ur.role='superviseur_mobilisation_fonciere' and p.region_id=proprietaires_terres.region_id)
 )
)
with check (
 private.has_role_permission('proprietaires.update') and (
   not exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('mobilisateur_foncier','superviseur_mobilisation_fonciere'))
   or exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role='mobilisateur_foncier' and created_by=auth.uid())
   or exists (select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where ur.user_id=auth.uid() and ur.role='superviseur_mobilisation_fonciere' and p.region_id=proprietaires_terres.region_id)
 )
);

-- New roles only see leads they created or leads in their supervised region.
drop policy if exists "Scoped staff view leads" on public.leads;
create policy "Scoped staff view leads" on public.leads
for select to authenticated
using (
 private.can_access_lead(auth.uid(), id)
 and (
   not exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('mobilisateur_foncier','superviseur_mobilisation_fonciere'))
   or exists (select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role='mobilisateur_foncier' and leads.created_by=auth.uid())
   or exists (select 1 from public.user_roles ur join public.profiles p on p.user_id=ur.user_id where ur.user_id=auth.uid() and ur.role='superviseur_mobilisation_fonciere' and p.region_id=leads.region_id)
 )
);


-- MIGRATION 20261012223817 | add_foncier_account_request_zone
alter table public.account_requests add column if not exists sous_prefecture_id uuid;
create index if not exists account_requests_sous_prefecture_idx on public.account_requests(sous_prefecture_id) where sous_prefecture_id is not null;

-- MIGRATION 20261012224212 | tighten_account_request_email_validation
drop policy if exists "Public can submit pending account requests" on public.account_requests;
create policy "Public can submit pending account requests" on public.account_requests
for insert to anon, authenticated
with check (
 statut='en_attente' and traite_par is null and traite_le is null and motif_rejet is null
 and nom_complet is not null and length(btrim(nom_complet)) between 2 and 120
 and email is not null and email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+[.][A-Z]{2,}$'
 and telephone is not null and length(btrim(telephone))>=8
 and role_souhaite = any(array['commercial','technicien','agent_terrain','user','mobilisateur_foncier','superviseur_mobilisation_fonciere']::text[])
 and district_id is not null
 and exists (select 1 from public.v_geo_districts d where d.id=district_id and d.est_actif_effectif=true)
 and (region_id is null or exists (select 1 from public.v_geo_regions r where r.id=region_id and r.district_id=district_id and r.est_active_effectif=true))
 and (departement_geo_id is null or exists (select 1 from public.v_geo_departements d where d.id=departement_geo_id and d.region_id=region_id and d.est_actif_effectif=true))
 and (sous_prefecture_id is null or exists (select 1 from public.v_geo_sous_prefectures s where s.id=sous_prefecture_id and s.departement_id=departement_geo_id and s.est_active_effectif=true))
 and (photo_url is null or photo_url like '%/storage/v1/object/%/documents/account-requests/%')
 and (cv_url is null or cv_url like '%/storage/v1/object/%/documents/account-requests/%')
);

-- MIGRATION 20261012224223 | qualify_account_request_geography_checks
drop policy if exists "Public can submit pending account requests" on public.account_requests;
create policy "Public can submit pending account requests" on public.account_requests
for insert to anon, authenticated
with check (
 statut='en_attente' and traite_par is null and traite_le is null and motif_rejet is null
 and nom_complet is not null and length(btrim(nom_complet)) between 2 and 120
 and email is not null and email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+[.][A-Z]{2,}$'
 and telephone is not null and length(btrim(telephone))>=8
 and role_souhaite = any(array['commercial','technicien','agent_terrain','user','mobilisateur_foncier','superviseur_mobilisation_fonciere']::text[])
 and account_requests.district_id is not null
 and exists (select 1 from public.v_geo_districts d where d.id=account_requests.district_id and d.est_actif_effectif=true)
 and (account_requests.region_id is null or exists (select 1 from public.v_geo_regions r where r.id=account_requests.region_id and r.district_id=account_requests.district_id and r.est_active_effectif=true))
 and (account_requests.departement_geo_id is null or exists (select 1 from public.v_geo_departements d where d.id=account_requests.departement_geo_id and d.region_id=account_requests.region_id and d.est_actif_effectif=true))
 and (account_requests.sous_prefecture_id is null or exists (select 1 from public.v_geo_sous_prefectures s where s.id=account_requests.sous_prefecture_id and s.departement_id=account_requests.departement_geo_id and s.est_active_effectif=true))
 and (account_requests.photo_url is null or account_requests.photo_url like '%/storage/v1/object/%/documents/account-requests/%')
 and (account_requests.cv_url is null or account_requests.cv_url like '%/storage/v1/object/%/documents/account-requests/%')
);

-- MIGRATION 20261012224244 | scope_foncier_supervisor_commissions_and_portfolios
create or replace function private.can_read_commission(_user_id uuid, _profile_id uuid, _type text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    private.is_global_admin(_user_id)
    or exists(select 1 from public.user_roles where user_id=_user_id and role in ('comptable','responsable_operations'))
    or exists(
      select 1
      from public.profiles viewer
      join public.profiles target on target.id=_profile_id
      where viewer.user_id=_user_id
        and (
          viewer.id=target.id
          or (
            viewer.equipe_id is not null and viewer.equipe_id=target.equipe_id
            and exists(select 1 from public.user_roles ur where ur.user_id=_user_id and ur.role in ('chef_equipe_commercial','chef_equipe_technique','chef_equipe_service_client'))
            and (
              (_type='technique' and exists(select 1 from public.user_roles ur where ur.user_id=target.user_id and ur.role='technicien'))
              or (_type<>'technique' and exists(select 1 from public.user_roles ur where ur.user_id=target.user_id and ur.role in ('commercial','chef_equipe_commercial')))
            )
          )
          or (
            exists(select 1 from public.user_roles ur where ur.user_id=_user_id and ur.role='responsable_commercial')
            and _type<>'technique'
            and exists(select 1 from public.user_roles ur where ur.user_id=target.user_id and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial'))
          )
          or (
            exists(select 1 from public.user_roles ur where ur.user_id=_user_id and ur.role='superviseur_mobilisation_fonciere')
            and viewer.region_id is not null and viewer.region_id=target.region_id
            and exists(select 1 from public.user_roles ur where ur.user_id=target.user_id and ur.role='mobilisateur_foncier')
          )
        )
    );
$function$;

drop policy if exists "Foncier supervisor regional portfolios" on public.portefeuilles;
create policy "Foncier supervisor regional portfolios" on public.portefeuilles
for select to authenticated
using (
 exists(select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role='superviseur_mobilisation_fonciere')
 and exists(
   select 1 from public.profiles viewer
   join public.profiles target on target.user_id=portefeuilles.user_id
   where viewer.user_id=auth.uid() and viewer.region_id is not null
     and viewer.region_id=target.region_id
     and exists(select 1 from public.user_roles ur where ur.user_id=target.user_id and ur.role='mobilisateur_foncier')
 )
);

-- MIGRATION 20261012224624 | preserve_existing_account_request_roles
drop policy if exists "Public can submit pending account requests" on public.account_requests;
create policy "Public can submit pending account requests" on public.account_requests
for insert to anon, authenticated
with check (
 statut='en_attente' and traite_par is null and traite_le is null and motif_rejet is null
 and nom_complet is not null and length(btrim(nom_complet)) between 2 and 120
 and email is not null and email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+[.][A-Z]{2,}$'
 and telephone is not null and length(btrim(telephone))>=8
 and role_souhaite = any(array[
   'commercial','technicien','agent_terrain','user','chef_equipe_commercial','chef_equipe_technique',
   'responsable_commercial','responsable_technique_agronomique','responsable_zone','comptable','service_client','operations',
   'mobilisateur_foncier','superviseur_mobilisation_fonciere'
 ]::text[])
 and account_requests.district_id is not null
 and exists (select 1 from public.v_geo_districts d where d.id=account_requests.district_id and d.est_actif_effectif=true)
 and (account_requests.region_id is null or exists (select 1 from public.v_geo_regions r where r.id=account_requests.region_id and r.district_id=account_requests.district_id and r.est_active_effectif=true))
 and (account_requests.departement_geo_id is null or exists (select 1 from public.v_geo_departements d where d.id=account_requests.departement_geo_id and d.region_id=account_requests.region_id and d.est_actif_effectif=true))
 and (account_requests.sous_prefecture_id is null or exists (select 1 from public.v_geo_sous_prefectures s where s.id=account_requests.sous_prefecture_id and s.departement_id=account_requests.departement_geo_id and s.est_active_effectif=true))
 and (account_requests.photo_url is null or account_requests.photo_url like '%/storage/v1/object/%/documents/account-requests/%')
 and (account_requests.cv_url is null or account_requests.cv_url like '%/storage/v1/object/%/documents/account-requests/%')
);

-- MIGRATION 20261012224634 | allow_voice_notification_campaigns
alter table public.notification_campaigns drop constraint if exists notification_campaigns_canal_check;
alter table public.notification_campaigns add constraint notification_campaigns_canal_check
check (canal = any (array['app','email','sms','whatsapp','auto','email_sms','voice']::text[]));

-- MIGRATION 20261012224711 | allow_active_offer_catalog_for_staff
drop policy if exists "Active offer catalogue visible to staff" on public.offres;
create policy "Active offer catalogue visible to staff" on public.offres
for select to authenticated
using (actif = true and private.is_staff(auth.uid()));

-- MIGRATION 20261012233953 | agricapital_internal_plantation_beneficiary
alter table public.clients add column if not exists is_internal boolean not null default false;
create unique index if not exists clients_single_internal_agricapital on public.clients (is_internal) where is_internal = true;
insert into public.clients (
  id_unique, nom, nom_famille, prenoms, nom_complet, telephone, type_client, offre_id,
  famille_offre, formule_code, formule_nom, compte_actif, statut, statut_global, is_internal
)
select 'AC-INTERNAL', 'AgriCapital', 'AgriCapital', '', 'AgriCapital', '+2250564551717',
       'client', o.id, 'PALMINVEST', 'palm-invest', 'PalmInvest', true, 'actif', 'actif', true
from public.offres o
where o.code='palm-invest' and o.actif=true
on conflict (is_internal) where is_internal = true
do update set
  offre_id=excluded.offre_id,
  famille_offre=excluded.famille_offre,
  formule_code=excluded.formule_code,
  formule_nom=excluded.formule_nom,
  compte_actif=true,
  statut='actif',
  statut_global='actif';
create or replace function public.transfer_agricapital_plantation(p_plantation_id uuid, p_client_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_internal_client uuid;
  v_target public.clients%rowtype;
  v_plantation public.plantations%rowtype;
begin
  if v_actor is null then raise exception 'Authentification requise'; end if;
  if not exists (
    select 1 from public.user_roles ur
    where ur.user_id=v_actor and ur.role in ('pdg','dg','admin','super_admin','responsable_operations','responsable_technique_agronomique','directeur_tc')
  ) then raise exception 'Permission insuffisante pour transférer une plantation'; end if;

  select c.id into v_internal_client from public.clients c where c.is_internal=true limit 1;
  if v_internal_client is null then raise exception 'Le bénéficiaire AgriCapital interne est introuvable'; end if;
  select * into v_target from public.clients where id=p_client_id;
  if not found then raise exception 'Client bénéficiaire introuvable'; end if;
  if v_target.is_internal then raise exception 'Choisissez un client destinataire, pas le compte interne'; end if;
  if not (upper(coalesce(v_target.famille_offre,''))='PALMINVEST'
      or upper(coalesce(v_target.formule_code,'')) like 'PALM%INVEST%'
      or lower(coalesce(v_target.formule_nom,'')) like '%palminvest%') then
    raise exception 'Le transfert est réservé aux clients PalmInvest';
  end if;

  select * into v_plantation from public.plantations where id=p_plantation_id for update;
  if not found then raise exception 'Plantation introuvable'; end if;
  if v_plantation.client_id is distinct from v_internal_client then
    raise exception 'Seules les plantations actuellement détenues par AgriCapital peuvent être transférées';
  end if;

  update public.plantations set client_id=p_client_id, updated_at=now() where id=p_plantation_id;
  if v_plantation.lot_id is not null then
    update public.lots_hectares set client_id=p_client_id, statut='attribue',
      date_attribution=coalesce(date_attribution,current_date)
    where id=v_plantation.lot_id and (client_id is null or client_id=v_internal_client);
  end if;
  update public.clients set nombre_plantations=(
    select count(*)::int from public.plantations where client_id=v_internal_client
  ), total_hectares=(
    select coalesce(sum(superficie_ha),0) from public.plantations where client_id=v_internal_client
  ) where id=v_internal_client;
  update public.clients set nombre_plantations=(
    select count(*)::int from public.plantations where client_id=p_client_id
  ), total_hectares=(
    select coalesce(sum(superficie_ha),0) from public.plantations where client_id=p_client_id
  ) where id=p_client_id;
  return jsonb_build_object('ok',true,'plantation_id',p_plantation_id,'client_id',p_client_id,'ancienne_entite','AgriCapital','nouveau_beneficiaire',v_target.nom_complet);
end;
$function$;
revoke all on function public.transfer_agricapital_plantation(uuid,uuid) from public, anon;
grant execute on function public.transfer_agricapital_plantation(uuid,uuid) to authenticated;

-- MIGRATION 20261012234152 | correct_offer_recap_descriptions_and_transfer_attributions
update public.offres
set description = case
  when code='palm-invest' then 'Plantation clé en main, sans terre préalable, avec un contrat de propriété de 28 ans. Les montants et la durée de paiement sont calculés selon la formule active.'
  when code='terra-palm' then 'Vous disposez de la terre ; AgriCapital vous accompagne pour en faire une plantation productive, avec propriété du bénéficiaire. Les montants et la durée de paiement sont calculés selon la formule active.'
  when code='PALMTERROIR' then 'Solution de valorisation de votre parcelle. Les tarifs, mensualités et échéances dépendent de la formule sélectionnée : Essentielle ou Flexible (+).'
  else description
end
where code in ('palm-invest','terra-palm','PALMTERROIR');

create or replace function public.transfer_agricapital_plantation(p_plantation_id uuid, p_client_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_internal_client uuid;
  v_target public.clients%rowtype;
  v_plantation public.plantations%rowtype;
begin
  if v_actor is null then raise exception 'Authentification requise'; end if;
  if not exists (
    select 1 from public.user_roles ur
    where ur.user_id=v_actor and ur.role in ('pdg','dg','admin','super_admin','responsable_operations','responsable_technique_agronomique','directeur_tc','technicien','chef_equipe_technique')
  ) then raise exception 'Permission insuffisante pour transférer une plantation'; end if;

  select c.id into v_internal_client from public.clients c where c.is_internal=true limit 1;
  if v_internal_client is null then raise exception 'Le bénéficiaire AgriCapital interne est introuvable'; end if;
  select * into v_target from public.clients where id=p_client_id;
  if not found then raise exception 'Client bénéficiaire introuvable'; end if;
  if v_target.is_internal then raise exception 'Choisissez un client destinataire, pas le compte interne'; end if;
  if not (upper(coalesce(v_target.famille_offre,''))='PALMINVEST'
      or upper(coalesce(v_target.formule_code,'')) like '%PALMINVEST%'
      or upper(coalesce(v_target.formule_nom,'')) like '%PALMINVEST%') then
    raise exception 'Le transfert est réservé aux clients PalmInvest';
  end if;

  select * into v_plantation from public.plantations where id=p_plantation_id for update;
  if not found then raise exception 'Plantation introuvable'; end if;
  if v_plantation.client_id is distinct from v_internal_client then
    raise exception 'Seules les plantations actuellement détenues par AgriCapital peuvent être transférées';
  end if;

  update public.plantations set client_id=p_client_id, updated_at=now() where id=p_plantation_id;
  if v_plantation.lot_id is not null then
    update public.lots_hectares set client_id=p_client_id, statut='attribue',
      date_attribution=coalesce(date_attribution,current_date)
    where id=v_plantation.lot_id and (client_id is null or client_id=v_internal_client);
  end if;
  update public.beneficiaire_attributions set client_id=p_client_id, updated_at=now()
    where plantation_id=p_plantation_id and client_id=v_internal_client;
  update public.clients set nombre_plantations=(
    select count(*)::int from public.plantations where client_id=v_internal_client
  ), total_hectares=(
    select coalesce(sum(superficie_ha),0) from public.plantations where client_id=v_internal_client
  ) where id=v_internal_client;
  update public.clients set nombre_plantations=(
    select count(*)::int from public.plantations where client_id=p_client_id
  ), total_hectares=(
    select coalesce(sum(superficie_ha),0) from public.plantations where client_id=p_client_id
  ) where id=p_client_id;
  return jsonb_build_object('ok',true,'plantation_id',p_plantation_id,'client_id',p_client_id,'ancienne_entite','AgriCapital','nouveau_beneficiaire',v_target.nom_complet);
end;
$function$;
revoke all on function public.transfer_agricapital_plantation(uuid,uuid) from public, anon;
grant execute on function public.transfer_agricapital_plantation(uuid,uuid) to authenticated;

-- MIGRATION 20261012234719 | allow_foncier_staff_to_read_active_offers
create or replace function private.is_staff(_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists(
    select 1 from public.user_roles
    where user_id=_user_id and role in (
      'pdg','dg','responsable_operations','comptable','commercial','service_client',
      'responsable_commercial','assistant_administratif','chef_equipe_commercial',
      'chef_equipe_technique','technicien','chef_equipe_service_client','associe_actionnaire',
      'mobilisateur_foncier','superviseur_mobilisation_fonciere'
    )
  );
$function$;

-- MIGRATION 20261012234941 | scope_foncier_lead_visibility
create or replace function private.can_access_lead(_user_id uuid, _lead_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare l record; p record;
begin
  if _user_id is null or _lead_id is null then return false; end if;

  if private.is_global_admin(_user_id)
     or private.has_role(_user_id,'responsable_operations')
     or private.has_role(_user_id,'service_client')
     or private.has_role(_user_id,'chef_equipe_service_client') then
    return true;
  end if;

  select * into l from public.leads where id=_lead_id;
  if not found then return false; end if;

  if private.has_role(_user_id,'mobilisateur_foncier') then
    return l.created_by=_user_id or l.assigned_to=_user_id;
  end if;

  if private.has_role(_user_id,'superviseur_mobilisation_fonciere') then
    return l.created_by=_user_id
      or l.assigned_to=_user_id
      or exists (
        select 1 from public.zone_assignments z
        where z.user_id=_user_id and z.zone_type='region'
          and z.zone_id=l.region_id
      );
  end if;

  if l.created_by=_user_id or l.assigned_to=_user_id then return true; end if;

  if exists (
    select 1 from public.zone_assignments z
    where z.user_id=_user_id
      and ((z.zone_type='region' and z.zone_id=l.region_id)
        or (z.zone_type='departement' and z.zone_id=l.departement_id)
        or (z.zone_type='sous_prefecture' and z.zone_id=l.sous_prefecture_id))
  ) then return true; end if;

  select * into p from public.profiles where user_id=_user_id limit 1;
  if not found then return false; end if;

  if l.region_id is not null and p.region_id=l.region_id then return true; end if;
  if l.district_id is not null and p.district_id=l.district_id then return true; end if;

  if private.has_role(_user_id,'chef_equipe_commercial') then
    if p.equipe_id is not null and exists (
      select 1 from public.profiles member
      where member.equipe_id=p.equipe_id
        and (member.user_id=l.assigned_to or member.user_id=l.created_by)
    ) then return true; end if;
  end if;

  if private.has_role(_user_id,'responsable_commercial') then
    if p.equipe_id is not null and exists (
      select 1 from public.profiles member
      where member.equipe_id=p.equipe_id
        and (member.user_id=l.assigned_to or member.user_id=l.created_by)
    ) then return true; end if;
  end if;

  return false;
end;
$function$;

-- MIGRATION 20261012235150 | derive_internal_plantation_surface_from_allocated_lot
create or replace function public.create_plantation_after_mise_en_terre()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_client public.clients%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_existing uuid;
  v_surface numeric;
  v_density integer;
  v_date date;
  v_name text;
  v_role text;
  v_active boolean;
  v_actor uuid;
begin
  if new.type_intervention <> 'mise_en_terre' or new.statut <> 'realisee' then return new; end if;
  if new.client_id is null or new.parcelle_id is null then
    raise exception 'La mise en terre doit être rattachée à un Client et à une parcelle';
  end if;
  select * into v_client from public.clients where id=new.client_id;
  if v_client.id is null then raise exception 'Client du parcours technique introuvable'; end if;
  select * into v_parcelle from public.parcelles where id=new.parcelle_id for update;
  if v_parcelle.id is null then raise exception 'Parcelle introuvable pour la mise en terre'; end if;

  v_surface := greatest(0,coalesce(v_client.total_hectares,0));
  v_role := 'beneficiaire';
  if v_surface <= 0 and new.lot_id is not null then
    select greatest(0,coalesce(l.surface_ha,0)) into v_surface
    from public.lots_hectares l
    where l.id=new.lot_id
      and l.client_id=new.client_id
      and l.parcelle_id=new.parcelle_id
      and (new.convention_id is null or l.convention_id=new.convention_id);
  end if;
  if v_client.type_client='beneficiaire_particulier' then
    select coalesce(max(ba.surface_attribuee_ha),v_surface),coalesce(max(ba.role_attribution),'beneficiaire')
      into v_surface,v_role
    from public.beneficiaire_attributions ba
    where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.statut='active';
  end if;
  if v_surface <= 0 then raise exception 'La superficie du dossier Client ou du lot doit être renseignée avant la mise en terre'; end if;

  v_active := coalesce(v_client.compte_actif,false) or v_client.paiement_initial_paye_at is not null or v_client.pi_paye_at is not null;
  v_density := coalesce(v_parcelle.plantation_densite_plants,143);
  v_date := new.date_intervention::date;
  v_name := 'Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);
  v_actor := coalesce(auth.uid(),v_client.created_by);

  select p.id into v_existing from public.plantations p
  where p.client_id=v_client.id and p.parcelle_id=v_parcelle.id
  order by p.created_at desc limit 1;

  if v_existing is null then
    insert into public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,
      nombre_plants,densite_plants,district_id,region_id,departement_id,sous_prefecture_id,
      village,village_nom,localite,localisation_gps_lat,localisation_gps_lng,latitude,longitude,
      date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by,lot_id
    )
    values(
      v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,
      case when v_active then v_surface else 0 end,(v_surface*v_density)::integer,v_density,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
      v_parcelle.village,v_parcelle.village,v_parcelle.village,v_parcelle.localisation_gps_lat,
      v_parcelle.localisation_gps_lng,v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_date,case when v_active then v_date else null end,
      case when v_active then 'actif' else 'en_attente_pi' end,
      case when v_active then 'actif' else 'en_attente_pi' end,
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      case when v_active then 'Créée automatiquement après validation technique de la mise en terre.'
           else 'Créée automatiquement après validation technique de la mise en terre ; activation après validation du paiement initial.' end,
      v_actor,v_actor,new.lot_id
    ) returning id into v_existing;
  else
    update public.plantations
    set date_plantation=coalesce(date_plantation,v_date),
        date_activation=case when v_active then coalesce(date_activation,v_date) else null end,
        superficie_activee=case when v_active then superficie_ha else 0 end,
        nombre_plants=coalesce(nombre_plants,(superficie_ha*v_density)::integer),
        densite_plants=coalesce(densite_plants,v_density),
        lot_id=coalesce(lot_id,new.lot_id),
        statut=case when v_active then 'actif' else 'en_attente_pi' end,
        statut_global=case when v_active then 'actif' else 'en_attente_pi' end,
        updated_at=now()
    where id=v_existing;
  end if;

  update public.clients
  set parcelle_id=coalesce(parcelle_id,v_parcelle.id),
      nombre_plantations=(select count(*) from public.plantations where client_id=v_client.id and statut not in ('archive','supprime')),
      phase_actuelle='plantation',
      updated_at=now()
  where id=v_client.id;

  if v_client.type_client='beneficiaire_particulier' then
    insert into public.beneficiaire_attributions(client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes)
    select v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active','Rattachement automatique de la plantation individuelle à la parcelle.'
    where not exists(
      select 1 from public.beneficiaire_attributions ba
      where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.plantation_id=v_existing and ba.statut='active'
    );
  end if;
  return new;
end;
$function$;

-- MIGRATION 20261012235202 | use_exact_lot_area_for_internal_plantations
create or replace function public.create_plantation_after_mise_en_terre()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_client public.clients%rowtype; v_parcelle public.parcelles%rowtype; v_existing uuid;
  v_surface numeric; v_density integer; v_date date; v_name text; v_role text; v_active boolean; v_actor uuid;
begin
  if new.type_intervention <> 'mise_en_terre' or new.statut <> 'realisee' then return new; end if;
  if new.client_id is null or new.parcelle_id is null then raise exception 'La mise en terre doit être rattachée à un Client et à une parcelle'; end if;
  select * into v_client from public.clients where id=new.client_id;
  if v_client.id is null then raise exception 'Client du parcours technique introuvable'; end if;
  select * into v_parcelle from public.parcelles where id=new.parcelle_id for update;
  if v_parcelle.id is null then raise exception 'Parcelle introuvable pour la mise en terre'; end if;

  v_role := 'beneficiaire';
  if coalesce(v_client.is_internal,false) and new.lot_id is not null then
    select greatest(0,coalesce(l.surface_ha,0)) into v_surface
    from public.lots_hectares l
    where l.id=new.lot_id and l.client_id=new.client_id and l.parcelle_id=new.parcelle_id
      and (new.convention_id is null or l.convention_id=new.convention_id);
  else
    v_surface := greatest(0,coalesce(v_client.total_hectares,0));
  end if;
  if coalesce(v_surface,0) <= 0 and new.lot_id is not null then
    select greatest(0,coalesce(l.surface_ha,0)) into v_surface
    from public.lots_hectares l
    where l.id=new.lot_id and l.client_id=new.client_id and l.parcelle_id=new.parcelle_id
      and (new.convention_id is null or l.convention_id=new.convention_id);
  end if;
  if v_client.type_client='beneficiaire_particulier' then
    select coalesce(max(ba.surface_attribuee_ha),v_surface),coalesce(max(ba.role_attribution),'beneficiaire')
      into v_surface,v_role
    from public.beneficiaire_attributions ba
    where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.statut='active';
  end if;
  if coalesce(v_surface,0) <= 0 then raise exception 'La superficie du dossier Client ou du lot doit être renseignée avant la mise en terre'; end if;

  v_active := coalesce(v_client.compte_actif,false) or v_client.paiement_initial_paye_at is not null or v_client.pi_paye_at is not null;
  v_density := coalesce(v_parcelle.plantation_densite_plants,143); v_date := new.date_intervention::date;
  v_name := 'Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique); v_actor := coalesce(auth.uid(),v_client.created_by);
  select p.id into v_existing from public.plantations p where p.client_id=v_client.id and p.parcelle_id=v_parcelle.id order by p.created_at desc limit 1;
  if v_existing is null then
    insert into public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,nombre_plants,densite_plants,
      district_id,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,localisation_gps_lat,localisation_gps_lng,
      latitude,longitude,date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by,lot_id
    ) values (
      v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,case when v_active then v_surface else 0 end,(v_surface*v_density)::integer,v_density,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_date,case when v_active then v_date else null end,case when v_active then 'actif' else 'en_attente_pi' end,
      case when v_active then 'actif' else 'en_attente_pi' end,coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      case when v_active then 'Créée automatiquement après validation technique de la mise en terre.'
        else 'Créée automatiquement après validation technique de la mise en terre ; activation après validation du paiement initial.' end,
      v_actor,v_actor,new.lot_id
    ) returning id into v_existing;
  else
    update public.plantations set date_plantation=coalesce(date_plantation,v_date),
      date_activation=case when v_active then coalesce(date_activation,v_date) else null end,
      superficie_activee=case when v_active then superficie_ha else 0 end,
      nombre_plants=coalesce(nombre_plants,(superficie_ha*v_density)::integer),
      densite_plants=coalesce(densite_plants,v_density),lot_id=coalesce(lot_id,new.lot_id),
      statut=case when v_active then 'actif' else 'en_attente_pi' end,
      statut_global=case when v_active then 'actif' else 'en_attente_pi' end,updated_at=now()
      where id=v_existing;
  end if;
  update public.clients set parcelle_id=coalesce(parcelle_id,v_parcelle.id),
    nombre_plantations=(select count(*) from public.plantations where client_id=v_client.id and statut not in ('archive','supprime')),
    phase_actuelle='plantation',updated_at=now() where id=v_client.id;
  if v_client.type_client='beneficiaire_particulier' then
    insert into public.beneficiaire_attributions(client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes)
    select v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active','Rattachement automatique de la plantation individuelle à la parcelle.'
    where not exists(select 1 from public.beneficiaire_attributions ba where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.plantation_id=v_existing and ba.statut='active');
  end if;
  return new;
end;
$function$;

-- MIGRATION 20261012235701 | remove_unused_client_enquiry_workflow
drop table if exists public.client_enquetes;
delete from public.referentiels_systeme where categorie in ('enquete_objectif','enquete_experience','enquete_disponibilite');

-- MIGRATION 20261013100735 | fix_admin_profile_activation
create or replace function public.admin_set_profile_active(p_user_id uuid, p_actif boolean)
returns table(profile_id uuid, user_id uuid, actif boolean)
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_user_id is null or p_actif is null then
    raise exception 'user_id et actif sont obligatoires' using errcode = '22023';
  end if;

  perform set_config('app.internal_coverage_sync', 'true', true);
  return query
    update public.profiles p
       set actif = p_actif,
           updated_at = now()
     where p.user_id = p_user_id or p.id = p_user_id
     returning p.id, p.user_id, p.actif;
  perform set_config('app.internal_coverage_sync', 'false', true);
end;
$$;

revoke all on function public.admin_set_profile_active(uuid, boolean) from public, anon, authenticated;
grant execute on function public.admin_set_profile_active(uuid, boolean) to service_role;

-- MIGRATION 20261013130824 | link_foncier_leads_to_proprietaires
alter table public.leads add column if not exists proprietaire_id uuid references public.proprietaires_terres(id) on delete set null; create index if not exists idx_leads_proprietaire_id on public.leads(proprietaire_id);

-- MIGRATION 20261013131056 | geo_cascade_permissions_and_client_scope
create or replace function private.is_service_client(_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    exists (
      select 1 from public.user_roles ur
      where ur.user_id = _user_id
        and ur.role in ('service_client', 'chef_equipe_service_client')
    )
    or exists (
      select 1 from public.profiles p
      where p.user_id = _user_id
        and (
          replace(lower(coalesce(p.poste, '')), '_', ' ') like '%service client%'
          or replace(lower(coalesce(p.relation_rh, '')), '_', ' ') like '%service client%'
        )
    );
$function$;

drop policy if exists "CRM clients update by permission and scope" on public.clients;
create policy "CRM clients update by permission and scope"
on public.clients for update
using (
  private.has_role_permission('clients.update')
  and not private.is_service_client((select auth.uid()))
  and private.can_access_client((select auth.uid()), id)
)
with check (
  private.has_role_permission('clients.update')
  and not private.is_service_client((select auth.uid()))
  and private.can_access_client((select auth.uid()), id)
);

drop policy if exists "CRM clients delete by explicit permission and scope" on public.clients;
create policy "CRM clients delete by explicit permission and scope"
on public.clients for delete
using (
  private.has_role_permission('clients.delete')
  and not private.is_service_client((select auth.uid()))
  and private.can_access_client((select auth.uid()), id)
);

do $geo$
declare
  tbl text;
begin
  foreach tbl in array array['districts','regions','departements','sous_prefectures','villages','campements']
  loop
    execute format('drop policy if exists %I on public.%I', 'Geo managers read all ' || tbl, tbl);
    execute format(
      'create policy %I on public.%I for select using (private.is_global_admin((select auth.uid())) or private.has_role_permission(''parametres.manage_geo''))',
      'Geo managers read all ' || tbl, tbl
    );
    execute format('drop policy if exists %I on public.%I', 'Geo managers update status ' || tbl, tbl);
    execute format(
      'create policy %I on public.%I for update using (private.is_global_admin((select auth.uid())) or private.has_role_permission(''parametres.manage_geo'')) with check (private.is_global_admin((select auth.uid())) or private.has_role_permission(''parametres.manage_geo''))',
      'Geo managers update status ' || tbl, tbl
    );
  end loop;
end;
$geo$;

create or replace function private.can_access_client(_user_id uuid, _client_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path to ''
as $function$
declare c record; p record; g record;
begin
 if _user_id is null or _client_id is null then return false; end if;
 if private.is_global_admin(_user_id)
    or private.has_role(_user_id,'responsable_operations')
    or private.has_role(_user_id,'service_client')
    or private.has_role(_user_id,'chef_equipe_service_client')
    or private.has_role(_user_id,'comptable') then return true; end if;
 select * into c from public.clients where id=_client_id;
 if not found then return false; end if;
 if c.commercial_id=_user_id or c.user_id=_user_id then return true; end if;
 if exists(select 1 from public.interventions_techniques i where i.client_id=_client_id and i.agent_technique_id=_user_id) then return true; end if;
 select * into p from public.profiles where user_id=_user_id limit 1;
 if not found then return false; end if;
 if exists (
   select 1 from public.plantations pl
   where pl.client_id=_client_id and (
     (pl.district_id is not null and p.district_id=pl.district_id)
     or (pl.region_id is not null and p.region_id=pl.region_id)
   )
 ) then return true; end if;
 if exists (
   select 1 from public.plantations pl
   join public.zone_assignments z on z.user_id=_user_id
   where pl.client_id=_client_id and (
     (z.zone_type='district' and z.zone_id=pl.district_id)
     or (z.zone_type='region' and z.zone_id=pl.region_id)
     or (z.zone_type='departement' and z.zone_id=pl.departement_id)
     or (z.zone_type='sous_prefecture' and z.zone_id=pl.sous_prefecture_id)
   )
 ) then return true; end if;
 select coalesce(c.district_id, pa.district_id) as district_id,
        coalesce(c.region_id, pa.region_id) as region_id,
        coalesce(c.departement_id, pa.departement_id) as departement_id,
        coalesce(c.sous_prefecture_id, pa.sous_prefecture_id) as sous_prefecture_id
 into g from (select 1) x left join public.parcelles pa on pa.id=c.parcelle_id;
 if g.district_id is not null and p.district_id=g.district_id then return true; end if;
 if g.region_id is not null and p.region_id=g.region_id then return true; end if;
 if exists(
   select 1 from public.zone_assignments z
   where z.user_id=_user_id
     and ((z.zone_type='district' and z.zone_id=g.district_id)
       or (z.zone_type='region' and z.zone_id=g.region_id)
       or (z.zone_type='departement' and z.zone_id=g.departement_id)
       or (z.zone_type='sous_prefecture' and z.zone_id=g.sous_prefecture_id))
 ) then return true; end if;
 if p.equipe_id is not null
    and (private.has_role(_user_id,'chef_equipe_commercial')
      or private.has_role(_user_id,'chef_equipe_technique')
      or private.has_role(_user_id,'responsable_commercial')) then
   if exists(
     select 1 from public.profiles member
     where member.equipe_id=p.equipe_id
       and (
         member.user_id=c.commercial_id
         or (g.region_id is not null and member.region_id=g.region_id)
         or (g.district_id is not null and member.district_id=g.district_id)
         or exists(
           select 1 from public.zone_assignments z
           where z.user_id=member.user_id
             and ((z.zone_type='district' and z.zone_id=g.district_id)
               or (z.zone_type='region' and z.zone_id=g.region_id)
               or (z.zone_type='departement' and z.zone_id=g.departement_id)
               or (z.zone_type='sous_prefecture' and z.zone_id=g.sous_prefecture_id)
             )
         )
       )
   ) then return true; end if;
 end if;
 return false;
end;
$function$;

-- MIGRATION 20261013131437 | settled_client_flag_and_donald_plantation_correction
alter table public.clients add column if not exists contrat_solde_at timestamptz;

create or replace function public.generate_client_id()
returns text
language plpgsql
security definer
set search_path to 'public'
as $function$
declare v_next bigint;
begin
  perform pg_advisory_xact_lock(hashtext('agricapital.clients.id_unique'));
  select coalesce(max(substring(id_unique from '^AGC-([0-9]+)$')::bigint),0)+1
    into v_next
  from public.clients
  where id_unique ~ '^AGC-[0-9]+$';
  return 'AGC-' || lpad(v_next::text,6,'0');
end;
$function$;

create or replace function public.actualiser_statut_client(p_client_id uuid)
returns text
language plpgsql
set search_path to 'public'
as $function$
declare v_status text; v_reste numeric; v_retard integer; v_compte boolean; v_total numeric;
begin
  select compte_actif,coalesce(reste_a_payer,0),coalesce(jours_retard,0),coalesce(montant_total_contrat,0)
    into v_compte,v_reste,v_retard,v_total
  from public.v_client_synthese where client_id=p_client_id;
  if not found then return null; end if;
  if coalesce(v_compte,false)=false then v_status:='ferme';
  elsif exists(select 1 from public.clients where id=p_client_id and statut_global='suspendu') then v_status:='suspendu';
  elsif v_retard>0 then v_status:='retard';
  else v_status:='a_jour';
  end if;
  update public.clients
  set statut_global=v_status,
      contrat_solde_at=case when v_total>0 and v_reste<=0 then coalesce(contrat_solde_at,now()) else null end
  where id=p_client_id;
  return v_status;
end;
$function$;

do $fix_donald$
declare
  v_client public.clients%rowtype;
  v_parcelle_id uuid;
  v_village text;
begin
  select * into v_client
  from public.clients
  where id_unique='AGC-000012' and upper(nom_complet)='KOUAKOU KONAN DONALD'
  for update;
  if not found then
    select * into v_client from public.clients where id_unique='AGC-000007' and upper(nom_complet)='KOUAKOU KONAN DONALD' for update;
  end if;
  if not found then raise exception 'Dossier Donald introuvable pour la régularisation'; end if;

  if exists(select 1 from public.clients where id_unique='AGC-000007' and id<>v_client.id) then
    raise exception 'AGC-000007 est déjà attribué à un autre client; arrêt sans modification';
  end if;

  update public.clients
  set id_unique='AGC-000007',
      commercial_id='bd9579fd-1d07-4431-9cc4-b57dfeeab593',
      updated_at=now()
  where id=v_client.id;

  select nom into v_village from public.villages where id=v_client.village_id;
  v_village:=coalesce(v_village,v_client.localite,'Localité à confirmer');

  if v_client.parcelle_id is null then
    insert into public.parcelles(
      nom,surface_totale_ha,surface_proprietaire_ha,surface_agricapital_ha,surface_attribuee_ha,surface_disponible_ha,
      district_id,region_id,departement_id,sous_prefecture_id,village,localisation_gps_lat,localisation_gps_lng,
      statut,mode_surface,notes,plantation_partagee_activee,plantation_surface_cible_ha,plantation_type_culture,
      plantation_densite_plants,plantation_date_activation,created_by,updated_by
    ) values (
      'Parcelle client — '||v_client.nom_complet,1,1,0,0,0,
      v_client.district_id,v_client.region_id,v_client.departement_id,v_client.sous_prefecture_id,v_village,null,null,
      'validee','propriete_client',
      'Parcelle client de 1 ha. La mise en terre est confirmée par la Direction; la date terrain exacte et les coordonnées GPS restent à renseigner.',
      false,1,'Palmier à huile',143,null,v_client.created_by,v_client.updated_by
    ) returning id into v_parcelle_id;
    update public.clients set parcelle_id=v_parcelle_id,updated_at=now() where id=v_client.id;
  else
    v_parcelle_id:=v_client.parcelle_id;
  end if;

  if not exists(select 1 from public.plantations where client_id=v_client.id and parcelle_id=v_parcelle_id and coalesce(statut,'') not in ('archive','supprime')) then
    insert into public.interventions_techniques(
      client_id,parcelle_id,type_intervention,date_intervention,statut,densite_plants,observations,recommandations
    ) values (
      v_client.id,v_parcelle_id,'mise_en_terre',current_date,'realisee',143,
      'Régularisation administrative à la demande de la Direction : la mise en terre est déjà réalisée. La date indiquée ici est celle de la régularisation; la date exacte de mise en terre reste à confirmer.',
      'Compléter la date terrain exacte et les coordonnées GPS après confirmation.'
    );
    update public.plantations
    set date_plantation=null,
        notes=concat_ws(' ',nullif(notes,''),'Plantation existante confirmée par la Direction; date exacte de mise en terre à confirmer.')
    where client_id=v_client.id and parcelle_id=v_parcelle_id;
  end if;

  update public.clients
  set phase_actuelle='plantation',
      nombre_plantations=(select count(*) from public.plantations where client_id=v_client.id and statut not in ('archive','supprime')),
      parcelle_id=v_parcelle_id,
      commercial_id='bd9579fd-1d07-4431-9cc4-b57dfeeab593',
      updated_at=now()
  where id=v_client.id;

  perform public.actualiser_statut_client(v_client.id);
end;
$fix_donald$;

do $sync$
declare v_id uuid;
begin
  for v_id in select client_id from public.v_client_synthese where coalesce(montant_total_contrat,0)>0 loop
    perform public.actualiser_statut_client(v_id);
  end loop;
end;
$sync$;

select setval('public.clients_agc_id_seq',
  greatest(coalesce((select max(substring(id_unique from '^AGC-([0-9]+)$')::bigint) from public.clients where id_unique ~ '^AGC-[0-9]+$'),1),1),
  true
);

-- MIGRATION 20261014013949 | complete_client_notification_templates
-- Modèles de notifications client et garde-fous des longueurs.
-- Les modèles, automatisations, préférences et médias restent persistés en base.
create or replace function public.enforce_notification_message_limits()
returns trigger language plpgsql set search_path=public as $$
begin
  if lower(coalesce(new.canal,'')) in ('sms','email_sms') and char_length(regexp_replace(btrim(coalesce(new.contenu,'')), '\s+', ' ', 'g')) > 155 then
    raise exception 'Le SMS ne peut pas dépasser 155 caractères, espaces et signes compris.';
  end if;
  if lower(coalesce(new.canal,'')) = 'whatsapp' and char_length(coalesce(new.contenu,'')) > 350 then
    raise exception 'Le message WhatsApp ne peut pas dépasser 350 caractères.';
  end if;
  return new;
end $$;

drop trigger if exists notification_campaigns_message_limits on public.notification_campaigns;
create trigger notification_campaigns_message_limits before insert or update of canal,contenu on public.notification_campaigns for each row execute function public.enforce_notification_message_limits();
drop trigger if exists notification_automations_message_limits on public.notification_automations;
create trigger notification_automations_message_limits before insert or update of canal,contenu on public.notification_automations for each row execute function public.enforce_notification_message_limits();
drop trigger if exists notification_templates_message_limits on public.notification_templates;
create trigger notification_templates_message_limits before insert or update of canal,contenu on public.notification_templates for each row execute function public.enforce_notification_message_limits();

insert into public.notification_templates(code,nom,canal,evenement,sujet,contenu,variables,parcours,actif)
values
('paiement_recu_sms','Paiement reçu · SMS','sms','paiement_recu','Paiement reçu','AgriCapital: paiement de {{montant}} FCFA reçu le {{date}}. Réf. {{reference}}. Merci.','["montant","date","reference"]'::jsonb,'commun',true),
('paiement_recu_whatsapp','Paiement reçu · WhatsApp','whatsapp','paiement_recu','Paiement reçu','Bonjour {{prenom}}, paiement de {{montant}} FCFA reçu le {{date}}. Réf. {{reference}}. Merci, AgriCapital.','["prenom","montant","date","reference"]'::jsonb,'commun',true),
('paiement_recu_email','Paiement reçu · E-mail','email','paiement_recu','Confirmation de votre paiement','Bonjour {{prenom}},<p>Nous confirmons la réception de votre paiement de {{montant}} FCFA le {{date}}.</p><p>Référence : {{reference}}</p><p>Merci pour votre confiance.<br>AgriCapital</p>','["prenom","montant","date","reference"]'::jsonb,'commun',true),
('solde_regle_sms','Solde réglé · SMS','sms','solde_regle','Contrat réglé','AgriCapital: contrat {{numero_contrat}} intégralement réglé. Merci pour votre confiance.','["numero_contrat"]'::jsonb,'commun',true),
('solde_regle_whatsapp','Solde réglé · WhatsApp','whatsapp','solde_regle','Contrat intégralement réglé','Bonjour {{prenom}}, votre contrat {{numero_contrat}} est intégralement réglé. Merci pour votre confiance. AgriCapital.','["prenom","numero_contrat"]'::jsonb,'commun',true),
('solde_regle_email','Solde réglé · E-mail','email','solde_regle','Confirmation de règlement intégral','Bonjour {{prenom}},<p>Nous vous confirmons que le contrat {{numero_contrat}} est intégralement réglé.</p><p>Merci pour votre confiance.<br>AgriCapital</p>','["prenom","numero_contrat"]'::jsonb,'commun',true),
('paiement_echeance_sms','Rappel d’échéance · SMS','sms','paiement_echeance','Rappel d’échéance','AgriCapital: échéance de {{montant}} FCFA prévue le {{date_echeance}}. Merci.','["montant","date_echeance"]'::jsonb,'commun',true),
('paiement_echeance_whatsapp','Rappel d’échéance · WhatsApp','whatsapp','paiement_echeance','Rappel d’échéance','Bonjour {{prenom}}, votre échéance de {{montant}} FCFA est prévue le {{date_echeance}}. Merci, AgriCapital.','["prenom","montant","date_echeance"]'::jsonb,'commun',true),
('paiement_echeance_email','Rappel d’échéance · E-mail','email','paiement_echeance','Votre prochaine échéance','Bonjour {{prenom}},<p>Votre échéance de {{montant}} FCFA est prévue le {{date_echeance}}.</p><p>Pour toute question, contactez votre conseiller AgriCapital.</p>','["prenom","montant","date_echeance"]'::jsonb,'commun',true),
('paiement_retard_sms','Retard de paiement · SMS','sms','paiement_retard','Échéance à régulariser','AgriCapital: échéance de {{montant}} FCFA en retard de {{jours_retard}} j. Contactez votre conseiller.','["montant","jours_retard"]'::jsonb,'commun',true),
('paiement_retard_whatsapp','Retard de paiement · WhatsApp','whatsapp','paiement_retard','Échéance à régulariser','Bonjour {{prenom}}, l’échéance de {{montant}} FCFA du {{date_echeance}} présente {{jours_retard}} jour(s) de retard. Contactez AgriCapital.','["prenom","montant","date_echeance","jours_retard"]'::jsonb,'commun',true),
('paiement_retard_email','Retard de paiement · E-mail','email','paiement_retard','Point sur votre échéance','Bonjour {{prenom}},<p>Notre suivi indique une échéance de {{montant}} FCFA en retard de {{jours_retard}} jour(s), prévue le {{date_echeance}}.</p><p>Merci de contacter votre conseiller afin de régulariser la situation.</p>','["prenom","montant","jours_retard","date_echeance"]'::jsonb,'commun',true),
('document_valide_sms','Document validé · SMS','sms','document_valide','Document validé','AgriCapital: votre document a été validé. Votre dossier poursuit son traitement.','[]'::jsonb,'commun',true),
('document_valide_whatsapp','Document validé · WhatsApp','whatsapp','document_valide','Documents validés','Bonjour {{prenom}}, vos documents ont été validés. Votre dossier avance. AgriCapital.','["prenom"]'::jsonb,'commun',true),
('document_valide_email','Document validé · E-mail','email','document_valide','Validation de vos documents','Bonjour {{prenom}},<p>Les documents transmis pour votre dossier ont été validés.</p><p>Votre équipe AgriCapital poursuit le traitement.</p>','["prenom"]'::jsonb,'commun',true),
('compte_active_sms','Compte activé · SMS','sms','compte_active','Compte activé','AgriCapital: votre compte est activé. Bienvenue et merci pour votre confiance.','[]'::jsonb,'commun',true),
('compte_active_whatsapp','Compte activé · WhatsApp','whatsapp','compte_active','Bienvenue chez AgriCapital','Bonjour {{prenom}}, votre compte AgriCapital est activé. Bienvenue !','["prenom"]'::jsonb,'commun',true),
('compte_active_email','Compte activé · E-mail','email','compte_active','Votre compte AgriCapital est activé','Bonjour {{prenom}},<p>Votre compte AgriCapital est activé.</p><p>Bienvenue et merci pour votre confiance.</p>','["prenom"]'::jsonb,'commun',true),
('nouveau_client_whatsapp','Bienvenue client · WhatsApp','whatsapp','nouveau_client','Bienvenue chez AgriCapital','Bonjour {{prenom}}, votre dossier AgriCapital est créé. Notre équipe vous accompagne pour la suite.','["prenom"]'::jsonb,'commun',true),
('nouveau_client_email','Bienvenue client · E-mail','email','nouveau_client','Bienvenue chez AgriCapital','Bonjour {{prenom}},<p>Votre dossier AgriCapital a été créé.</p><p>Notre équipe vous accompagne pour les prochaines étapes.</p>','["prenom"]'::jsonb,'commun',true),
('visite_technique_whatsapp','Visite technique · WhatsApp','whatsapp','visite_technique','Rapport de visite technique','Bonjour {{prenom}}, le rapport de visite de votre plantation {{plantation}} est disponible. AgriCapital.','["prenom","plantation"]'::jsonb,'commun',true),
('visite_technique_email','Visite technique · E-mail','email','visite_technique','Rapport de visite technique','Bonjour {{prenom}},<p>Le rapport de visite de votre plantation {{plantation}} est disponible.</p><p>Votre équipe AgriCapital reste à votre disposition.</p>','["prenom","plantation"]'::jsonb,'commun',true),
('intervention_technique_whatsapp','Intervention technique · WhatsApp','whatsapp','intervention_technique','Intervention technique','Bonjour {{prenom}}, une intervention technique a été enregistrée pour votre plantation {{plantation}}. AgriCapital.','["prenom","plantation"]'::jsonb,'commun',true),
('recolte_whatsapp','Récolte · WhatsApp','whatsapp','recolte','Information récolte','Bonjour {{prenom}}, une mise à jour concernant la récolte de votre plantation {{plantation}} est disponible. AgriCapital.','["prenom","plantation"]'::jsonb,'commun',true),
('lot_attribue_whatsapp','Lot attribué · WhatsApp','whatsapp','lot_attribue','Lot attribué','Bonjour {{prenom}}, le lot {{lot_reference}} de votre dossier a été attribué. AgriCapital.','["prenom","lot_reference"]'::jsonb,'commun',true),
('plantation_activee_whatsapp','Plantation activée · WhatsApp','whatsapp','plantation_activee','Plantation activée','Bonjour {{prenom}}, votre plantation {{plantation}} est activée. Notre équipe vous accompagne. AgriCapital.','["prenom","plantation"]'::jsonb,'commun',true),
('prospect_relance_sms','Relance prospect · SMS','sms','prospect_relance','Votre projet agricole','AgriCapital: nous restons disponibles pour faire le point sur votre projet. Rappelez-nous si besoin.','[]'::jsonb,'commun',true),
('prospect_relance_whatsapp','Relance prospect · WhatsApp','whatsapp','prospect_relance','Votre projet agricole','Bonjour {{prenom}}, souhaitez-vous faire le point sur votre projet avec AgriCapital ?','["prenom"]'::jsonb,'commun',true),
('prospect_relance_email','Relance prospect · E-mail','email','prospect_relance','Faisons le point sur votre projet','Bonjour {{prenom}},<p>Nous revenons vers vous au sujet de votre projet agricole.</p><p>Répondez à ce message pour convenir de la prochaine étape avec AgriCapital.</p>','["prenom"]'::jsonb,'commun',true)
on conflict(code) do update set nom=excluded.nom,canal=excluded.canal,evenement=excluded.evenement,sujet=excluded.sujet,contenu=excluded.contenu,variables=excluded.variables,parcours=excluded.parcours,actif=true;

insert into public.notification_automations(code,nom,description,evenement,canal,sujet,contenu,criteres,actif,cooldown_minutes)
values
('client_paiement_recu_auto','Confirmation de paiement client','Confirmation lors de la validation d’un paiement','paiement_recu','auto','Paiement reçu','Bonjour {{prenom}}, paiement de {{montant}} FCFA reçu le {{date}}. Réf. {{reference}}. Merci, AgriCapital.','{"audience":"clients"}'::jsonb,true,0),
('client_solde_regle_auto','Confirmation de solde intégral réglé','Utilise le canal de finalisation défini dans la fiche client','solde_regle','auto','Contrat intégralement réglé','Bonjour {{prenom}}, votre contrat {{numero_contrat}} est intégralement réglé. Merci pour votre confiance. AgriCapital.','{"audience":"clients"}'::jsonb,true,0),
('client_echeance_auto','Rappel d’échéance client','Rappel ciblé selon les échéances réelles enregistrées','paiement_echeance','auto','Rappel d’échéance','Bonjour {{prenom}}, votre échéance de {{montant}} FCFA est prévue le {{date_echeance}}. Merci, AgriCapital.','{"audience":"clients"}'::jsonb,true,1440),
('client_retard_auto','Rappel de retard client','Rappel ciblé selon les échéances réellement en retard','paiement_retard','auto','Échéance à régulariser','Bonjour {{prenom}}, échéance de {{montant}} FCFA en retard de {{jours_retard}} j. Contactez AgriCapital.','{"audience":"clients"}'::jsonb,true,1440),
('client_document_valide_auto','Document validé client','Confirmation de validation d’un document','document_valide','auto','Document validé','Bonjour {{prenom}}, vos documents ont été validés. Votre dossier avance. AgriCapital.','{"audience":"clients"}'::jsonb,true,0),
('client_compte_active_auto','Compte client activé','Message de bienvenue lors de l’activation','compte_active','auto','Compte activé','Bonjour {{prenom}}, votre compte AgriCapital est activé. Bienvenue !','{"audience":"clients"}'::jsonb,true,0),
('client_visite_technique_auto','Rapport de visite technique','Message après publication d’un rapport visible par le client','visite_technique','auto','Rapport de visite technique','Bonjour {{prenom}}, le rapport de visite de votre plantation {{plantation}} est disponible. AgriCapital.','{"audience":"clients"}'::jsonb,true,0),
('client_intervention_technique_auto','Intervention technique enregistrée','Confirmation d’une intervention technique','intervention_technique','auto','Intervention technique','Bonjour {{prenom}}, une intervention technique a été enregistrée pour votre plantation {{plantation}}. AgriCapital.','{"audience":"clients"}'::jsonb,true,0),
('client_recolte_auto','Information récolte','Notification liée à un événement de récolte enregistré','recolte','auto','Information récolte','Bonjour {{prenom}}, une mise à jour concernant la récolte de votre plantation {{plantation}} est disponible. AgriCapital.','{"audience":"clients"}'::jsonb,true,0),
('client_lot_attribue_auto','Lot attribué','Notification d’attribution d’un lot','lot_attribue','auto','Lot attribué','Bonjour {{prenom}}, le lot {{lot_reference}} de votre dossier a été attribué. AgriCapital.','{"audience":"clients"}'::jsonb,true,0),
('client_plantation_activee_auto','Plantation activée','Notification d’activation de plantation','plantation_activee','auto','Plantation activée','Bonjour {{prenom}}, votre plantation {{plantation}} est activée. Notre équipe vous accompagne. AgriCapital.','{"audience":"clients"}'::jsonb,true,0)
on conflict(code) do update set nom=excluded.nom,description=excluded.description,evenement=excluded.evenement,canal=excluded.canal,sujet=excluded.sujet,contenu=excluded.contenu,criteres=excluded.criteres,actif=excluded.actif,cooldown_minutes=excluded.cooldown_minutes,updated_at=now();


-- MIGRATION 20261014014821 | allow_trusted_portal_service_role_payment_rpcs
CREATE OR REPLACE FUNCTION public.portal_current_payment_state(_client_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  c public.clients%rowtype;
  active_ha numeric:=0;
  pi_official numeric:=0;
  pi_paid numeric:=0;
  pi_balance numeric:=0;
  monthly_amount numeric:=0;
  daily_rate numeric:=0;
  monthly_start date;
  elapsed_days integer:=0;
  paid_days integer:=0;
  arrears_days integer:=0;
  arrears_amount numeric:=0;
  current_monthly_due numeric:=0;
  custom jsonb;
  monthly jsonb;
begin
  -- Trusted server-side portal requests use the service role after verifying
  -- the client's hashed portal session. Normal JWT users must still pass ownership checks.
  if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or not private.can_access_client(auth.uid(), _client_id)) then
    raise exception 'Accès refusé' using errcode='42501';
  end if;
  select * into c from public.clients where id=_client_id;
  if not found then raise exception 'Client introuvable'; end if;

  select coalesce(sum(greatest(coalesce(p.superficie_activee,0),0)),0)
    into active_ha from public.plantations p where p.client_id=_client_id;
  pi_official := greatest(coalesce(public.get_client_effective_pi(_client_id),0),0);
  select coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0)
    into pi_paid from public.paiements p
    where p.client_id=_client_id and p.statut='valide' and coalesce(p.est_paiement_initial,false)=true;
  pi_balance := greatest(0,pi_official-pi_paid);
  custom := coalesce(c.paiement_personnalise,'{}'::jsonb);
  monthly := coalesce(custom->'mensualite','{}'::jsonb);

  if coalesce((monthly->>'active')::boolean,false) and coalesce((monthly->>'montant')::numeric,0)>0 then
    monthly_amount := greatest(0,(monthly->>'montant')::numeric);
    monthly_start := coalesce(nullif(monthly->>'date_debut','')::date,
      case when coalesce((monthly->>'decalage_mois')::integer,0)>0
        then (coalesce(c.contrat_debut_at,current_date)+(coalesce((monthly->>'decalage_mois')::integer,0)||' months')::interval)::date
        else c.contrat_debut_at end);
  elsif c.offre_id is not null then
    select greatest(0,coalesce(o.mensualite_par_ha,0)*greatest(active_ha,coalesce(c.total_hectares,0)))
      into monthly_amount from public.offres o where o.id=c.offre_id;
    monthly_start := c.contrat_debut_at;
  end if;

  if monthly_start is not null and current_date>=monthly_start and monthly_amount>0 then
    elapsed_days := greatest(0,current_date-monthly_start);
    paid_days := greatest(0,coalesce(c.jours_payes,0));
    daily_rate := monthly_amount/30;
    arrears_days := greatest(0,elapsed_days-paid_days);
    arrears_amount := round(arrears_days*daily_rate,2);
    current_monthly_due := case when arrears_amount>0 then arrears_amount else monthly_amount end;
  else current_monthly_due := 0;
  end if;

  return jsonb_build_object(
    'paiement_initial',jsonb_build_object('montant_officiel',round(pi_official,2),'deja_paye',round(pi_paid,2),'solde',round(pi_balance,2),'disponible',pi_balance>0),
    'mensualite',jsonb_build_object('montant',round(monthly_amount,2),'montant_a_payer',round(current_monthly_due,2),'disponible',current_monthly_due>0,'jours_retard',arrears_days,'montant_arriere',round(arrears_amount,2),'hectares_actifs',round(active_ha,4)),
    'total_paye',round(pi_paid+coalesce((select sum(greatest(coalesce(p.montant_paye,p.montant,0),0)) from public.paiements p where p.client_id=_client_id and p.statut='valide' and p.type_paiement='MENSUALITE'),0),2)
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.portal_client_daily_rate(_client_id uuid, _at_date date DEFAULT CURRENT_DATE)
 RETURNS numeric
 LANGUAGE plpgsql
 STABLE
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
 v_client record;
 v_custom jsonb;
 v_monthly jsonb;
 v_start date;
 v_amount numeric;
 v_active boolean;
 v_contract_day integer;
 v_cursor integer:=0;
 v_months integer;
 v_rate numeric:=0;
 v_tranche jsonb;
begin
 if auth.role() is distinct from 'service_role'
    and (auth.uid() is null or not private.can_access_client(auth.uid(),_client_id)) then
   raise exception 'Accès refusé' using errcode='42501';
 end if;
 select c.*,o.tranches_paiement,o.mensualite_par_ha into v_client
 from public.clients c left join public.offres o on o.id=c.offre_id where c.id=_client_id;
 if v_client is null then return 0; end if;
 v_custom:=coalesce(v_client.paiement_personnalise,'{}'::jsonb);
 if v_custom ? 'mensualite' then
   v_monthly:=coalesce(v_custom->'mensualite','{}'::jsonb);
   v_active:=coalesce((v_monthly->>'active')::boolean,false);
   v_amount:=coalesce((v_monthly->>'montant')::numeric,0);
   if v_monthly ? 'date_debut' and nullif(v_monthly->>'date_debut','') is not null then v_start:=(v_monthly->>'date_debut')::date;
   else v_start:=(coalesce(v_client.contrat_debut_at,current_date)+(greatest(0,coalesce((v_monthly->>'decalage_mois')::integer,0))||' months')::interval)::date; end if;
   if not v_active or v_amount<=0 or _at_date<v_start then return 0; end if;
   return greatest(v_amount/coalesce(nullif(v_client.total_hectares,0),1),0)/30;
 end if;
 if v_client.contrat_debut_at is null then return coalesce(v_client.taux_journalier_ha,0); end if;
 v_contract_day=greatest(0,(_at_date-v_client.contrat_debut_at));
 if jsonb_typeof(v_client.tranches_paiement)='array' then
   for v_tranche in select value from jsonb_array_elements(v_client.tranches_paiement) loop
     v_months:=coalesce((v_tranche->>'mois')::integer,0);
     if coalesce(v_tranche->>'type','')='paiement_initial' or v_months<=0 then continue; end if;
     if v_contract_day<v_cursor+v_months*30 then v_rate:=coalesce((v_tranche->>'mensualite_par_ha')::numeric,0)/30; exit; end if;
     v_cursor:=v_cursor+v_months*30;
   end loop;
 end if;
 if v_rate<=0 then v_rate:=coalesce(v_client.mensualite_par_ha,0)/30; end if;
 return greatest(v_rate,0);
end;
$function$;

-- MIGRATION 20261014020151 | add_en_cours_notification_delivery_status
alter table public.notification_deliveries
  drop constraint if exists notification_deliveries_statut_check;

alter table public.notification_deliveries
  add constraint notification_deliveries_statut_check
  check (statut = any (array['en_attente'::text, 'en_cours'::text, 'envoye'::text, 'livre'::text, 'echoue'::text, 'ignore'::text]));

-- MIGRATION 20261014124810 | media_upload_limits_512mb
-- Allow large source videos to be optimized in-browser before final storage.
-- The UI still enforces a 10-minute recording cap and a 30-minute upload cap.
update storage.buckets
set file_size_limit = 536870912
where id in ('notification-media', 'rapports-techniques');

-- MIGRATION 20261014124957 | enforce_notification_delivery_limits
create or replace function public.enforce_notification_delivery_message_limits() returns trigger language plpgsql set search_path=public as $$ begin if lower(coalesce(new.canal,'')) = 'sms' and char_length(regexp_replace(btrim(coalesce(new.contenu,'')), '\s+', ' ', 'g')) > 155 then raise exception 'Le SMS ne peut pas dépasser 155 caractères, espaces et signes compris.'; end if; if lower(coalesce(new.canal,'')) = 'whatsapp' and char_length(coalesce(new.contenu,'')) > 350 then raise exception 'Le message WhatsApp ne peut pas dépasser 350 caractères.'; end if; return new; end $$; drop trigger if exists notification_deliveries_message_limits on public.notification_deliveries; create trigger notification_deliveries_message_limits before insert or update of canal,contenu on public.notification_deliveries for each row execute function public.enforce_notification_delivery_message_limits();

-- MIGRATION 20261014130012 | separate_leads_and_prospects_pipeline
-- Sépare l'étape commerciale du statut de qualification sans dupliquer les contacts.
ALTER TABLE public.leads
  ADD COLUMN IF NOT EXISTS etape_pipeline text NOT NULL DEFAULT 'lead';

UPDATE public.leads
SET etape_pipeline = CASE
  WHEN client_id IS NOT NULL OR proprietaire_id IS NOT NULL OR statut = 'converti' THEN 'converti'
  WHEN statut IN ('qualifie', 'interesse', 'tres_interesse', 'en_discussion', 'preparation_dossier', 'pret_souscrire') THEN 'prospect'
  ELSE 'lead'
END;

ALTER TABLE public.leads
  DROP CONSTRAINT IF EXISTS leads_etape_pipeline_check;
ALTER TABLE public.leads
  ADD CONSTRAINT leads_etape_pipeline_check
  CHECK (etape_pipeline IN ('lead', 'prospect', 'converti'));

CREATE INDEX IF NOT EXISTS idx_leads_etape_pipeline_created_at
  ON public.leads (etape_pipeline, created_at DESC);

-- MIGRATION 20261014130201 | add_lead_civilite_for_contact_templates
ALTER TABLE public.leads ADD COLUMN IF NOT EXISTS civilite text;

-- MIGRATION 20261014131306 | track_lead_conversion_origin
ALTER TABLE public.leads ADD COLUMN IF NOT EXISTS etape_conversion text;
UPDATE public.leads SET etape_conversion = 'lead' WHERE etape_pipeline = 'converti' AND etape_conversion IS NULL;
ALTER TABLE public.leads DROP CONSTRAINT IF EXISTS leads_etape_conversion_check;
ALTER TABLE public.leads ADD CONSTRAINT leads_etape_conversion_check CHECK (etape_conversion IS NULL OR etape_conversion IN ('lead', 'prospect'));
CREATE INDEX IF NOT EXISTS idx_leads_etape_conversion ON public.leads (etape_conversion) WHERE etape_conversion IS NOT NULL;

-- MIGRATION 20261014150458 | add_existing_client_plantation_subscription
create or replace function public.register_additional_client_lot(
  p_client_id uuid,
  p_lot_id uuid,
  p_notes text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_user uuid := auth.uid();
  v_client public.clients%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_acquisition_id uuid;
begin
  if v_user is null or not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital';
  end if;
  select * into v_client from public.clients where id = p_client_id for update;
  if v_client.id is null then raise exception 'Client introuvable'; end if;
  select * into v_lot from public.lots_hectares where id = p_lot_id for update;
  if v_lot.id is null then raise exception 'Lot introuvable'; end if;
  if v_lot.client_id is not null or lower(coalesce(v_lot.statut, '')) not in ('disponible', 'libre') then
    raise exception 'Ce lot n’est plus disponible. Actualisez la liste et choisissez un autre lot.';
  end if;
  if v_lot.parcelle_id is null then raise exception 'Le lot doit être rattaché à une parcelle.'; end if;
  if coalesce(v_lot.surface_ha, 0) <= 0 then raise exception 'La superficie du lot doit être positive.'; end if;
  if exists (select 1 from public.acquisition_lots where lot_id = v_lot.id) then
    raise exception 'Ce lot est déjà enregistré dans une souscription.';
  end if;
  insert into public.acquisition_lots(client_id, lot_id, date_attribution, surface_ha, notes, created_by)
  values (v_client.id, v_lot.id, current_date, v_lot.surface_ha, nullif(trim(coalesce(p_notes, '')), ''), v_user)
  returning id into v_acquisition_id;
  update public.lots_hectares set client_id = v_client.id, statut = 'attribue',
    date_attribution = coalesce(date_attribution, current_date) where id = v_lot.id;
  update public.clients set total_hectares = coalesce(total_hectares, 0) + v_lot.surface_ha,
    parcelle_id = coalesce(parcelle_id, v_lot.parcelle_id), updated_by = v_user, updated_at = now()
    where id = v_client.id;
  return jsonb_build_object('acquisition_lot_id', v_acquisition_id, 'client_id', v_client.id,
    'lot_id', v_lot.id, 'parcelle_id', v_lot.parcelle_id, 'surface_ha', v_lot.surface_ha, 'status', 'attribue');
end;
$function$;
revoke all on function public.register_additional_client_lot(uuid, uuid, text) from public;
grant execute on function public.register_additional_client_lot(uuid, uuid, text) to authenticated;

create or replace function public.create_plantation_after_mise_en_terre()
returns trigger language plpgsql security definer set search_path = public
as $function$
declare
  v_client public.clients%rowtype; v_parcelle public.parcelles%rowtype; v_lot public.lots_hectares%rowtype;
  v_existing uuid; v_surface numeric; v_density integer; v_date date; v_name text;
  v_role text; v_active boolean; v_actor uuid;
begin
  if new.type_intervention <> 'mise_en_terre' or new.statut <> 'realisee' then return new; end if;
  if new.client_id is null or new.parcelle_id is null then raise exception 'La mise en terre doit être rattachée à un Client et à une parcelle'; end if;
  select * into v_client from public.clients where id = new.client_id;
  if v_client.id is null then raise exception 'Client du parcours technique introuvable'; end if;
  select * into v_parcelle from public.parcelles where id = new.parcelle_id for update;
  if v_parcelle.id is null then raise exception 'Parcelle introuvable pour la mise en terre'; end if;
  v_role := 'beneficiaire';
  if new.lot_id is not null then
    select * into v_lot from public.lots_hectares l where l.id = new.lot_id and l.client_id = new.client_id
      and l.parcelle_id = new.parcelle_id and (new.convention_id is null or l.convention_id = new.convention_id);
    if v_lot.id is null or coalesce(v_lot.surface_ha, 0) <= 0 then
      raise exception 'Le lot sélectionné n’est pas attribué à ce Client ou sa superficie est invalide';
    end if;
    v_surface := v_lot.surface_ha;
  else
    v_surface := greatest(0, coalesce(v_client.total_hectares, 0));
  end if;
  if v_client.type_client = 'beneficiaire_particulier' and new.lot_id is null then
    select coalesce(max(ba.surface_attribuee_ha), v_surface), coalesce(max(ba.role_attribution), 'beneficiaire')
      into v_surface, v_role from public.beneficiaire_attributions ba
      where ba.client_id = v_client.id and ba.parcelle_id = v_parcelle.id and ba.statut = 'active';
  end if;
  if coalesce(v_surface, 0) <= 0 then raise exception 'La superficie du dossier Client ou du lot doit être renseignée avant la mise en terre'; end if;
  v_active := coalesce(v_client.compte_actif, false) or v_client.paiement_initial_paye_at is not null or v_client.pi_paye_at is not null;
  v_density := coalesce(v_parcelle.plantation_densite_plants, 143); v_date := new.date_intervention::date;
  v_name := 'Plantation ' || coalesce(nullif(v_client.nom_complet, ''), v_client.id_unique);
  v_actor := coalesce(auth.uid(), v_client.created_by);
  select p.id into v_existing from public.plantations p where p.client_id = v_client.id and p.parcelle_id = v_parcelle.id
    and ((new.lot_id is not null and p.lot_id = new.lot_id) or (new.lot_id is null and p.lot_id is null))
    order by p.created_at desc limit 1;
  if v_existing is null then
    insert into public.plantations(client_id, parcelle_id, role_attribution, nom, nom_plantation, superficie_ha,
      superficie_activee, nombre_plants, densite_plants, district_id, region_id, departement_id, sous_prefecture_id,
      village, village_nom, localite, localisation_gps_lat, localisation_gps_lng, latitude, longitude, date_plantation,
      date_activation, statut, statut_global, type_culture, notes, created_by, updated_by, lot_id)
    values (v_client.id, v_parcelle.id, v_role, v_name, v_name, v_surface, case when v_active then v_surface else 0 end,
      (v_surface * v_density)::integer, v_density, v_parcelle.district_id, v_parcelle.region_id, v_parcelle.departement_id,
      v_parcelle.sous_prefecture_id, v_parcelle.village, v_parcelle.village, v_parcelle.village,
      v_parcelle.localisation_gps_lat, v_parcelle.localisation_gps_lng, v_parcelle.localisation_gps_lat,
      v_parcelle.localisation_gps_lng, v_date, case when v_active then v_date else null end,
      case when v_active then 'actif' else 'en_attente_pi' end, case when v_active then 'actif' else 'en_attente_pi' end,
      coalesce(v_parcelle.plantation_type_culture, 'Palmier à huile'),
      case when v_active then 'Créée automatiquement après validation technique de la mise en terre.'
      else 'Créée automatiquement après validation technique de la mise en terre ; activation après validation du paiement initial.' end,
      v_actor, v_actor, new.lot_id) returning id into v_existing;
  else
    update public.plantations set date_plantation = coalesce(date_plantation, v_date),
      date_activation = case when v_active then coalesce(date_activation, v_date) else null end,
      superficie_activee = case when v_active then superficie_ha else 0 end,
      nombre_plants = coalesce(nombre_plants, (superficie_ha * v_density)::integer),
      densite_plants = coalesce(densite_plants, v_density), lot_id = coalesce(lot_id, new.lot_id),
      statut = case when v_active then 'actif' else 'en_attente_pi' end,
      statut_global = case when v_active then 'actif' else 'en_attente_pi' end, updated_at = now()
      where id = v_existing;
  end if;
  update public.clients set parcelle_id = coalesce(parcelle_id, v_parcelle.id),
    nombre_plantations = (select count(*) from public.plantations where client_id = v_client.id and statut not in ('archive', 'supprime')),
    phase_actuelle = 'plantation', updated_at = now() where id = v_client.id;
  if v_client.type_client = 'beneficiaire_particulier' then
    insert into public.beneficiaire_attributions(client_id, parcelle_id, plantation_id, surface_attribuee_ha, role_attribution, statut, notes)
    select v_client.id, v_parcelle.id, v_existing, v_surface, v_role, 'active', 'Rattachement automatique de la plantation individuelle à la parcelle.'
    where not exists (select 1 from public.beneficiaire_attributions ba where ba.client_id = v_client.id
      and ba.parcelle_id = v_parcelle.id and ba.plantation_id = v_existing and ba.statut = 'active');
  end if;
  return new;
end;
$function$;

-- MIGRATION 20261014153237 | multi_subscription_financial_model
-- Multi-subscription model: one client may own multiple offers/formulas without
-- overwriting the original contract, financial terms or hectares.
create table if not exists public.client_souscriptions (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.clients(id) on delete restrict,
  offre_id uuid not null references public.offres(id) on delete restrict,
  offre_code text not null,
  offre_nom text not null,
  famille_offre text,
  formule_code text not null,
  formule_nom text not null,
  gestion_type text,
  necessite_foncier_client boolean not null default false,
  superficie_ha numeric not null check (superficie_ha > 0),
  parcelle_id uuid references public.parcelles(id) on delete restrict,
  lot_id uuid references public.lots_hectares(id) on delete restrict,
  mode_paiement text not null default 'echeancier' check (mode_paiement in ('echeancier','comptant')),
  montant_pi_par_ha numeric not null default 0 check (montant_pi_par_ha >= 0),
  montant_pi_total numeric not null default 0 check (montant_pi_total >= 0),
  montant_total_par_ha numeric not null default 0 check (montant_total_par_ha >= 0),
  montant_total_contrat numeric not null default 0 check (montant_total_contrat >= 0),
  mensualite_par_ha numeric not null default 0 check (mensualite_par_ha >= 0),
  mensualite_montant numeric not null default 0 check (mensualite_montant >= 0),
  duree_paiement_mois integer not null default 0 check (duree_paiement_mois >= 0),
  echeancier jsonb not null default '[]'::jsonb,
  promotion_id uuid references public.promotions(id) on delete set null,
  montant_promo_applique numeric not null default 0,
  statut text not null default 'souscrite',
  statut_technique text not null default 'en_attente_intervention',
  notes text,
  metadata jsonb not null default '{}'::jsonb,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists idx_client_souscriptions_client_created
  on public.client_souscriptions(client_id, created_at desc);
create index if not exists idx_client_souscriptions_lot
  on public.client_souscriptions(lot_id) where lot_id is not null;
create index if not exists idx_client_souscriptions_technique
  on public.client_souscriptions(statut_technique, created_at desc);

alter table public.paiements
  add column if not exists souscription_id uuid references public.client_souscriptions(id) on delete restrict;
alter table public.plantations
  add column if not exists souscription_id uuid references public.client_souscriptions(id) on delete set null;
alter table public.interventions_techniques
  add column if not exists souscription_id uuid references public.client_souscriptions(id) on delete set null;
alter table public.lots_hectares
  add column if not exists souscription_id uuid references public.client_souscriptions(id) on delete set null;
alter table public.acquisition_lots
  add column if not exists souscription_id uuid references public.client_souscriptions(id) on delete set null;

create index if not exists idx_paiements_souscription on public.paiements(souscription_id) where souscription_id is not null;
create unique index if not exists uq_souscription_initial_payment
  on public.paiements(souscription_id) where souscription_id is not null and coalesce(est_paiement_initial,false);
create unique index if not exists uq_lot_souscription
  on public.lots_hectares(souscription_id) where souscription_id is not null;

alter table public.client_souscriptions enable row level security;
drop policy if exists client_souscriptions_staff_select on public.client_souscriptions;
create policy client_souscriptions_staff_select on public.client_souscriptions
  for select to authenticated using (public.is_staff(auth.uid()));
grant select on public.client_souscriptions to authenticated;

create or replace function public.create_client_souscription(
  p_client_id uuid,
  p_offre_id uuid,
  p_formule_code text,
  p_superficie_ha numeric,
  p_mode_paiement text default 'echeancier',
  p_parcelle_id uuid default null,
  p_lot_id uuid default null,
  p_notes text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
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
  v_cash_base numeric := 0;
  v_total_base numeric := 0;
  v_monthly_base numeric := 0;
  v_pi_effective numeric := 0;
  v_total_effective numeric := 0;
  v_monthly_effective numeric := 0;
  v_ratio numeric := 1;
  v_first_monthly numeric := 0;
  v_duration integer := 0;
  v_surface numeric := greatest(coalesce(p_superficie_ha,0),0);
  v_mode text := lower(coalesce(p_mode_paiement,'echeancier'));
  v_total_pi numeric := 0;
  v_total_contract numeric := 0;
  v_promo_amount numeric := 0;
  v_subscription_id uuid;
  v_payment_id uuid;
  v_land_required boolean;
begin
  if v_user is null or not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital' using errcode='42501';
  end if;
  if v_surface <= 0 then raise exception 'La superficie doit être supérieure à zéro'; end if;
  if v_mode not in ('echeancier','comptant') then raise exception 'Mode de paiement invalide'; end if;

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
      if v_client.proprietaire_id is not null and v_parcelle.proprietaire_id is distinct from v_client.proprietaire_id then
        raise exception 'La parcelle choisie ne correspond pas au propriétaire foncier associé au client.';
      end if;
    elsif v_client.parcelle_id is not null then
      p_parcelle_id := v_client.parcelle_id;
    end if;
  else
    if p_lot_id is null then raise exception 'Cette offre nécessite de sélectionner un lot disponible sur une parcelle partenaire.'; end if;
    select * into v_lot from public.lots_hectares where id=p_lot_id for update;
    if v_lot.id is null then raise exception 'Lot introuvable'; end if;
    if v_lot.client_id is not null or lower(coalesce(v_lot.statut,'')) not in ('disponible','libre') or v_lot.souscription_id is not null then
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
  end if;

  v_pi_base := greatest(0,coalesce(nullif(v_formula->>'montant_pi_par_ha','')::numeric,v_offer.montant_pi_par_ha,0));
  v_cash_base := greatest(0,coalesce(nullif(v_formula->>'montant_cash_par_ha','')::numeric,v_offer.montant_cash_par_ha,0));
  v_total_base := greatest(0,coalesce(nullif(v_formula->>'montant_total_par_ha','')::numeric,v_offer.montant_total_par_ha,0));
  v_monthly_base := greatest(0,coalesce(nullif(v_formula->>'mensualite_par_ha','')::numeric,v_offer.mensualite_par_ha,0));
  v_duration := greatest(0,coalesce(nullif(v_formula->>'duree_paiement_mois','')::integer,v_offer.duree_paiement_mois,0));
  if jsonb_typeof(v_formula->'tranches_paiement')='array' then
    v_tranches := v_formula->'tranches_paiement';
  else
    v_tranches := coalesce(v_offer.tranches_paiement,'[]'::jsonb);
  end if;

  if v_mode='comptant' then
    v_total_base := case when v_cash_base>0 then v_cash_base else v_total_base end;
    v_pi_base := v_total_base;
    v_monthly_base := 0;
  end if;

  select p.* into v_promo
  from public.promotions p
  where p.active=true and p.date_debut<=now() and p.date_fin>=now()
    and (coalesce(p.applique_toutes_offres,false)
      or exists (
        select 1 from jsonb_array_elements_text(coalesce(p.offre_ids,'[]'::jsonb)) x(value)
        where x.value in (v_offer.id::text,v_offer.code)
      ))
  order by coalesce(p.pourcentage_reduction,0) desc,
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
  if v_mode='comptant' then
    if v_promo_target='cout_global' then v_total_effective := greatest(v_total_base*(1-v_pct/100)-v_fixed,0); end if;
    v_pi_effective := v_total_effective;
  elsif v_promo_id is not null and v_promo_target='cout_global' then
    v_total_effective := greatest(v_total_base*(1-v_pct/100)-v_fixed,0);
    v_pi_effective := least(v_pi_base,v_total_effective);
  elsif v_promo_id is not null then
    v_pi_effective := greatest(v_pi_base*(1-v_pct/100)-v_fixed,0);
    v_total_effective := greatest(v_total_base-(v_pi_base-v_pi_effective),0);
  end if;

  if v_mode='echeancier' and v_total_base>v_pi_base then
    v_ratio := greatest(v_total_effective-least(v_pi_effective,v_total_effective),0)/greatest(v_total_base-v_pi_base,0);
  end if;
  if v_mode='comptant' then
    v_schedule := '[]'::jsonb;
  else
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
  end if;

  v_total_pi := round(v_pi_effective*v_surface,2);
  v_total_contract := round(v_total_effective*v_surface,2);
  v_promo_amount := greatest(0,round((v_total_base-v_total_effective)*v_surface,2));

  insert into public.client_souscriptions(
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
    'souscrite','en_attente_intervention',nullif(trim(coalesce(p_notes,'')),''),v_user,
    jsonb_build_object('promotion_nom',v_promo_name,'promotion_cible',v_promo_target,'reduction_pct',v_pct,
      'montant_total_base',v_total_base*v_surface,'montant_pi_base',v_pi_base*v_surface)
  ) returning id into v_subscription_id;

  if p_lot_id is not null then
    update public.lots_hectares set client_id=v_client.id,statut='attribue',
      date_attribution=coalesce(date_attribution,current_date),souscription_id=v_subscription_id,updated_at=now()
    where id=p_lot_id;
    update public.acquisition_lots set souscription_id=v_subscription_id
    where client_id=v_client.id and lot_id=p_lot_id;
  end if;

  if v_total_pi>0 then
    insert into public.paiements(
      client_id,souscription_id,type_paiement,montant,montant_paye,montant_theorique,
      statut,mode_paiement,parcours,est_paiement_initial,phase,date_echeance,metadata,created_by
    ) values (
      v_client.id,v_subscription_id,'PI',v_total_pi,0,v_total_pi,'en_attente',
      v_mode,coalesce(v_offer.famille_offre,v_offer.code),true,'paiement_initial',current_date,
      jsonb_build_object('source','souscription_supplementaire','souscription_id',v_subscription_id,
        'offre_id',v_offer.id,'offre_code',v_offer.code,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
        'superficie_ha',v_surface,'montant_total_contrat',v_total_contract),v_user
    ) returning id into v_payment_id;
  end if;

  return jsonb_build_object(
    'souscription_id',v_subscription_id,'paiement_initial_id',v_payment_id,
    'client_id',v_client.id,'offre_id',v_offer.id,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    'superficie_ha',v_surface,'montant_pi_total',v_total_pi,'montant_total_contrat',v_total_contract,
    'mensualite_montant',v_first_monthly*v_surface,'mode_paiement',v_mode,
    'parcelle_id',p_parcelle_id,'lot_id',p_lot_id,'statut_technique','en_attente_intervention'
  );
end;
$function$;

revoke all on function public.create_client_souscription(uuid,uuid,text,numeric,text,uuid,uuid,text) from public;
grant execute on function public.create_client_souscription(uuid,uuid,text,numeric,text,uuid,uuid,text) to authenticated;

-- An additional PI activates only the lot belonging to that subscription.
-- Legacy first-acquisition payments retain their previous client-wide behavior.
create or replace function public.trg_activate_client_lot_after_initial_payment()
returns trigger
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_lot record;
  v_activation jsonb;
  v_owner_id uuid;
  v_subscription_lot uuid;
begin
  if not coalesce(new.est_paiement_initial,false)
     or lower(coalesce(new.statut,'')) not in ('valide','paye','paid','success','successful','completed')
     or (tg_op='UPDATE' and lower(coalesce(old.statut,'')) in ('valide','paye','paid','success','successful','completed')) then
    return new;
  end if;

  if new.souscription_id is not null then
    select s.lot_id into v_subscription_lot
    from public.client_souscriptions s
    where s.id=new.souscription_id and s.client_id=new.client_id;
    if v_subscription_lot is null then return new; end if;
    select l.id,l.client_id,l.parcelle_id,l.surface_ha,l.reference
      into v_lot from public.lots_hectares l
      where l.id=v_subscription_lot and l.client_id=new.client_id and l.statut='attribue';
    if v_lot.id is null then raise exception 'Le lot de cette souscription n’est plus attribué au client'; end if;
    v_activation:=public.activate_client_lot_from_lot(v_lot.id,v_lot.client_id,coalesce(new.date_paiement::date,current_date));
    select p.proprietaire_id into v_owner_id from public.parcelles p where p.id=v_lot.parcelle_id;
    perform public.notification_emit_event('lot_attribue',jsonb_build_object(
      'lot_id',v_lot.id,'client_id',v_lot.client_id,'parcelle_id',v_lot.parcelle_id,
      'proprietaire_id',v_owner_id,'surface',coalesce(v_lot.surface_ha,1),
      'surface_client',coalesce(v_lot.surface_ha,1),'surface_proprietaire',coalesce(v_lot.surface_ha,1),
      'lot_reference',coalesce(v_lot.reference,v_lot.id::text),
      'date_activation',coalesce(new.date_paiement::date,current_date),
      'souscription_id',new.souscription_id
    ));
    update public.client_souscriptions set statut='active',updated_at=now()
      where id=new.souscription_id and statut='souscrite';
    return new;
  end if;

  for v_lot in
    select l.id,l.client_id,l.parcelle_id,l.surface_ha,l.reference
    from public.lots_hectares l
    where l.client_id=new.client_id and l.statut='attribue'
    order by l.created_at
  loop
    v_activation:=public.activate_client_lot_from_lot(v_lot.id,v_lot.client_id,coalesce(new.date_paiement::date,current_date));
    select p.proprietaire_id into v_owner_id from public.parcelles p where p.id=v_lot.parcelle_id;
    perform public.notification_emit_event('lot_attribue',jsonb_build_object(
      'lot_id',v_lot.id,'client_id',v_lot.client_id,'parcelle_id',v_lot.parcelle_id,
      'proprietaire_id',v_owner_id,'surface',coalesce(v_lot.surface_ha,1),
      'surface_client',coalesce(v_lot.surface_ha,1),'surface_proprietaire',coalesce(v_lot.surface_ha,1),
      'lot_reference',coalesce(v_lot.reference,v_lot.id::text),
      'date_activation',coalesce(new.date_paiement::date,current_date)
    ));
  end loop;
  return new;
end;
$function$;

-- Disable Marahoue without deleting it; an authorized user can reactivate it
-- from Paramètres > Géographie.
create or replace function public.create_plantation_after_mise_en_terre()
returns trigger language plpgsql security definer set search_path=public as $function$
declare
  v_client public.clients%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_sub public.client_souscriptions%rowtype;
  v_existing uuid;
  v_surface numeric;
  v_density integer;
  v_date date;
  v_name text;
  v_role text:='beneficiaire';
  v_active boolean;
  v_actor uuid;
  v_lot_id uuid;
  v_parcelle_id uuid;
begin
  if new.type_intervention<>'mise_en_terre' or new.statut<>'realisee' then return new; end if;
  if new.client_id is null then raise exception 'La mise en terre doit être rattachée à un Client'; end if;
  select * into v_client from public.clients where id=new.client_id;
  if v_client.id is null then raise exception 'Client du parcours technique introuvable'; end if;

  v_lot_id:=new.lot_id;
  v_parcelle_id:=new.parcelle_id;
  if new.souscription_id is not null then
    select * into v_sub from public.client_souscriptions where id=new.souscription_id and client_id=new.client_id for update;
    if v_sub.id is null then raise exception 'Souscription du client introuvable'; end if;
    if v_sub.statut_technique='mise_en_terre_realisee' then
      if exists(select 1 from public.plantations where souscription_id=v_sub.id) then return new; end if;
    end if;
    v_lot_id:=coalesce(v_lot_id,v_sub.lot_id);
    v_parcelle_id:=coalesce(v_parcelle_id,v_sub.parcelle_id);
    if v_sub.parcelle_id is not null and v_parcelle_id is distinct from v_sub.parcelle_id then
      raise exception 'La parcelle de l’intervention ne correspond pas à la souscription';
    end if;
    v_surface:=v_sub.superficie_ha;
    v_role:='beneficiaire';
    v_active:=v_sub.montant_pi_total<=0 or exists(
      select 1 from public.paiements p where p.souscription_id=v_sub.id
        and coalesce(p.est_paiement_initial,false)
        and lower(coalesce(p.statut,'')) in ('valide','paye','paid','success','successful','completed')
    );
  end if;

  if v_lot_id is not null then
    select * into v_lot from public.lots_hectares where id=v_lot_id for update;
    if v_lot.id is null then raise exception 'Lot introuvable pour la mise en terre'; end if;
    if v_lot.client_id is distinct from new.client_id then raise exception 'Le lot n’est pas attribué à ce client'; end if;
    if v_parcelle_id is not null and v_parcelle_id is distinct from v_lot.parcelle_id then raise exception 'Le lot ne correspond pas à la parcelle de l’intervention'; end if;
    v_parcelle_id:=coalesce(v_parcelle_id,v_lot.parcelle_id);
    if new.souscription_id is null then v_surface:=greatest(0,coalesce(v_lot.surface_ha,0)); end if;
  end if;
  if v_parcelle_id is null then raise exception 'La parcelle doit être précisée dans l’intervention technique'; end if;
  select * into v_parcelle from public.parcelles where id=v_parcelle_id for update;
  if v_parcelle.id is null then raise exception 'Parcelle introuvable pour la mise en terre'; end if;

  if new.souscription_id is null then
    if v_lot_id is null then v_surface:=greatest(0,coalesce(v_client.total_hectares,0)); end if;
    if v_client.type_client='beneficiaire_particulier' and v_lot_id is null then
      select coalesce(max(ba.surface_attribuee_ha),v_surface),coalesce(max(ba.role_attribution),'beneficiaire')
        into v_surface,v_role from public.beneficiaire_attributions ba
        where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.statut='active';
    end if;
    v_active:=coalesce(v_client.compte_actif,false) or v_client.paiement_initial_paye_at is not null or v_client.pi_paye_at is not null;
  end if;
  if coalesce(v_surface,0)<=0 then raise exception 'La superficie du dossier ou de la souscription doit être positive avant la mise en terre'; end if;

  v_density:=coalesce(v_parcelle.plantation_densite_plants,143);
  v_date:=new.date_intervention::date;
  v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);
  v_actor:=coalesce(auth.uid(),v_client.created_by);

  if new.souscription_id is not null then
    select p.id into v_existing from public.plantations p where p.souscription_id=new.souscription_id order by p.created_at desc limit 1;
  else
    select p.id into v_existing from public.plantations p where p.client_id=v_client.id and p.parcelle_id=v_parcelle.id
      and ((v_lot_id is not null and p.lot_id=v_lot_id) or (v_lot_id is null and p.lot_id is null))
      order by p.created_at desc limit 1;
  end if;

  if v_existing is null then
    insert into public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,nombre_plants,densite_plants,
      district_id,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
      localisation_gps_lat,localisation_gps_lng,latitude,longitude,date_plantation,date_activation,statut,statut_global,
      type_culture,notes,created_by,updated_by,lot_id,souscription_id
    ) values (
      v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,case when v_active then v_surface else 0 end,
      (v_surface*v_density)::integer,v_density,v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,
      v_parcelle.sous_prefecture_id,v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_date,case when v_active then v_date else null end,case when v_active then 'actif' else 'en_attente_pi' end,
      case when v_active then 'actif' else 'en_attente_pi' end,coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      case when new.souscription_id is not null then 'Créée après validation technique de la souscription '||new.souscription_id::text
        else 'Créée automatiquement après validation technique de la mise en terre.' end,
      v_actor,v_actor,v_lot_id,new.souscription_id
    ) returning id into v_existing;
  else
    update public.plantations set date_plantation=coalesce(date_plantation,v_date),
      date_activation=case when v_active then coalesce(date_activation,v_date) else null end,
      superficie_ha=case when new.souscription_id is not null then v_surface else superficie_ha end,
      superficie_activee=case when v_active then v_surface else 0 end,
      nombre_plants=(v_surface*v_density)::integer,densite_plants=v_density,
      lot_id=coalesce(lot_id,v_lot_id),souscription_id=coalesce(souscription_id,new.souscription_id),
      statut=case when v_active then 'actif' else 'en_attente_pi' end,
      statut_global=case when v_active then 'actif' else 'en_attente_pi' end,updated_at=now()
      where id=v_existing;
  end if;

  update public.clients set parcelle_id=coalesce(parcelle_id,v_parcelle.id),
    nombre_plantations=(select count(*) from public.plantations where client_id=v_client.id and statut not in ('archive','supprime')),
    phase_actuelle='plantation',updated_at=now() where id=v_client.id;
  if new.souscription_id is not null then
    update public.client_souscriptions set parcelle_id=coalesce(parcelle_id,v_parcelle.id),
      statut_technique='mise_en_terre_realisee',statut=case when v_active then 'active' else 'en_attente_paiement' end,updated_at=now()
      where id=new.souscription_id;
  elsif v_client.type_client='beneficiaire_particulier' then
    insert into public.beneficiaire_attributions(client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes)
    select v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active','Rattachement automatique de la plantation individuelle à la parcelle.'
    where not exists(select 1 from public.beneficiaire_attributions ba where ba.client_id=v_client.id
      and ba.parcelle_id=v_parcelle.id and ba.plantation_id=v_existing and ba.statut='active');
  end if;
  return new;
end;
$function$;

update public.regions set est_active=false
where id='717529b6-6133-41f4-b247-7c782d300885' and lower(nom)='marahoue';

-- Extend the existing client synthesis with additional subscription totals while
-- preserving the original client acquisition fields as the original contract.
create or replace view public.v_client_synthese as
with client_totals as (
  select c.*,coalesce(sum(s.montant_total_contrat),0)::numeric as additional_contract_total
  from public.clients c
  left join public.client_souscriptions s on s.client_id=c.id
  group by c.id
)
select
  c.id as client_id,
  c.id_unique,
  c.nom_complet,
  c.offre_id,
  o.nom as offre_nom,
  o.gestion_type,
  o.pourcentage_revenus_reverses,
  c.total_hectares,
  case
    when c.total_hectares=1 then '1 ha'
    when c.total_hectares=2 then '2 ha'
    when c.total_hectares=3 then '3 ha'
    when c.total_hectares>=5 and c.total_hectares<10 then '5–10 ha'
    when c.total_hectares>=10 and c.total_hectares<50 then '10–50 ha'
    when c.total_hectares>=50 and c.total_hectares<100 then '50–100 ha'
    when c.total_hectares>=100 then '100+ ha'
    else null
  end as tranche_superficie,
  c.compte_actif,
  c.phase_actuelle,
  c.contrat_debut_at,
  c.contrat_fin_at,
  (coalesce(c.montant_total_contrat,0)+c.additional_contract_total) as montant_total_contrat,
  c.taux_journalier_ha,
  c.prochaine_echeance,
  c.jours_retard,
  coalesce(o.duree_paiement_mois,34) as duree_paiement_mois,
  (select count(*) from public.paiements p where p.client_id=c.id and upper(p.type_paiement)='MENSUALITE' and p.statut='valide') as mois_payes,
  (select count(*) from public.paiements p where p.client_id=c.id and upper(p.type_paiement)='MENSUALITE' and p.statut<>'valide') as mois_restants,
  coalesce((select sum(coalesce(p.montant_paye,p.montant)) from public.paiements p where p.client_id=c.id and p.statut='valide'),0) as total_paye,
  greatest(0,(coalesce(c.montant_total_contrat,0)+c.additional_contract_total)-coalesce((select sum(coalesce(p.montant_paye,p.montant)) from public.paiements p where p.client_id=c.id and p.statut='valide'),0)) as reste_a_payer,
  case when coalesce(c.montant_total_contrat,0)+c.additional_contract_total>0
    then round(coalesce((select sum(coalesce(p.montant_paye,p.montant)) from public.paiements p where p.client_id=c.id and p.statut='valide'),0)*100.0/(coalesce(c.montant_total_contrat,0)+c.additional_contract_total),2)
    else 0 end as pourcentage_avancement
from client_totals c
left join public.offres o on o.id=c.offre_id;



-- MIGRATION 20261014154317 | scope_technical_interventions_to_subscription
create or replace function public.ensure_client_parcel_from_technical()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
declare
  v_client public.clients%rowtype;
  v_sub public.client_souscriptions%rowtype;
  v_parcelle uuid;
  v_formula text;
  v_surface numeric;
  v_is_client_land boolean;
  v_target_surface numeric;
begin
  if new.client_id is null or new.statut<>'realisee' then return new; end if;
  select * into v_client from public.clients where id=new.client_id;
  if not found then return new; end if;

  if new.souscription_id is not null then
    select * into v_sub from public.client_souscriptions where id=new.souscription_id and client_id=new.client_id;
    if not found then raise exception 'La souscription ne correspond pas au client de l’intervention'; end if;
    v_is_client_land:=coalesce(v_sub.necessite_foncier_client,false);
    v_surface:=coalesce(v_sub.superficie_ha,0);
  else
    v_formula:=upper(coalesce(v_client.formule_code,''));
    v_is_client_land:=v_formula like 'PALMTERROIR%' or v_formula like 'TERRAPALM%';
    v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
  end if;

  -- Le mode foncier est déterminé par l'offre de cette souscription, pas par
  -- l'offre historique principale du client.
  if not v_is_client_land then return new; end if;

  v_parcelle:=coalesce(new.parcelle_id,v_sub.parcelle_id,v_client.parcelle_id);
  if v_parcelle is null then
    insert into public.parcelles(
      nom,surface_totale_ha,surface_proprietaire_ha,surface_agricapital_ha,surface_attribuee_ha,surface_disponible_ha,
      district_id,region_id,departement_id,sous_prefecture_id,village,localisation_gps_lat,localisation_gps_lng,
      statut,mode_surface,notes,plantation_partagee_activee,plantation_surface_cible_ha,plantation_type_culture,
      plantation_densite_plants,plantation_date_activation,created_by,updated_by
    ) values (
      coalesce(nullif(v_client.localite,''),v_client.nom_complet,'Parcelle client'),
      v_surface,v_surface,0,0,0,v_client.district_id,v_client.region_id,v_client.departement_id,v_client.sous_prefecture_id,
      v_client.localite,null,null,'a_valider','propriete_client',
      'Parcelle créée automatiquement lors d’une intervention liée à une souscription sur terrain propre.',
      false,v_surface,'Palmier à huile',143,null,v_client.created_by,v_client.updated_by
    ) returning id into v_parcelle;
  end if;

  v_target_surface:=v_surface;
  if new.souscription_id is not null then
    select coalesce(sum(s.superficie_ha),0)+v_surface into v_target_surface
    from public.client_souscriptions s
    where s.client_id=new.client_id and s.parcelle_id=v_parcelle and s.id<>new.souscription_id;
    update public.client_souscriptions set parcelle_id=coalesce(parcelle_id,v_parcelle),updated_at=now()
      where id=new.souscription_id;
  end if;

  update public.parcelles
  set mode_surface='propriete_client',
      plantation_partagee_activee=false,
      plantation_surface_cible_ha=greatest(coalesce(v_target_surface,plantation_surface_cible_ha,0),0),
      plantation_type_culture='Palmier à huile',
      plantation_densite_plants=coalesce(plantation_densite_plants,143),
      updated_at=now()
  where id=v_parcelle;

  update public.clients set parcelle_id=coalesce(parcelle_id,v_parcelle),updated_at=now() where id=v_client.id;
  new.parcelle_id:=v_parcelle;
  return new;
end;
$function$;

create or replace function public.handle_paiement_valide()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
begin
  if new.statut <> 'valide' or coalesce(old.statut,'')='valide' then return new; end if;

  if coalesce(new.est_paiement_initial,false) then
    update public.clients
    set paiement_initial_paye_at=coalesce(paiement_initial_paye_at,now()),updated_at=now()
    where id=new.client_id;
    perform public.refresh_client_account_activation(new.client_id);

    if new.souscription_id is not null then
      update public.client_souscriptions
      set statut=case when lot_id is not null then 'active' else 'paiement_initial_paye' end,updated_at=now()
      where id=new.souscription_id and client_id=new.client_id and statut='souscrite';
    end if;
  elsif new.type_paiement='MENSUALITE' then
    update public.clients set updated_at=now() where id=new.client_id;
  end if;
  return new;
end;
$function$;


-- MIGRATION 20261014154529 | scope_formula_validation_and_plantation_sync_to_subscription
create or replace function public.validate_formula_technical_intervention()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
declare
  v_formula text;
  v_plantation_date date;
  v_client_id uuid;
  v_client_parcelle uuid;
  v_sub public.client_souscriptions%rowtype;
begin
  if new.plantation_id is not null then
    select p.client_id,p.parcelle_id,p.date_plantation,coalesce(s.formule_code,c.formule_code)
      into v_client_id,new.parcelle_id,v_plantation_date,v_formula
    from public.plantations p
    join public.clients c on c.id=p.client_id
    left join public.client_souscriptions s on s.id=p.souscription_id
    where p.id=new.plantation_id;
    if v_client_id is null then raise exception 'Plantation introuvable pour l’intervention'; end if;
    if new.client_id is null then new.client_id:=v_client_id; end if;
    if new.client_id is distinct from v_client_id then raise exception 'Le Client de l’intervention ne correspond pas à la plantation sélectionnée'; end if;
    if new.souscription_id is null then
      select p.souscription_id into new.souscription_id from public.plantations p where p.id=new.plantation_id;
    end if;
  else
    v_client_id:=new.client_id;
    if new.souscription_id is not null then
      select * into v_sub from public.client_souscriptions where id=new.souscription_id;
      if not found then raise exception 'Souscription introuvable pour l’intervention'; end if;
      if v_client_id is null then v_client_id:=v_sub.client_id; new.client_id:=v_client_id; end if;
      if v_client_id is distinct from v_sub.client_id then raise exception 'La souscription ne correspond pas au client de l’intervention'; end if;
      v_formula:=v_sub.formule_code;
      v_client_parcelle:=v_sub.parcelle_id;
      if new.parcelle_id is null and v_client_parcelle is not null then new.parcelle_id:=v_client_parcelle;
      elsif new.parcelle_id is not null and v_client_parcelle is not null and new.parcelle_id is distinct from v_client_parcelle then
        raise exception 'La parcelle de l’intervention ne correspond pas à la souscription sélectionnée';
      end if;
      select p.date_plantation into v_plantation_date from public.plantations p
        where p.souscription_id=new.souscription_id order by p.date_plantation desc nulls last limit 1;
    elsif v_client_id is not null then
      select c.formule_code,c.parcelle_id into v_formula,v_client_parcelle from public.clients c where c.id=v_client_id;
      if new.parcelle_id is null and v_client_parcelle is not null then new.parcelle_id:=v_client_parcelle;
      elsif new.parcelle_id is not null and v_client_parcelle is not null and new.parcelle_id is distinct from v_client_parcelle then
        raise exception 'La parcelle de l’intervention ne correspond pas au dossier Client';
      end if;
      select p.date_plantation into v_plantation_date from public.plantations p
        where p.client_id=v_client_id and p.parcelle_id=new.parcelle_id
        order by p.date_plantation desc nulls last limit 1;
    end if;
  end if;

  if new.type_intervention='mise_en_terre' and new.statut='realisee'
     and (new.client_id is null or new.parcelle_id is null) then
    raise exception 'La mise en terre réalisée doit être rattachée à un Client et à une parcelle';
  end if;

  if coalesce(v_formula,'') like 'PALMTERROIR%' and v_plantation_date is not null
     and new.date_intervention::date>v_plantation_date
     and new.type_intervention not in ('suivi_mensuel','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir après la mise en terre : %',new.type_intervention;
  elsif coalesce(v_formula,'') like 'PALMTERROIR%'
     and (v_plantation_date is null or new.date_intervention::date<v_plantation_date)
     and new.type_intervention not in ('validation_parcelle','piquetage','trouaison','mise_en_terre','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir avant la mise en terre : %',new.type_intervention;
  end if;
  return new;
end;
$function$;

create or replace function public.trg_sync_technical_plantation()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
declare
  p record;
  v_plantation_id uuid;
  target_count integer;
begin
  v_plantation_id:=new.plantation_id;
  if v_plantation_id is null and new.souscription_id is not null
     and new.type_intervention='mise_en_terre' and new.statut='realisee' then
    select id into v_plantation_id from public.plantations where souscription_id=new.souscription_id order by created_at desc limit 1;
  end if;
  if v_plantation_id is null or new.statut<>'realisee' then return new; end if;
  select * into p from public.plantations where id=v_plantation_id;
  if p.id is null then return new; end if;

  if new.type_intervention='mise_en_terre' then
    target_count:=coalesce(new.nombre_plants_realises,round(coalesce(p.superficie_ha,0)*coalesce(new.densite_plants,p.densite_cible,143)));
    update public.plantations
    set date_plantation=coalesce(date_plantation,new.date_intervention),
        date_activation=case when p.statut='actif' then coalesce(date_activation,new.date_intervention) else null end,
        statut_global=case when p.statut='actif' then 'actif' else coalesce(p.statut,'en_attente_pi') end,
        densite_cible=coalesce(new.densite_plants,densite_cible,143),
        densite_plants=coalesce(new.densite_plants,densite_cible,143),
        nombre_plants_prevus=coalesce(new.nombre_plants_prevus,nombre_plants_prevus,round(superficie_ha*coalesce(new.densite_plants,densite_cible,143))),
        nombre_plants_mis_en_terre=target_count,
        nombre_plants=target_count,
        surface_reellement_plantee=coalesce(surface_reellement_plantee,superficie_ha),
        taux_reussite=coalesce(taux_reussite,100),updated_at=now()
    where id=v_plantation_id;
  elsif new.type_intervention='remplacement' then
    update public.plantations set nombre_plants_remplaces=coalesce(nombre_plants_remplaces,0)+coalesce(new.nombre_plants_remplaces,0),updated_at=now()
      where id=v_plantation_id;
  end if;
  return new;
end;
$function$;


-- MIGRATION 20261014154633 | validate_partner_land_subscription
create or replace function public.validate_client_souscription_foncier()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
declare
  v_lot public.lots_hectares%rowtype;
  v_parcelle public.parcelles%rowtype;
begin
  if new.necessite_foncier_client then
    if new.lot_id is not null then raise exception 'Une offre sur terrain propre ne peut pas réserver un lot partenaire.'; end if;
    return new;
  end if;
  if new.lot_id is null then raise exception 'Une offre partenaire doit être liée à un lot disponible.'; end if;
  select * into v_lot from public.lots_hectares where id=new.lot_id;
  if v_lot.id is null or v_lot.parcelle_id is null then raise exception 'Lot partenaire introuvable ou sans parcelle.'; end if;
  if v_lot.client_id is distinct from new.client_id or v_lot.souscription_id is distinct from new.id or v_lot.statut<>'attribue' then
    raise exception 'Le lot doit être attribué au client et à cette souscription avant validation.';
  end if;
  select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id;
  if v_parcelle.id is null or v_parcelle.proprietaire_id is null then raise exception 'Le propriétaire partenaire doit être enregistré.'; end if;
  if not exists (
    select 1 from public.conventions_foncieres cf
    where cf.id=v_lot.convention_id and cf.parcelle_id=v_lot.parcelle_id and cf.statut='active'
  ) then
    raise exception 'Le lot doit dépendre d’une convention foncière active.';
  end if;
  if new.parcelle_id is distinct from v_lot.parcelle_id then raise exception 'La parcelle de la souscription ne correspond pas au lot réservé.'; end if;
  return new;
end;
$function$;

drop trigger if exists trg_validate_client_souscription_foncier on public.client_souscriptions;
create trigger trg_validate_client_souscription_foncier
before insert or update of necessite_foncier_client,lot_id,parcelle_id,client_id
on public.client_souscriptions
for each row execute function public.validate_client_souscription_foncier();


-- MIGRATION 20261014154647 | allow_pending_lot_during_subscription_insert
create or replace function public.validate_client_souscription_foncier()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
declare
  v_lot public.lots_hectares%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot_available boolean;
  v_lot_reserved_for_subscription boolean;
begin
  if new.necessite_foncier_client then
    if new.lot_id is not null then raise exception 'Une offre sur terrain propre ne peut pas réserver un lot partenaire.'; end if;
    return new;
  end if;
  if new.lot_id is null then raise exception 'Une offre partenaire doit être liée à un lot disponible.'; end if;
  select * into v_lot from public.lots_hectares where id=new.lot_id;
  if v_lot.id is null or v_lot.parcelle_id is null then raise exception 'Lot partenaire introuvable ou sans parcelle.'; end if;
  v_lot_available:=v_lot.client_id is null and v_lot.souscription_id is null and lower(coalesce(v_lot.statut,'')) in ('disponible','libre');
  v_lot_reserved_for_subscription:=v_lot.client_id=new.client_id and v_lot.souscription_id=new.id and v_lot.statut='attribue';
  if not v_lot_available and not v_lot_reserved_for_subscription then
    raise exception 'Le lot n’est plus disponible ou est réservé à une autre souscription.';
  end if;
  select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id;
  if v_parcelle.id is null or v_parcelle.proprietaire_id is null then raise exception 'Le propriétaire partenaire doit être enregistré.'; end if;
  if not exists (
    select 1 from public.conventions_foncieres cf
    where cf.id=v_lot.convention_id and cf.parcelle_id=v_lot.parcelle_id and cf.statut='active'
  ) then raise exception 'Le lot doit dépendre d’une convention foncière active.'; end if;
  if new.parcelle_id is distinct from v_lot.parcelle_id then raise exception 'La parcelle de la souscription ne correspond pas au lot réservé.'; end if;
  return new;
end;
$function$;

-- MIGRATION 20261014154759 | finalize_subscription_intervention_triggers
CREATE OR REPLACE FUNCTION public.create_plantation_after_mise_en_terre()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_client public.clients%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot public.lots_hectares%rowtype;
  v_sub public.client_souscriptions%rowtype;
  v_existing uuid;
  v_surface numeric;
  v_density integer;
  v_date date;
  v_name text;
  v_role text:='beneficiaire';
  v_active boolean;
  v_actor uuid;
  v_lot_id uuid;
  v_parcelle_id uuid;
begin
  if new.type_intervention<>'mise_en_terre' or new.statut<>'realisee' then return new; end if;
  if new.client_id is null then raise exception 'La mise en terre doit être rattachée à un Client'; end if;
  select * into v_client from public.clients where id=new.client_id;
  if v_client.id is null then raise exception 'Client du parcours technique introuvable'; end if;

  v_lot_id:=new.lot_id;
  v_parcelle_id:=new.parcelle_id;
  if new.souscription_id is not null then
    select * into v_sub from public.client_souscriptions where id=new.souscription_id and client_id=new.client_id for update;
    if v_sub.id is null then raise exception 'Souscription du client introuvable'; end if;
    if v_sub.statut_technique='mise_en_terre_realisee' then
      if exists(select 1 from public.plantations where souscription_id=v_sub.id) then return new; end if;
    end if;
    v_lot_id:=coalesce(v_lot_id,v_sub.lot_id);
    v_parcelle_id:=coalesce(v_parcelle_id,v_sub.parcelle_id);
    if v_sub.parcelle_id is not null and v_parcelle_id is distinct from v_sub.parcelle_id then
      raise exception 'La parcelle de l’intervention ne correspond pas à la souscription';
    end if;
    v_surface:=v_sub.superficie_ha;
    v_role:='beneficiaire';
    v_active:=v_sub.montant_pi_total<=0 or exists(
      select 1 from public.paiements p where p.souscription_id=v_sub.id
        and coalesce(p.est_paiement_initial,false)
        and lower(coalesce(p.statut,'')) in ('valide','paye','paid','success','successful','completed')
    );
  end if;

  if v_lot_id is not null then
    select * into v_lot from public.lots_hectares where id=v_lot_id for update;
    if v_lot.id is null then raise exception 'Lot introuvable pour la mise en terre'; end if;
    if v_lot.client_id is distinct from new.client_id then raise exception 'Le lot n’est pas attribué à ce client'; end if;
    if v_parcelle_id is not null and v_parcelle_id is distinct from v_lot.parcelle_id then raise exception 'Le lot ne correspond pas à la parcelle de l’intervention'; end if;
    v_parcelle_id:=coalesce(v_parcelle_id,v_lot.parcelle_id);
    if new.souscription_id is null then v_surface:=greatest(0,coalesce(v_lot.surface_ha,0)); end if;
  end if;
  if v_parcelle_id is null then raise exception 'La parcelle doit être précisée dans l’intervention technique'; end if;
  select * into v_parcelle from public.parcelles where id=v_parcelle_id for update;
  if v_parcelle.id is null then raise exception 'Parcelle introuvable pour la mise en terre'; end if;

  if new.souscription_id is null then
    if v_lot_id is null then v_surface:=greatest(0,coalesce(v_client.total_hectares,0)); end if;
    if v_client.type_client='beneficiaire_particulier' and v_lot_id is null then
      select coalesce(max(ba.surface_attribuee_ha),v_surface),coalesce(max(ba.role_attribution),'beneficiaire')
        into v_surface,v_role from public.beneficiaire_attributions ba
        where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.statut='active';
    end if;
    v_active:=coalesce(v_client.compte_actif,false) or v_client.paiement_initial_paye_at is not null or v_client.pi_paye_at is not null;
  end if;
  if coalesce(v_surface,0)<=0 then raise exception 'La superficie du dossier ou de la souscription doit être positive avant la mise en terre'; end if;

  v_density:=coalesce(v_parcelle.plantation_densite_plants,143);
  v_date:=new.date_intervention::date;
  v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);
  v_actor:=coalesce(auth.uid(),v_client.created_by);

  if new.souscription_id is not null then
    select p.id into v_existing from public.plantations p where p.souscription_id=new.souscription_id order by p.created_at desc limit 1;
  else
    select p.id into v_existing from public.plantations p where p.client_id=v_client.id and p.parcelle_id=v_parcelle.id
      and ((v_lot_id is not null and p.lot_id=v_lot_id) or (v_lot_id is null and p.lot_id is null))
      order by p.created_at desc limit 1;
  end if;

  if v_existing is null then
    insert into public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,nombre_plants,densite_plants,
      district_id,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
      localisation_gps_lat,localisation_gps_lng,latitude,longitude,date_plantation,date_activation,statut,statut_global,
      type_culture,notes,created_by,updated_by,lot_id,souscription_id
    ) values (
      v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,case when v_active then v_surface else 0 end,
      (v_surface*v_density)::integer,v_density,v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,
      v_parcelle.sous_prefecture_id,v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_date,case when v_active then v_date else null end,case when v_active then 'actif' else 'en_attente_pi' end,
      case when v_active then 'actif' else 'en_attente_pi' end,coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      case when new.souscription_id is not null then 'Créée après validation technique de la souscription '||new.souscription_id::text
        else 'Créée automatiquement après validation technique de la mise en terre.' end,
      v_actor,v_actor,v_lot_id,new.souscription_id
    ) returning id into v_existing;
  else
    update public.plantations set date_plantation=coalesce(date_plantation,v_date),
      date_activation=case when v_active then coalesce(date_activation,v_date) else null end,
      superficie_ha=case when new.souscription_id is not null then v_surface else superficie_ha end,
      superficie_activee=case when v_active then v_surface else 0 end,
      nombre_plants=(v_surface*v_density)::integer,densite_plants=v_density,
      lot_id=coalesce(lot_id,v_lot_id),souscription_id=coalesce(souscription_id,new.souscription_id),
      statut=case when v_active then 'actif' else 'en_attente_pi' end,
      statut_global=case when v_active then 'actif' else 'en_attente_pi' end,updated_at=now()
      where id=v_existing;
  end if;

  update public.clients set parcelle_id=coalesce(parcelle_id,v_parcelle.id),
    nombre_plantations=(select count(*) from public.plantations where client_id=v_client.id and statut not in ('archive','supprime')),
    phase_actuelle='plantation',updated_at=now() where id=v_client.id;
  if new.souscription_id is not null then
    update public.client_souscriptions set parcelle_id=coalesce(parcelle_id,v_parcelle.id),
      statut_technique='mise_en_terre_realisee',statut=case when v_active then 'active' else 'en_attente_paiement' end,updated_at=now()
      where id=new.souscription_id;
  elsif v_client.type_client='beneficiaire_particulier' then
    insert into public.beneficiaire_attributions(client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes)
    select v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active','Rattachement automatique de la plantation individuelle à la parcelle.'
    where not exists(select 1 from public.beneficiaire_attributions ba where ba.client_id=v_client.id
      and ba.parcelle_id=v_parcelle.id and ba.plantation_id=v_existing and ba.statut='active');
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.ensure_client_parcel_from_technical()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_client public.clients%rowtype;
  v_sub public.client_souscriptions%rowtype;
  v_parcelle uuid;
  v_formula text;
  v_surface numeric;
  v_is_client_land boolean;
  v_target_surface numeric;
begin
  if new.client_id is null or new.statut<>'realisee' then return new; end if;
  select * into v_client from public.clients where id=new.client_id;
  if not found then return new; end if;

  if new.souscription_id is not null then
    select * into v_sub from public.client_souscriptions where id=new.souscription_id and client_id=new.client_id;
    if not found then raise exception 'La souscription ne correspond pas au client de l’intervention'; end if;
    v_is_client_land:=coalesce(v_sub.necessite_foncier_client,false);
    v_surface:=coalesce(v_sub.superficie_ha,0);
  else
    v_formula:=upper(coalesce(v_client.formule_code,''));
    v_is_client_land:=v_formula like 'PALMTERROIR%' or v_formula like 'TERRAPALM%';
    v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
  end if;

  -- Le mode foncier est déterminé par l'offre de cette souscription, pas par
  -- l'offre historique principale du client.
  if not v_is_client_land then return new; end if;

  v_parcelle:=coalesce(new.parcelle_id,v_sub.parcelle_id,v_client.parcelle_id);
  if v_parcelle is null then
    insert into public.parcelles(
      nom,surface_totale_ha,surface_proprietaire_ha,surface_agricapital_ha,surface_attribuee_ha,surface_disponible_ha,
      district_id,region_id,departement_id,sous_prefecture_id,village,localisation_gps_lat,localisation_gps_lng,
      statut,mode_surface,notes,plantation_partagee_activee,plantation_surface_cible_ha,plantation_type_culture,
      plantation_densite_plants,plantation_date_activation,created_by,updated_by
    ) values (
      coalesce(nullif(v_client.localite,''),v_client.nom_complet,'Parcelle client'),
      v_surface,v_surface,0,0,0,v_client.district_id,v_client.region_id,v_client.departement_id,v_client.sous_prefecture_id,
      v_client.localite,null,null,'a_valider','propriete_client',
      'Parcelle créée automatiquement lors d’une intervention liée à une souscription sur terrain propre.',
      false,v_surface,'Palmier à huile',143,null,v_client.created_by,v_client.updated_by
    ) returning id into v_parcelle;
  end if;

  v_target_surface:=v_surface;
  if new.souscription_id is not null then
    select coalesce(sum(s.superficie_ha),0)+v_surface into v_target_surface
    from public.client_souscriptions s
    where s.client_id=new.client_id and s.parcelle_id=v_parcelle and s.id<>new.souscription_id;
    update public.client_souscriptions set parcelle_id=coalesce(parcelle_id,v_parcelle),updated_at=now()
      where id=new.souscription_id;
  end if;

  update public.parcelles
  set mode_surface='propriete_client',
      plantation_partagee_activee=false,
      plantation_surface_cible_ha=greatest(coalesce(v_target_surface,plantation_surface_cible_ha,0),0),
      plantation_type_culture='Palmier à huile',
      plantation_densite_plants=coalesce(plantation_densite_plants,143),
      updated_at=now()
  where id=v_parcelle;

  update public.clients set parcelle_id=coalesce(parcelle_id,v_parcelle),updated_at=now() where id=v_client.id;
  new.parcelle_id:=v_parcelle;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.handle_paiement_valide()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.statut <> 'valide' or coalesce(old.statut,'')='valide' then return new; end if;

  if coalesce(new.est_paiement_initial,false) then
    update public.clients
    set paiement_initial_paye_at=coalesce(paiement_initial_paye_at,now()),updated_at=now()
    where id=new.client_id;
    perform public.refresh_client_account_activation(new.client_id);

    if new.souscription_id is not null then
      update public.client_souscriptions
      set statut=case when lot_id is not null then 'active' else 'paiement_initial_paye' end,updated_at=now()
      where id=new.souscription_id and client_id=new.client_id and statut='souscrite';
    end if;
  elsif new.type_paiement='MENSUALITE' then
    update public.clients set updated_at=now() where id=new.client_id;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.trg_activate_client_lot_after_initial_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_lot record;
  v_activation jsonb;
  v_owner_id uuid;
  v_subscription_lot uuid;
begin
  if not coalesce(new.est_paiement_initial,false)
     or lower(coalesce(new.statut,'')) not in ('valide','paye','paid','success','successful','completed')
     or (tg_op='UPDATE' and lower(coalesce(old.statut,'')) in ('valide','paye','paid','success','successful','completed')) then
    return new;
  end if;

  if new.souscription_id is not null then
    select s.lot_id into v_subscription_lot
    from public.client_souscriptions s
    where s.id=new.souscription_id and s.client_id=new.client_id;
    if v_subscription_lot is null then return new; end if;
    select l.id,l.client_id,l.parcelle_id,l.surface_ha,l.reference
      into v_lot from public.lots_hectares l
      where l.id=v_subscription_lot and l.client_id=new.client_id and l.statut='attribue';
    if v_lot.id is null then raise exception 'Le lot de cette souscription n’est plus attribué au client'; end if;
    v_activation:=public.activate_client_lot_from_lot(v_lot.id,v_lot.client_id,coalesce(new.date_paiement::date,current_date));
    select p.proprietaire_id into v_owner_id from public.parcelles p where p.id=v_lot.parcelle_id;
    perform public.notification_emit_event('lot_attribue',jsonb_build_object(
      'lot_id',v_lot.id,'client_id',v_lot.client_id,'parcelle_id',v_lot.parcelle_id,
      'proprietaire_id',v_owner_id,'surface',coalesce(v_lot.surface_ha,1),
      'surface_client',coalesce(v_lot.surface_ha,1),'surface_proprietaire',coalesce(v_lot.surface_ha,1),
      'lot_reference',coalesce(v_lot.reference,v_lot.id::text),
      'date_activation',coalesce(new.date_paiement::date,current_date),
      'souscription_id',new.souscription_id
    ));
    update public.client_souscriptions set statut='active',updated_at=now()
      where id=new.souscription_id and statut='souscrite';
    return new;
  end if;

  for v_lot in
    select l.id,l.client_id,l.parcelle_id,l.surface_ha,l.reference
    from public.lots_hectares l
    where l.client_id=new.client_id and l.statut='attribue'
    order by l.created_at
  loop
    v_activation:=public.activate_client_lot_from_lot(v_lot.id,v_lot.client_id,coalesce(new.date_paiement::date,current_date));
    select p.proprietaire_id into v_owner_id from public.parcelles p where p.id=v_lot.parcelle_id;
    perform public.notification_emit_event('lot_attribue',jsonb_build_object(
      'lot_id',v_lot.id,'client_id',v_lot.client_id,'parcelle_id',v_lot.parcelle_id,
      'proprietaire_id',v_owner_id,'surface',coalesce(v_lot.surface_ha,1),
      'surface_client',coalesce(v_lot.surface_ha,1),'surface_proprietaire',coalesce(v_lot.surface_ha,1),
      'lot_reference',coalesce(v_lot.reference,v_lot.id::text),
      'date_activation',coalesce(new.date_paiement::date,current_date)
    ));
  end loop;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.trg_sync_technical_plantation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  p record;
  v_plantation_id uuid;
  target_count integer;
begin
  v_plantation_id:=new.plantation_id;
  if v_plantation_id is null and new.souscription_id is not null
     and new.type_intervention='mise_en_terre' and new.statut='realisee' then
    select id into v_plantation_id from public.plantations where souscription_id=new.souscription_id order by created_at desc limit 1;
  end if;
  if v_plantation_id is null or new.statut<>'realisee' then return new; end if;
  select * into p from public.plantations where id=v_plantation_id;
  if p.id is null then return new; end if;

  if new.type_intervention='mise_en_terre' then
    target_count:=coalesce(new.nombre_plants_realises,round(coalesce(p.superficie_ha,0)*coalesce(new.densite_plants,p.densite_cible,143)));
    update public.plantations
    set date_plantation=coalesce(date_plantation,new.date_intervention),
        date_activation=case when p.statut='actif' then coalesce(date_activation,new.date_intervention) else null end,
        statut_global=case when p.statut='actif' then 'actif' else coalesce(p.statut,'en_attente_pi') end,
        densite_cible=coalesce(new.densite_plants,densite_cible,143),
        densite_plants=coalesce(new.densite_plants,densite_cible,143),
        nombre_plants_prevus=coalesce(new.nombre_plants_prevus,nombre_plants_prevus,round(superficie_ha*coalesce(new.densite_plants,densite_cible,143))),
        nombre_plants_mis_en_terre=target_count,
        nombre_plants=target_count,
        surface_reellement_plantee=coalesce(surface_reellement_plantee,superficie_ha),
        taux_reussite=coalesce(taux_reussite,100),updated_at=now()
    where id=v_plantation_id;
  elsif new.type_intervention='remplacement' then
    update public.plantations set nombre_plants_remplaces=coalesce(nombre_plants_remplaces,0)+coalesce(new.nombre_plants_remplaces,0),updated_at=now()
      where id=v_plantation_id;
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.validate_client_souscription_foncier()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_lot public.lots_hectares%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_lot_available boolean;
  v_lot_reserved_for_subscription boolean;
begin
  if new.necessite_foncier_client then
    if new.lot_id is not null then raise exception 'Une offre sur terrain propre ne peut pas réserver un lot partenaire.'; end if;
    return new;
  end if;
  if new.lot_id is null then raise exception 'Une offre partenaire doit être liée à un lot disponible.'; end if;
  select * into v_lot from public.lots_hectares where id=new.lot_id;
  if v_lot.id is null or v_lot.parcelle_id is null then raise exception 'Lot partenaire introuvable ou sans parcelle.'; end if;
  v_lot_available:=v_lot.client_id is null and v_lot.souscription_id is null and lower(coalesce(v_lot.statut,'')) in ('disponible','libre');
  v_lot_reserved_for_subscription:=v_lot.client_id=new.client_id and v_lot.souscription_id=new.id and v_lot.statut='attribue';
  if not v_lot_available and not v_lot_reserved_for_subscription then
    raise exception 'Le lot n’est plus disponible ou est réservé à une autre souscription.';
  end if;
  select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id;
  if v_parcelle.id is null or v_parcelle.proprietaire_id is null then raise exception 'Le propriétaire partenaire doit être enregistré.'; end if;
  if not exists (
    select 1 from public.conventions_foncieres cf
    where cf.id=v_lot.convention_id and cf.parcelle_id=v_lot.parcelle_id and cf.statut='active'
  ) then raise exception 'Le lot doit dépendre d’une convention foncière active.'; end if;
  if new.parcelle_id is distinct from v_lot.parcelle_id then raise exception 'La parcelle de la souscription ne correspond pas au lot réservé.'; end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.validate_formula_technical_intervention()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_formula text;
  v_plantation_date date;
  v_client_id uuid;
  v_client_parcelle uuid;
  v_sub public.client_souscriptions%rowtype;
begin
  if new.plantation_id is not null then
    select p.client_id,p.parcelle_id,p.date_plantation,coalesce(s.formule_code,c.formule_code)
      into v_client_id,new.parcelle_id,v_plantation_date,v_formula
    from public.plantations p
    join public.clients c on c.id=p.client_id
    left join public.client_souscriptions s on s.id=p.souscription_id
    where p.id=new.plantation_id;
    if v_client_id is null then raise exception 'Plantation introuvable pour l’intervention'; end if;
    if new.client_id is null then new.client_id:=v_client_id; end if;
    if new.client_id is distinct from v_client_id then raise exception 'Le Client de l’intervention ne correspond pas à la plantation sélectionnée'; end if;
    if new.souscription_id is null then
      select p.souscription_id into new.souscription_id from public.plantations p where p.id=new.plantation_id;
    end if;
  else
    v_client_id:=new.client_id;
    if new.souscription_id is not null then
      select * into v_sub from public.client_souscriptions where id=new.souscription_id;
      if not found then raise exception 'Souscription introuvable pour l’intervention'; end if;
      if v_client_id is null then v_client_id:=v_sub.client_id; new.client_id:=v_client_id; end if;
      if v_client_id is distinct from v_sub.client_id then raise exception 'La souscription ne correspond pas au client de l’intervention'; end if;
      v_formula:=v_sub.formule_code;
      v_client_parcelle:=v_sub.parcelle_id;
      if new.parcelle_id is null and v_client_parcelle is not null then new.parcelle_id:=v_client_parcelle;
      elsif new.parcelle_id is not null and v_client_parcelle is not null and new.parcelle_id is distinct from v_client_parcelle then
        raise exception 'La parcelle de l’intervention ne correspond pas à la souscription sélectionnée';
      end if;
      select p.date_plantation into v_plantation_date from public.plantations p
        where p.souscription_id=new.souscription_id order by p.date_plantation desc nulls last limit 1;
    elsif v_client_id is not null then
      select c.formule_code,c.parcelle_id into v_formula,v_client_parcelle from public.clients c where c.id=v_client_id;
      if new.parcelle_id is null and v_client_parcelle is not null then new.parcelle_id:=v_client_parcelle;
      elsif new.parcelle_id is not null and v_client_parcelle is not null and new.parcelle_id is distinct from v_client_parcelle then
        raise exception 'La parcelle de l’intervention ne correspond pas au dossier Client';
      end if;
      select p.date_plantation into v_plantation_date from public.plantations p
        where p.client_id=v_client_id and p.parcelle_id=new.parcelle_id
        order by p.date_plantation desc nulls last limit 1;
    end if;
  end if;

  if new.type_intervention='mise_en_terre' and new.statut='realisee'
     and (new.client_id is null or new.parcelle_id is null) then
    raise exception 'La mise en terre réalisée doit être rattachée à un Client et à une parcelle';
  end if;

  if coalesce(v_formula,'') like 'PALMTERROIR%' and v_plantation_date is not null
     and new.date_intervention::date>v_plantation_date
     and new.type_intervention not in ('suivi_mensuel','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir après la mise en terre : %',new.type_intervention;
  elsif coalesce(v_formula,'') like 'PALMTERROIR%'
     and (v_plantation_date is null or new.date_intervention::date<v_plantation_date)
     and new.type_intervention not in ('validation_parcelle','piquetage','trouaison','mise_en_terre','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir avant la mise en terre : %',new.type_intervention;
  end if;
  return new;
end;
$function$;


-- MIGRATION 20261014155144 | link_planned_interventions_to_subscription_parcel
create or replace function public.ensure_client_parcel_from_technical()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
declare
  v_client public.clients%rowtype;
  v_sub public.client_souscriptions%rowtype;
  v_parcelle uuid;
  v_formula text;
  v_surface numeric;
  v_is_client_land boolean;
  v_target_surface numeric;
begin
  if new.client_id is null then return new; end if;
  select * into v_client from public.clients where id=new.client_id;
  if not found then return new; end if;

  if new.souscription_id is not null then
    select * into v_sub from public.client_souscriptions where id=new.souscription_id and client_id=new.client_id;
    if not found then raise exception 'La souscription ne correspond pas au client de l’intervention'; end if;
    v_is_client_land:=coalesce(v_sub.necessite_foncier_client,false);
    v_surface:=coalesce(v_sub.superficie_ha,0);
    if v_sub.parcelle_id is not null and new.parcelle_id is not null and v_sub.parcelle_id is distinct from new.parcelle_id then
      raise exception 'La parcelle de l’intervention ne correspond pas à la souscription';
    end if;
    v_parcelle:=coalesce(new.parcelle_id,v_sub.parcelle_id);
    if v_parcelle is not null then
      update public.client_souscriptions set parcelle_id=coalesce(parcelle_id,v_parcelle),updated_at=now()
        where id=new.souscription_id;
      new.parcelle_id:=v_parcelle;
    end if;
    -- Même une intervention planifiée doit conserver son lien à la bonne parcelle.
    if new.statut<>'realisee' then return new; end if;
  else
    if new.statut<>'realisee' then return new; end if;
    v_formula:=upper(coalesce(v_client.formule_code,''));
    v_is_client_land:=v_formula like 'PALMTERROIR%' or v_formula like 'TERRAPALM%';
    v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
  end if;

  if not v_is_client_land then return new; end if;
  v_parcelle:=coalesce(new.parcelle_id,v_sub.parcelle_id,v_client.parcelle_id);
  if v_parcelle is null then
    insert into public.parcelles(
      nom,surface_totale_ha,surface_proprietaire_ha,surface_agricapital_ha,surface_attribuee_ha,surface_disponible_ha,
      district_id,region_id,departement_id,sous_prefecture_id,village,localisation_gps_lat,localisation_gps_lng,
      statut,mode_surface,notes,plantation_partagee_activee,plantation_surface_cible_ha,plantation_type_culture,
      plantation_densite_plants,plantation_date_activation,created_by,updated_by,proprietaire_id
    ) values (
      coalesce(nullif(v_client.localite,''),v_client.nom_complet,'Parcelle client'),
      v_surface,v_surface,0,0,0,v_client.district_id,v_client.region_id,v_client.departement_id,v_client.sous_prefecture_id,
      v_client.localite,null,null,'a_valider','propriete_client',
      'Parcelle créée automatiquement lors d’une intervention liée à une souscription sur terrain propre.',
      false,v_surface,'Palmier à huile',143,null,v_client.created_by,v_client.updated_by,v_client.proprietaire_id
    ) returning id into v_parcelle;
  end if;

  v_target_surface:=v_surface;
  if new.souscription_id is not null then
    select coalesce(sum(s.superficie_ha),0)+v_surface into v_target_surface
    from public.client_souscriptions s
    where s.client_id=new.client_id and s.parcelle_id=v_parcelle and s.id<>new.souscription_id;
    update public.client_souscriptions set parcelle_id=coalesce(parcelle_id,v_parcelle),updated_at=now()
      where id=new.souscription_id;
  end if;

  update public.parcelles
  set mode_surface='propriete_client',
      plantation_partagee_activee=false,
      plantation_surface_cible_ha=greatest(coalesce(v_target_surface,plantation_surface_cible_ha,0),0),
      plantation_type_culture='Palmier à huile',
      plantation_densite_plants=coalesce(plantation_densite_plants,143),
      updated_at=now()
  where id=v_parcelle;

  update public.clients set parcelle_id=coalesce(parcelle_id,v_parcelle),updated_at=now() where id=v_client.id;
  new.parcelle_id:=v_parcelle;
  return new;
end;
$function$;

create or replace function public.validate_formula_technical_intervention()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
declare
  v_formula text;
  v_plantation_date date;
  v_client_id uuid;
  v_client_parcelle uuid;
  v_sub public.client_souscriptions%rowtype;
  v_plantation_subscription uuid;
begin
  if new.plantation_id is not null then
    select p.client_id,p.parcelle_id,p.date_plantation,coalesce(s.formule_code,c.formule_code),p.souscription_id
      into v_client_id,new.parcelle_id,v_plantation_date,v_formula,v_plantation_subscription
    from public.plantations p
    join public.clients c on c.id=p.client_id
    left join public.client_souscriptions s on s.id=p.souscription_id
    where p.id=new.plantation_id;
    if v_client_id is null then raise exception 'Plantation introuvable pour l’intervention'; end if;
    if new.client_id is null then new.client_id:=v_client_id; end if;
    if new.client_id is distinct from v_client_id then raise exception 'Le Client de l’intervention ne correspond pas à la plantation sélectionnée'; end if;
    if new.souscription_id is null then new.souscription_id:=v_plantation_subscription; end if;
  else
    v_client_id:=new.client_id;
    if new.souscription_id is not null then
      select * into v_sub from public.client_souscriptions where id=new.souscription_id;
      if not found then raise exception 'Souscription introuvable pour l’intervention'; end if;
      if v_client_id is null then v_client_id:=v_sub.client_id; new.client_id:=v_client_id; end if;
      if v_client_id is distinct from v_sub.client_id then raise exception 'La souscription ne correspond pas au client de l’intervention'; end if;
      v_formula:=v_sub.formule_code;
      v_client_parcelle:=v_sub.parcelle_id;
      if new.parcelle_id is null and v_client_parcelle is not null then new.parcelle_id:=v_client_parcelle;
      elsif new.parcelle_id is not null and v_client_parcelle is not null and new.parcelle_id is distinct from v_client_parcelle then
        raise exception 'La parcelle de l’intervention ne correspond pas à la souscription sélectionnée';
      end if;
      select p.date_plantation into v_plantation_date from public.plantations p
        where p.souscription_id=new.souscription_id order by p.date_plantation desc nulls last limit 1;
    elsif v_client_id is not null then
      select c.formule_code,c.parcelle_id into v_formula,v_client_parcelle from public.clients c where c.id=v_client_id;
      if new.parcelle_id is null and v_client_parcelle is not null then new.parcelle_id:=v_client_parcelle;
      elsif new.parcelle_id is not null and v_client_parcelle is not null and new.parcelle_id is distinct from v_client_parcelle then
        raise exception 'La parcelle de l’intervention ne correspond pas au dossier Client';
      end if;
      select p.date_plantation into v_plantation_date from public.plantations p
        where p.client_id=v_client_id and p.parcelle_id=new.parcelle_id
        order by p.date_plantation desc nulls last limit 1;
    end if;
  end if;

  if new.type_intervention='mise_en_terre' and new.statut='realisee'
     and (new.client_id is null or new.parcelle_id is null) then
    raise exception 'La mise en terre réalisée doit être rattachée à un Client et à une parcelle';
  end if;
  if coalesce(v_formula,'') like 'PALMTERROIR%' and v_plantation_date is not null
     and new.date_intervention::date>v_plantation_date
     and new.type_intervention not in ('suivi_mensuel','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir après la mise en terre : %',new.type_intervention;
  elsif coalesce(v_formula,'') like 'PALMTERROIR%'
     and (v_plantation_date is null or new.date_intervention::date<v_plantation_date)
     and new.type_intervention not in ('validation_parcelle','piquetage','trouaison','mise_en_terre','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir avant la mise en terre : %',new.type_intervention;
  end if;
  return new;
end;
$function$;


-- MIGRATION 20261014155252 | validate_client_owned_parcel_for_subscription
CREATE OR REPLACE FUNCTION public.create_client_souscription(p_client_id uuid, p_offre_id uuid, p_formule_code text, p_superficie_ha numeric, p_mode_paiement text DEFAULT 'echeancier'::text, p_parcelle_id uuid DEFAULT NULL::uuid, p_lot_id uuid DEFAULT NULL::uuid, p_notes text DEFAULT NULL::text)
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
  v_cash_base numeric := 0;
  v_total_base numeric := 0;
  v_monthly_base numeric := 0;
  v_pi_effective numeric := 0;
  v_total_effective numeric := 0;
  v_monthly_effective numeric := 0;
  v_ratio numeric := 1;
  v_first_monthly numeric := 0;
  v_duration integer := 0;
  v_surface numeric := greatest(coalesce(p_superficie_ha,0),0);
  v_mode text := lower(coalesce(p_mode_paiement,'echeancier'));
  v_total_pi numeric := 0;
  v_total_contract numeric := 0;
  v_promo_amount numeric := 0;
  v_subscription_id uuid;
  v_payment_id uuid;
  v_land_required boolean;
begin
  if v_user is null or not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital' using errcode='42501';
  end if;
  if v_surface <= 0 then raise exception 'La superficie doit être supérieure à zéro'; end if;
  if v_mode not in ('echeancier','comptant') then raise exception 'Mode de paiement invalide'; end if;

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
    if p_lot_id is null then raise exception 'Cette offre nécessite de sélectionner un lot disponible sur une parcelle partenaire.'; end if;
    select * into v_lot from public.lots_hectares where id=p_lot_id for update;
    if v_lot.id is null then raise exception 'Lot introuvable'; end if;
    if v_lot.client_id is not null or lower(coalesce(v_lot.statut,'')) not in ('disponible','libre') or v_lot.souscription_id is not null then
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
  end if;

  v_pi_base := greatest(0,coalesce(nullif(v_formula->>'montant_pi_par_ha','')::numeric,v_offer.montant_pi_par_ha,0));
  v_cash_base := greatest(0,coalesce(nullif(v_formula->>'montant_cash_par_ha','')::numeric,v_offer.montant_cash_par_ha,0));
  v_total_base := greatest(0,coalesce(nullif(v_formula->>'montant_total_par_ha','')::numeric,v_offer.montant_total_par_ha,0));
  v_monthly_base := greatest(0,coalesce(nullif(v_formula->>'mensualite_par_ha','')::numeric,v_offer.mensualite_par_ha,0));
  v_duration := greatest(0,coalesce(nullif(v_formula->>'duree_paiement_mois','')::integer,v_offer.duree_paiement_mois,0));
  if jsonb_typeof(v_formula->'tranches_paiement')='array' then
    v_tranches := v_formula->'tranches_paiement';
  else
    v_tranches := coalesce(v_offer.tranches_paiement,'[]'::jsonb);
  end if;

  if v_mode='comptant' then
    v_total_base := case when v_cash_base>0 then v_cash_base else v_total_base end;
    v_pi_base := v_total_base;
    v_monthly_base := 0;
  end if;

  select p.* into v_promo
  from public.promotions p
  where p.active=true and p.date_debut<=now() and p.date_fin>=now()
    and (coalesce(p.applique_toutes_offres,false)
      or exists (
        select 1 from jsonb_array_elements_text(coalesce(p.offre_ids,'[]'::jsonb)) x(value)
        where x.value in (v_offer.id::text,v_offer.code)
      ))
  order by coalesce(p.pourcentage_reduction,0) desc,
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
  if v_mode='comptant' then
    if v_promo_target='cout_global' then v_total_effective := greatest(v_total_base*(1-v_pct/100)-v_fixed,0); end if;
    v_pi_effective := v_total_effective;
  elsif v_promo_id is not null and v_promo_target='cout_global' then
    v_total_effective := greatest(v_total_base*(1-v_pct/100)-v_fixed,0);
    v_pi_effective := least(v_pi_base,v_total_effective);
  elsif v_promo_id is not null then
    v_pi_effective := greatest(v_pi_base*(1-v_pct/100)-v_fixed,0);
    v_total_effective := greatest(v_total_base-(v_pi_base-v_pi_effective),0);
  end if;

  if v_mode='echeancier' and v_total_base>v_pi_base then
    v_ratio := greatest(v_total_effective-least(v_pi_effective,v_total_effective),0)/greatest(v_total_base-v_pi_base,0);
  end if;
  if v_mode='comptant' then
    v_schedule := '[]'::jsonb;
  else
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
  end if;

  v_total_pi := round(v_pi_effective*v_surface,2);
  v_total_contract := round(v_total_effective*v_surface,2);
  v_promo_amount := greatest(0,round((v_total_base-v_total_effective)*v_surface,2));

  insert into public.client_souscriptions(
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
    'souscrite','en_attente_intervention',nullif(trim(coalesce(p_notes,'')),''),v_user,
    jsonb_build_object('promotion_nom',v_promo_name,'promotion_cible',v_promo_target,'reduction_pct',v_pct,
      'montant_total_base',v_total_base*v_surface,'montant_pi_base',v_pi_base*v_surface)
  ) returning id into v_subscription_id;

  if p_lot_id is not null then
    update public.lots_hectares set client_id=v_client.id,statut='attribue',
      date_attribution=coalesce(date_attribution,current_date),souscription_id=v_subscription_id,updated_at=now()
    where id=p_lot_id;
    update public.acquisition_lots set souscription_id=v_subscription_id
    where client_id=v_client.id and lot_id=p_lot_id;
  end if;

  if v_total_pi>0 then
    insert into public.paiements(
      client_id,souscription_id,type_paiement,montant,montant_paye,montant_theorique,
      statut,mode_paiement,parcours,est_paiement_initial,phase,date_echeance,metadata,created_by
    ) values (
      v_client.id,v_subscription_id,'PI',v_total_pi,0,v_total_pi,'en_attente',
      v_mode,coalesce(v_offer.famille_offre,v_offer.code),true,'paiement_initial',current_date,
      jsonb_build_object('source','souscription_supplementaire','souscription_id',v_subscription_id,
        'offre_id',v_offer.id,'offre_code',v_offer.code,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
        'superficie_ha',v_surface,'montant_total_contrat',v_total_contract),v_user
    ) returning id into v_payment_id;
  end if;

  return jsonb_build_object(
    'souscription_id',v_subscription_id,'paiement_initial_id',v_payment_id,
    'client_id',v_client.id,'offre_id',v_offer.id,'formule_code',coalesce(v_formula->>'code',v_offer.formule_code,v_offer.code),
    'superficie_ha',v_surface,'montant_pi_total',v_total_pi,'montant_total_contrat',v_total_contract,
    'mensualite_montant',v_first_monthly*v_surface,'mode_paiement',v_mode,
    'parcelle_id',p_parcelle_id,'lot_id',p_lot_id,'statut_technique','en_attente_intervention'
  );
end;
$function$


-- MIGRATION 20261014155448 | activate_own_land_subscription_after_pi
CREATE OR REPLACE FUNCTION public.handle_paiement_valide()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.statut <> 'valide' or coalesce(old.statut,'')='valide' then return new; end if;

  if coalesce(new.est_paiement_initial,false) then
    update public.clients
    set paiement_initial_paye_at=coalesce(paiement_initial_paye_at,now()),updated_at=now()
    where id=new.client_id;
    perform public.refresh_client_account_activation(new.client_id);

    if new.souscription_id is not null then
      update public.client_souscriptions
      set statut=case when lot_id is not null or statut_technique='mise_en_terre_realisee' then 'active' else 'paiement_initial_paye' end,
          updated_at=now()
      where id=new.souscription_id and client_id=new.client_id and statut<>'active';
    end if;
  elsif new.type_paiement='MENSUALITE' then
    update public.clients set updated_at=now() where id=new.client_id;
  end if;
  return new;
end;
$function$


-- MIGRATION 20261014155954 | activate_subscription_plantation_after_payment
CREATE OR REPLACE FUNCTION public.handle_paiement_valide()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.statut <> 'valide' or coalesce(old.statut,'')='valide' then return new; end if;

  if coalesce(new.est_paiement_initial,false) then
    update public.clients
    set paiement_initial_paye_at=coalesce(paiement_initial_paye_at,now()),updated_at=now()
    where id=new.client_id;
    perform public.refresh_client_account_activation(new.client_id);

    if new.souscription_id is not null then
      update public.client_souscriptions
      set statut=case when lot_id is not null or statut_technique='mise_en_terre_realisee' then 'active' else 'paiement_initial_paye' end,
          updated_at=now()
      where id=new.souscription_id and client_id=new.client_id and statut<>'active';

      update public.plantations p
      set statut='actif',statut_global='actif',
          superficie_activee=coalesce(p.superficie_ha,0),
          date_activation=coalesce(p.date_activation,coalesce(new.date_paiement::date,current_date)),
          updated_at=now()
      where p.souscription_id=new.souscription_id
        and exists(select 1 from public.client_souscriptions s
          where s.id=new.souscription_id and s.statut_technique='mise_en_terre_realisee');
    end if;
  elsif new.type_paiement='MENSUALITE' then
    update public.clients set updated_at=now() where id=new.client_id;
  end if;
  return new;
end;
$function$


-- MIGRATION 20261014160108 | validate_intervention_plantation_subscription_match
CREATE OR REPLACE FUNCTION public.validate_formula_technical_intervention()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_formula text;
  v_plantation_date date;
  v_client_id uuid;
  v_client_parcelle uuid;
  v_sub public.client_souscriptions%rowtype;
  v_plantation_subscription uuid;
begin
  if new.plantation_id is not null then
    select p.client_id,p.parcelle_id,p.date_plantation,coalesce(s.formule_code,c.formule_code),p.souscription_id
      into v_client_id,new.parcelle_id,v_plantation_date,v_formula,v_plantation_subscription
    from public.plantations p
    join public.clients c on c.id=p.client_id
    left join public.client_souscriptions s on s.id=p.souscription_id
    where p.id=new.plantation_id;
    if v_client_id is null then raise exception 'Plantation introuvable pour l’intervention'; end if;
    if new.client_id is null then new.client_id:=v_client_id; end if;
    if new.client_id is distinct from v_client_id then raise exception 'Le Client de l’intervention ne correspond pas à la plantation sélectionnée'; end if;
    if new.souscription_id is not null and new.souscription_id is distinct from v_plantation_subscription then
      raise exception 'La souscription ne correspond pas à la plantation sélectionnée';
    end if;
    if new.souscription_id is null then new.souscription_id:=v_plantation_subscription; end if;
  else
    v_client_id:=new.client_id;
    if new.souscription_id is not null then
      select * into v_sub from public.client_souscriptions where id=new.souscription_id;
      if not found then raise exception 'Souscription introuvable pour l’intervention'; end if;
      if v_client_id is null then v_client_id:=v_sub.client_id; new.client_id:=v_client_id; end if;
      if v_client_id is distinct from v_sub.client_id then raise exception 'La souscription ne correspond pas au client de l’intervention'; end if;
      v_formula:=v_sub.formule_code;
      v_client_parcelle:=v_sub.parcelle_id;
      if new.parcelle_id is null and v_client_parcelle is not null then new.parcelle_id:=v_client_parcelle;
      elsif new.parcelle_id is not null and v_client_parcelle is not null and new.parcelle_id is distinct from v_client_parcelle then
        raise exception 'La parcelle de l’intervention ne correspond pas à la souscription sélectionnée';
      end if;
      select p.date_plantation into v_plantation_date from public.plantations p
        where p.souscription_id=new.souscription_id order by p.date_plantation desc nulls last limit 1;
    elsif v_client_id is not null then
      select c.formule_code,c.parcelle_id into v_formula,v_client_parcelle from public.clients c where c.id=v_client_id;
      if new.parcelle_id is null and v_client_parcelle is not null then new.parcelle_id:=v_client_parcelle;
      elsif new.parcelle_id is not null and v_client_parcelle is not null and new.parcelle_id is distinct from v_client_parcelle then
        raise exception 'La parcelle de l’intervention ne correspond pas au dossier Client';
      end if;
      select p.date_plantation into v_plantation_date from public.plantations p
        where p.client_id=v_client_id and p.parcelle_id=new.parcelle_id
        order by p.date_plantation desc nulls last limit 1;
    end if;
  end if;

  if new.type_intervention='mise_en_terre' and new.statut='realisee'
     and (new.client_id is null or new.parcelle_id is null) then
    raise exception 'La mise en terre réalisée doit être rattachée à un Client et à une parcelle';
  end if;
  if coalesce(v_formula,'') like 'PALMTERROIR%' and v_plantation_date is not null
     and new.date_intervention::date>v_plantation_date
     and new.type_intervention not in ('suivi_mensuel','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir après la mise en terre : %',new.type_intervention;
  elsif coalesce(v_formula,'') like 'PALMTERROIR%'
     and (v_plantation_date is null or new.date_intervention::date<v_plantation_date)
     and new.type_intervention not in ('validation_parcelle','piquetage','trouaison','mise_en_terre','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir avant la mise en terre : %',new.type_intervention;
  end if;
  return new;
end;
$function$


-- MIGRATION 20261014160745 | scope_legacy_payment_state_to_base_contract
CREATE OR REPLACE FUNCTION public.portal_current_payment_state(_client_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  c public.clients%rowtype;
  active_ha numeric:=0;
  pi_official numeric:=0;
  pi_paid numeric:=0;
  pi_balance numeric:=0;
  monthly_amount numeric:=0;
  daily_rate numeric:=0;
  monthly_start date;
  elapsed_days integer:=0;
  paid_days integer:=0;
  arrears_days integer:=0;
  arrears_amount numeric:=0;
  current_monthly_due numeric:=0;
  custom jsonb;
  monthly jsonb;
begin
  -- Trusted server-side portal requests use the service role after verifying
  -- the client's hashed portal session. Normal JWT users must still pass ownership checks.
  if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or not private.can_access_client(auth.uid(), _client_id)) then
    raise exception 'Accès refusé' using errcode='42501';
  end if;
  select * into c from public.clients where id=_client_id;
  if not found then raise exception 'Client introuvable'; end if;

  select coalesce(sum(greatest(coalesce(p.superficie_activee,0),0)),0)
    into active_ha from public.plantations p where p.client_id=_client_id and p.souscription_id is null;
  pi_official := greatest(coalesce(public.get_client_effective_pi(_client_id),0),0);
  select coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0)
    into pi_paid from public.paiements p
    where p.client_id=_client_id and p.souscription_id is null and p.statut='valide' and coalesce(p.est_paiement_initial,false)=true;
  pi_balance := greatest(0,pi_official-pi_paid);
  custom := coalesce(c.paiement_personnalise,'{}'::jsonb);
  monthly := coalesce(custom->'mensualite','{}'::jsonb);

  if coalesce((monthly->>'active')::boolean,false) and coalesce((monthly->>'montant')::numeric,0)>0 then
    monthly_amount := greatest(0,(monthly->>'montant')::numeric);
    monthly_start := coalesce(nullif(monthly->>'date_debut','')::date,
      case when coalesce((monthly->>'decalage_mois')::integer,0)>0
        then (coalesce(c.contrat_debut_at,current_date)+(coalesce((monthly->>'decalage_mois')::integer,0)||' months')::interval)::date
        else c.contrat_debut_at end);
  elsif c.offre_id is not null then
    select greatest(0,coalesce(o.mensualite_par_ha,0)*greatest(active_ha,coalesce(c.total_hectares,0)))
      into monthly_amount from public.offres o where o.id=c.offre_id;
    monthly_start := c.contrat_debut_at;
  end if;

  if monthly_start is not null and current_date>=monthly_start and monthly_amount>0 then
    elapsed_days := greatest(0,current_date-monthly_start);
    paid_days := greatest(0,coalesce(c.jours_payes,0));
    daily_rate := monthly_amount/30;
    arrears_days := greatest(0,elapsed_days-paid_days);
    arrears_amount := round(arrears_days*daily_rate,2);
    current_monthly_due := case when arrears_amount>0 then arrears_amount else monthly_amount end;
  else current_monthly_due := 0;
  end if;

  return jsonb_build_object(
    'paiement_initial',jsonb_build_object('montant_officiel',round(pi_official,2),'deja_paye',round(pi_paid,2),'solde',round(pi_balance,2),'disponible',pi_balance>0),
    'mensualite',jsonb_build_object('montant',round(monthly_amount,2),'montant_a_payer',round(current_monthly_due,2),'disponible',current_monthly_due>0,'jours_retard',arrears_days,'montant_arriere',round(arrears_amount,2),'hectares_actifs',round(active_ha,4)),
    'total_paye',round(pi_paid+coalesce((select sum(greatest(coalesce(p.montant_paye,p.montant,0),0)) from public.paiements p where p.client_id=_client_id and p.statut='valide' and p.type_paiement='MENSUALITE'),0),2)
  );
end;
$function$


-- MIGRATION 20261014160821 | add_subscription_specific_payment_state
create or replace function public.subscription_current_payment_state(_souscription_id uuid)
returns jsonb
language plpgsql
security definer
set search_path=public
as $function$
declare
  s public.client_souscriptions%rowtype;
  v_pi_paid numeric:=0;
  v_pi_balance numeric:=0;
  v_monthly_paid numeric:=0;
  v_monthly_due numeric:=0;
  v_monthly_amount numeric:=0;
  v_rate numeric:=0;
  v_month_start date;
  v_months_due integer:=0;
  v_month integer;
  v_area numeric:=0;
  v_total_paid numeric:=0;
begin
  select * into s from public.client_souscriptions where id=_souscription_id;
  if not found then raise exception 'Souscription introuvable'; end if;
  if auth.role() is distinct from 'service_role'
     and (auth.uid() is null or (not public.is_staff(auth.uid()) and not private.can_access_client(auth.uid(),s.client_id))) then
    raise exception 'Accès refusé' using errcode='42501';
  end if;

  v_area:=greatest(0,coalesce(s.superficie_ha,0));
  select coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0)
    into v_pi_paid from public.paiements p
    where p.souscription_id=s.id and p.statut='valide' and coalesce(p.est_paiement_initial,false)=true;
  v_pi_balance:=greatest(0,coalesce(s.montant_pi_total,0)-v_pi_paid);

  select coalesce(sum(greatest(coalesce(p.montant_paye,p.montant,0),0)),0)
    into v_monthly_paid from public.paiements p
    where p.souscription_id=s.id and p.statut='valide' and p.type_paiement='MENSUALITE';

  select min(p.created_at::date) into v_month_start
    from public.paiements p
    where p.souscription_id=s.id and p.statut='valide' and coalesce(p.est_paiement_initial,false)=true;
  v_month_start:=coalesce(v_month_start,s.created_at::date);

  if s.mode_paiement<>'comptant' and v_area>0 and coalesce(s.duree_paiement_mois,0)>0 and v_pi_balance<=0 then
    v_months_due:=greatest(0,
      (extract(year from age(current_date,v_month_start))*12 + extract(month from age(current_date,v_month_start)))::integer
    );
    for v_month in 1..v_months_due loop
      v_rate:=0;
      if jsonb_typeof(s.echeancier)='array' then
        select coalesce(
          nullif(tranche.value->>'mensualite_par_ha_effective','')::numeric,
          nullif(tranche.value->>'mensualite_par_ha','')::numeric,
          0
        ) into v_rate
        from jsonb_array_elements(s.echeancier) as tranche(value)
        where coalesce(nullif(tranche.value->>'mois_debut','')::integer,1)<=v_month
          and coalesce(nullif(tranche.value->>'mois_fin','')::integer,s.duree_paiement_mois)>=v_month
        order by coalesce(nullif(tranche.value->>'mois_debut','')::integer,1)
        limit 1;
      end if;
      if coalesce(v_rate,0)<=0 and coalesce(s.mensualite_montant,0)>0 then
        v_rate:=s.mensualite_montant/v_area;
      end if;
      v_monthly_due:=v_monthly_due+greatest(0,coalesce(v_rate,0))*v_area;
    end loop;

    v_month:=greatest(1,v_months_due+1);
    v_rate:=0;
    if jsonb_typeof(s.echeancier)='array' then
      select coalesce(
        nullif(tranche.value->>'mensualite_par_ha_effective','')::numeric,
        nullif(tranche.value->>'mensualite_par_ha','')::numeric,
        0
      ) into v_rate
      from jsonb_array_elements(s.echeancier) as tranche(value)
      where coalesce(nullif(tranche.value->>'mois_debut','')::integer,1)<=v_month
        and coalesce(nullif(tranche.value->>'mois_fin','')::integer,s.duree_paiement_mois)>=v_month
      order by coalesce(nullif(tranche.value->>'mois_debut','')::integer,1)
      limit 1;
    end if;
    if coalesce(v_rate,0)<=0 and coalesce(s.mensualite_montant,0)>0 then
      v_rate:=s.mensualite_montant/v_area;
    end if;
    v_monthly_amount:=greatest(0,coalesce(v_rate,0))*v_area;
  end if;

  v_total_paid:=v_pi_paid+v_monthly_paid;
  return jsonb_build_object(
    'souscription_id',s.id,
    'montant_total_contrat',round(coalesce(s.montant_total_contrat,0),2),
    'paiement_initial',jsonb_build_object(
      'montant_officiel',round(coalesce(s.montant_pi_total,0),2),
      'deja_paye',round(v_pi_paid,2),
      'solde',round(v_pi_balance,2),
      'disponible',v_pi_balance>0
    ),
    'mensualite',jsonb_build_object(
      'montant',round(v_monthly_amount,2),
      'montant_a_payer',round(greatest(0,v_monthly_due-v_monthly_paid),2),
      'disponible',greatest(0,v_monthly_due-v_monthly_paid)>0,
      'mensualites_arrivees',v_months_due,
      'mensualites_payees_montant',round(v_monthly_paid,2),
      'hectares_actifs',round(v_area,4)
    ),
    'total_paye',round(v_total_paid,2),
    'reste_contrat',round(greatest(0,coalesce(s.montant_total_contrat,0)-v_total_paid),2)
  );
end;
$function$;

revoke all on function public.subscription_current_payment_state(uuid) from public;
grant execute on function public.subscription_current_payment_state(uuid) to authenticated, service_role;


-- MIGRATION 20261014175541 | fix_client_subscription_staff_policy
drop policy if exists client_souscriptions_staff_select on public.client_souscriptions;
create policy client_souscriptions_staff_select
on public.client_souscriptions
for select
to authenticated
using (private.is_staff((select auth.uid())));

-- MIGRATION 20261014175611 | secure_public_is_staff_execution
create or replace function public.is_staff(_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    ((_user_id = auth.uid()) and private.is_staff(auth.uid()))
    or private.is_admin(auth.uid());
$function$;

revoke all on function public.is_staff(uuid) from public, anon;
grant execute on function public.is_staff(uuid) to authenticated, service_role;

-- MIGRATION 20261014175734 | finance_expense_proof_attachments
alter table public.finance_expenses
  add column if not exists proof_path text,
  add column if not exists proof_name text,
  add column if not exists proof_mime_type text;

-- MIGRATION 20261014200752 | team_identity_coverage_and_leader_membership
-- Team identity, coverage, and automatic team-leader membership.
alter table public.equipes
  add column if not exists photo_url text,
  add column if not exists zone_couverture text;

insert into public.equipe_membres (equipe_id, profile_id)
select e.id, e.responsable_id
from public.equipes e
where e.responsable_id is not null
on conflict (equipe_id, profile_id) do nothing;

create or replace function public.sync_equipe_responsable_membership()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.responsable_id is not null then
    insert into public.equipe_membres (equipe_id, profile_id, created_by)
    values (new.id, new.responsable_id, auth.uid())
    on conflict (equipe_id, profile_id) do nothing;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_sync_equipe_responsable_membership on public.equipes;
create trigger trg_sync_equipe_responsable_membership
after insert or update of responsable_id on public.equipes
for each row
execute function public.sync_equipe_responsable_membership();

-- Team logos are public for display in tables, while writes remain staff-only.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos-equipes', 'photos-equipes', true, 5242880, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update
set public = true, file_size_limit = 5242880,
    allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists "Team logo upload managers" on storage.objects;
create policy "Team logo upload managers" on storage.objects
for insert to authenticated
with check (
  bucket_id = 'photos-equipes'
  and (private.has_role_permission('parametres.manage_teams') or private.is_global_admin(auth.uid()))
);

drop policy if exists "Team logo update managers" on storage.objects;
create policy "Team logo update managers" on storage.objects
for update to authenticated
using (
  bucket_id = 'photos-equipes'
  and (private.has_role_permission('parametres.manage_teams') or private.is_global_admin(auth.uid()))
)
with check (
  bucket_id = 'photos-equipes'
  and (private.has_role_permission('parametres.manage_teams') or private.is_global_admin(auth.uid()))
);

drop policy if exists "Team logo delete managers" on storage.objects;
create policy "Team logo delete managers" on storage.objects
for delete to authenticated
using (
  bucket_id = 'photos-equipes'
  and (private.has_role_permission('parametres.manage_teams') or private.is_global_admin(auth.uid()))
);


-- MIGRATION 20261014200915 | commission_team_membership_scope
-- Commission access and team attribution must respect multi-team memberships.
create or replace function private.can_view_commission_team(_user_id uuid, _team_id uuid, _type text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    exists (
      select 1 from public.user_roles ur
      join public.role_permissions rp on rp.role_code = ur.role
      where ur.user_id = _user_id and rp.permission_code = 'commissions.view'
    )
    and exists (
      select 1
      from public.equipes t
      where t.id = _team_id
        and (
          private.is_global_admin(_user_id)
          or exists (select 1 from public.user_roles ur where ur.user_id = _user_id and ur.role in ('comptable','responsable_operations'))
          or (
            lower(coalesce(t.type_equipe,'')) like '%commercial%'
            and _type <> 'technique'
            and exists (select 1 from public.user_roles ur where ur.user_id = _user_id and ur.role = 'responsable_commercial')
          )
          or exists (
            select 1
            from public.profiles viewer
            where viewer.user_id = _user_id
              and (
                (lower(coalesce(t.type_equipe,'')) like '%technique%'
                  and exists (select 1 from public.user_roles ur where ur.user_id = _user_id and ur.role = 'chef_equipe_technique')
                  and (_type = 'technique')
                )
                or
                (lower(coalesce(t.type_equipe,'')) like '%commercial%'
                  and exists (select 1 from public.user_roles ur where ur.user_id = _user_id and ur.role = 'chef_equipe_commercial')
                  and (_type <> 'technique')
                )
              )
              and (
                viewer.equipe_id = t.id
                or exists (select 1 from public.equipe_membres viewer_em where viewer_em.profile_id = viewer.id and viewer_em.equipe_id = t.id)
              )
          )
        )
    );
$function$;

create or replace function private.can_read_commission(_user_id uuid, _profile_id uuid, _type text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select
    exists (
      select 1 from public.user_roles ur
      join public.role_permissions rp on rp.role_code = ur.role
      where ur.user_id = _user_id and rp.permission_code = 'commissions.view'
    )
    and (
      private.is_global_admin(_user_id)
      or exists (select 1 from public.user_roles ur where ur.user_id = _user_id and ur.role in ('comptable','responsable_operations'))
      or exists (
        select 1 from public.profiles viewer
        join public.profiles target on target.id = _profile_id
        where viewer.user_id = _user_id and viewer.id = target.id
      )
      or (
        _type <> 'technique'
        and exists (select 1 from public.user_roles ur where ur.user_id = _user_id and ur.role = 'responsable_commercial')
        and exists (select 1 from public.user_roles ur where ur.user_id = (select p.user_id from public.profiles p where p.id = _profile_id) and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial'))
      )
      or (
        exists (select 1 from public.user_roles ur where ur.user_id = _user_id and ur.role = 'superviseur_mobilisation_fonciere')
        and exists (
          select 1 from public.profiles viewer
          join public.profiles target on target.id = _profile_id
          where viewer.user_id = _user_id and viewer.region_id is not null and viewer.region_id = target.region_id
        )
        and exists (select 1 from public.user_roles ur where ur.user_id = (select p.user_id from public.profiles p where p.id = _profile_id) and ur.role = 'mobilisateur_foncier')
      )
      or (
        (
          (_type = 'technique' and exists (select 1 from public.user_roles ur where ur.user_id = _user_id and ur.role = 'chef_equipe_technique')
            and exists (select 1 from public.user_roles ur where ur.user_id = (select p.user_id from public.profiles p where p.id = _profile_id) and ur.role = 'technicien'))
          or
          (_type <> 'technique' and exists (select 1 from public.user_roles ur where ur.user_id = _user_id and ur.role = 'chef_equipe_commercial')
            and exists (select 1 from public.user_roles ur where ur.user_id = (select p.user_id from public.profiles p where p.id = _profile_id) and ur.role in ('commercial','chef_equipe_commercial')))
        )
        and exists (
          select 1
          from public.equipes t
          where (
            (_type = 'technique' and lower(coalesce(t.type_equipe,'')) like '%technique')
            or (_type <> 'technique' and lower(coalesce(t.type_equipe,'')) like '%commercial%')
          )
          and private.can_view_commission_team(_user_id, t.id, _type)
          and (
            t.id = (select target.equipe_id from public.profiles target where target.id = _profile_id)
            or exists (select 1 from public.equipe_membres target_em where target_em.profile_id = _profile_id and target_em.equipe_id = t.id)
          )
        )
      )
    );
$function$;

drop policy if exists equipe_membres_select_commission_scope on public.equipe_membres;
create policy equipe_membres_select_commission_scope on public.equipe_membres
for select to authenticated
using (
  private.can_view_commission_team(auth.uid(), equipe_id, 'acquisition')
  or private.can_view_commission_team(auth.uid(), equipe_id, 'technique')
);


-- MIGRATION 20261014203023 | commission_rules_wallet_scope_and_foncier_validation

alter table public.grille_remuneration drop constraint if exists grille_remuneration_role_cible_check;
alter table public.grille_remuneration add constraint grille_remuneration_role_cible_check
check (role_cible = any (array['commercial'::text,'equipe_technique'::text,'mobilisateur_foncier'::text]));

alter table public.grille_remuneration drop constraint if exists grille_remuneration_type_remuneration_check;
alter table public.grille_remuneration add constraint grille_remuneration_type_remuneration_check
check (type_remuneration = any (array['acquisition'::text,'recouvrement_mensuel'::text,'cash'::text,'salaire_fixe'::text,'prime_ha'::text,'bonus_qualite'::text,'commission_ha_signature'::text,'commission_cash'::text,'commission_surplus_pi'::text,'commission_recouvrement'::text,'bonus_palier'::text,'objectif_mensuel'::text,'mobilisation_fonciere'::text,'commission_technique'::text]));

update public.grille_remuneration
set description='Offre PalmInvest / TerraPalme — prime fixe à la vente',
    montant=10000,taux_pourcentage=null,annee_application=1,actif=true,updated_at=now()
where role_cible='commercial' and type_remuneration='acquisition'
  and (lower(coalesce(description,'')) like '%palminvest%' or lower(coalesce(description,'')) like '%terrapalm%');

update public.grille_remuneration
set description='Offre Essentiel (PalmTerroir) — prime fixe à la vente',
    montant=15000,taux_pourcentage=null,annee_application=1,actif=true,updated_at=now()
where role_cible='commercial' and type_remuneration='acquisition'
  and lower(coalesce(description,'')) like '%palmterroir%';

update public.grille_remuneration
set description='Offre flexible — prime fixe à la vente',
    montant=5000,taux_pourcentage=null,annee_application=1,actif=true,updated_at=now()
where role_cible='commercial' and type_remuneration='acquisition'
  and lower(coalesce(description,'')) like '%flexible%';

update public.grille_remuneration
set description='Offre flexible — 2,5 % par mensualité — année 1',
    montant=null,taux_pourcentage=2.5,annee_application=1,actif=true,updated_at=now()
where role_cible='commercial' and type_remuneration='recouvrement_mensuel'
  and lower(coalesce(description,'')) not like '%palminvest%'
  and lower(coalesce(description,'')) not like '%terrapalm%'
  and annee_application=1;

insert into public.grille_remuneration(role_cible,type_remuneration,montant,taux_pourcentage,annee_application,description,actif)
select v.role_cible,v.type_remuneration,v.montant,v.taux_pourcentage,v.annee_application,v.description,true
from (values
 ('commercial','acquisition',5000::numeric,null::numeric,1,'Offre flexible — prime fixe à la vente'),
 ('commercial','recouvrement_mensuel',null::numeric,2.5::numeric,2,'Offre flexible — 2,5 % par mensualité — année 2'),
 ('commercial','recouvrement_mensuel',null::numeric,2.5::numeric,3,'Offre flexible — 2,5 % par mensualité — année 3'),
 ('commercial','recouvrement_mensuel',null::numeric,2.5::numeric,1,'Offre PalmInvest / TerraPalme — 2,5 % par mensualité — année 1'),
 ('commercial','recouvrement_mensuel',null::numeric,2.0::numeric,2,'Offre PalmInvest / TerraPalme — 2 % par mensualité — année 2'),
 ('commercial','recouvrement_mensuel',null::numeric,1.5::numeric,3,'Offre PalmInvest / TerraPalme — 1,5 % par mensualité — année 3'),
 ('mobilisateur_foncier','mobilisation_fonciere',10000::numeric,0::numeric,1,'Propriétaire foncier validé — prime par hectare mobilisé'),
 ('equipe_technique','commission_technique',5000::numeric,0::numeric,1,'Commission technique par mise en terre réalisée')
) as v(role_cible,type_remuneration,montant,taux_pourcentage,annee_application,description)
where not exists (
 select 1 from public.grille_remuneration g
 where g.role_cible=v.role_cible and g.type_remuneration=v.type_remuneration
   and g.annee_application=v.annee_application and lower(coalesce(g.description,''))=lower(v.description)
);

create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void language plpgsql security definer set search_path to 'public'
as $function$
declare
  p record; v_client record; v_profile_id uuid; v_montant numeric:=0; v_base numeric:=0;
  v_taux numeric:=0; v_formule text:=''; v_offer_class text:=''; v_commission_id uuid; v_annee integer:=1;
begin
  select * into p from public.paiements where id=p_paiement_id;
  if not found or lower(coalesce(p.statut,''))<>'valide' then return; end if;

  select c.id,c.commercial_id,c.total_hectares,c.formule_code,c.famille_offre,c.formule_nom,
         c.montant_total_contrat,c.contrat_debut_at
  into v_client from public.clients c where c.id=p.client_id;
  if not found or v_client.commercial_id is null then return; end if;

  select pr.id into v_profile_id from public.profiles pr
  where pr.user_id=v_client.commercial_id and pr.actif=true limit 1;
  if v_profile_id is null or not private.is_commercial_assignable(v_client.commercial_id) then return; end if;

  v_formule:=upper(concat_ws(' ',v_client.formule_code,v_client.famille_offre,v_client.formule_nom));
  if v_formule like '%FLEXIBLE%' then v_offer_class:='flexible';
  elsif v_formule like '%ESSENTIEL%' or v_formule like '%PALMTERROIR%' then v_offer_class:='essentiel';
  elsif v_formule like '%PALMINVEST%' or v_formule like '%TERRAPALM%' or v_formule like '%TERRA PALM%' then v_offer_class:='partenaire';
  else v_offer_class:='inconnu'; end if;

  if coalesce(p.est_paiement_initial,false) or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
    select cm.id into v_commission_id from public.commissions cm where cm.paiement_id=p.id and cm.type_commission='acquisition' limit 1;
    v_base:=coalesce(v_client.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);

    if v_offer_class='flexible' then
      select gr.montant into v_montant from public.grille_remuneration gr
      where gr.role_cible='commercial' and gr.type_remuneration='acquisition' and gr.actif and lower(coalesce(gr.description,'')) like '%flexible%'
      order by gr.updated_at desc limit 1;
    elsif v_offer_class='essentiel' then
      select gr.montant into v_montant from public.grille_remuneration gr
      where gr.role_cible='commercial' and gr.type_remuneration='acquisition' and gr.actif
        and (lower(coalesce(gr.description,'')) like '%essentiel%' or lower(coalesce(gr.description,'')) like '%palmterroir%')
      order by gr.updated_at desc limit 1;
    elsif v_offer_class='partenaire' then
      select gr.montant into v_montant from public.grille_remuneration gr
      where gr.role_cible='commercial' and gr.type_remuneration='acquisition' and gr.actif
        and (lower(coalesce(gr.description,'')) like '%palminvest%' or lower(coalesce(gr.description,'')) like '%terrapalm%')
      order by gr.updated_at desc limit 1;
    end if;

    v_montant:=coalesce(v_montant,0);
    if v_commission_id is not null then
      update public.commissions
      set profile_id=case when lower(coalesce(statut,''))='payee' then profile_id else v_profile_id end,
          client_id=v_client.id,montant_base=coalesce(montant_base,v_base),
          montant_commission=case when lower(coalesce(statut,''))='payee' then montant_commission else v_montant end,
          date_calcul=coalesce(date_calcul,now())
      where id=v_commission_id;
    elsif v_montant>0 then
      insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
      values(v_profile_id,p.plantation_id,'acquisition',v_base,0,v_montant,coalesce(p.date_paiement::date,current_date),'validee',
        coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,v_client.id,0,1);
    end if;
    perform public.recalculer_portefeuilles_commissions();
    return;
  end if;

  if upper(coalesce(p.type_paiement,''))<>'MENSUALITE' then return; end if;
  select cm.id into v_commission_id from public.commissions cm where cm.paiement_id=p.id and cm.type_commission='recouvrement_mensuel' limit 1;
  if v_commission_id is not null or v_offer_class in ('essentiel','inconnu') then return; end if;

  if coalesce(p.numero_echeance,0)>0 then v_annee:=ceil(p.numero_echeance::numeric/12.0)::integer;
  elsif v_client.contrat_debut_at is not null then v_annee:=greatest(1,extract(year from age(coalesce(p.date_paiement::date,current_date),v_client.contrat_debut_at))::integer+1);
  else v_annee:=1; end if;
  v_annee:=greatest(1,least(3,v_annee));

  if v_offer_class='flexible' then
    select coalesce(gr.taux_pourcentage,0) into v_taux from public.grille_remuneration gr
    where gr.role_cible='commercial' and gr.type_remuneration='recouvrement_mensuel' and gr.actif and gr.annee_application=v_annee
      and lower(coalesce(gr.description,'')) like '%flexible%' order by gr.updated_at desc limit 1;
  else
    select coalesce(gr.taux_pourcentage,0) into v_taux from public.grille_remuneration gr
    where gr.role_cible='commercial' and gr.type_remuneration='recouvrement_mensuel' and gr.actif and gr.annee_application=v_annee
      and (lower(coalesce(gr.description,'')) like '%palminvest%' or lower(coalesce(gr.description,'')) like '%terrapalm%')
    order by gr.updated_at desc limit 1;
  end if;

  v_base:=coalesce(p.montant_paye,p.montant,0);
  v_montant:=round(v_base*coalesce(v_taux,0)/100.0,2);
  if v_montant<=0 then return; end if;
  insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
  values(v_profile_id,p.plantation_id,'recouvrement_mensuel',v_base,v_taux,v_montant,coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,v_client.id,v_taux,v_annee);
  perform public.recalculer_portefeuilles_commissions();
end;
$function$;

create or replace function public.compute_commission_foncier_client()
returns trigger language plpgsql security definer set search_path to 'public'
as $function$
declare v_profile_id uuid; v_rate numeric; v_amount numeric;
begin
  if not coalesce(new.compte_actif,false) and new.documents_valides_at is null then return new; end if;
  if tg_op='UPDATE' and coalesce(old.compte_actif,false) and old.documents_valides_at is not null then return new; end if;
  if new.created_by is null or coalesce(new.total_hectares,0)<=0 then return new; end if;

  select pr.id into v_profile_id from public.profiles pr
  join public.user_roles ur on ur.user_id=pr.user_id and ur.role='mobilisateur_foncier'
  where pr.user_id=new.created_by and pr.actif=true limit 1;
  if v_profile_id is null then return new; end if;

  select gr.montant into v_rate from public.grille_remuneration gr
  where gr.role_cible='mobilisateur_foncier' and gr.type_remuneration='mobilisation_fonciere' and gr.actif
  order by gr.updated_at desc limit 1;
  if coalesce(v_rate,0)<=0 then return new; end if;
  v_amount:=round(coalesce(new.total_hectares,0)*v_rate,2);

  if not exists(select 1 from public.commissions c where c.profile_id=v_profile_id and c.client_id=new.id and c.type_commission='mobilisation_fonciere') then
    insert into public.commissions(profile_id,client_id,type_commission,montant_base,taux_commission,montant_commission,periode,date_calcul,statut)
    values(v_profile_id,new.id,'mobilisation_fonciere',new.total_hectares,0,v_amount,current_date,now(),'calculee');
    perform public.recalculer_portefeuilles_commissions();
  end if;
  return new;
end;
$function$;

drop trigger if exists trg_commission_foncier_client on public.clients;
create trigger trg_commission_foncier_client after insert or update of compte_actif,documents_valides_at on public.clients
for each row execute function public.compute_commission_foncier_client();

create or replace function public.generer_commission_technique_a_la_creation_plantation()
returns trigger language plpgsql set search_path to 'public'
as $function$
declare v_profile_id uuid; v_client_id uuid; v_montant numeric;
begin
  v_client_id:=new.client_id;
  if v_client_id is null then return new; end if;
  select i.agent_technique_id into v_profile_id from public.interventions_techniques i
  where i.client_id=v_client_id and i.type_intervention='mise_en_terre' and i.statut='realisee'
  order by i.date_intervention desc nulls last,i.created_at desc limit 1;
  if v_profile_id is null then return new; end if;
  select gr.montant into v_montant from public.grille_remuneration gr
  where gr.role_cible='equipe_technique' and gr.type_remuneration='commission_technique' and gr.actif
  order by gr.updated_at desc limit 1;
  if coalesce(v_montant,0)<=0 then return new; end if;
  if not exists(select 1 from public.commissions c where c.profile_id=v_profile_id and c.client_id=v_client_id and c.type_commission='technique' and c.plantation_id=new.id) then
    insert into public.commissions(profile_id,plantation_id,client_id,type_commission,montant_base,taux_commission,montant_commission,periode,date_calcul,statut)
    values(v_profile_id,new.id,v_client_id,'technique',v_montant,0,v_montant,coalesce(new.date_plantation,current_date),now(),'validee');
  end if;
  return new;
end;
$function$;

create or replace function public.generer_commission_technique_mise_en_terre()
returns trigger language plpgsql set search_path to 'public'
as $function$
declare v_client_id uuid; v_plantation_id uuid; v_profile_id uuid; v_montant numeric;
begin
  if new.statut<>'realisee' or new.type_intervention<>'mise_en_terre' then return new; end if;
  v_client_id:=new.client_id; v_plantation_id:=new.plantation_id;
  if v_plantation_id is null and v_client_id is not null then
    select p.id into v_plantation_id from public.plantations p where p.client_id=v_client_id
    order by p.date_plantation desc nulls last,p.created_at desc limit 1;
  end if;
  v_profile_id:=new.agent_technique_id;
  if v_profile_id is null or v_client_id is null then return new; end if;
  select gr.montant into v_montant from public.grille_remuneration gr
  where gr.role_cible='equipe_technique' and gr.type_remuneration='commission_technique' and gr.actif
  order by gr.updated_at desc limit 1;
  if coalesce(v_montant,0)<=0 then return new; end if;
  if not exists(select 1 from public.commissions c where c.profile_id=v_profile_id and c.client_id=v_client_id and c.type_commission='technique'
    and ((v_plantation_id is not null and c.plantation_id=v_plantation_id) or (v_plantation_id is null and c.plantation_id is null))) then
    insert into public.commissions(profile_id,plantation_id,client_id,type_commission,montant_base,taux_commission,montant_commission,periode,date_calcul,statut)
    values(v_profile_id,v_plantation_id,v_client_id,'technique',v_montant,0,v_montant,coalesce(new.date_intervention,current_date),now(),'validee');
  end if;
  return new;
end;
$function$;

create or replace function public.recalculer_portefeuilles_commissions()
returns void language plpgsql security definer set search_path to 'public'
as $function$
begin
  insert into public.portefeuilles(user_id,created_at,updated_at)
  select distinct pr.user_id,now(),now() from public.profiles pr
  join public.user_roles ur on ur.user_id=pr.user_id and ur.role in ('commercial','technicien','mobilisateur_foncier')
  where pr.user_id is not null on conflict (user_id) do nothing;

  update public.portefeuilles pf
  set total_gagne=coalesce((select sum(c.montant_commission) from public.commissions c where c.profile_id=pr.id and c.statut in ('calculee','validee','payee')),0),
      solde_commissions=coalesce((select sum(c.montant_commission) from public.commissions c where c.profile_id=pr.id and c.statut in ('calculee','validee')),0),
      total_verse=coalesce((select sum(v.montant_paye) from public.portefeuille_versements v where v.profile_id=pr.id and v.statut='paye'),0),
      total_retire=coalesce((select sum(v.montant_paye) from public.portefeuille_versements v where v.profile_id=pr.id and v.statut='paye'),0),
      updated_at=now()
  from public.profiles pr where pr.user_id=pf.user_id;
end;
$function$;


-- MIGRATION 20261014203825 | list_assignable_technicians_scoped

create or replace function public.list_assignable_technicians()
returns table(id uuid, nom_complet text, user_id uuid, equipe_id uuid, region_id uuid)
language plpgsql
stable
security definer
set search_path to ''
as $function$
begin
  if auth.uid() is null then return; end if;
  if not (
    private.is_global_admin(auth.uid())
    or private.has_role(auth.uid(),'responsable_operations')
    or private.has_role(auth.uid(),'chef_equipe_technique')
  ) then
    return;
  end if;

  return query
  select p.id,p.nom_complet,p.user_id,p.equipe_id,p.region_id
  from public.profiles p
  where p.actif is true
    and private.can_assign_technician_to(auth.uid(),p.id)
  order by p.nom_complet;
end;
$function$;

revoke all on function public.list_assignable_technicians() from public;
grant execute on function public.list_assignable_technicians() to authenticated;


-- MIGRATION 20261014203937 | list_visible_portfolio_profiles_scoped

create or replace function public.list_visible_portfolio_profiles()
returns table(
  id uuid,user_id uuid,nom_complet text,telephone text,equipe_id uuid,region_id uuid,poste text,actif boolean,
  roles text[],equipe jsonb,team_memberships jsonb
)
language sql stable security definer set search_path to ''
as $function$
  select p.id,p.user_id,p.nom_complet,p.telephone,p.equipe_id,p.region_id,p.poste,p.actif,
    coalesce((select array_agg(ur.role order by ur.role) from public.user_roles ur where ur.user_id=p.user_id),array[]::text[]),
    case when primary_team.id is null then null else jsonb_build_object('id',primary_team.id,'type_equipe',primary_team.type_equipe) end,
    coalesce((select jsonb_agg(jsonb_build_object('profile_id',em.profile_id,'equipe_id',em.equipe_id,'equipe',jsonb_build_object('id',mt.id,'type_equipe',mt.type_equipe)))
      from public.equipe_membres em join public.equipes mt on mt.id=em.equipe_id where em.profile_id=p.id),'[]'::jsonb)
  from public.profiles p
  left join public.equipes primary_team on primary_team.id=p.equipe_id
  where p.actif is true and (
    private.is_global_admin(auth.uid())
    or private.has_role(auth.uid(),'comptable')
    or private.has_role(auth.uid(),'responsable_operations')
    or p.user_id=auth.uid()
    or (
      (private.has_role(auth.uid(),'chef_equipe_technique'))
      and exists (
        select 1 from public.profiles viewer
        join public.equipes t on lower(coalesce(t.type_equipe,'')) like '%technique%'
        where viewer.user_id=auth.uid()
          and ((viewer.equipe_id=t.id and p.equipe_id=t.id)
            or (exists(select 1 from public.equipe_membres vem where vem.profile_id=viewer.id and vem.equipe_id=t.id)
                and exists(select 1 from public.equipe_membres tem where tem.profile_id=p.id and tem.equipe_id=t.id)))
          and exists(select 1 from public.user_roles tur where tur.user_id=p.user_id and tur.role='technicien')
      )
    )
    or (
      (private.has_role(auth.uid(),'chef_equipe_commercial') or private.has_role(auth.uid(),'responsable_commercial'))
      and exists (
        select 1 from public.profiles viewer
        join public.equipes t on lower(coalesce(t.type_equipe,'')) like '%commercial%'
        where viewer.user_id=auth.uid()
          and ((viewer.equipe_id=t.id and p.equipe_id=t.id)
            or (exists(select 1 from public.equipe_membres vem where vem.profile_id=viewer.id and vem.equipe_id=t.id)
                and exists(select 1 from public.equipe_membres tem where tem.profile_id=p.id and tem.equipe_id=t.id)))
          and exists(select 1 from public.user_roles tur where tur.user_id=p.user_id and tur.role in ('commercial','chef_equipe_commercial','responsable_commercial'))
      )
    )
    or (
      private.has_role(auth.uid(),'superviseur_mobilisation_fonciere')
      and exists(select 1 from public.profiles viewer where viewer.user_id=auth.uid() and viewer.region_id is not null and viewer.region_id=p.region_id)
      and exists(select 1 from public.user_roles tur where tur.user_id=p.user_id and tur.role='mobilisateur_foncier')
    )
  )
  order by p.nom_complet;
$function$;
revoke all on function public.list_visible_portfolio_profiles() from public;
grant execute on function public.list_visible_portfolio_profiles() to authenticated;


-- MIGRATION 20261014204034 | stable_commission_rule_codes

alter table public.grille_remuneration add column if not exists code_regle text;

update public.grille_remuneration set code_regle='COMMERCIAL_ACQUISITION_FLEXIBLE'
where role_cible='commercial' and type_remuneration='acquisition' and lower(coalesce(description,'')) like '%flexible%';
update public.grille_remuneration set code_regle='COMMERCIAL_ACQUISITION_ESSENTIEL'
where role_cible='commercial' and type_remuneration='acquisition' and (lower(coalesce(description,'')) like '%essentiel%' or lower(coalesce(description,'')) like '%palmterroir%');
update public.grille_remuneration set code_regle='COMMERCIAL_ACQUISITION_PARTENAIRE'
where role_cible='commercial' and type_remuneration='acquisition' and (lower(coalesce(description,'')) like '%palminvest%' or lower(coalesce(description,'')) like '%terrapalm%');

update public.grille_remuneration set code_regle='COMMERCIAL_REC_FLEXIBLE_AN1'
where role_cible='commercial' and type_remuneration='recouvrement_mensuel' and annee_application=1 and lower(coalesce(description,'')) like '%flexible%';
update public.grille_remuneration set code_regle='COMMERCIAL_REC_FLEXIBLE_AN2'
where role_cible='commercial' and type_remuneration='recouvrement_mensuel' and annee_application=2 and lower(coalesce(description,'')) like '%flexible%';
update public.grille_remuneration set code_regle='COMMERCIAL_REC_FLEXIBLE_AN3'
where role_cible='commercial' and type_remuneration='recouvrement_mensuel' and annee_application=3 and lower(coalesce(description,'')) like '%flexible%';
update public.grille_remuneration set code_regle='COMMERCIAL_REC_PARTENAIRE_AN1'
where role_cible='commercial' and type_remuneration='recouvrement_mensuel' and annee_application=1 and (lower(coalesce(description,'')) like '%palminvest%' or lower(coalesce(description,'')) like '%terrapalm%');
update public.grille_remuneration set code_regle='COMMERCIAL_REC_PARTENAIRE_AN2'
where role_cible='commercial' and type_remuneration='recouvrement_mensuel' and annee_application=2 and (lower(coalesce(description,'')) like '%palminvest%' or lower(coalesce(description,'')) like '%terrapalm%');
update public.grille_remuneration set code_regle='COMMERCIAL_REC_PARTENAIRE_AN3'
where role_cible='commercial' and type_remuneration='recouvrement_mensuel' and annee_application=3 and (lower(coalesce(description,'')) like '%palminvest%' or lower(coalesce(description,'')) like '%terrapalm%');
update public.grille_remuneration set code_regle='MOBILISATEUR_FONCIER_PAR_HA'
where role_cible='mobilisateur_foncier' and type_remuneration='mobilisation_fonciere';
update public.grille_remuneration set code_regle='TECHNIQUE_MISE_EN_TERRE'
where role_cible='equipe_technique' and type_remuneration='commission_technique';

create unique index if not exists grille_remuneration_code_regle_uidx on public.grille_remuneration(code_regle) where code_regle is not null;


-- MIGRATION 20261014204425 | technical_visit_media_limit_and_visibility
-- Limite métier stricte : 10 photos/vidéos maximum par rapport de visite.
-- Le verrou transactionnel empêche deux imports simultanés de dépasser le plafond.
create or replace function public.enforce_technical_visit_media_limit()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  current_count integer;
begin
  if new.media_type not in ('photo', 'video') then
    raise exception 'Type de média non autorisé pour une visite.'
      using errcode = '23514';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(new.rapport_id::text, 0));

  select count(*) into current_count
  from public.rapports_visites_medias m
  where m.rapport_id = new.rapport_id
    and m.media_type in ('photo', 'video')
    and (tg_op <> 'UPDATE' or m.id <> new.id);

  if current_count >= 10 then
    raise exception 'Une visite ne peut contenir que 10 photos et vidéos au maximum.'
      using errcode = '23514';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_technical_visit_media_limit on public.rapports_visites_medias;
create trigger trg_technical_visit_media_limit
before insert or update of rapport_id, media_type
on public.rapports_visites_medias
for each row execute function public.enforce_technical_visit_media_limit();

comment on function public.enforce_technical_visit_media_limit() is
'Empêche plus de dix photos/vidéos par rapport de visite, même lors d’imports concurrents.';


-- MIGRATION 20261014204832 | finalize_portfolio_scope_and_remuneration_recalculation

-- Keep portfolio visibility aligned with financial authority, team membership and coverage zones.
create or replace function public.list_visible_portfolio_profiles()
returns table(id uuid,user_id uuid,nom_complet text,telephone text,equipe_id uuid,region_id uuid,poste text,actif boolean,roles text[],equipe jsonb,team_memberships jsonb)
language sql stable security definer set search_path to ''
as $function$
 select p.id,p.user_id,p.nom_complet,p.telephone,p.equipe_id,p.region_id,p.poste,p.actif,
  coalesce((select array_agg(ur.role order by ur.role) from public.user_roles ur where ur.user_id=p.user_id),array[]::text[]),
  case when primary_team.id is null then null else jsonb_build_object('id',primary_team.id,'type_equipe',primary_team.type_equipe,'zone_couverture',primary_team.zone_couverture) end,
  coalesce((select jsonb_agg(jsonb_build_object('profile_id',em.profile_id,'equipe_id',em.equipe_id,'equipe',jsonb_build_object('id',mt.id,'type_equipe',mt.type_equipe,'zone_couverture',mt.zone_couverture))) from public.equipe_membres em join public.equipes mt on mt.id=em.equipe_id where em.profile_id=p.id),'[]'::jsonb)
 from public.profiles p left join public.equipes primary_team on primary_team.id=p.equipe_id
 where p.actif is true and (
  private.is_global_admin(auth.uid())
  or private.has_role(auth.uid(),'pdg')
  or private.has_role(auth.uid(),'dg')
  or private.has_role(auth.uid(),'comptable')
  or private.has_role_permission('portefeuilles.manage_payouts')
  or private.has_role_permission('commissions.manage_payouts')
  or p.user_id=auth.uid()
  or (private.has_role(auth.uid(),'chef_equipe_technique') and exists(
    select 1 from public.profiles viewer join public.equipes t on lower(coalesce(t.type_equipe,'')) like '%technique%'
    where viewer.user_id=auth.uid() and ((viewer.equipe_id=t.id and p.equipe_id=t.id)
      or (exists(select 1 from public.equipe_membres vem where vem.profile_id=viewer.id and vem.equipe_id=t.id)
        and exists(select 1 from public.equipe_membres tem where tem.profile_id=p.id and tem.equipe_id=t.id)))
      and exists(select 1 from public.user_roles tur where tur.user_id=p.user_id and tur.role='technicien')))
  or ((private.has_role(auth.uid(),'chef_equipe_commercial') or private.has_role(auth.uid(),'responsable_commercial')) and exists(
    select 1 from public.profiles viewer join public.equipes t on lower(coalesce(t.type_equipe,'')) like '%commercial%'
    where viewer.user_id=auth.uid() and ((viewer.equipe_id=t.id and p.equipe_id=t.id)
      or (exists(select 1 from public.equipe_membres vem where vem.profile_id=viewer.id and vem.equipe_id=t.id)
        and exists(select 1 from public.equipe_membres tem where tem.profile_id=p.id and tem.equipe_id=t.id)))
      and exists(select 1 from public.user_roles tur where tur.user_id=p.user_id and tur.role in ('commercial','chef_equipe_commercial','responsable_commercial'))))
  or (private.has_role(auth.uid(),'superviseur_mobilisation_fonciere') and exists(
    select 1 from public.profiles viewer where viewer.user_id=auth.uid() and (
      (exists(select 1 from public.equipe_membres vem join public.equipes vt on vt.id=vem.equipe_id where vem.profile_id=viewer.id and nullif(trim(vt.zone_couverture),'') is not null)
       and exists(select 1 from public.equipe_membres vem join public.equipes vt on vt.id=vem.equipe_id join public.equipe_membres candidate on candidate.equipe_id=vt.id where vem.profile_id=viewer.id and nullif(trim(vt.zone_couverture),'') is not null and candidate.profile_id=p.id))
      or (not exists(select 1 from public.equipe_membres vem join public.equipes vt on vt.id=vem.equipe_id where vem.profile_id=viewer.id and nullif(trim(vt.zone_couverture),'') is not null)
          and viewer.region_id is not null and viewer.region_id=p.region_id)))
    and exists(select 1 from public.user_roles tur where tur.user_id=p.user_id and tur.role='mobilisateur_foncier'))
 ) order by p.nom_complet;
$function$;
revoke all on function public.list_visible_portfolio_profiles() from public;
grant execute on function public.list_visible_portfolio_profiles() to authenticated;

-- Monthly commissions already created are recalculated from the stable remuneration code,
-- but paid commission rows remain immutable.
create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare p record; c record; pid uuid; amount numeric:=0; base_amount numeric:=0; rate numeric:=0; offer text; kind text; existing_id uuid; yr integer:=1; rule_key text; existing_status text;
begin
 select * into p from public.paiements where id=p_paiement_id;
 if not found or lower(coalesce(p.statut,''))<>'valide' then return; end if;
 select id,commercial_id,formule_code,famille_offre,formule_nom,montant_total_contrat,contrat_debut_at into c from public.clients where id=p.client_id;
 if not found or c.commercial_id is null then return; end if;
 select id into pid from public.profiles where user_id=c.commercial_id and actif=true limit 1;
 if pid is null or not private.is_commercial_assignable(c.commercial_id) then return; end if;
 offer:=upper(concat_ws(' ',c.formule_code,c.famille_offre,c.formule_nom));
 if offer like '%FLEXIBLE%' then kind:='flexible';
 elsif offer like '%ESSENTIEL%' or offer like '%PALMTERROIR%' then kind:='essentiel';
 elsif offer like '%PALMINVEST%' or offer like '%TERRAPALM%' or offer like '%TERRA PALM%' then kind:='partenaire';
 else kind:='inconnu'; end if;
 if coalesce(p.est_paiement_initial,false) or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
  select id,statut into existing_id,existing_status from public.commissions where paiement_id=p.id and type_commission='acquisition' limit 1;
  base_amount:=coalesce(c.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
  rule_key:=case kind when 'flexible' then 'COMMERCIAL_ACQUISITION_FLEXIBLE' when 'essentiel' then 'COMMERCIAL_ACQUISITION_ESSENTIEL' when 'partenaire' then 'COMMERCIAL_ACQUISITION_PARTENAIRE' else null end;
  if rule_key is not null then select montant into amount from public.grille_remuneration where code_regle=rule_key and actif order by updated_at desc limit 1; end if;
  amount:=coalesce(amount,0);
  if existing_id is not null then
   if lower(coalesce(existing_status,''))<>'payee' then
    update public.commissions set profile_id=pid,client_id=c.id,montant_base=base_amount,montant_commission=amount,date_calcul=now(),taux_applique=0,annee_contrat=1 where id=existing_id;
   end if;
  elsif amount>0 then
   insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
   values(pid,p.plantation_id,'acquisition',base_amount,0,amount,coalesce(p.date_paiement::date,current_date),'validee',coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,c.id,0,1);
  end if;
  perform public.recalculer_portefeuilles_commissions(); return;
 end if;
 if upper(coalesce(p.type_paiement,''))<>'MENSUALITE' or kind in ('essentiel','inconnu') then return; end if;
 select id,statut into existing_id,existing_status from public.commissions where paiement_id=p.id and type_commission='recouvrement_mensuel' limit 1;
 if coalesce(p.numero_echeance,0)>0 then yr:=ceil(p.numero_echeance::numeric/12.0)::integer;
 elsif c.contrat_debut_at is not null then yr:=greatest(1,extract(year from age(coalesce(p.date_paiement::date,current_date),c.contrat_debut_at))::integer+1);
 else yr:=1; end if;
 yr:=greatest(1,least(3,yr));
 rule_key:=case when kind='flexible' then 'COMMERCIAL_REC_FLEXIBLE_AN'||yr::text else 'COMMERCIAL_REC_PARTENAIRE_AN'||yr::text end;
 select coalesce(taux_pourcentage,0) into rate from public.grille_remuneration where code_regle=rule_key and actif order by updated_at desc limit 1;
 base_amount:=coalesce(p.montant_paye,p.montant,0); amount:=round(base_amount*coalesce(rate,0)/100.0,2);
 if existing_id is not null then
  if lower(coalesce(existing_status,''))<>'payee' then
   update public.commissions set profile_id=pid,montant_base=base_amount,taux_commission=rate,montant_commission=amount,taux_applique=rate,annee_contrat=yr,date_calcul=now() where id=existing_id;
  end if;
 elsif amount>0 then
  insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
  values(pid,p.plantation_id,'recouvrement_mensuel',base_amount,rate,amount,coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,c.id,rate,yr);
 end if;
 perform public.recalculer_portefeuilles_commissions();
end; $function$;

create or replace function public.recalculer_commissions_depuis_grille()
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare payment_row record; updated_land integer:=0; updated_technical integer:=0;
begin
 if not (private.is_global_admin(auth.uid()) or private.has_role(auth.uid(),'pdg') or private.has_role(auth.uid(),'dg')) then
  raise exception 'Accès réservé à la direction pour recalculer la rémunération.';
 end if;
 for payment_row in select id from public.paiements where lower(coalesce(statut,''))='valide' loop
  perform public.compute_commission_for_paiement(payment_row.id);
 end loop;
 update public.commissions cm set montant_commission=round(coalesce(cm.montant_base,0)*coalesce(gr.montant,0),2),taux_commission=0,taux_applique=0,date_calcul=now()
 from public.grille_remuneration gr
 where cm.type_commission='mobilisation_fonciere' and cm.statut in ('calculee','validee')
  and gr.code_regle='MOBILISATEUR_FONCIER_PAR_HA' and gr.actif;
 get diagnostics updated_land=row_count;
 update public.commissions cm set montant_base=gr.montant,montant_commission=gr.montant,taux_commission=0,taux_applique=0,date_calcul=now()
 from public.grille_remuneration gr
 where cm.type_commission='technique' and cm.statut in ('calculee','validee')
  and gr.code_regle='TECHNIQUE_MISE_EN_TERRE' and gr.actif;
 get diagnostics updated_technical=row_count;
 perform public.recalculer_portefeuilles_commissions();
 return jsonb_build_object('ok',true,'foncier_recalcule',updated_land,'technique_recalcule',updated_technical);
end; $function$;
revoke all on function public.recalculer_commissions_depuis_grille() from public;
grant execute on function public.recalculer_commissions_depuis_grille() to authenticated;


-- MIGRATION 20261014205208 | include_inactive_profiles_with_commission_balances
-- Portfolio access follows financial permissions, team membership and mobilization coverage zones.
create or replace function public.list_visible_portfolio_profiles()
returns table(id uuid,user_id uuid,nom_complet text,telephone text,equipe_id uuid,region_id uuid,poste text,actif boolean,roles text[],equipe jsonb,team_memberships jsonb)
language sql stable security definer set search_path to ''
as $function$
 select p.id,p.user_id,p.nom_complet,p.telephone,p.equipe_id,p.region_id,p.poste,p.actif,
  coalesce((select array_agg(ur.role order by ur.role) from public.user_roles ur where ur.user_id=p.user_id),array[]::text[]),
  case when t.id is null then null else jsonb_build_object('id',t.id,'type_equipe',t.type_equipe,'zone_couverture',t.zone_couverture) end,
  coalesce((select jsonb_agg(jsonb_build_object('profile_id',em.profile_id,'equipe_id',em.equipe_id,'equipe',jsonb_build_object('id',mt.id,'type_equipe',mt.type_equipe,'zone_couverture',mt.zone_couverture))) from public.equipe_membres em join public.equipes mt on mt.id=em.equipe_id where em.profile_id=p.id),'[]'::jsonb)
 from public.profiles p left join public.equipes t on t.id=p.equipe_id
 where (
  private.is_global_admin(auth.uid()) or private.has_role(auth.uid(),'pdg') or private.has_role(auth.uid(),'dg')
  or private.has_role(auth.uid(),'comptable')
  or private.has_role_permission('portefeuilles.manage_payouts')
  or private.has_role_permission('commissions.manage_payouts')
  or p.user_id=auth.uid()
  or (private.has_role(auth.uid(),'chef_equipe_technique') and exists(
    select 1 from public.profiles viewer join public.equipes et on lower(coalesce(et.type_equipe,'')) like '%technique%'
    where viewer.user_id=auth.uid() and ((viewer.equipe_id=et.id and p.equipe_id=et.id)
      or (exists(select 1 from public.equipe_membres vm where vm.profile_id=viewer.id and vm.equipe_id=et.id)
        and exists(select 1 from public.equipe_membres pm where pm.profile_id=p.id and pm.equipe_id=et.id)))
      and exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role='technicien')))
  or ((private.has_role(auth.uid(),'chef_equipe_commercial') or private.has_role(auth.uid(),'responsable_commercial')) and exists(
    select 1 from public.profiles viewer join public.equipes et on lower(coalesce(et.type_equipe,'')) like '%commercial%'
    where viewer.user_id=auth.uid() and ((viewer.equipe_id=et.id and p.equipe_id=et.id)
      or (exists(select 1 from public.equipe_membres vm where vm.profile_id=viewer.id and vm.equipe_id=et.id)
        and exists(select 1 from public.equipe_membres pm where pm.profile_id=p.id and pm.equipe_id=et.id)))
      and exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial'))))
  or (private.has_role(auth.uid(),'superviseur_mobilisation_fonciere') and exists(
    select 1 from public.profiles viewer where viewer.user_id=auth.uid() and (
      (exists(select 1 from public.equipe_membres vm join public.equipes vt on vt.id=vm.equipe_id where vm.profile_id=viewer.id and nullif(trim(vt.zone_couverture),'') is not null)
       and exists(select 1 from public.equipe_membres vm join public.equipes vt on vt.id=vm.equipe_id join public.equipe_membres pm on pm.equipe_id=vt.id where vm.profile_id=viewer.id and nullif(trim(vt.zone_couverture),'') is not null and pm.profile_id=p.id))
      or (not exists(select 1 from public.equipe_membres vm join public.equipes vt on vt.id=vm.equipe_id where vm.profile_id=viewer.id and nullif(trim(vt.zone_couverture),'') is not null)
          and viewer.region_id is not null and viewer.region_id=p.region_id)))
    and exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role='mobilisateur_foncier'))
 ) order by p.nom_complet;
$function$;
revoke all on function public.list_visible_portfolio_profiles() from public;
grant execute on function public.list_visible_portfolio_profiles() to authenticated;

-- Recalculate existing unpaid commercial commissions from the editable rule codes.
create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare p record; c record; pid uuid; amount numeric:=0; base_amount numeric:=0; rate numeric:=0; offer text; kind text; existing_id uuid; existing_status text; yr integer:=1; rule_key text;
begin
 select * into p from public.paiements where id=p_paiement_id;
 if not found or lower(coalesce(p.statut,''))<>'valide' then return; end if;
 select id,commercial_id,formule_code,famille_offre,formule_nom,montant_total_contrat,contrat_debut_at into c from public.clients where id=p.client_id;
 if not found or c.commercial_id is null then return; end if;
 select id into pid from public.profiles where user_id=c.commercial_id and actif=true limit 1;
 if pid is null or not private.is_commercial_assignable(c.commercial_id) then return; end if;
 offer:=upper(concat_ws(' ',c.formule_code,c.famille_offre,c.formule_nom));
 if offer like '%FLEXIBLE%' then kind:='flexible';
 elsif offer like '%ESSENTIEL%' or offer like '%PALMTERROIR%' then kind:='essentiel';
 elsif offer like '%PALMINVEST%' or offer like '%TERRAPALM%' or offer like '%TERRA PALM%' then kind:='partenaire';
 else kind:='inconnu'; end if;
 if coalesce(p.est_paiement_initial,false) or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
  select id,statut into existing_id,existing_status from public.commissions where paiement_id=p.id and type_commission='acquisition' limit 1;
  base_amount:=coalesce(c.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
  rule_key:=case kind when 'flexible' then 'COMMERCIAL_ACQUISITION_FLEXIBLE' when 'essentiel' then 'COMMERCIAL_ACQUISITION_ESSENTIEL' when 'partenaire' then 'COMMERCIAL_ACQUISITION_PARTENAIRE' else null end;
  if rule_key is not null then select montant into amount from public.grille_remuneration where code_regle=rule_key and actif order by updated_at desc limit 1; end if;
  amount:=coalesce(amount,0);
  if existing_id is not null then
   if lower(coalesce(existing_status,''))<>'payee' then update public.commissions set profile_id=pid,client_id=c.id,montant_base=base_amount,montant_commission=amount,date_calcul=now(),taux_applique=0,annee_contrat=1 where id=existing_id; end if;
  elsif amount>0 then
   insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
   values(pid,p.plantation_id,'acquisition',base_amount,0,amount,coalesce(p.date_paiement::date,current_date),'validee',coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,c.id,0,1);
  end if;
  perform public.recalculer_portefeuilles_commissions(); return;
 end if;
 if upper(coalesce(p.type_paiement,''))<>'MENSUALITE' or kind in ('essentiel','inconnu') then return; end if;
 select id,statut into existing_id,existing_status from public.commissions where paiement_id=p.id and type_commission='recouvrement_mensuel' limit 1;
 if coalesce(p.numero_echeance,0)>0 then yr:=ceil(p.numero_echeance::numeric/12.0)::integer;
 elsif c.contrat_debut_at is not null then yr:=greatest(1,extract(year from age(coalesce(p.date_paiement::date,current_date),c.contrat_debut_at))::integer+1);
 else yr:=1; end if;
 yr:=greatest(1,least(3,yr));
 rule_key:=case when kind='flexible' then 'COMMERCIAL_REC_FLEXIBLE_AN'||yr::text else 'COMMERCIAL_REC_PARTENAIRE_AN'||yr::text end;
 select coalesce(taux_pourcentage,0) into rate from public.grille_remuneration where code_regle=rule_key and actif order by updated_at desc limit 1;
 base_amount:=coalesce(p.montant_paye,p.montant,0); amount:=round(base_amount*coalesce(rate,0)/100.0,2);
 if existing_id is not null then
  if lower(coalesce(existing_status,''))<>'payee' then update public.commissions set profile_id=pid,montant_base=base_amount,taux_commission=rate,montant_commission=amount,taux_applique=rate,annee_contrat=yr,date_calcul=now() where id=existing_id; end if;
 elsif amount>0 then
  insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
  values(pid,p.plantation_id,'recouvrement_mensuel',base_amount,rate,amount,coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,c.id,rate,yr);
 end if;
 perform public.recalculer_portefeuilles_commissions();
end; $function$;

create or replace function public.recalculer_commissions_depuis_grille()
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare p record; foncier_count integer:=0; technique_count integer:=0;
begin
 if not (private.is_global_admin(auth.uid()) or private.has_role(auth.uid(),'pdg') or private.has_role(auth.uid(),'dg')) then
  raise exception 'Accès réservé à la direction pour recalculer la rémunération.';
 end if;
 for p in select id from public.paiements where lower(coalesce(statut,''))='valide' loop
  perform public.compute_commission_for_paiement(p.id);
 end loop;
 update public.commissions c set montant_commission=round(coalesce(c.montant_base,0)*coalesce(g.montant,0),2),taux_commission=0,taux_applique=0,date_calcul=now()
 from public.grille_remuneration g where c.type_commission='mobilisation_fonciere' and c.statut in ('calculee','validee') and g.code_regle='MOBILISATEUR_FONCIER_PAR_HA' and g.actif;
 get diagnostics foncier_count=row_count;
 update public.commissions c set montant_base=g.montant,montant_commission=g.montant,taux_commission=0,taux_applique=0,date_calcul=now()
 from public.grille_remuneration g where c.type_commission='technique' and c.statut in ('calculee','validee') and g.code_regle='TECHNIQUE_MISE_EN_TERRE' and g.actif;
 get diagnostics technique_count=row_count;
 perform public.recalculer_portefeuilles_commissions();
 return jsonb_build_object('ok',true,'foncier_recalcule',foncier_count,'technique_recalcule',technique_count);
end; $function$;
revoke all on function public.recalculer_commissions_depuis_grille() from public;
grant execute on function public.recalculer_commissions_depuis_grille() to authenticated;


-- MIGRATION 20261014205408 | require_commission_permission_for_self_wallet
-- Portfolio access follows financial permissions, team membership and mobilization coverage zones.
create or replace function public.list_visible_portfolio_profiles()
returns table(id uuid,user_id uuid,nom_complet text,telephone text,equipe_id uuid,region_id uuid,poste text,actif boolean,roles text[],equipe jsonb,team_memberships jsonb)
language sql stable security definer set search_path to ''
as $function$
 select p.id,p.user_id,p.nom_complet,p.telephone,p.equipe_id,p.region_id,p.poste,p.actif,
  coalesce((select array_agg(ur.role order by ur.role) from public.user_roles ur where ur.user_id=p.user_id),array[]::text[]),
  case when t.id is null then null else jsonb_build_object('id',t.id,'type_equipe',t.type_equipe,'zone_couverture',t.zone_couverture) end,
  coalesce((select jsonb_agg(jsonb_build_object('profile_id',em.profile_id,'equipe_id',em.equipe_id,'equipe',jsonb_build_object('id',mt.id,'type_equipe',mt.type_equipe,'zone_couverture',mt.zone_couverture))) from public.equipe_membres em join public.equipes mt on mt.id=em.equipe_id where em.profile_id=p.id),'[]'::jsonb)
 from public.profiles p left join public.equipes t on t.id=p.equipe_id
 where (
  private.is_global_admin(auth.uid()) or private.has_role(auth.uid(),'pdg') or private.has_role(auth.uid(),'dg')
  or private.has_role(auth.uid(),'comptable')
  or private.has_role_permission('portefeuilles.manage_payouts')
  or private.has_role_permission('commissions.manage_payouts')
  or (p.user_id=auth.uid() and private.has_role_permission('commissions.view'))
  or (private.has_role(auth.uid(),'chef_equipe_technique') and exists(
    select 1 from public.profiles viewer join public.equipes et on lower(coalesce(et.type_equipe,'')) like '%technique%'
    where viewer.user_id=auth.uid() and ((viewer.equipe_id=et.id and p.equipe_id=et.id)
      or (exists(select 1 from public.equipe_membres vm where vm.profile_id=viewer.id and vm.equipe_id=et.id)
        and exists(select 1 from public.equipe_membres pm where pm.profile_id=p.id and pm.equipe_id=et.id)))
      and exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role='technicien')))
  or ((private.has_role(auth.uid(),'chef_equipe_commercial') or private.has_role(auth.uid(),'responsable_commercial')) and exists(
    select 1 from public.profiles viewer join public.equipes et on lower(coalesce(et.type_equipe,'')) like '%commercial%'
    where viewer.user_id=auth.uid() and ((viewer.equipe_id=et.id and p.equipe_id=et.id)
      or (exists(select 1 from public.equipe_membres vm where vm.profile_id=viewer.id and vm.equipe_id=et.id)
        and exists(select 1 from public.equipe_membres pm where pm.profile_id=p.id and pm.equipe_id=et.id)))
      and exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial'))))
  or (private.has_role(auth.uid(),'superviseur_mobilisation_fonciere') and exists(
    select 1 from public.profiles viewer where viewer.user_id=auth.uid() and (
      (exists(select 1 from public.equipe_membres vm join public.equipes vt on vt.id=vm.equipe_id where vm.profile_id=viewer.id and nullif(trim(vt.zone_couverture),'') is not null)
       and exists(select 1 from public.equipe_membres vm join public.equipes vt on vt.id=vm.equipe_id join public.equipe_membres pm on pm.equipe_id=vt.id where vm.profile_id=viewer.id and nullif(trim(vt.zone_couverture),'') is not null and pm.profile_id=p.id))
      or (not exists(select 1 from public.equipe_membres vm join public.equipes vt on vt.id=vm.equipe_id where vm.profile_id=viewer.id and nullif(trim(vt.zone_couverture),'') is not null)
          and viewer.region_id is not null and viewer.region_id=p.region_id)))
    and exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role='mobilisateur_foncier'))
 ) order by p.nom_complet;
$function$;
revoke all on function public.list_visible_portfolio_profiles() from public;
grant execute on function public.list_visible_portfolio_profiles() to authenticated;

-- Recalculate existing unpaid commercial commissions from the editable rule codes.
create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare p record; c record; pid uuid; amount numeric:=0; base_amount numeric:=0; rate numeric:=0; offer text; kind text; existing_id uuid; existing_status text; yr integer:=1; rule_key text;
begin
 select * into p from public.paiements where id=p_paiement_id;
 if not found or lower(coalesce(p.statut,''))<>'valide' then return; end if;
 select id,commercial_id,formule_code,famille_offre,formule_nom,montant_total_contrat,contrat_debut_at into c from public.clients where id=p.client_id;
 if not found or c.commercial_id is null then return; end if;
 select id into pid from public.profiles where user_id=c.commercial_id and actif=true limit 1;
 if pid is null or not private.is_commercial_assignable(c.commercial_id) then return; end if;
 offer:=upper(concat_ws(' ',c.formule_code,c.famille_offre,c.formule_nom));
 if offer like '%FLEXIBLE%' then kind:='flexible';
 elsif offer like '%ESSENTIEL%' or offer like '%PALMTERROIR%' then kind:='essentiel';
 elsif offer like '%PALMINVEST%' or offer like '%TERRAPALM%' or offer like '%TERRA PALM%' then kind:='partenaire';
 else kind:='inconnu'; end if;
 if coalesce(p.est_paiement_initial,false) or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
  select id,statut into existing_id,existing_status from public.commissions where paiement_id=p.id and type_commission='acquisition' limit 1;
  base_amount:=coalesce(c.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
  rule_key:=case kind when 'flexible' then 'COMMERCIAL_ACQUISITION_FLEXIBLE' when 'essentiel' then 'COMMERCIAL_ACQUISITION_ESSENTIEL' when 'partenaire' then 'COMMERCIAL_ACQUISITION_PARTENAIRE' else null end;
  if rule_key is not null then select montant into amount from public.grille_remuneration where code_regle=rule_key and actif order by updated_at desc limit 1; end if;
  amount:=coalesce(amount,0);
  if existing_id is not null then
   if lower(coalesce(existing_status,''))<>'payee' then update public.commissions set profile_id=pid,client_id=c.id,montant_base=base_amount,montant_commission=amount,date_calcul=now(),taux_applique=0,annee_contrat=1 where id=existing_id; end if;
  elsif amount>0 then
   insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
   values(pid,p.plantation_id,'acquisition',base_amount,0,amount,coalesce(p.date_paiement::date,current_date),'validee',coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,c.id,0,1);
  end if;
  perform public.recalculer_portefeuilles_commissions(); return;
 end if;
 if upper(coalesce(p.type_paiement,''))<>'MENSUALITE' or kind in ('essentiel','inconnu') then return; end if;
 select id,statut into existing_id,existing_status from public.commissions where paiement_id=p.id and type_commission='recouvrement_mensuel' limit 1;
 if coalesce(p.numero_echeance,0)>0 then yr:=ceil(p.numero_echeance::numeric/12.0)::integer;
 elsif c.contrat_debut_at is not null then yr:=greatest(1,extract(year from age(coalesce(p.date_paiement::date,current_date),c.contrat_debut_at))::integer+1);
 else yr:=1; end if;
 yr:=greatest(1,least(3,yr));
 rule_key:=case when kind='flexible' then 'COMMERCIAL_REC_FLEXIBLE_AN'||yr::text else 'COMMERCIAL_REC_PARTENAIRE_AN'||yr::text end;
 select coalesce(taux_pourcentage,0) into rate from public.grille_remuneration where code_regle=rule_key and actif order by updated_at desc limit 1;
 base_amount:=coalesce(p.montant_paye,p.montant,0); amount:=round(base_amount*coalesce(rate,0)/100.0,2);
 if existing_id is not null then
  if lower(coalesce(existing_status,''))<>'payee' then update public.commissions set profile_id=pid,montant_base=base_amount,taux_commission=rate,montant_commission=amount,taux_applique=rate,annee_contrat=yr,date_calcul=now() where id=existing_id; end if;
 elsif amount>0 then
  insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
  values(pid,p.plantation_id,'recouvrement_mensuel',base_amount,rate,amount,coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,c.id,rate,yr);
 end if;
 perform public.recalculer_portefeuilles_commissions();
end; $function$;

create or replace function public.recalculer_commissions_depuis_grille()
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare p record; foncier_count integer:=0; technique_count integer:=0;
begin
 if not (private.is_global_admin(auth.uid()) or private.has_role(auth.uid(),'pdg') or private.has_role(auth.uid(),'dg')) then
  raise exception 'Accès réservé à la direction pour recalculer la rémunération.';
 end if;
 for p in select id from public.paiements where lower(coalesce(statut,''))='valide' loop
  perform public.compute_commission_for_paiement(p.id);
 end loop;
 update public.commissions c set montant_commission=round(coalesce(c.montant_base,0)*coalesce(g.montant,0),2),taux_commission=0,taux_applique=0,date_calcul=now()
 from public.grille_remuneration g where c.type_commission='mobilisation_fonciere' and c.statut in ('calculee','validee') and g.code_regle='MOBILISATEUR_FONCIER_PAR_HA' and g.actif;
 get diagnostics foncier_count=row_count;
 update public.commissions c set montant_base=g.montant,montant_commission=g.montant,taux_commission=0,taux_applique=0,date_calcul=now()
 from public.grille_remuneration g where c.type_commission='technique' and c.statut in ('calculee','validee') and g.code_regle='TECHNIQUE_MISE_EN_TERRE' and g.actif;
 get diagnostics technique_count=row_count;
 perform public.recalculer_portefeuilles_commissions();
 return jsonb_build_object('ok',true,'foncier_recalcule',foncier_count,'technique_recalcule',technique_count);
end; $function$;
revoke all on function public.recalculer_commissions_depuis_grille() from public;
grant execute on function public.recalculer_commissions_depuis_grille() to authenticated;


-- MIGRATION 20261014205526 | remove_portfolio_access_from_operations_role

-- Operations is not a financial role and must not see the wallet/commission page.
delete from public.role_permissions where role_code='responsable_operations' and permission_code in ('portefeuilles.view','commissions.view');


-- MIGRATION 20261014205737 | recalculate_inactive_foncier_technical_rules_as_zero
-- Portfolio access follows financial permissions, team membership and mobilization coverage zones.
create or replace function public.list_visible_portfolio_profiles()
returns table(id uuid,user_id uuid,nom_complet text,telephone text,equipe_id uuid,region_id uuid,poste text,actif boolean,roles text[],equipe jsonb,team_memberships jsonb)
language sql stable security definer set search_path to ''
as $function$
 select p.id,p.user_id,p.nom_complet,p.telephone,p.equipe_id,p.region_id,p.poste,p.actif,
  coalesce((select array_agg(ur.role order by ur.role) from public.user_roles ur where ur.user_id=p.user_id),array[]::text[]),
  case when t.id is null then null else jsonb_build_object('id',t.id,'type_equipe',t.type_equipe,'zone_couverture',t.zone_couverture) end,
  coalesce((select jsonb_agg(jsonb_build_object('profile_id',em.profile_id,'equipe_id',em.equipe_id,'equipe',jsonb_build_object('id',mt.id,'type_equipe',mt.type_equipe,'zone_couverture',mt.zone_couverture))) from public.equipe_membres em join public.equipes mt on mt.id=em.equipe_id where em.profile_id=p.id),'[]'::jsonb)
 from public.profiles p left join public.equipes t on t.id=p.equipe_id
 where (
  private.is_global_admin(auth.uid()) or private.has_role(auth.uid(),'pdg') or private.has_role(auth.uid(),'dg')
  or private.has_role(auth.uid(),'comptable')
  or private.has_role_permission('portefeuilles.manage_payouts')
  or private.has_role_permission('commissions.manage_payouts')
  or (p.user_id=auth.uid() and private.has_role_permission('commissions.view'))
  or (private.has_role(auth.uid(),'chef_equipe_technique') and exists(
    select 1 from public.profiles viewer join public.equipes et on lower(coalesce(et.type_equipe,'')) like '%technique%'
    where viewer.user_id=auth.uid() and ((viewer.equipe_id=et.id and p.equipe_id=et.id)
      or (exists(select 1 from public.equipe_membres vm where vm.profile_id=viewer.id and vm.equipe_id=et.id)
        and exists(select 1 from public.equipe_membres pm where pm.profile_id=p.id and pm.equipe_id=et.id)))
      and exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role='technicien')))
  or ((private.has_role(auth.uid(),'chef_equipe_commercial') or private.has_role(auth.uid(),'responsable_commercial')) and exists(
    select 1 from public.profiles viewer join public.equipes et on lower(coalesce(et.type_equipe,'')) like '%commercial%'
    where viewer.user_id=auth.uid() and ((viewer.equipe_id=et.id and p.equipe_id=et.id)
      or (exists(select 1 from public.equipe_membres vm where vm.profile_id=viewer.id and vm.equipe_id=et.id)
        and exists(select 1 from public.equipe_membres pm where pm.profile_id=p.id and pm.equipe_id=et.id)))
      and exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial'))))
  or (private.has_role(auth.uid(),'superviseur_mobilisation_fonciere') and exists(
    select 1 from public.profiles viewer where viewer.user_id=auth.uid() and (
      (exists(select 1 from public.equipe_membres vm join public.equipes vt on vt.id=vm.equipe_id where vm.profile_id=viewer.id and nullif(trim(vt.zone_couverture),'') is not null)
       and exists(select 1 from public.equipe_membres vm join public.equipes vt on vt.id=vm.equipe_id join public.equipe_membres pm on pm.equipe_id=vt.id where vm.profile_id=viewer.id and nullif(trim(vt.zone_couverture),'') is not null and pm.profile_id=p.id))
      or (not exists(select 1 from public.equipe_membres vm join public.equipes vt on vt.id=vm.equipe_id where vm.profile_id=viewer.id and nullif(trim(vt.zone_couverture),'') is not null)
          and viewer.region_id is not null and viewer.region_id=p.region_id)))
    and exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role='mobilisateur_foncier'))
 ) order by p.nom_complet;
$function$;
revoke all on function public.list_visible_portfolio_profiles() from public;
grant execute on function public.list_visible_portfolio_profiles() to authenticated;

-- Recalculate existing unpaid commercial commissions from the editable rule codes.
create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare p record; c record; pid uuid; amount numeric:=0; base_amount numeric:=0; rate numeric:=0; offer text; kind text; existing_id uuid; existing_status text; yr integer:=1; rule_key text;
begin
 select * into p from public.paiements where id=p_paiement_id;
 if not found or lower(coalesce(p.statut,''))<>'valide' then return; end if;
 select id,commercial_id,formule_code,famille_offre,formule_nom,montant_total_contrat,contrat_debut_at into c from public.clients where id=p.client_id;
 if not found or c.commercial_id is null then return; end if;
 select id into pid from public.profiles where user_id=c.commercial_id and actif=true limit 1;
 if pid is null or not private.is_commercial_assignable(c.commercial_id) then return; end if;
 offer:=upper(concat_ws(' ',c.formule_code,c.famille_offre,c.formule_nom));
 if offer like '%FLEXIBLE%' then kind:='flexible';
 elsif offer like '%ESSENTIEL%' or offer like '%PALMTERROIR%' then kind:='essentiel';
 elsif offer like '%PALMINVEST%' or offer like '%TERRAPALM%' or offer like '%TERRA PALM%' then kind:='partenaire';
 else kind:='inconnu'; end if;
 if coalesce(p.est_paiement_initial,false) or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
  select id,statut into existing_id,existing_status from public.commissions where paiement_id=p.id and type_commission='acquisition' limit 1;
  base_amount:=coalesce(c.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
  rule_key:=case kind when 'flexible' then 'COMMERCIAL_ACQUISITION_FLEXIBLE' when 'essentiel' then 'COMMERCIAL_ACQUISITION_ESSENTIEL' when 'partenaire' then 'COMMERCIAL_ACQUISITION_PARTENAIRE' else null end;
  if rule_key is not null then select montant into amount from public.grille_remuneration where code_regle=rule_key and actif order by updated_at desc limit 1; end if;
  amount:=coalesce(amount,0);
  if existing_id is not null then
   if lower(coalesce(existing_status,''))<>'payee' then update public.commissions set profile_id=pid,client_id=c.id,montant_base=base_amount,montant_commission=amount,date_calcul=now(),taux_applique=0,annee_contrat=1 where id=existing_id; end if;
  elsif amount>0 then
   insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
   values(pid,p.plantation_id,'acquisition',base_amount,0,amount,coalesce(p.date_paiement::date,current_date),'validee',coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,c.id,0,1);
  end if;
  perform public.recalculer_portefeuilles_commissions(); return;
 end if;
 if upper(coalesce(p.type_paiement,''))<>'MENSUALITE' or kind in ('essentiel','inconnu') then return; end if;
 select id,statut into existing_id,existing_status from public.commissions where paiement_id=p.id and type_commission='recouvrement_mensuel' limit 1;
 if coalesce(p.numero_echeance,0)>0 then yr:=ceil(p.numero_echeance::numeric/12.0)::integer;
 elsif c.contrat_debut_at is not null then yr:=greatest(1,extract(year from age(coalesce(p.date_paiement::date,current_date),c.contrat_debut_at))::integer+1);
 else yr:=1; end if;
 yr:=greatest(1,least(3,yr));
 rule_key:=case when kind='flexible' then 'COMMERCIAL_REC_FLEXIBLE_AN'||yr::text else 'COMMERCIAL_REC_PARTENAIRE_AN'||yr::text end;
 select coalesce(taux_pourcentage,0) into rate from public.grille_remuneration where code_regle=rule_key and actif order by updated_at desc limit 1;
 base_amount:=coalesce(p.montant_paye,p.montant,0); amount:=round(base_amount*coalesce(rate,0)/100.0,2);
 if existing_id is not null then
  if lower(coalesce(existing_status,''))<>'payee' then update public.commissions set profile_id=pid,montant_base=base_amount,taux_commission=rate,montant_commission=amount,taux_applique=rate,annee_contrat=yr,date_calcul=now() where id=existing_id; end if;
 elsif amount>0 then
  insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
  values(pid,p.plantation_id,'recouvrement_mensuel',base_amount,rate,amount,coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,c.id,rate,yr);
 end if;
 perform public.recalculer_portefeuilles_commissions();
end; $function$;

create or replace function public.recalculer_commissions_depuis_grille()
returns jsonb language plpgsql security definer set search_path to 'public' as $function$
declare p record; foncier_count integer:=0; technique_count integer:=0;
begin
 if not (private.is_global_admin(auth.uid()) or private.has_role(auth.uid(),'pdg') or private.has_role(auth.uid(),'dg')) then
  raise exception 'Accès réservé à la direction pour recalculer la rémunération.';
 end if;
 for p in select id from public.paiements where lower(coalesce(statut,''))='valide' loop
  perform public.compute_commission_for_paiement(p.id);
 end loop;
 update public.commissions c set
  montant_commission=round(coalesce(c.montant_base,0)*coalesce((select g.montant from public.grille_remuneration g where g.code_regle='MOBILISATEUR_FONCIER_PAR_HA' and g.actif limit 1),0),2),
  taux_commission=0,taux_applique=0,date_calcul=now()
 where c.type_commission='mobilisation_fonciere' and c.statut in ('calculee','validee');
 get diagnostics foncier_count=row_count;
 update public.commissions c set
  montant_base=coalesce((select g.montant from public.grille_remuneration g where g.code_regle='TECHNIQUE_MISE_EN_TERRE' and g.actif limit 1),0),
  montant_commission=coalesce((select g.montant from public.grille_remuneration g where g.code_regle='TECHNIQUE_MISE_EN_TERRE' and g.actif limit 1),0),
  taux_commission=0,taux_applique=0,date_calcul=now()
 where c.type_commission='technique' and c.statut in ('calculee','validee');
 get diagnostics technique_count=row_count;
 perform public.recalculer_portefeuilles_commissions();
 return jsonb_build_object('ok',true,'foncier_recalcule',foncier_count,'technique_recalcule',technique_count);
end; $function$;
revoke all on function public.recalculer_commissions_depuis_grille() from public;
grant execute on function public.recalculer_commissions_depuis_grille() to authenticated;

-- Operations is not a financial role and must not see the wallet/commission page.
delete from public.role_permissions where role_code='responsable_operations' and permission_code in ('portefeuilles.view','commissions.view');


-- MIGRATION 20261014210349 | fix_team_management_global_admin_rls
-- Team management must honor the same global administrator rule as team membership.
-- The previous equipes ALL policy only checked the permission matrix, which could
-- deny PDG/DG users even though the CRM grants them global administration.
drop policy if exists "CRM equipes manage by parameter permission" on public.equipes;

create policy "CRM equipes manage by parameter permission"
on public.equipes
for all
to authenticated
using (
  private.has_role_permission('parametres.manage_teams')
  or private.is_global_admin(auth.uid())
  or private.has_role(auth.uid(), 'pdg')
  or private.has_role(auth.uid(), 'dg')
)
with check (
  private.has_role_permission('parametres.manage_teams')
  or private.is_global_admin(auth.uid())
  or private.has_role(auth.uid(), 'pdg')
  or private.has_role(auth.uid(), 'dg')
);


-- MIGRATION 20261014210916 | secure_client_summary_view_rls
ALTER VIEW public.v_client_synthese SET (security_invoker = true);
REVOKE ALL ON TABLE public.v_client_synthese FROM anon;
GRANT SELECT ON TABLE public.v_client_synthese TO authenticated;

-- MIGRATION 20261014211250 | restrict_anonymous_crm_api_privileges
-- Restrict anonymous Data API privileges to the explicit public-facing CRM workflows.
-- RLS remains enabled; these grants are an additional least-privilege layer.
revoke all privileges on all tables in schema public from anon;

-- Public forms may submit new leads and account requests only.
grant insert on table public.leads to anon;
grant insert on table public.account_requests to anon;

-- Public-facing geography selectors and active public catalog labels.
grant select on table
  public.districts,
  public.regions,
  public.departements,
  public.sous_prefectures,
  public.villages,
  public.campements,
  public.promotions,
  public.referentiels_systeme
to anon;

-- Geography views are SECURITY INVOKER and therefore require explicit access
-- to both the views and the underlying active geography tables above.
grant select on table
  public.v_geo_districts,
  public.v_geo_regions,
  public.v_geo_departements,
  public.v_geo_sous_prefectures,
  public.v_geo_villages,
  public.v_geo_campements
to anon;


-- MIGRATION 20261014211327 | restore_missing_crm_foreign_keys
-- Restore missing relational constraints after confirming there are no orphan rows.
alter table public.account_requests
  add constraint account_requests_sous_prefecture_id_fkey
  foreign key (sous_prefecture_id) references public.sous_prefectures(id)
  on delete set null not valid;
alter table public.account_requests validate constraint account_requests_sous_prefecture_id_fkey;

alter table public.acquisition_lots
  add constraint acquisition_lots_client_id_fkey
  foreign key (client_id) references public.clients(id)
  not valid;
alter table public.acquisition_lots validate constraint acquisition_lots_client_id_fkey;

alter table public.kkiapay_events
  add constraint kkiapay_events_paiement_id_fkey
  foreign key (paiement_id) references public.paiements(id)
  on delete set null not valid;
alter table public.kkiapay_events validate constraint kkiapay_events_paiement_id_fkey;

alter table public.profiles
  add constraint profiles_district_id_fkey
  foreign key (district_id) references public.districts(id)
  on delete set null not valid;
alter table public.profiles validate constraint profiles_district_id_fkey;

alter table public.profiles
  add constraint profiles_region_id_fkey
  foreign key (region_id) references public.regions(id)
  on delete set null not valid;
alter table public.profiles validate constraint profiles_region_id_fkey;

alter table public.tickets_techniques
  add constraint tickets_techniques_region_id_fkey
  foreign key (region_id) references public.regions(id)
  on delete set null not valid;
alter table public.tickets_techniques validate constraint tickets_techniques_region_id_fkey;


-- MIGRATION 20261014211455 | store_demo_client_classification_in_db
-- Store demo-record classification as data instead of coupling business metrics to a hard-coded client code.
alter table public.clients
  add column if not exists is_demo boolean not null default false;

update public.clients
set is_demo = true
where id_unique = 'AC-DEMO'
  and is_demo is distinct from true;

comment on column public.clients.is_demo is
  'True only for synthetic/demo client records; excluded from production business KPIs.';


-- MIGRATION 20261014211932 | auto_link_auth_accounts_to_existing_clients
-- Automatically link a newly created Auth account to one unlinked, matching CRM client.
-- A match must be unambiguous and based on a stable identifier, never name alone.
CREATE OR REPLACE FUNCTION private.link_existing_client_to_auth_user(
  p_user_id uuid,
  p_email text,
  p_phone text,
  p_whatsapp text,
  p_name text,
  p_piece text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_client_id uuid;
  v_match_count integer := 0;
  v_name text := lower(regexp_replace(trim(coalesce(p_name, '')), '[[:space:]]+', ' ', 'g'));
  v_email text := lower(trim(coalesce(p_email, '')));
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_whatsapp text := regexp_replace(coalesce(p_whatsapp, ''), '[^0-9]', '', 'g');
  v_piece text := lower(trim(coalesce(p_piece, '')));
BEGIN
  IF p_user_id IS NULL THEN
    RETURN NULL;
  END IF;

  -- Do not steal a record already linked to another account, and never attach demo/internal rows.
  WITH candidates AS (
    SELECT c.id
    FROM public.clients c
    WHERE c.user_id IS NULL
      AND coalesce(c.is_demo, false) = false
      AND coalesce(c.is_internal, false) = false
      AND (
        (
          v_email <> ''
          AND lower(trim(coalesce(c.email, ''))) = v_email
          AND (
            v_name = ''
            OR lower(regexp_replace(trim(coalesce(
              nullif(c.nom_complet, ''),
              nullif(concat_ws(' ', c.nom_famille, c.prenoms), ''),
              c.nom,
              ''
            )), '[[:space:]]+', ' ', 'g')) = v_name
          )
        )
        OR (
          v_name <> ''
          AND (
            lower(regexp_replace(trim(coalesce(
              nullif(c.nom_complet, ''),
              nullif(concat_ws(' ', c.nom_famille, c.prenoms), ''),
              c.nom,
              ''
            )), '[[:space:]]+', ' ', 'g')) = v_name
          )
          AND v_phone <> ''
          AND v_phone IN (
            regexp_replace(coalesce(c.telephone, ''), '[^0-9]', '', 'g'),
            regexp_replace(coalesce(c.whatsapp, ''), '[^0-9]', '', 'g')
          )
        )
        OR (
          v_name <> ''
          AND v_piece <> ''
          AND lower(regexp_replace(trim(coalesce(
            nullif(c.nom_complet, ''),
            nullif(concat_ws(' ', c.nom_famille, c.prenoms), ''),
            c.nom,
            ''
          )), '[[:space:]]+', ' ', 'g')) = v_name
          AND lower(trim(coalesce(c.numero_piece, ''))) = v_piece
        )
        OR (
          v_name <> ''
          AND v_whatsapp <> ''
          AND lower(regexp_replace(trim(coalesce(
            nullif(c.nom_complet, ''),
            nullif(concat_ws(' ', c.nom_famille, c.prenoms), ''),
            c.nom,
            ''
          )), '[[:space:]]+', ' ', 'g')) = v_name
          AND v_whatsapp IN (
            regexp_replace(coalesce(c.telephone, ''), '[^0-9]', '', 'g'),
            regexp_replace(coalesce(c.whatsapp, ''), '[^0-9]', '', 'g')
          )
        )
      )
  )
  SELECT count(*)::integer, (array_agg(id))[1]
    INTO v_match_count, v_client_id
  FROM candidates;

  -- Ambiguous or absent matches must never be guessed.
  IF v_match_count <> 1 THEN
    RETURN NULL;
  END IF;

  UPDATE public.clients
     SET user_id = p_user_id,
         updated_at = now()
   WHERE id = v_client_id
     AND user_id IS NULL;

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  RETURN v_client_id;
END;
$$;

REVOKE ALL ON FUNCTION private.link_existing_client_to_auth_user(uuid,text,text,text,text,text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = 'public'
AS $function$
DECLARE
  v_username text;
  v_pending boolean;
  v_existing_profile uuid;
  v_meta_name text;
  v_meta_phone text;
  v_meta_whatsapp text;
  v_meta_piece text;
  v_previous_internal text;
BEGIN
  v_username := lower(trim(coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1))));
  v_pending := nullif(new.raw_user_meta_data->>'pending_role', '') IS NOT NULL;
  v_existing_profile := nullif(new.raw_user_meta_data->>'existing_profile_id','')::uuid;

  v_meta_name := lower(regexp_replace(trim(coalesce(
    new.raw_user_meta_data->>'nom_complet',
    new.raw_user_meta_data->>'full_name',
    new.raw_user_meta_data->>'name',
    ''
  )), '[[:space:]]+', ' ', 'g'));
  v_meta_phone := regexp_replace(coalesce(new.phone, new.raw_user_meta_data->>'telephone', ''), '[^0-9]', '', 'g');
  v_meta_whatsapp := regexp_replace(coalesce(new.raw_user_meta_data->>'whatsapp', ''), '[^0-9]', '', 'g');
  v_meta_piece := lower(trim(coalesce(
    new.raw_user_meta_data->>'numero_piece_identite',
    new.raw_user_meta_data->>'identity_document_number',
    ''
  )));

  -- 1. Explicit profile id supplied by an authorized creation flow.
  IF v_existing_profile IS NULL AND new.email IS NOT NULL THEN
    SELECT p.id INTO v_existing_profile
    FROM public.profiles p
    WHERE p.user_id IS NULL
      AND lower(trim(coalesce(p.email,''))) = lower(trim(new.email))
    ORDER BY p.created_at ASC
    LIMIT 1;
  END IF;

  -- 2. Reconcile a pre-existing staff profile only when name and an independent identifier agree.
  IF v_existing_profile IS NULL AND v_meta_name <> '' THEN
    SELECT p.id INTO v_existing_profile
    FROM public.profiles p
    WHERE p.user_id IS NULL
      AND lower(regexp_replace(trim(coalesce(p.nom_complet,'')), '[[:space:]]+', ' ', 'g')) = v_meta_name
      AND (
        (new.email IS NOT NULL AND lower(trim(coalesce(p.email,''))) = lower(trim(new.email)))
        OR (v_meta_phone <> '' AND v_meta_phone IN (
          regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'),
          regexp_replace(coalesce(p.whatsapp,''), '[^0-9]', '', 'g')
        ))
        OR (v_meta_whatsapp <> '' AND v_meta_whatsapp IN (
          regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'),
          regexp_replace(coalesce(p.whatsapp,''), '[^0-9]', '', 'g')
        ))
        OR (v_meta_piece <> '' AND lower(trim(coalesce(p.numero_piece_identite,''))) = v_meta_piece)
      )
    ORDER BY p.created_at ASC
    LIMIT 1;
  END IF;

  IF v_existing_profile IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.profiles WHERE id = v_existing_profile AND user_id IS NULL) THEN
    -- These profile guards intentionally protect user_id from normal client-side updates.
    -- Temporarily mark this trusted Auth trigger update as internal so they do not undo it.
    v_previous_internal := current_setting('app.internal_coverage_sync', true);
    PERFORM set_config('app.internal_coverage_sync', 'true', true);

    UPDATE public.profiles
       SET user_id = new.id,
           email = coalesce(new.email, email),
           nom_complet = coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''), nom_complet),
           username = coalesce(nullif(v_username,''), username),
           actif = CASE WHEN v_pending THEN false ELSE actif END
     WHERE id = v_existing_profile
       AND user_id IS NULL;

    PERFORM set_config('app.internal_coverage_sync', coalesce(v_previous_internal, 'false'), true);

    PERFORM private.link_existing_client_to_auth_user(
      new.id, new.email, v_meta_phone, v_meta_whatsapp, v_meta_name, v_meta_piece
    );
    RETURN new;
  END IF;

  INSERT INTO public.profiles (id,user_id,email,nom_complet,username,actif)
  VALUES (
    new.id,
    new.id,
    new.email,
    coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''), split_part(new.email,'@',1)),
    v_username,
    NOT v_pending
  )
  ON CONFLICT (id) DO UPDATE
    SET user_id = excluded.user_id,
        email = excluded.email,
        nom_complet = excluded.nom_complet,
        username = excluded.username,
        actif = CASE WHEN v_pending THEN false ELSE public.profiles.actif END;

  PERFORM private.link_existing_client_to_auth_user(
    new.id, new.email, v_meta_phone, v_meta_whatsapp, v_meta_name, v_meta_piece
  );

  RETURN new;
END;
$function$;


-- MIGRATION 20261014211933 | remove_demo_account_traces
-- AgriCapital CRM has no demo accounts. Remove demo-only schema, guards and fields.
-- Keep v_client_synthese functional while removing its unused demo_access_code dependency.
do $$
declare
  view_sql text;
  trigger_row record;
begin
  view_sql := pg_get_viewdef('public.v_client_synthese'::regclass, true);
  view_sql := replace(view_sql, E'            c_1.demo_access_code,\n', '');
  if position('demo_access_code' in view_sql) > 0 then
    raise exception 'Unexpected remaining demo_access_code dependency in v_client_synthese';
  end if;
  execute 'create or replace view public.v_client_synthese as ' || view_sql;

  for trigger_row in
    select distinct n.nspname as schema_name, c.relname as table_name
    from pg_trigger t
    join pg_class c on c.oid = t.tgrelid
    join pg_namespace n on n.oid = c.relnamespace
    where t.tgname = 'trg_block_demo_writes'
      and not t.tgisinternal
      and n.nspname = 'public'
  loop
    execute format('drop trigger if exists %I on %I.%I', 'trg_block_demo_writes', trigger_row.schema_name, trigger_row.table_name);
  end loop;
end $$;

drop function if exists public.block_demo_writes();
drop function if exists public.is_demo(uuid);

alter table public.clients drop column if exists demo_access_code;
alter table public.clients drop column if exists is_demo;

comment on table public.clients is 'AgriCapital CRM client records; no demo-account classification.';


-- MIGRATION 20261014211953 | harden_internal_auto_account_link
-- Use a dedicated transaction-local marker for trusted account-link operations.
CREATE OR REPLACE FUNCTION public.guard_profiles_sensitive_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF current_setting('app.internal_coverage_sync', true)='true'
     OR current_setting('app.internal_account_link', true)='true'
     OR public.is_admin(auth.uid()) THEN
    RETURN NEW;
  END IF;
  NEW.user_id:=OLD.user_id;
  NEW.taux_commission:=OLD.taux_commission;
  NEW.poste:=OLD.poste;
  NEW.equipe_id:=OLD.equipe_id;
  NEW.actif:=OLD.actif;
  NEW.district_id:=OLD.district_id;
  NEW.region_id:=OLD.region_id;
  NEW.departement:=OLD.departement;
  NEW.relation_rh:=OLD.relation_rh;
  NEW.username:=OLD.username;
  NEW.email:=OLD.email;
  NEW.telephone:=OLD.telephone;
  NEW.telephone_indicatif:=OLD.telephone_indicatif;
  NEW.telephone_local:=OLD.telephone_local;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.prevent_profile_privilege_escalation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF current_setting('app.internal_coverage_sync', true)='true'
     OR current_setting('app.internal_account_link', true)='true'
     OR public.is_admin(auth.uid()) THEN
    RETURN NEW;
  END IF;
  NEW.taux_commission:=OLD.taux_commission;
  NEW.actif:=OLD.actif;
  NEW.equipe_id:=OLD.equipe_id;
  NEW.poste:=OLD.poste;
  NEW.district_id:=OLD.district_id;
  NEW.region_id:=OLD.region_id;
  NEW.departement:=OLD.departement;
  NEW.user_id:=OLD.user_id;
  NEW.username:=OLD.username;
  NEW.relation_rh:=OLD.relation_rh;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.validate_client_commercial()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF current_setting('app.internal_account_link', true)='true' THEN
    RETURN NEW;
  END IF;
  IF NEW.commercial_id IS NOT NULL AND NOT private.is_commercial_assignable(NEW.commercial_id) THEN
    RAISE EXCEPTION 'Le commercial sélectionné est inactif ou ne possède aucun rôle commercial autorisé.';
  END IF;
  IF NEW.commercial_id IS NOT NULL AND NOT private.can_assign_commercial_to(auth.uid(), NEW.commercial_id) THEN
    RAISE EXCEPTION 'Vous ne pouvez pas attribuer ce Client à ce commercial.';
  END IF;
  IF auth.uid() IS NOT NULL THEN
    NEW.updated_by := auth.uid();
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.link_existing_client_to_auth_user(
  p_user_id uuid,
  p_email text,
  p_phone text,
  p_whatsapp text,
  p_name text,
  p_piece text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_client_id uuid;
  v_match_count integer := 0;
  v_name text := lower(regexp_replace(trim(coalesce(p_name, '')), '[[:space:]]+', ' ', 'g'));
  v_email text := lower(trim(coalesce(p_email, '')));
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_whatsapp text := regexp_replace(coalesce(p_whatsapp, ''), '[^0-9]', '', 'g');
  v_piece text := lower(trim(coalesce(p_piece, '')));
  v_previous_internal text;
BEGIN
  IF p_user_id IS NULL THEN
    RETURN NULL;
  END IF;

  WITH candidates AS (
    SELECT c.id
    FROM public.clients c
    WHERE c.user_id IS NULL
      AND coalesce(c.is_demo, false) = false
      AND coalesce(c.is_internal, false) = false
      AND (
        (
          v_email <> ''
          AND lower(trim(coalesce(c.email, ''))) = v_email
          AND (
            v_name = ''
            OR lower(regexp_replace(trim(coalesce(
              nullif(c.nom_complet, ''),
              nullif(concat_ws(' ', c.nom_famille, c.prenoms), ''),
              c.nom,
              ''
            )), '[[:space:]]+', ' ', 'g')) = v_name
          )
        )
        OR (
          v_name <> ''
          AND lower(regexp_replace(trim(coalesce(
            nullif(c.nom_complet, ''),
            nullif(concat_ws(' ', c.nom_famille, c.prenoms), ''),
            c.nom,
            ''
          )), '[[:space:]]+', ' ', 'g')) = v_name
          AND v_phone <> ''
          AND v_phone IN (
            regexp_replace(coalesce(c.telephone, ''), '[^0-9]', '', 'g'),
            regexp_replace(coalesce(c.whatsapp, ''), '[^0-9]', '', 'g')
          )
        )
        OR (
          v_name <> ''
          AND v_piece <> ''
          AND lower(regexp_replace(trim(coalesce(
            nullif(c.nom_complet, ''),
            nullif(concat_ws(' ', c.nom_famille, c.prenoms), ''),
            c.nom,
            ''
          )), '[[:space:]]+', ' ', 'g')) = v_name
          AND lower(trim(coalesce(c.numero_piece, ''))) = v_piece
        )
        OR (
          v_name <> ''
          AND v_whatsapp <> ''
          AND lower(regexp_replace(trim(coalesce(
            nullif(c.nom_complet, ''),
            nullif(concat_ws(' ', c.nom_famille, c.prenoms), ''),
            c.nom,
            ''
          )), '[[:space:]]+', ' ', 'g')) = v_name
          AND v_whatsapp IN (
            regexp_replace(coalesce(c.telephone, ''), '[^0-9]', '', 'g'),
            regexp_replace(coalesce(c.whatsapp, ''), '[^0-9]', '', 'g')
          )
        )
      )
  )
  SELECT count(*)::integer, (array_agg(id))[1]
    INTO v_match_count, v_client_id
  FROM candidates;

  IF v_match_count <> 1 THEN
    RETURN NULL;
  END IF;

  v_previous_internal := current_setting('app.internal_account_link', true);
  PERFORM set_config('app.internal_account_link', 'true', true);

  UPDATE public.clients
     SET user_id = p_user_id,
         updated_at = now()
   WHERE id = v_client_id
     AND user_id IS NULL;

  PERFORM set_config('app.internal_account_link', coalesce(v_previous_internal, 'false'), true);

  IF NOT FOUND THEN
    RETURN NULL;
  END IF;
  RETURN v_client_id;
END;
$$;

REVOKE ALL ON FUNCTION private.link_existing_client_to_auth_user(uuid,text,text,text,text,text) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = 'public'
AS $function$
DECLARE
  v_username text;
  v_pending boolean;
  v_existing_profile uuid;
  v_meta_name text;
  v_meta_phone text;
  v_meta_whatsapp text;
  v_meta_piece text;
  v_previous_internal text;
BEGIN
  v_username := lower(trim(coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1))));
  v_pending := nullif(new.raw_user_meta_data->>'pending_role', '') IS NOT NULL;
  v_existing_profile := nullif(new.raw_user_meta_data->>'existing_profile_id','')::uuid;

  v_meta_name := lower(regexp_replace(trim(coalesce(
    new.raw_user_meta_data->>'nom_complet',
    new.raw_user_meta_data->>'full_name',
    new.raw_user_meta_data->>'name',
    ''
  )), '[[:space:]]+', ' ', 'g'));
  v_meta_phone := regexp_replace(coalesce(new.phone, new.raw_user_meta_data->>'telephone', ''), '[^0-9]', '', 'g');
  v_meta_whatsapp := regexp_replace(coalesce(new.raw_user_meta_data->>'whatsapp', ''), '[^0-9]', '', 'g');
  v_meta_piece := lower(trim(coalesce(
    new.raw_user_meta_data->>'numero_piece_identite',
    new.raw_user_meta_data->>'identity_document_number',
    ''
  )));

  IF v_existing_profile IS NULL AND new.email IS NOT NULL THEN
    SELECT p.id INTO v_existing_profile
    FROM public.profiles p
    WHERE p.user_id IS NULL
      AND lower(trim(coalesce(p.email,''))) = lower(trim(new.email))
    ORDER BY p.created_at ASC
    LIMIT 1;
  END IF;

  IF v_existing_profile IS NULL AND v_meta_name <> '' THEN
    SELECT p.id INTO v_existing_profile
    FROM public.profiles p
    WHERE p.user_id IS NULL
      AND lower(regexp_replace(trim(coalesce(p.nom_complet,'')), '[[:space:]]+', ' ', 'g')) = v_meta_name
      AND (
        (new.email IS NOT NULL AND lower(trim(coalesce(p.email,''))) = lower(trim(new.email)))
        OR (v_meta_phone <> '' AND v_meta_phone IN (
          regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'),
          regexp_replace(coalesce(p.whatsapp,''), '[^0-9]', '', 'g')
        ))
        OR (v_meta_whatsapp <> '' AND v_meta_whatsapp IN (
          regexp_replace(coalesce(p.telephone,''), '[^0-9]', '', 'g'),
          regexp_replace(coalesce(p.whatsapp,''), '[^0-9]', '', 'g')
        ))
        OR (v_meta_piece <> '' AND lower(trim(coalesce(p.numero_piece_identite,''))) = v_meta_piece)
      )
    ORDER BY p.created_at ASC
    LIMIT 1;
  END IF;

  IF v_existing_profile IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.profiles WHERE id = v_existing_profile AND user_id IS NULL) THEN
    v_previous_internal := current_setting('app.internal_account_link', true);
    PERFORM set_config('app.internal_account_link', 'true', true);

    UPDATE public.profiles
       SET user_id = new.id,
           email = coalesce(new.email, email),
           nom_complet = coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''), nom_complet),
           username = coalesce(nullif(v_username,''), username),
           actif = CASE WHEN v_pending THEN false ELSE actif END
     WHERE id = v_existing_profile
       AND user_id IS NULL;

    PERFORM set_config('app.internal_account_link', coalesce(v_previous_internal, 'false'), true);

    PERFORM private.link_existing_client_to_auth_user(
      new.id, new.email, v_meta_phone, v_meta_whatsapp, v_meta_name, v_meta_piece
    );
    RETURN new;
  END IF;

  INSERT INTO public.profiles (id,user_id,email,nom_complet,username,actif)
  VALUES (
    new.id,
    new.id,
    new.email,
    coalesce(nullif(new.raw_user_meta_data->>'nom_complet',''), split_part(new.email,'@',1)),
    v_username,
    NOT v_pending
  )
  ON CONFLICT (id) DO UPDATE
    SET user_id = excluded.user_id,
        email = excluded.email,
        nom_complet = excluded.nom_complet,
        username = excluded.username,
        actif = CASE WHEN v_pending THEN false ELSE public.profiles.actif END;

  PERFORM private.link_existing_client_to_auth_user(
    new.id, new.email, v_meta_phone, v_meta_whatsapp, v_meta_name, v_meta_piece
  );

  RETURN new;
END;
$function$;

-- MIGRATION 20261014213241 | restrict_reassignment_to_technical_roles
CREATE OR REPLACE FUNCTION private.can_assign_technician_to(_actor uuid, _target_profile uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT _target_profile IS NOT NULL
    AND EXISTS (
      SELECT 1
      FROM public.profiles t
      JOIN public.user_roles ur ON ur.user_id = t.user_id
      WHERE t.id = _target_profile
        AND coalesce(t.actif, false) = true
        AND ur.role IN ('technicien', 'chef_equipe_technique', 'responsable_technique')
    )
    AND (
      private.is_global_admin(_actor)
      OR private.has_role(_actor, 'responsable_operations')
      OR _actor = (SELECT user_id FROM public.profiles WHERE id = _target_profile)
      OR (
        private.has_role(_actor, 'chef_equipe_technique')
        AND (
          EXISTS (
            SELECT 1
            FROM public.profiles a, public.profiles t
            WHERE a.user_id = _actor
              AND t.id = _target_profile
              AND (
                (a.equipe_id IS NOT NULL AND a.equipe_id = t.equipe_id)
                OR (a.district_id IS NOT NULL AND a.district_id = t.district_id)
                OR (a.region_id IS NOT NULL AND a.region_id = t.region_id)
              )
          )
          OR EXISTS (
            SELECT 1
            FROM public.zone_assignments z
            JOIN public.profiles t ON t.id = _target_profile
            WHERE z.user_id = _actor
              AND (
                (z.zone_type = 'region' AND z.zone_id = t.region_id)
                OR (z.zone_type = 'district' AND z.zone_id = t.district_id)
                OR (
                  z.zone_type = 'departement'
                  AND EXISTS (
                    SELECT 1 FROM public.departements d
                    WHERE d.id = z.zone_id AND d.region_id = t.region_id
                  )
                )
              )
          )
        )
      )
    );
$function$;

CREATE OR REPLACE FUNCTION public.list_assignable_technicians()
RETURNS TABLE(id uuid, nom_complet text, user_id uuid, equipe_id uuid, region_id uuid)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN RETURN; END IF;
  IF NOT (
    private.is_global_admin(auth.uid())
    OR private.has_role(auth.uid(), 'responsable_operations')
    OR private.has_role(auth.uid(), 'chef_equipe_technique')
  ) THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT DISTINCT p.id, p.nom_complet, p.user_id, p.equipe_id, p.region_id
  FROM public.profiles p
  JOIN public.user_roles ur ON ur.user_id = p.user_id
  WHERE p.actif IS TRUE
    AND ur.role IN ('technicien', 'chef_equipe_technique', 'responsable_technique')
    AND private.can_assign_technician_to(auth.uid(), p.id)
  ORDER BY p.nom_complet;
END;
$function$;

-- MIGRATION 20261014213435 | fix_zone_assignment_global_admin_rls
-- Allow authorized geography managers (including PDG/DG global admins) to manage zone assignments.
-- Keep the restriction server-side; do not grant blanket write access to every authenticated user.
DROP POLICY IF EXISTS "CRM manage zone assignments by geo permission" ON public.zone_assignments;

CREATE POLICY "CRM manage zone assignments by geo permission"
ON public.zone_assignments
FOR ALL
TO authenticated
USING (
  private.has_role_permission('parametres.manage_geo')
  OR private.is_global_admin(auth.uid())
)
WITH CHECK (
  private.has_role_permission('parametres.manage_geo')
  OR private.is_global_admin(auth.uid())
);

-- MIGRATION 20261014214431 | simplify_offer_commissions
UPDATE public.grille_remuneration SET montant=10000,taux_pourcentage=NULL,annee_application=1,description='Palme Invest / Terra Palm — commission de vente unique',actif=true,updated_at=now() WHERE code_regle='COMMERCIAL_ACQUISITION_PARTENAIRE';
UPDATE public.grille_remuneration SET montant=NULL,taux_pourcentage=2.5,annee_application=1,description='Palme Invest / Terra Palm — recouvrement mensuel année 1',actif=true,updated_at=now() WHERE code_regle='COMMERCIAL_REC_PARTENAIRE_AN1';
UPDATE public.grille_remuneration SET montant=NULL,taux_pourcentage=2.0,annee_application=2,description='Palme Invest / Terra Palm — recouvrement mensuel année 2',actif=true,updated_at=now() WHERE code_regle='COMMERCIAL_REC_PARTENAIRE_AN2';
UPDATE public.grille_remuneration SET montant=NULL,taux_pourcentage=1.5,annee_application=3,description='Palme Invest / Terra Palm — recouvrement mensuel année 3',actif=true,updated_at=now() WHERE code_regle='COMMERCIAL_REC_PARTENAIRE_AN3';
UPDATE public.grille_remuneration SET montant=15000,taux_pourcentage=NULL,annee_application=1,description='PalmTerroir — formule essentielle, commission de vente unique',actif=true,updated_at=now() WHERE code_regle='COMMERCIAL_ACQUISITION_ESSENTIEL';
UPDATE public.grille_remuneration SET montant=7000,taux_pourcentage=NULL,annee_application=1,description='PalmTerroir — formule flexible, commission de vente unique',actif=true,updated_at=now() WHERE code_regle='COMMERCIAL_ACQUISITION_FLEXIBLE';
INSERT INTO public.grille_remuneration(role_cible,type_remuneration,montant,taux_pourcentage,annee_application,description,actif,code_regle)
SELECT 'commercial','recouvrement_mensuel',NULL,2.5,1,'PalmTerroir — formule flexible, commission sur chaque mensualité',true,'COMMERCIAL_REC_FLEXIBLE'
WHERE NOT EXISTS(SELECT 1 FROM public.grille_remuneration WHERE code_regle='COMMERCIAL_REC_FLEXIBLE');
UPDATE public.grille_remuneration SET montant=NULL,taux_pourcentage=2.5,annee_application=1,description='PalmTerroir — formule flexible, commission sur chaque mensualité',actif=true,updated_at=now() WHERE code_regle='COMMERCIAL_REC_FLEXIBLE';
UPDATE public.grille_remuneration SET actif=false,updated_at=now() WHERE code_regle IN ('COMMERCIAL_REC_FLEXIBLE_AN1','COMMERCIAL_REC_FLEXIBLE_AN2','COMMERCIAL_REC_FLEXIBLE_AN3');
UPDATE public.grille_remuneration SET montant=10000,taux_pourcentage=0,description='Mobilisateur foncier — prime par hectare après validation du propriétaire',actif=true,updated_at=now() WHERE code_regle='MOBILISATEUR_FONCIER_PAR_HA';

CREATE OR REPLACE FUNCTION public.compute_commission_for_paiement(p_paiement_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare p record; c record; pid uuid; amount numeric:=0; base_amount numeric:=0; rate numeric:=0; offer text; kind text; existing_id uuid; existing_status text; yr integer:=1; rule_key text;
begin
 select * into p from public.paiements where id=p_paiement_id;
 if not found or lower(coalesce(p.statut,''))<>'valide' then return; end if;
 select id,commercial_id,formule_code,famille_offre,formule_nom,montant_total_contrat,contrat_debut_at into c from public.clients where id=p.client_id;
 if not found or c.commercial_id is null then return; end if;
 select id into pid from public.profiles where user_id=c.commercial_id and actif=true limit 1;
 if pid is null or not private.is_commercial_assignable(c.commercial_id) then return; end if;
 offer:=upper(concat_ws(' ',c.formule_code,c.famille_offre,c.formule_nom));
 if offer like '%FLEXIBLE%' then kind:='flexible';
 elsif offer like '%ESSENTIEL%' or offer like '%PALMTERROIR%' then kind:='essentiel';
 elsif offer like '%PALMINVEST%' or offer like '%TERRAPALM%' or offer like '%TERRA PALM%' then kind:='partenaire';
 else kind:='inconnu'; end if;
 if coalesce(p.est_paiement_initial,false) or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
  select id,statut into existing_id,existing_status from public.commissions where paiement_id=p.id and type_commission='acquisition' limit 1;
  base_amount:=coalesce(c.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
  rule_key:=case kind when 'flexible' then 'COMMERCIAL_ACQUISITION_FLEXIBLE' when 'essentiel' then 'COMMERCIAL_ACQUISITION_ESSENTIEL' when 'partenaire' then 'COMMERCIAL_ACQUISITION_PARTENAIRE' else null end;
  if rule_key is not null then select montant into amount from public.grille_remuneration where code_regle=rule_key and actif order by updated_at desc limit 1; end if;
  amount:=coalesce(amount,0);
  if existing_id is not null then
   if lower(coalesce(existing_status,''))<>'payee' then update public.commissions set profile_id=pid,client_id=c.id,montant_base=base_amount,montant_commission=amount,date_calcul=now(),taux_applique=0,annee_contrat=1 where id=existing_id; end if;
  elsif amount>0 then
   insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
   values(pid,p.plantation_id,'acquisition',base_amount,0,amount,coalesce(p.date_paiement::date,current_date),'validee',coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,c.id,0,1);
  end if;
  perform public.recalculer_portefeuilles_commissions(); return;
 end if;
 if upper(coalesce(p.type_paiement,''))<>'MENSUALITE' or kind in ('essentiel','inconnu') then return; end if;
 select id,statut into existing_id,existing_status from public.commissions where paiement_id=p.id and type_commission='recouvrement_mensuel' limit 1;
 if kind='partenaire' then
  if coalesce(p.numero_echeance,0)>0 then yr:=ceil(p.numero_echeance::numeric/12.0)::integer;
  elsif c.contrat_debut_at is not null then yr:=greatest(1,extract(year from age(coalesce(p.date_paiement::date,current_date),c.contrat_debut_at))::integer+1);
  else yr:=1; end if;
  yr:=greatest(1,least(3,yr)); rule_key:='COMMERCIAL_REC_PARTENAIRE_AN'||yr::text;
 else rule_key:='COMMERCIAL_REC_FLEXIBLE'; yr:=1; end if;
 select coalesce(taux_pourcentage,0) into rate from public.grille_remuneration where code_regle=rule_key and actif order by updated_at desc limit 1;
 base_amount:=coalesce(p.montant_paye,p.montant,0); amount:=round(base_amount*coalesce(rate,0)/100.0,2);
 if existing_id is not null then
  if lower(coalesce(existing_status,''))<>'payee' then update public.commissions set profile_id=pid,montant_base=base_amount,taux_commission=rate,montant_commission=amount,taux_applique=rate,annee_contrat=yr,date_calcul=now() where id=existing_id; end if;
 elsif amount>0 then
  insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
  values(pid,p.plantation_id,'recouvrement_mensuel',base_amount,rate,amount,coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,c.id,rate,yr);
 end if;
 perform public.recalculer_portefeuilles_commissions();
end;
$function$;

-- MIGRATION 20261014214602 | single_sale_commission_and_blank_technical_rules
UPDATE public.grille_remuneration SET montant=NULL,taux_pourcentage=NULL,actif=false,description='Commission technique non configurée pour le moment',updated_at=now() WHERE code_regle='TECHNIQUE_MISE_EN_TERRE';
CREATE UNIQUE INDEX IF NOT EXISTS commissions_acquisition_client_once_idx ON public.commissions(client_id) WHERE type_commission='acquisition' AND client_id IS NOT NULL;
CREATE OR REPLACE FUNCTION public.compute_commission_for_paiement(p_paiement_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare p record; c record; pid uuid; amount numeric:=0; base_amount numeric:=0; rate numeric:=0; offer text; kind text; existing_id uuid; existing_status text; yr integer:=1; rule_key text;
begin
 select * into p from public.paiements where id=p_paiement_id;
 if not found or lower(coalesce(p.statut,''))<>'valide' then return; end if;
 select id,commercial_id,formule_code,famille_offre,formule_nom,montant_total_contrat,contrat_debut_at into c from public.clients where id=p.client_id;
 if not found or c.commercial_id is null then return; end if;
 select id into pid from public.profiles where user_id=c.commercial_id and actif=true limit 1;
 if pid is null or not private.is_commercial_assignable(c.commercial_id) then return; end if;
 offer:=upper(concat_ws(' ',c.formule_code,c.famille_offre,c.formule_nom));
 if offer like '%FLEXIBLE%' then kind:='flexible';
 elsif offer like '%ESSENTIEL%' or offer like '%PALMTERROIR%' then kind:='essentiel';
 elsif offer like '%PALMINVEST%' or offer like '%TERRAPALM%' or offer like '%TERRA PALM%' then kind:='partenaire';
 else kind:='inconnu'; end if;
 if coalesce(p.est_paiement_initial,false) or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
  select id,statut into existing_id,existing_status from public.commissions where client_id=c.id and type_commission='acquisition' limit 1;
  base_amount:=coalesce(c.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
  rule_key:=case kind when 'flexible' then 'COMMERCIAL_ACQUISITION_FLEXIBLE' when 'essentiel' then 'COMMERCIAL_ACQUISITION_ESSENTIEL' when 'partenaire' then 'COMMERCIAL_ACQUISITION_PARTENAIRE' else null end;
  if rule_key is not null then select montant into amount from public.grille_remuneration where code_regle=rule_key and actif order by updated_at desc limit 1; end if;
  amount:=coalesce(amount,0);
  if existing_id is not null then
   if lower(coalesce(existing_status,''))<>'payee' then update public.commissions set profile_id=pid,client_id=c.id,montant_base=base_amount,montant_commission=amount,date_calcul=now(),taux_applique=0,annee_contrat=1 where id=existing_id; end if;
  elsif amount>0 then
   insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
   values(pid,p.plantation_id,'acquisition',base_amount,0,amount,coalesce(p.date_paiement::date,current_date),'validee',coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,c.id,0,1)
   on conflict (client_id) where type_commission='acquisition' and client_id is not null do nothing;
  end if;
  perform public.recalculer_portefeuilles_commissions(); return;
 end if;
 if upper(coalesce(p.type_paiement,''))<>'MENSUALITE' or kind in ('essentiel','inconnu') then return; end if;
 select id,statut into existing_id,existing_status from public.commissions where paiement_id=p.id and type_commission='recouvrement_mensuel' limit 1;
 if kind='partenaire' then
  if coalesce(p.numero_echeance,0)>0 then yr:=ceil(p.numero_echeance::numeric/12.0)::integer;
  elsif c.contrat_debut_at is not null then yr:=greatest(1,extract(year from age(coalesce(p.date_paiement::date,current_date),c.contrat_debut_at))::integer+1);
  else yr:=1; end if;
  yr:=greatest(1,least(3,yr)); rule_key:='COMMERCIAL_REC_PARTENAIRE_AN'||yr::text;
 else rule_key:='COMMERCIAL_REC_FLEXIBLE'; yr:=1; end if;
 select coalesce(taux_pourcentage,0) into rate from public.grille_remuneration where code_regle=rule_key and actif order by updated_at desc limit 1;
 base_amount:=coalesce(p.montant_paye,p.montant,0); amount:=round(base_amount*coalesce(rate,0)/100.0,2);
 if existing_id is not null then
  if lower(coalesce(existing_status,''))<>'payee' then update public.commissions set profile_id=pid,montant_base=base_amount,taux_commission=rate,montant_commission=amount,taux_applique=rate,annee_contrat=yr,date_calcul=now() where id=existing_id; end if;
 elsif amount>0 then
  insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
  values(pid,p.plantation_id,'recouvrement_mensuel',base_amount,rate,amount,coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,c.id,rate,yr);
 end if;
 perform public.recalculer_portefeuilles_commissions();
end;
$function$;
CREATE OR REPLACE FUNCTION public.recalculer_commissions_depuis_grille()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare p record; foncier_count integer:=0; technique_count integer:=0;
begin
 if not (private.is_global_admin(auth.uid()) or private.has_role(auth.uid(),'pdg') or private.has_role(auth.uid(),'dg')) then raise exception 'Accès réservé à la direction pour recalculer la rémunération.'; end if;
 for p in select id from public.paiements where lower(coalesce(statut,''))='valide' loop perform public.compute_commission_for_paiement(p.id); end loop;
 update public.commissions c set montant_commission=round(coalesce(c.montant_base,0)*coalesce((select g.montant from public.grille_remuneration g where g.code_regle='MOBILISATEUR_FONCIER_PAR_HA' and g.actif limit 1),0),2),taux_commission=0,taux_applique=0,date_calcul=now()
 where c.type_commission='mobilisation_fonciere' and c.statut in ('calculee','validee');
 get diagnostics foncier_count=row_count;
 if exists(select 1 from public.grille_remuneration where code_regle='TECHNIQUE_MISE_EN_TERRE' and actif and montant is not null) then
  update public.commissions c set montant_base=(select g.montant from public.grille_remuneration g where g.code_regle='TECHNIQUE_MISE_EN_TERRE' and g.actif and g.montant is not null limit 1),montant_commission=(select g.montant from public.grille_remuneration g where g.code_regle='TECHNIQUE_MISE_EN_TERRE' and g.actif and g.montant is not null limit 1),taux_commission=0,taux_applique=0,date_calcul=now()
  where c.type_commission='technique' and c.statut in ('calculee','validee');
  get diagnostics technique_count=row_count;
 end if;
 perform public.recalculer_portefeuilles_commissions();
 return jsonb_build_object('ok',true,'foncier_recalcule',foncier_count,'technique_recalcule',technique_count);
end;
$function$;

-- MIGRATION 20261014214709 | commission_subvention_wording
UPDATE public.grille_remuneration
SET description='Palme Invest / Terra Palm — commission subvention unique, paiement à la quinzaine', updated_at=now()
WHERE code_regle='COMMERCIAL_ACQUISITION_PARTENAIRE';
UPDATE public.grille_remuneration
SET description='PalmTerroir — formule essentielle, commission subvention unique, paiement à la quinzaine', updated_at=now()
WHERE code_regle='COMMERCIAL_ACQUISITION_ESSENTIEL';
UPDATE public.grille_remuneration
SET description='PalmTerroir — formule flexible, commission subvention unique, paiement à la quinzaine', updated_at=now()
WHERE code_regle='COMMERCIAL_ACQUISITION_FLEXIBLE';

-- MIGRATION 20261014222355 | pdg_global_remuneration_and_permissions_access

-- Direction: accès global explicite pour le PDG/DG aux réglages de rémunération,
-- au catalogue des rôles et à la matrice de permissions.
create table if not exists public.app_permissions (
  code text primary key,
  module text not null,
  action text not null,
  libelle text not null,
  description text not null default '',
  actif boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint app_permissions_code_format check (code ~ '^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$')
);

alter table public.app_permissions enable row level security;

drop policy if exists app_permissions_select_staff on public.app_permissions;
create policy app_permissions_select_staff on public.app_permissions
for select to authenticated
using (private.is_staff(auth.uid()) or private.is_global_admin(auth.uid()));

drop policy if exists app_permissions_insert_global_admin on public.app_permissions;
create policy app_permissions_insert_global_admin on public.app_permissions
for insert to authenticated
with check (private.is_global_admin(auth.uid()));

drop policy if exists app_permissions_update_global_admin on public.app_permissions;
create policy app_permissions_update_global_admin on public.app_permissions
for update to authenticated
using (private.is_global_admin(auth.uid()))
with check (private.is_global_admin(auth.uid()));

drop policy if exists app_permissions_delete_global_admin on public.app_permissions;
create policy app_permissions_delete_global_admin on public.app_permissions
for delete to authenticated
using (private.is_global_admin(auth.uid()));

drop policy if exists app_roles_insert_global_admin on public.app_roles;
create policy app_roles_insert_global_admin on public.app_roles
for insert to authenticated
with check (private.is_global_admin(auth.uid()));

drop policy if exists app_roles_update_global_admin on public.app_roles;
create policy app_roles_update_global_admin on public.app_roles
for update to authenticated
using (private.is_global_admin(auth.uid()))
with check (private.is_global_admin(auth.uid()));

drop policy if exists app_roles_delete_global_admin on public.app_roles;
create policy app_roles_delete_global_admin on public.app_roles
for delete to authenticated
using (private.is_global_admin(auth.uid()));

drop policy if exists role_permissions_insert_global_admin on public.role_permissions;
create policy role_permissions_insert_global_admin on public.role_permissions
for insert to authenticated
with check (private.is_global_admin(auth.uid()));

drop policy if exists role_permissions_update_global_admin on public.role_permissions;
create policy role_permissions_update_global_admin on public.role_permissions
for update to authenticated
using (private.is_global_admin(auth.uid()))
with check (private.is_global_admin(auth.uid()));

drop policy if exists role_permissions_delete_global_admin on public.role_permissions;
create policy role_permissions_delete_global_admin on public.role_permissions
for delete to authenticated
using (private.is_global_admin(auth.uid()));

drop policy if exists grille_remuneration_insert_global_admin on public.grille_remuneration;
create policy grille_remuneration_insert_global_admin on public.grille_remuneration
for insert to authenticated
with check (private.is_global_admin(auth.uid()));

drop policy if exists grille_remuneration_update_global_admin on public.grille_remuneration;
create policy grille_remuneration_update_global_admin on public.grille_remuneration
for update to authenticated
using (private.is_global_admin(auth.uid()))
with check (private.is_global_admin(auth.uid()));

drop policy if exists grille_remuneration_delete_global_admin on public.grille_remuneration;
create policy grille_remuneration_delete_global_admin on public.grille_remuneration
for delete to authenticated
using (private.is_global_admin(auth.uid()));

update public.grille_remuneration
set description = replace(description, 'commission subvention', 'commission / vente'),
    updated_at = now()
where description ilike '%commission subvention%';

-- The technical realization commission remains editable even while inactive.
update public.grille_remuneration
set description = 'Commission technique sur réalisation / mise en terre',
    updated_at = now()
where code_regle = 'TECHNIQUE_MISE_EN_TERRE';


-- MIGRATION 20261014223016 | role_geographic_coverage_from_database
-- Configuration des niveaux de couverture des rôles depuis la base de données.
alter table public.app_roles
  add column if not exists niveau_couverture text not null default 'global',
  add column if not exists libelle_couverture text not null default 'Périmètre';

alter table public.app_roles
  drop constraint if exists app_roles_niveau_couverture_check;

alter table public.app_roles
  add constraint app_roles_niveau_couverture_check
  check (niveau_couverture in ('global','region','departement','sous_prefecture'));

-- Hiérarchie de couverture demandée : le rôle détermine le niveau, la zone
-- affichée est ensuite résolue à partir des affectations géographiques en base.
update public.app_roles
set niveau_couverture='sous_prefecture', libelle_couverture='Zone d’intervention', updated_at=now()
where code in ('commercial','technicien','mobilisateur_foncier');

update public.app_roles
set niveau_couverture='departement', libelle_couverture='Département', updated_at=now()
where code in ('chef_equipe_commercial','chef_equipe_technique');

update public.app_roles
set niveau_couverture='region', libelle_couverture='Région', updated_at=now()
where code in ('responsable_commercial','superviseur_mobilisation_fonciere');

update public.app_roles
set niveau_couverture='global', libelle_couverture='Périmètre', updated_at=now()
where code not in ('commercial','technicien','mobilisateur_foncier','chef_equipe_commercial','chef_equipe_technique','responsable_commercial','superviseur_mobilisation_fonciere');

-- Les agents doivent pouvoir lire les paramètres de couverture des rôles.
drop policy if exists app_roles_select_staff on public.app_roles;
create policy app_roles_select_staff on public.app_roles
for select to authenticated
using (private.is_staff(auth.uid()) or private.is_global_admin(auth.uid()));


-- MIGRATION 20261014223307 | operations_role_regional_coverage
update public.app_roles
set niveau_couverture='region', libelle_couverture='Région', updated_at=now()
where code='responsable_operations';

-- MIGRATION 20261014223612 | fix_geo_sous_prefecture_view_columns
create or replace view public.v_geo_sous_prefectures as
select
  sp.id,
  sp.nom,
  sp.code,
  sp.departement_id,
  sp.est_active,
  sp.created_at,
  sp.code_sp,
  sp.sp_assigned_at,
  dep.est_actif as departement_actif,
  r.est_active as region_actif,
  d.est_actif as district_actif,
  (coalesce(d.est_actif,false) and coalesce(r.est_active,false) and coalesce(dep.est_actif,false) and coalesce(sp.est_active,false)) as est_active_effectif,
  dep.nom as departement_nom,
  r.nom as region_nom,
  d.nom as district_nom
from public.sous_prefectures sp
join public.departements dep on dep.id=sp.departement_id
join public.regions r on r.id=dep.region_id
join public.districts d on d.id=r.district_id;

-- MIGRATION 20261014224118 | notification_recipients_include_prospects
CREATE OR REPLACE FUNCTION public.notification_resolve_recipients(_criteres jsonb DEFAULT '{}'::jsonb)
RETURNS TABLE(source_type text, source_id uuid, user_id uuid, nom_complet text, email text, telephone text, role_code text, offre_id uuid, offre_code text, offre_nom text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
WITH contacts(source_type,source_id,user_id,nom_complet,email,telephone,role_code,offre_id,offre_code,offre_nom) AS (
  SELECT 'equipe',p.id,p.user_id,p.nom_complet,p.email,COALESCE(p.telephone,p.whatsapp),ur.role,NULL::uuid,NULL::text,NULL::text
  FROM public.profiles p
  LEFT JOIN LATERAL (SELECT r.role FROM public.user_roles r WHERE r.user_id=p.user_id ORDER BY r.created_at LIMIT 1) ur ON true
  WHERE COALESCE(p.actif,true) AND public.is_staff(p.user_id)
  UNION ALL
  SELECT CASE
      WHEN c.proprietaire_id IS NOT NULL AND c.type_client='beneficiaire_particulier' THEN 'proprietaire_foncier+beneficiaire_particulier'
      WHEN c.proprietaire_id IS NOT NULL THEN 'proprietaire_foncier'
      WHEN c.type_client='beneficiaire_particulier' THEN 'beneficiaire_particulier'
      ELSE 'client' END,
    c.id,c.user_id,COALESCE(NULLIF(c.nom_complet,''),concat_ws(' ',c.prenoms,c.nom_famille)),
    c.email,COALESCE(c.telephone,c.whatsapp),NULL::text,c.offre_id,o.code,o.nom
  FROM public.clients c LEFT JOIN public.offres o ON o.id=c.offre_id
  WHERE COALESCE(c.statut_global,'actif') NOT IN ('archive','supprime') AND COALESCE(c.compte_actif,true)
  UNION ALL
  SELECT 'prospect',l.id,NULL::uuid,concat_ws(' ',NULLIF(l.prenoms,''),NULLIF(l.nom,'')),
    l.email,COALESCE(NULLIF(l.whatsapp,''),l.telephone),NULL::text,o.id,l.offre_code,o.nom
  FROM public.leads l
  LEFT JOIN public.offres o ON lower(o.code)=lower(l.offre_code)
  WHERE l.etape_pipeline='prospect'
    AND COALESCE(l.statut,'') NOT IN ('converti','converti_client','archive','supprime')
    AND l.client_id IS NULL
)
SELECT c.* FROM contacts c
WHERE (
  COALESCE(_criteres->>'audience','tous') IN ('tous','all')
  OR (COALESCE(_criteres->>'audience','') IN ('clients','client') AND c.source_type='client')
  OR (COALESCE(_criteres->>'audience','') IN ('prospects','prospect') AND c.source_type='prospect')
  OR (COALESCE(_criteres->>'audience','') IN ('proprietaires_fonciers','proprietaire_foncier','owners') AND c.source_type LIKE 'proprietaire_foncier%')
  OR (COALESCE(_criteres->>'audience','') IN ('beneficiaires_particuliers','beneficiaire_particulier','beneficiaries') AND c.source_type LIKE '%beneficiaire_particulier%')
  OR (COALESCE(_criteres->>'audience','') IN ('equipe','equipe_interne','staff','team') AND c.source_type='equipe')
  OR (COALESCE(_criteres->>'audience','')='commerciaux' AND c.role_code IN ('commercial','responsable_commercial','chef_equipe_commercial'))
  OR (COALESCE(_criteres->>'audience','')='palminvest' AND lower(COALESCE(c.offre_code,''))='palm-invest')
  OR (COALESCE(_criteres->>'audience','')='terrapalm' AND lower(COALESCE(c.offre_code,''))='terra-palm')
  OR (COALESCE(_criteres->>'audience','')='palmterroir' AND lower(COALESCE(c.offre_code,''))='palmterroir')
)
AND (NULLIF(_criteres->>'offer_code','') IS NULL OR lower(COALESCE(c.offre_code,''))=lower(_criteres->>'offer_code'))
AND (NULLIF(_criteres->>'role_code','') IS NULL OR c.role_code=_criteres->>'role_code')
AND (NULLIF(_criteres->>'has_email','') IS NULL OR CASE WHEN (_criteres->>'has_email')::boolean THEN NULLIF(trim(c.email),'') IS NOT NULL ELSE NULLIF(trim(c.email),'') IS NULL END)
AND (NULLIF(_criteres->>'has_phone','') IS NULL OR CASE WHEN (_criteres->>'has_phone')::boolean THEN NULLIF(trim(c.telephone),'') IS NOT NULL ELSE NULLIF(trim(c.telephone),'') IS NULL END);
$function$;

-- MIGRATION 20261014224651 | allow_senndo_email_and_whatsapp_secrets
CREATE OR REPLACE FUNCTION private.senndo_get_secret(p_name text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'vault', 'private'
AS $function$
DECLARE v_value text;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' THEN
    RAISE EXCEPTION 'forbidden' USING errcode = '42501';
  END IF;
  IF p_name NOT IN ('senndo_api_key','senndo_webhook_secret','senndo_email_sender_id','senndo_whatsapp_sender_phone') THEN
    RAISE EXCEPTION 'invalid secret name' USING errcode = '22023';
  END IF;
  SELECT decrypted_secret INTO v_value FROM vault.decrypted_secrets WHERE name = p_name LIMIT 1;
  RETURN v_value;
END;
$function$;

CREATE OR REPLACE FUNCTION private.senndo_store_secret(p_name text, p_value text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'vault', 'private'
AS $function$
DECLARE v_id uuid;
BEGIN
  IF coalesce(auth.role(), '') <> 'service_role' THEN
    RAISE EXCEPTION 'forbidden' USING errcode = '42501';
  END IF;
  IF p_name NOT IN ('senndo_api_key','senndo_webhook_secret','senndo_email_sender_id','senndo_whatsapp_sender_phone') THEN
    RAISE EXCEPTION 'invalid secret name' USING errcode = '22023';
  END IF;
  IF p_value IS NULL OR length(trim(p_value)) < 8 OR length(p_value) > 4096 THEN
    RAISE EXCEPTION 'invalid secret value' USING errcode = '22023';
  END IF;
  SELECT id INTO v_id FROM vault.secrets WHERE name = p_name LIMIT 1;
  IF v_id IS NULL THEN
    PERFORM vault.create_secret(p_value, p_name, 'AgriCapital Senndo integration secret', NULL);
  ELSE
    PERFORM vault.update_secret(v_id, p_value, p_name, 'AgriCapital Senndo integration secret', NULL);
  END IF;
END;
$function$;

-- MIGRATION 20261014224851 | normalize_agricapital_senndo_whatsapp_number
DO $$
DECLARE v_id uuid;
BEGIN
  SELECT id INTO v_id FROM vault.secrets WHERE name='senndo_whatsapp_sender_phone' LIMIT 1;
  IF v_id IS NOT NULL THEN
    PERFORM vault.update_secret(v_id, '+2250564551717', 'senndo_whatsapp_sender_phone', 'AgriCapital paired WhatsApp business number', NULL);
  ELSE
    PERFORM vault.create_secret('+2250564551717', 'senndo_whatsapp_sender_phone', 'AgriCapital paired WhatsApp business number', NULL);
  END IF;
END $$;

-- MIGRATION 20261014225842 | finalize_system_configuration_permissions_and_senndo_number
-- Only global administrators may change system-wide configuration.
DROP POLICY IF EXISTS config_update_global_admin ON public.configurations_systeme;
CREATE POLICY config_update_global_admin
ON public.configurations_systeme
FOR UPDATE
TO authenticated
USING (private.is_global_admin(auth.uid()) AND modifiable = true)
WITH CHECK (private.is_global_admin(auth.uid()) AND modifiable = true);

-- Keep updated_at reliable for all future configuration writes.
CREATE OR REPLACE FUNCTION public.set_configurations_systeme_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_configurations_systeme_updated_at ON public.configurations_systeme;
CREATE TRIGGER trg_configurations_systeme_updated_at
BEFORE UPDATE ON public.configurations_systeme
FOR EACH ROW
EXECUTE FUNCTION public.set_configurations_systeme_updated_at();

-- Synchronize the registered WhatsApp sender number in Vault.
SELECT vault.update_secret(
  '3571dc43-b64e-4b38-8ece-1284377c1ae1'::uuid,
  '+22564551717',
  'senndo_whatsapp_sender_phone',
  'Numéro WhatsApp appairé AgriCapital confirmé dans le panneau Senndo',
  NULL
);

-- MIGRATION 20261014225911 | validate_and_atomically_update_system_configurations
CREATE OR REPLACE FUNCTION public.validate_configurations_systeme_value()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.type_valeur = 'boolean' AND NEW.valeur NOT IN ('true','false') THEN
    RAISE EXCEPTION 'La valeur de % doit être true ou false.', NEW.cle USING ERRCODE = '22023';
  ELSIF NEW.type_valeur = 'number' AND (NEW.valeur !~ '^-?[0-9]+([.][0-9]+)?$' OR NEW.valeur::numeric::text IN ('NaN','Infinity','-Infinity')) THEN
    RAISE EXCEPTION 'La valeur de % doit être un nombre valide.', NEW.cle USING ERRCODE = '22023';
  ELSIF NEW.type_valeur = 'email' AND NEW.valeur !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' THEN
    RAISE EXCEPTION 'La valeur de % doit être une adresse e-mail valide.', NEW.cle USING ERRCODE = '22023';
  ELSIF NEW.type_valeur = 'url' AND NEW.valeur !~ '^https?://[^[:space:]]+$' THEN
    RAISE EXCEPTION 'La valeur de % doit être une URL http(s) valide.', NEW.cle USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_configurations_systeme_value ON public.configurations_systeme;
CREATE TRIGGER trg_validate_configurations_systeme_value
BEFORE INSERT OR UPDATE OF valeur, type_valeur ON public.configurations_systeme
FOR EACH ROW EXECUTE FUNCTION public.validate_configurations_systeme_value();

CREATE OR REPLACE FUNCTION public.update_configurations_systeme_batch(p_changes jsonb)
RETURNS integer
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  item jsonb;
  changed_count integer := 0;
  target_id uuid;
  target_value text;
  updated_rows integer;
BEGIN
  IF auth.uid() IS NULL OR NOT private.is_global_admin(auth.uid()) THEN
    RAISE EXCEPTION 'Seuls les administrateurs globaux peuvent modifier la configuration système.' USING ERRCODE = '42501';
  END IF;
  IF jsonb_typeof(p_changes) <> 'array' OR jsonb_array_length(p_changes) = 0 THEN
    RAISE EXCEPTION 'La liste des modifications est vide ou invalide.' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_changes) > 100 THEN
    RAISE EXCEPTION 'Maximum 100 réglages par enregistrement.' USING ERRCODE = '22023';
  END IF;
  FOR item IN SELECT value FROM jsonb_array_elements(p_changes)
  LOOP
    BEGIN
      target_id := (item->>'id')::uuid;
    EXCEPTION WHEN OTHERS THEN
      RAISE EXCEPTION 'Identifiant de réglage invalide.' USING ERRCODE = '22023';
    END;
    IF jsonb_typeof(item->'valeur') <> 'string' THEN
      RAISE EXCEPTION 'Chaque valeur doit être transmise comme texte.' USING ERRCODE = '22023';
    END IF;
    target_value := item->>'valeur';
    UPDATE public.configurations_systeme
       SET valeur = target_value
     WHERE id = target_id AND modifiable = true;
    GET DIAGNOSTICS updated_rows = ROW_COUNT;
    IF updated_rows <> 1 THEN
      RAISE EXCEPTION 'Réglage absent, non modifiable ou inaccessible : %.', target_id USING ERRCODE = '42501';
    END IF;
    changed_count := changed_count + 1;
  END LOOP;
  RETURN changed_count;
END;
$$;

REVOKE ALL ON FUNCTION public.update_configurations_systeme_batch(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.update_configurations_systeme_batch(jsonb) TO authenticated;

-- MIGRATION 20261015010631 | add_client_gps_coordinates
alter table public.clients add column if not exists latitude numeric; alter table public.clients add column if not exists longitude numeric; comment on column public.clients.latitude is 'Latitude GPS du site associé au client'; comment on column public.clients.longitude is 'Longitude GPS du site associé au client';

-- MIGRATION 20261015124715 | user_roles_primary_role
ALTER TABLE public.user_roles ADD COLUMN IF NOT EXISTS is_primary boolean NOT NULL DEFAULT false;
CREATE UNIQUE INDEX IF NOT EXISTS user_roles_one_primary_per_user ON public.user_roles (user_id) WHERE is_primary = true;
UPDATE public.user_roles ur SET is_primary = true WHERE ur.id = (SELECT ur2.id FROM public.user_roles ur2 WHERE ur2.user_id = ur.user_id ORDER BY ur2.created_at ASC NULLS LAST, ur2.id ASC LIMIT 1) AND NOT EXISTS (SELECT 1 FROM public.user_roles existing WHERE existing.user_id = ur.user_id AND existing.is_primary = true);

-- MIGRATION 20261015125906 | correct_larissa_profile_title
UPDATE public.profiles SET poste = 'Relation client & Support', updated_at = now() WHERE lower(trim(nom_complet)) = lower('KONAN AMENAN LARISSA') AND lower(coalesce(poste, '')) LIKE '%relation client%';

-- MIGRATION 20261016090530 | fix_lead_status_constraints_and_pipeline_integrity
ALTER TABLE public.leads DROP CONSTRAINT IF EXISTS leads_statut_check;
ALTER TABLE public.leads ADD CONSTRAINT leads_statut_check CHECK (statut = ANY (ARRAY['nouveau','contacte','interesse','tres_interesse','qualifie','en_discussion','preparation_dossier','pret_souscrire','converti','abandonne']::text[]));


-- MIGRATION 20261016090817 | separate_leads_prospects_relational_model_v2
-- Relational Lead -> Prospect separation, preserving original lead identity/history.
create table if not exists public.prospects (
  id uuid primary key default gen_random_uuid(),
  lead_id uuid not null unique references public.leads(id) on delete restrict,
  client_id uuid references public.clients(id) on delete set null,
  proprietaire_id uuid references public.proprietaires_terres(id) on delete set null,
  nom text not null, prenoms text not null, civilite text, telephone text not null, whatsapp text, email text,
  district_id uuid, region_id uuid, departement_id uuid, sous_prefecture_id uuid, village_id uuid, campement_id uuid,
  region_residence text, campement_quartier text, type_lead text not null default 'client',
  offre_code text, formule_code text, dispose_terrain boolean not null default false,
  superficie_disponible_ha numeric, superficie_a_valoriser_ha numeric, superficie_souhaitee_ha numeric,
  delai_demarrage text, date_contact_souhaitee date, creneau_prefere text, mode_contact_prefere text,
  statut text not null default 'qualifie', source text not null, assigned_to uuid, created_by uuid, commentaire text,
  converted_client_at timestamptz, created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index if not exists prospects_assigned_created_idx on public.prospects(assigned_to, created_at desc);
create index if not exists prospects_client_id_idx on public.prospects(client_id);
create index if not exists prospects_proprietaire_id_idx on public.prospects(proprietaire_id);
alter table public.leads add column if not exists prospect_id uuid;
do $$ begin
 if not exists (select 1 from pg_constraint where conname='leads_prospect_id_fkey') then
  alter table public.leads add constraint leads_prospect_id_fkey foreign key (prospect_id) references public.prospects(id) on delete set null;
 end if;
end $$;
create unique index if not exists leads_prospect_id_unique_idx on public.leads(prospect_id) where prospect_id is not null;
alter table public.prospects enable row level security;
drop policy if exists prospects_staff_select on public.prospects;
create policy prospects_staff_select on public.prospects for select to authenticated using (
 private.is_global_admin(auth.uid()) or (private.has_role_permission('leads.view') and (created_by=auth.uid() or assigned_to=auth.uid() or private.can_access_lead(auth.uid(),lead_id))
));
drop policy if exists prospects_staff_insert on public.prospects;
create policy prospects_staff_insert on public.prospects for insert to authenticated with check (
 private.is_global_admin(auth.uid()) or (private.has_role_permission('leads.create') and created_by=auth.uid() and (assigned_to is null or assigned_to=auth.uid() or private.can_supervise_leads(auth.uid()) or private.can_service_assign_lead(auth.uid(),assigned_to))
));
drop policy if exists prospects_staff_update on public.prospects;
create policy prospects_staff_update on public.prospects for update to authenticated using (
 private.is_global_admin(auth.uid()) or (private.has_role_permission('leads.update') and (created_by=auth.uid() or assigned_to=auth.uid()))
) with check (
 private.is_global_admin(auth.uid()) or (private.has_role_permission('leads.update') and (created_by=auth.uid() or assigned_to=auth.uid()))
);
drop policy if exists prospects_global_delete on public.prospects;
create policy prospects_global_delete on public.prospects for delete to authenticated using (private.is_global_admin(auth.uid()) or private.has_role_permission('leads.delete'));
grant select,insert,update,delete on public.prospects to authenticated;
create or replace function public.convert_lead_to_prospect(_lead_id uuid)
returns uuid language plpgsql security invoker set search_path=public,private as $$
declare l public.leads%rowtype; p_id uuid;
begin
 select * into l from public.leads where id=_lead_id for update;
 if not found then raise exception 'Lead introuvable'; end if;
 if not (private.is_global_admin(auth.uid()) or ((private.has_role_permission('leads.update') or private.has_role_permission('leads.create')) and (l.created_by=auth.uid() or l.assigned_to=auth.uid() or private.can_access_lead(auth.uid(),l.id)))) then
  raise exception 'Permission insuffisante pour convertir ce lead';
 end if;
 if l.prospect_id is not null then return l.prospect_id; end if;
 select id into p_id from public.prospects where lead_id=l.id;
 if p_id is null then
  insert into public.prospects(lead_id,proprietaire_id,nom,prenoms,civilite,telephone,whatsapp,email,district_id,region_id,departement_id,sous_prefecture_id,village_id,campement_id,region_residence,campement_quartier,type_lead,offre_code,formule_code,dispose_terrain,superficie_disponible_ha,superficie_a_valoriser_ha,superficie_souhaitee_ha,delai_demarrage,date_contact_souhaitee,creneau_prefere,mode_contact_prefere,statut,source,assigned_to,created_by,commentaire)
  values(l.id,l.proprietaire_id,l.nom,l.prenoms,l.civilite,l.telephone,l.whatsapp,l.email,l.district_id,l.region_id,l.departement_id,l.sous_prefecture_id,l.village_id,l.campement_id,l.region_residence,l.campement_quartier,l.type_lead,l.offre_code,l.formule_code,l.dispose_terrain,l.superficie_disponible_ha,l.superficie_a_valoriser_ha,l.superficie_souhaitee_ha,l.delai_demarrage,l.date_contact_souhaitee,l.creneau_prefere,l.mode_contact_prefere,'qualifie',l.source,l.assigned_to,l.created_by,l.commentaire)
  returning id into p_id;
 end if;
 update public.leads set prospect_id=p_id,etape_pipeline='prospect',etape_conversion='prospect',statut='qualifie',updated_at=now() where id=l.id;
 return p_id;
end $$;
grant execute on function public.convert_lead_to_prospect(uuid) to authenticated;


-- MIGRATION 20261016092941 | add_atomic_prospect_to_client_conversion
create or replace function public.convert_prospect_to_client(_prospect_id uuid)
returns uuid language plpgsql security invoker set search_path=public,private as $$
declare p public.prospects%rowtype; v_client_id uuid;
begin
 select * into p from public.prospects where id=_prospect_id for update;
 if not found then raise exception 'Prospect introuvable'; end if;
 if not (private.is_global_admin(auth.uid()) or ((private.has_role_permission('leads.update') or private.has_role_permission('clients.create')) and (p.created_by=auth.uid() or p.assigned_to=auth.uid() or private.can_access_lead(auth.uid(),p.lead_id)))) then
  raise exception 'Permission insuffisante pour convertir ce prospect';
 end if;
 if p.client_id is not null then return p.client_id; end if;
 select id into v_client_id from public.clients where telephone=p.telephone limit 1;
 if v_client_id is null then
  insert into public.clients(nom_famille,prenoms,nom_complet,nom,telephone,whatsapp,email,type_client,type_client_foncier,statut,statut_global,created_by,commercial_id,proprietaire_id,district_id,region_id,departement_id,sous_prefecture_id,village_id,campement_id,domicile,offre_id,famille_offre,formule_code,formule_nom,compte_actif,phase_actuelle)
  values(p.nom,p.prenoms,trim(concat_ws(' ',p.prenoms,p.nom)),trim(concat_ws(' ',p.prenoms,p.nom)),p.telephone,p.whatsapp,p.email,
    case when p.type_lead='proprietaire_foncier' then 'avec_terre' else 'sans_terre' end,
    case when p.type_lead='proprietaire_foncier' then 'EXT' else 'EXT' end,
    'actif','actif',coalesce(p.created_by,auth.uid()),p.assigned_to,p.proprietaire_id,p.district_id,p.region_id,p.departement_id,p.sous_prefecture_id,p.village_id,p.campement_id,p.campement_quartier,
    (select o.id from public.offres o where o.code=p.offre_code limit 1),nullif(p.offre_code,''),nullif(p.formule_code,''),nullif(p.formule_code,''),false,'pre_activation')
  returning id into v_client_id;
 end if;
 update public.prospects set client_id=v_client_id,converted_client_at=now(),statut='converti',updated_at=now() where id=p.id;
 update public.leads set client_id=v_client_id,etape_pipeline='converti',etape_conversion='prospect',statut='converti',converti_at=coalesce(converti_at,now()),updated_at=now() where id=p.lead_id;
 return v_client_id;
end $$;
grant execute on function public.convert_prospect_to_client(uuid) to authenticated;

-- MIGRATION 20261016093030 | align_pipeline_conversion_actor_permissions
create or replace function public.convert_lead_to_prospect(_lead_id uuid)
returns uuid language plpgsql security invoker set search_path=public,private as $$
declare l public.leads%rowtype; p_id uuid;
begin
 select * into l from public.leads where id=_lead_id for update;
 if not found then raise exception 'Lead introuvable'; end if;
 if not (private.is_global_admin(auth.uid()) or ((private.has_role_permission('leads.update') or private.has_role_permission('leads.create')) and (l.created_by=auth.uid() or l.assigned_to=auth.uid() or private.can_access_lead(auth.uid(),l.id)))) then raise exception 'Permission insuffisante pour convertir ce lead'; end if;
 if l.prospect_id is not null then return l.prospect_id; end if;
 select id into p_id from public.prospects where lead_id=l.id;
 if p_id is null then
  insert into public.prospects(lead_id,proprietaire_id,nom,prenoms,civilite,telephone,whatsapp,email,district_id,region_id,departement_id,sous_prefecture_id,village_id,campement_id,region_residence,campement_quartier,type_lead,offre_code,formule_code,dispose_terrain,superficie_disponible_ha,superficie_a_valoriser_ha,superficie_souhaitee_ha,delai_demarrage,date_contact_souhaitee,creneau_prefere,mode_contact_prefere,statut,source,assigned_to,created_by,commentaire)
  values(l.id,l.proprietaire_id,l.nom,l.prenoms,l.civilite,l.telephone,l.whatsapp,l.email,l.district_id,l.region_id,l.departement_id,l.sous_prefecture_id,l.village_id,l.campement_id,l.region_residence,l.campement_quartier,l.type_lead,l.offre_code,l.formule_code,l.dispose_terrain,l.superficie_disponible_ha,l.superficie_a_valoriser_ha,l.superficie_souhaitee_ha,l.delai_demarrage,l.date_contact_souhaitee,l.creneau_prefere,l.mode_contact_prefere,'qualifie',l.source,l.assigned_to,auth.uid(),l.commentaire)
  returning id into p_id;
 end if;
 update public.leads set prospect_id=p_id,etape_pipeline='prospect',etape_conversion='prospect',statut='qualifie',updated_at=now() where id=l.id;
 return p_id;
end $$;
create or replace function public.convert_prospect_to_client(_prospect_id uuid)
returns uuid language plpgsql security invoker set search_path=public,private as $$
declare p public.prospects%rowtype; v_client_id uuid;
begin
 select * into p from public.prospects where id=_prospect_id for update;
 if not found then raise exception 'Prospect introuvable'; end if;
 if not (private.is_global_admin(auth.uid()) or ((private.has_role_permission('leads.update') or private.has_role_permission('clients.create')) and (p.created_by=auth.uid() or p.assigned_to=auth.uid() or private.can_access_lead(auth.uid(),p.lead_id)))) then raise exception 'Permission insuffisante pour convertir ce prospect'; end if;
 if p.client_id is not null then return p.client_id; end if;
 select id into v_client_id from public.clients where telephone=p.telephone limit 1;
 if v_client_id is null then
  insert into public.clients(nom_famille,prenoms,nom_complet,nom,telephone,whatsapp,email,type_client,type_client_foncier,statut,statut_global,created_by,commercial_id,proprietaire_id,district_id,region_id,departement_id,sous_prefecture_id,village_id,campement_id,domicile,offre_id,famille_offre,formule_code,formule_nom,compte_actif,phase_actuelle)
  values(p.nom,p.prenoms,trim(concat_ws(' ',p.prenoms,p.nom)),trim(concat_ws(' ',p.prenoms,p.nom)),p.telephone,p.whatsapp,p.email,
    case when p.type_lead='proprietaire_foncier' then 'avec_terre' else 'sans_terre' end,'EXT','actif','actif',auth.uid(),p.assigned_to,p.proprietaire_id,p.district_id,p.region_id,p.departement_id,p.sous_prefecture_id,p.village_id,p.campement_id,p.campement_quartier,
    (select o.id from public.offres o where o.code=p.offre_code limit 1),nullif(p.offre_code,''),nullif(p.formule_code,''),nullif(p.formule_code,''),false,'pre_activation')
  returning id into v_client_id;
 end if;
 update public.prospects set client_id=v_client_id,converted_client_at=now(),statut='converti',updated_at=now() where id=p.id;
 update public.leads set client_id=v_client_id,etape_pipeline='converti',etape_conversion='prospect',statut='converti',converti_at=coalesce(converti_at,now()),updated_at=now() where id=p.lead_id;
 return v_client_id;
end $$;
grant execute on function public.convert_lead_to_prospect(uuid) to authenticated;
grant execute on function public.convert_prospect_to_client(uuid) to authenticated;

-- MIGRATION 20261016103841 | reconcile_existing_lead_prospect_client_journeys
create or replace function public.reconcile_lead_prospect_client_links()
returns jsonb language plpgsql security definer set search_path=public,private as $$
declare v_lc int:=0; v_pc int:=0; v_lp int:=0;
begin
  with candidates as (
    select l.id lead_id,c.id client_id from public.leads l join public.clients c
    on (regexp_replace(coalesce(l.telephone,''),'\D','','g')<>'' and regexp_replace(coalesce(l.telephone,''),'\D','','g')=regexp_replace(coalesce(c.telephone,''),'\D','','g'))
    or (lower(trim(coalesce(l.email,'')))<>'' and lower(trim(coalesce(l.email,'')))=lower(trim(coalesce(c.email,''))))
  ), lc as (select lead_id,min(client_id::text)::uuid client_id from candidates group by lead_id having count(distinct client_id)=1),
  cc as (select client_id,count(distinct lead_id) n from candidates group by client_id),
  safe as (select lc.* from lc join cc using(client_id) where cc.n=1),
  upd as (update public.leads l set client_id=s.client_id,etape_pipeline='converti',statut='converti',converti_at=coalesce(l.converti_at,now()),updated_at=now()
    from safe s where l.id=s.lead_id and (l.client_id is null or l.client_id=s.client_id) returning l.id)
  select count(*) into v_lc from upd;

  with candidates as (
    select p.id prospect_id,c.id client_id from public.prospects p join public.clients c
    on (regexp_replace(coalesce(p.telephone,''),'\D','','g')<>'' and regexp_replace(coalesce(p.telephone,''),'\D','','g')=regexp_replace(coalesce(c.telephone,''),'\D','','g'))
    or (lower(trim(coalesce(p.email,'')))<>'' and lower(trim(coalesce(p.email,'')))=lower(trim(coalesce(c.email,''))))
  ), pc as (select prospect_id,min(client_id::text)::uuid client_id from candidates group by prospect_id having count(distinct client_id)=1),
  cc as (select client_id,count(distinct prospect_id) n from candidates group by client_id),
  safe as (select pc.* from pc join cc using(client_id) where cc.n=1),
  upd as (update public.prospects p set client_id=s.client_id,statut='converti',converted_client_at=coalesce(p.converted_client_at,now()),updated_at=now()
    from safe s where p.id=s.prospect_id and (p.client_id is null or p.client_id=s.client_id) returning p.id)
  select count(*) into v_pc from upd;

  update public.leads l set prospect_id=p.id, etape_pipeline=case when l.client_id is not null then 'converti' else 'prospect' end,
    etape_conversion='prospect',updated_at=now()
  from public.prospects p where p.lead_id=l.id and l.prospect_id is distinct from p.id;
  get diagnostics v_lp=row_count;

  with candidates as (
    select l.id lead_id,p.id prospect_id from public.leads l join public.prospects p
    on (regexp_replace(coalesce(l.telephone,''),'\D','','g')<>'' and regexp_replace(coalesce(l.telephone,''),'\D','','g')=regexp_replace(coalesce(p.telephone,''),'\D','','g'))
    or (lower(trim(coalesce(l.email,'')))<>'' and lower(trim(coalesce(l.email,'')))=lower(trim(coalesce(p.email,''))))
    where l.prospect_id is null
  ), lp as (select lead_id,min(prospect_id::text)::uuid prospect_id from candidates group by lead_id having count(distinct prospect_id)=1),
  pp as (select prospect_id,count(distinct lead_id) n from candidates group by prospect_id),
  safe as (select lp.* from lp join pp using(prospect_id) where pp.n=1)
  update public.leads l set prospect_id=s.prospect_id,etape_pipeline=case when l.client_id is not null then 'converti' else 'prospect' end,
    etape_conversion='prospect',updated_at=now() from safe s where l.id=s.lead_id;

  update public.leads l set client_id=p.client_id,etape_pipeline='converti',statut='converti',
    converti_at=coalesce(l.converti_at,p.converted_client_at,now()),updated_at=now()
  from public.prospects p where p.lead_id=l.id and p.client_id is not null and (l.client_id is null or l.client_id=p.client_id);

  return jsonb_build_object('lead_client_links',v_lc,'prospect_client_links',v_pc,'lead_prospect_links',v_lp);
end; $$;
select public.reconcile_lead_prospect_client_links();

-- MIGRATION 20261016124906 | ensure_separate_prospect_records_from_combined_crm_page
-- Keep one combined CRM screen while storing qualified prospects independently.
-- A lead entering the prospect stage must have exactly one linked row in public.prospects.
CREATE OR REPLACE FUNCTION public.sync_lead_to_prospect_record()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
  v_prospect_id uuid;
BEGIN
  IF NEW.etape_pipeline <> 'prospect' THEN
    RETURN NEW;
  END IF;

  IF NEW.prospect_id IS NOT NULL THEN
    RETURN NEW;
  END IF;

  SELECT p.id INTO v_prospect_id
  FROM public.prospects p
  WHERE p.lead_id = NEW.id
  LIMIT 1;

  IF v_prospect_id IS NULL THEN
    INSERT INTO public.prospects (
      lead_id, client_id, proprietaire_id, nom, prenoms, civilite,
      telephone, whatsapp, email, district_id, region_id, departement_id,
      sous_prefecture_id, village_id, campement_id, region_residence,
      campement_quartier, type_lead, offre_code, formule_code, dispose_terrain,
      superficie_disponible_ha, superficie_a_valoriser_ha, superficie_souhaitee_ha,
      delai_demarrage, date_contact_souhaitee, creneau_prefere, mode_contact_prefere,
      statut, source, assigned_to, created_by, commentaire, created_at, updated_at
    ) VALUES (
      NEW.id, NEW.client_id, NEW.proprietaire_id, NEW.nom, NEW.prenoms, NEW.civilite,
      NEW.telephone, NEW.whatsapp, NEW.email, NEW.district_id, NEW.region_id,
      NEW.departement_id, NEW.sous_prefecture_id, NEW.village_id, NEW.campement_id,
      NEW.region_residence, NEW.campement_quartier, NEW.type_lead, NEW.offre_code,
      NEW.formule_code, COALESCE(NEW.dispose_terrain, false), NEW.superficie_disponible_ha,
      NEW.superficie_a_valoriser_ha, NEW.superficie_souhaitee_ha, NEW.delai_demarrage,
      NEW.date_contact_souhaitee, NEW.creneau_prefere, NEW.mode_contact_prefere,
      CASE WHEN NEW.statut IN ('nouveau','contacte') THEN 'qualifie' ELSE NEW.statut END,
      COALESCE(NEW.source, 'commercial_terrain'), NEW.assigned_to, NEW.created_by,
      NEW.commentaire, COALESCE(NEW.created_at, now()), now()
    )
    ON CONFLICT (lead_id) DO UPDATE SET updated_at = now()
    RETURNING id INTO v_prospect_id;

    IF v_prospect_id IS NULL THEN
      SELECT p.id INTO v_prospect_id FROM public.prospects p WHERE p.lead_id = NEW.id;
    END IF;
  END IF;

  NEW.prospect_id := v_prospect_id;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_lead_to_prospect_record ON public.leads;
CREATE TRIGGER trg_sync_lead_to_prospect_record
BEFORE INSERT OR UPDATE OF etape_pipeline, prospect_id ON public.leads
FOR EACH ROW
WHEN (NEW.etape_pipeline = 'prospect')
EXECUTE FUNCTION public.sync_lead_to_prospect_record();

-- Backfill existing qualified records without changing their lead IDs.
DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT l.id
    FROM public.leads l
    LEFT JOIN public.prospects p ON p.lead_id = l.id
    WHERE l.etape_pipeline = 'prospect' AND p.id IS NULL
  LOOP
    UPDATE public.leads SET etape_pipeline = 'prospect' WHERE id = r.id;
  END LOOP;
END $$;

-- Repair the reverse link for any prospect rows already present.
UPDATE public.leads l
SET prospect_id = p.id,
    updated_at = now()
FROM public.prospects p
WHERE p.lead_id = l.id
  AND l.prospect_id IS DISTINCT FROM p.id;

CREATE INDEX IF NOT EXISTS prospects_lead_id_idx ON public.prospects(lead_id);


-- MIGRATION 20261016124912 | fix_prospect_pipeline_trigger_after_lead_insert
CREATE OR REPLACE FUNCTION public.sync_lead_to_prospect_record()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
DECLARE
  v_prospect_id uuid;
BEGIN
  IF NEW.etape_pipeline <> 'prospect' THEN
    RETURN NEW;
  END IF;

  IF NEW.prospect_id IS NOT NULL THEN
    RETURN NEW;
  END IF;

  SELECT p.id INTO v_prospect_id
  FROM public.prospects p
  WHERE p.lead_id = NEW.id
  LIMIT 1;

  IF v_prospect_id IS NULL THEN
    INSERT INTO public.prospects (
      lead_id, client_id, proprietaire_id, nom, prenoms, civilite,
      telephone, whatsapp, email, district_id, region_id, departement_id,
      sous_prefecture_id, village_id, campement_id, region_residence,
      campement_quartier, type_lead, offre_code, formule_code, dispose_terrain,
      superficie_disponible_ha, superficie_a_valoriser_ha, superficie_souhaitee_ha,
      delai_demarrage, date_contact_souhaitee, creneau_prefere, mode_contact_prefere,
      statut, source, assigned_to, created_by, commentaire, created_at, updated_at
    ) VALUES (
      NEW.id, NEW.client_id, NEW.proprietaire_id, NEW.nom, NEW.prenoms, NEW.civilite,
      NEW.telephone, NEW.whatsapp, NEW.email, NEW.district_id, NEW.region_id,
      NEW.departement_id, NEW.sous_prefecture_id, NEW.village_id, NEW.campement_id,
      NEW.region_residence, NEW.campement_quartier, NEW.type_lead, NEW.offre_code,
      NEW.formule_code, COALESCE(NEW.dispose_terrain, false), NEW.superficie_disponible_ha,
      NEW.superficie_a_valoriser_ha, NEW.superficie_souhaitee_ha, NEW.delai_demarrage,
      NEW.date_contact_souhaitee, NEW.creneau_prefere, NEW.mode_contact_prefere,
      CASE WHEN NEW.statut IN ('nouveau','contacte') THEN 'qualifie' ELSE NEW.statut END,
      COALESCE(NEW.source, 'commercial_terrain'), NEW.assigned_to, NEW.created_by,
      NEW.commentaire, COALESCE(NEW.created_at, now()), now()
    )
    ON CONFLICT (lead_id) DO UPDATE SET updated_at = now()
    RETURNING id INTO v_prospect_id;

    IF v_prospect_id IS NULL THEN
      SELECT p.id INTO v_prospect_id FROM public.prospects p WHERE p.lead_id = NEW.id;
    END IF;
  END IF;

  IF v_prospect_id IS NOT NULL THEN
    UPDATE public.leads SET prospect_id = v_prospect_id
    WHERE id = NEW.id AND prospect_id IS DISTINCT FROM v_prospect_id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_lead_to_prospect_record ON public.leads;
CREATE TRIGGER trg_sync_lead_to_prospect_record
AFTER INSERT OR UPDATE OF etape_pipeline, prospect_id ON public.leads
FOR EACH ROW
WHEN (NEW.etape_pipeline = 'prospect')
EXECUTE FUNCTION public.sync_lead_to_prospect_record();

-- Ensure existing qualified rows are materialized as independent prospect records.
UPDATE public.leads
SET etape_pipeline = 'prospect'
WHERE etape_pipeline = 'prospect'
  AND prospect_id IS NULL;


-- MIGRATION 20261016201030 | allow_standalone_prospects
ALTER TABLE public.prospects ALTER COLUMN lead_id DROP NOT NULL;
CREATE INDEX IF NOT EXISTS prospects_lead_id_idx ON public.prospects(lead_id) WHERE lead_id IS NOT NULL;


-- MIGRATION 20261016232502 | allow_clients_own_portal_message_attachments
-- Allow a portal client to upload/read only attachments inside their own client folder.
DROP POLICY IF EXISTS "Clients upload own portal message attachments" ON storage.objects;
CREATE POLICY "Clients upload own portal message attachments"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'portail-messages'
  AND (storage.foldername(name))[1] = 'clients'
  AND EXISTS (
    SELECT 1 FROM public.clients c
    WHERE c.id::text = (storage.foldername(name))[2]
      AND c.user_id = (SELECT auth.uid())
  )
);

DROP POLICY IF EXISTS "Clients read own portal message attachments" ON storage.objects;
CREATE POLICY "Clients read own portal message attachments"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'portail-messages'
  AND (storage.foldername(name))[1] = 'clients'
  AND EXISTS (
    SELECT 1 FROM public.clients c
    WHERE c.id::text = (storage.foldername(name))[2]
      AND c.user_id = (SELECT auth.uid())
  )
);


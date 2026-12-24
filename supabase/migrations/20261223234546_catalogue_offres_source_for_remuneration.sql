-- Le catalogue Offres est la source unique des prix, mensualités et durées.
-- La grille de rémunération ne conserve que les règles de rémunération réellement configurables.
begin;

delete from public.grille_remuneration
where code_regle in (
  'PARAM_MENSUALITE_PALMINVEST',
  'PARAM_MENSUALITE_TERRAPALM',
  'PARAM_PRIX_COMPTANT_PALMINVEST',
  'PARAM_PRIX_COMPTANT_TERRAPALM',
  'PARAM_PRIX_CREDIT_PALMINVEST',
  'PARAM_PRIX_CREDIT_TERRAPALM',
  'PARAM_DUREE_PALMINVEST_TERRAPALM',
  'PARAM_DUREE_PALMTERROIR'
);

drop policy if exists grille_remuneration_public_read on public.grille_remuneration;
create policy grille_remuneration_public_read on public.grille_remuneration
for select to anon
using (
  code_regle in (
    'COMMERCIAL_ACQUISITION_PARTENAIRE',
    'COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA',
    'COMMERCIAL_ACQUISITION_ESSENTIEL',
    'COMMERCIAL_ACQUISITION_FLEXIBLE',
    'COMMERCIAL_REC_PARTENAIRE_AN1',
    'COMMERCIAL_REC_FLEXIBLE',
    'COMMERCIAL_BONUS_GLOBAL_PALIER_1',
    'COMMERCIAL_BONUS_GLOBAL_PALIER_2',
    'COMMERCIAL_BONUS_GLOBAL_PALIER_3',
    'COMMERCIAL_BONUS_GLOBAL_PALIER_4',
    'TECHNIQUE_MISE_EN_TERRE',
    'FONCIER_MOBILISATION_PAR_HECTARE',
    'FONCIER_BONUS_MENSUEL_50_HECTARES',
    'PARAM_COMMERCIAL_COMPTANT_TAUX',
    'PARAM_SEUIL_IMPAYES_BONUS',
    'PARAM_TECH_VISITE_AN1',
    'PARAM_TECH_VISITE_AN2',
    'PARAM_TECH_VISITE_AN3',
    'PARAM_TECH_TRANCHE_HA',
    'PARAM_TECH_BONUS_REUSSITE_90',
    'PARAM_TECH_BONUS_REUSSITE_95',
    'PARAM_TECH_BONUS_REUSSITE_98'
  )
);

create or replace view public.v_public_remuneration
with (security_barrier = true, security_invoker = false) as
select role_cible, type_remuneration, code_regle, montant, taux_pourcentage,
       annee_application, description, actif, offre_code, updated_at
from public.grille_remuneration
where code_regle in (
  'COMMERCIAL_ACQUISITION_PARTENAIRE',
  'COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA',
  'COMMERCIAL_ACQUISITION_ESSENTIEL',
  'COMMERCIAL_ACQUISITION_FLEXIBLE',
  'COMMERCIAL_REC_PARTENAIRE_AN1',
  'COMMERCIAL_REC_FLEXIBLE',
  'COMMERCIAL_BONUS_GLOBAL_PALIER_1',
  'COMMERCIAL_BONUS_GLOBAL_PALIER_2',
  'COMMERCIAL_BONUS_GLOBAL_PALIER_3',
  'COMMERCIAL_BONUS_GLOBAL_PALIER_4',
  'TECHNIQUE_MISE_EN_TERRE',
  'FONCIER_MOBILISATION_PAR_HECTARE',
  'FONCIER_BONUS_MENSUEL_50_HECTARES',
  'PARAM_COMMERCIAL_COMPTANT_TAUX',
  'PARAM_SEUIL_IMPAYES_BONUS',
  'PARAM_TECH_VISITE_AN1',
  'PARAM_TECH_VISITE_AN2',
  'PARAM_TECH_VISITE_AN3',
  'PARAM_TECH_TRANCHE_HA',
  'PARAM_TECH_BONUS_REUSSITE_90',
  'PARAM_TECH_BONUS_REUSSITE_95',
  'PARAM_TECH_BONUS_REUSSITE_98'
)

union all
select 'commercial', 'parametre_simulateur', 'PARAM_MENSUALITE_PALMINVEST',
       o.mensualite_par_ha::numeric, null::numeric, null::integer,
       'Mensualité issue du catalogue PalmInvest.', true, o.code, o.updated_at
from public.offres o
where upper(coalesce(o.famille_offre,'')) = 'PALMINVEST' and o.actif = true

union all
select 'commercial', 'parametre_simulateur', 'PARAM_MENSUALITE_TERRAPALM',
       o.mensualite_par_ha::numeric, null::numeric, null::integer,
       'Mensualité issue du catalogue TerraPalm.', true, o.code, o.updated_at
from public.offres o
where upper(coalesce(o.famille_offre,'')) = 'TERRAPALM' and o.actif = true

union all
select 'commercial', 'parametre_simulateur', 'PARAM_DUREE_PALMINVEST',
       o.duree_paiement_mois::numeric, null::numeric, null::integer,
       'Durée issue du catalogue PalmInvest.', true, o.code, o.updated_at
from public.offres o
where upper(coalesce(o.famille_offre,'')) = 'PALMINVEST' and o.actif = true

union all
select 'commercial', 'parametre_simulateur', 'PARAM_DUREE_TERRAPALM',
       o.duree_paiement_mois::numeric, null::numeric, null::integer,
       'Durée issue du catalogue TerraPalm.', true, o.code, o.updated_at
from public.offres o
where upper(coalesce(o.famille_offre,'')) = 'TERRAPALM' and o.actif = true

union all
select 'commercial', 'parametre_simulateur', 'PARAM_DUREE_PALMTERROIR',
       (formula.value->>'duree_paiement_mois')::numeric, null::numeric, null::integer,
       'Durée de la formule Flexible issue du catalogue PalmTerroir.', true, o.code, o.updated_at
from public.offres o
cross join lateral jsonb_array_elements(coalesce(o.formules_configuration::jsonb, '[]'::jsonb)) as formula(value)
where upper(coalesce(o.famille_offre,'')) = 'PALMTERROIR'
  and o.actif = true
  and upper(coalesce(formula.value->>'code','')) like '%FLEXIBLE%'

union all
select 'commercial', 'parametre_simulateur', 'PARAM_COMMISSION_COMPTANT_PALMINVEST',
       (o.montant_cash_par_ha::numeric * coalesce((
         select max(r.taux_pourcentage)::numeric / 100
         from public.grille_remuneration r
         where r.code_regle = 'PARAM_COMMERCIAL_COMPTANT_TAUX' and r.actif = true
       ), 0.03)), null::numeric, null::integer,
       'Commission comptant par hectare calculée depuis le prix du catalogue PalmInvest.', true, o.code, o.updated_at
from public.offres o
where upper(coalesce(o.famille_offre,'')) = 'PALMINVEST' and o.actif = true

union all
select 'commercial', 'parametre_simulateur', 'PARAM_COMMISSION_COMPTANT_TERRAPALM',
       (o.montant_cash_par_ha::numeric * coalesce((
         select max(r.taux_pourcentage)::numeric / 100
         from public.grille_remuneration r
         where r.code_regle = 'PARAM_COMMERCIAL_COMPTANT_TAUX' and r.actif = true
       ), 0.03)), null::numeric, null::integer,
       'Commission comptant par hectare calculée depuis le prix du catalogue TerraPalm.', true, o.code, o.updated_at
from public.offres o
where upper(coalesce(o.famille_offre,'')) = 'TERRAPALM' and o.actif = true;

revoke all on table public.v_public_remuneration from public;
revoke all on table public.v_public_remuneration from anon;
revoke all on table public.v_public_remuneration from authenticated;
grant select on table public.v_public_remuneration to anon, authenticated;

commit;

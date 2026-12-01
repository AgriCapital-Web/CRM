-- Public remuneration view: enforce caller RLS rather than view-owner privileges.
begin;
drop policy if exists grille_remuneration_public_read on public.grille_remuneration;
create policy grille_remuneration_public_read on public.grille_remuneration for select to anon
using (code_regle in ('COMMERCIAL_ACQUISITION_PARTENAIRE','COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA','COMMERCIAL_ACQUISITION_ESSENTIEL','COMMERCIAL_ACQUISITION_FLEXIBLE','COMMERCIAL_REC_PARTENAIRE_AN1','COMMERCIAL_REC_FLEXIBLE','COMMERCIAL_BONUS_GLOBAL_PALIER_1','COMMERCIAL_BONUS_GLOBAL_PALIER_2','COMMERCIAL_BONUS_GLOBAL_PALIER_3','COMMERCIAL_BONUS_GLOBAL_PALIER_4','TECHNIQUE_MISE_EN_TERRE','FONCIER_MOBILISATION_PAR_HECTARE','FONCIER_BONUS_MENSUEL_50_HECTARES'));
grant select (role_cible,type_remuneration,code_regle,montant,taux_pourcentage,annee_application,description,actif,offre_code,updated_at) on public.grille_remuneration to anon;
create or replace view public.v_public_remuneration with (security_barrier=true,security_invoker=true) as
select role_cible,type_remuneration,code_regle,montant,taux_pourcentage,annee_application,description,actif,offre_code,updated_at
from public.grille_remuneration
where code_regle in ('COMMERCIAL_ACQUISITION_PARTENAIRE','COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA','COMMERCIAL_ACQUISITION_ESSENTIEL','COMMERCIAL_ACQUISITION_FLEXIBLE','COMMERCIAL_REC_PARTENAIRE_AN1','COMMERCIAL_REC_FLEXIBLE','COMMERCIAL_BONUS_GLOBAL_PALIER_1','COMMERCIAL_BONUS_GLOBAL_PALIER_2','COMMERCIAL_BONUS_GLOBAL_PALIER_3','COMMERCIAL_BONUS_GLOBAL_PALIER_4','TECHNIQUE_MISE_EN_TERRE','FONCIER_MOBILISATION_PAR_HECTARE','FONCIER_BONUS_MENSUEL_50_HECTARES');
revoke all on table public.v_public_remuneration from public;
revoke all on table public.v_public_remuneration from anon;
revoke all on table public.v_public_remuneration from authenticated;
grant select on table public.v_public_remuneration to anon,authenticated;
commit;

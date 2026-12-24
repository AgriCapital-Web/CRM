-- Page publique /remuneration : paramètres du simulateur (42/36 mois, comptant 3 %, barèmes techniques).
-- Migration additive : conserve les règles métier existantes et les paramètres déjà édités.
begin;
alter table public.grille_remuneration drop constraint if exists grille_remuneration_type_remuneration_check;
alter table public.grille_remuneration add constraint grille_remuneration_type_remuneration_check check (type_remuneration = any (array['acquisition'::text,'recouvrement_mensuel'::text,'cash'::text,'salaire_fixe'::text,'prime_ha'::text,'bonus_qualite'::text,'commission_ha_signature'::text,'commission_cash'::text,'commission_surplus_pi'::text,'commission_recouvrement'::text,'bonus_palier'::text,'objectif_mensuel'::text,'mobilisation_fonciere'::text,'commission_technique'::text,'parametre_simulateur'::text]));
insert into public.grille_remuneration(role_cible,type_remuneration,montant,taux_pourcentage,annee_application,description,actif,code_regle,offre_code,updated_at) values
('commercial','parametre_simulateur',null,3,null,'Paiement comptant intégral : 3 % du montant encaissé, en remplacement de la commission de recouvrement.',true,'PARAM_COMMERCIAL_COMPTANT_TAUX',null,now()),
('commercial','parametre_simulateur',null,25,null,'Seuil d''impayés à partir duquel le bonus mensuel est annulé.',true,'PARAM_SEUIL_IMPAYES_BONUS',null,now()),
('commercial','parametre_simulateur',56600,null,null,'PalmInvest — mensualité unique par hectare, identique chaque mois.',true,'PARAM_MENSUALITE_PALMINVEST','PALMINVEST',now()),
('commercial','parametre_simulateur',36600,null,null,'TerraPalm — mensualité unique par hectare, identique chaque mois.',true,'PARAM_MENSUALITE_TERRAPALM','TERRAPALM',now()),
('commercial','parametre_simulateur',2266000,null,null,'PalmInvest — prix au comptant par hectare.',true,'PARAM_PRIX_COMPTANT_PALMINVEST','PALMINVEST',now()),
('commercial','parametre_simulateur',1466200,null,null,'TerraPalm — prix au comptant par hectare.',true,'PARAM_PRIX_COMPTANT_TERRAPALM','TERRAPALM',now()),
('commercial','parametre_simulateur',2467900,null,null,'PalmInvest — prix à crédit par hectare.',true,'PARAM_PRIX_CREDIT_PALMINVEST','PALMINVEST',now()),
('commercial','parametre_simulateur',1621900,null,null,'TerraPalm — prix à crédit par hectare.',true,'PARAM_PRIX_CREDIT_TERRAPALM','TERRAPALM',now()),
('commercial','parametre_simulateur',42,null,null,'PalmInvest / TerraPalm — durée de paiement en mois.',true,'PARAM_DUREE_PALMINVEST_TERRAPALM',null,now()),
('commercial','parametre_simulateur',36,null,null,'PalmTerroir Flexible — durée de paiement en mois.',true,'PARAM_DUREE_PALMTERROIR',null,now()),
('equipe_technique','parametre_simulateur',2000,null,1,'Visite par hectare et par mois — 12 premiers mois après la mise en terre.',true,'PARAM_TECH_VISITE_AN1',null,now()),
('equipe_technique','parametre_simulateur',1000,null,2,'Visite par hectare et par mois — année 2.',true,'PARAM_TECH_VISITE_AN2',null,now()),
('equipe_technique','parametre_simulateur',500,null,3,'Visite par hectare et par mois — année 3 et suivantes.',true,'PARAM_TECH_VISITE_AN3',null,now()),
('equipe_technique','parametre_simulateur',50,null,null,'Bonus annuel de réussite : taille de la tranche, en hectares suivis.',true,'PARAM_TECH_TRANCHE_HA',null,now()),
('equipe_technique','parametre_simulateur',50000,90,null,'Bonus annuel par tranche de 50 ha — taux de réussite au 12e mois ≥ 90 %.',true,'PARAM_TECH_BONUS_REUSSITE_90',null,now()),
('equipe_technique','parametre_simulateur',75000,95,null,'Bonus annuel par tranche de 50 ha — taux de réussite au 12e mois ≥ 95 %.',true,'PARAM_TECH_BONUS_REUSSITE_95',null,now()),
('equipe_technique','parametre_simulateur',100000,98,null,'Bonus annuel par tranche de 50 ha — taux de réussite au 12e mois ≥ 98 %.',true,'PARAM_TECH_BONUS_REUSSITE_98',null,now())
on conflict(code_regle) where code_regle is not null do nothing;
drop policy if exists grille_remuneration_public_read on public.grille_remuneration;
create policy grille_remuneration_public_read on public.grille_remuneration for select to anon
using (code_regle in ('COMMERCIAL_ACQUISITION_PARTENAIRE','COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA','COMMERCIAL_ACQUISITION_ESSENTIEL','COMMERCIAL_ACQUISITION_FLEXIBLE','COMMERCIAL_REC_PARTENAIRE_AN1','COMMERCIAL_REC_FLEXIBLE','COMMERCIAL_BONUS_GLOBAL_PALIER_1','COMMERCIAL_BONUS_GLOBAL_PALIER_2','COMMERCIAL_BONUS_GLOBAL_PALIER_3','COMMERCIAL_BONUS_GLOBAL_PALIER_4','TECHNIQUE_MISE_EN_TERRE','FONCIER_MOBILISATION_PAR_HECTARE','FONCIER_BONUS_MENSUEL_50_HECTARES') or code_regle like 'PARAM\_%');
create or replace view public.v_public_remuneration with (security_barrier=true,security_invoker=true) as
select role_cible,type_remuneration,code_regle,montant,taux_pourcentage,annee_application,description,actif,offre_code,updated_at
from public.grille_remuneration
where code_regle in ('COMMERCIAL_ACQUISITION_PARTENAIRE','COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA','COMMERCIAL_ACQUISITION_ESSENTIEL','COMMERCIAL_ACQUISITION_FLEXIBLE','COMMERCIAL_REC_PARTENAIRE_AN1','COMMERCIAL_REC_FLEXIBLE','COMMERCIAL_BONUS_GLOBAL_PALIER_1','COMMERCIAL_BONUS_GLOBAL_PALIER_2','COMMERCIAL_BONUS_GLOBAL_PALIER_3','COMMERCIAL_BONUS_GLOBAL_PALIER_4','TECHNIQUE_MISE_EN_TERRE','FONCIER_MOBILISATION_PAR_HECTARE','FONCIER_BONUS_MENSUEL_50_HECTARES') or code_regle like 'PARAM\_%';
revoke all on table public.v_public_remuneration from public;
revoke all on table public.v_public_remuneration from anon;
revoke all on table public.v_public_remuneration from authenticated;
grant select on table public.v_public_remuneration to anon,authenticated;
update public.grille_remuneration set description='5 000 FCFA par intervention complète validée : défrichage et nettoyage du terrain, préparation puis mise en terre intégralement achevée. Les tâches isolées ne constituent pas chacune une intervention distincte.',updated_at=now() where code_regle='TECHNIQUE_MISE_EN_TERRE';
commit;

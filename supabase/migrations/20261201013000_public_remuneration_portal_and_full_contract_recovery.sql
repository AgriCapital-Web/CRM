-- Portail public des rémunérations, barème foncier et recouvrement sur toute la durée contractuelle.
begin;
update public.grille_remuneration set description='PalmInvest / TerraPalm — 2,5 % sur chaque mensualité encaissée pendant toute la durée du contrat.',actif=true,updated_at=now() where code_regle='COMMERCIAL_REC_PARTENAIRE_AN1';
update public.grille_remuneration set description='PalmInvest / TerraPalm — règle historique remplacée par le taux commun appliqué pendant toute la durée du contrat.',actif=false,updated_at=now() where code_regle in ('COMMERCIAL_REC_PARTENAIRE_AN2','COMMERCIAL_REC_PARTENAIRE_AN3');
update public.grille_remuneration set description='PalmTerroir — Flexible : 2,5 % sur chaque mensualité encaissée pendant toute la durée du contrat.',actif=true,updated_at=now() where code_regle='COMMERCIAL_REC_FLEXIBLE';

insert into public.grille_remuneration(role_cible,type_remuneration,montant,taux_pourcentage,annee_application,description,actif,code_regle,offre_code,updated_at)
values
('mobilisateur_foncier','mobilisation_fonciere',10000,0,1,'Rémunération unique de 10 000 FCFA par hectare mobilisé.',true,'FONCIER_MOBILISATION_PAR_HECTARE',null,now()),
('mobilisateur_foncier','mobilisation_fonciere',25000,0,50,'Bonus mensuel de 25 000 FCFA par tranche complète de 50 hectares mobilisés dans le mois.',true,'FONCIER_BONUS_MENSUEL_50_HECTARES',null,now())
on conflict(code_regle) where code_regle is not null do update set role_cible=excluded.role_cible,type_remuneration=excluded.type_remuneration,montant=excluded.montant,taux_pourcentage=excluded.taux_pourcentage,annee_application=excluded.annee_application,description=excluded.description,actif=true,updated_at=now();

create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void language plpgsql security definer set search_path to 'public'
as $function$
declare p record; c record; pid uuid; amount numeric:=0; base_amount numeric:=0; rate numeric:=0; offer text; kind text; existing_id uuid; yr integer:=1; rule_key text;
begin
 select * into p from public.paiements where id=p_paiement_id;
 if not found or lower(coalesce(p.statut,''))<>'valide' then return; end if;
 select id,commercial_id,formule_code,famille_offre,formule_nom,montant_total_contrat,contrat_debut_at,total_hectares into c from public.clients where id=p.client_id;
 if not found or c.commercial_id is null then return; end if;
 select id into pid from public.profiles where user_id=c.commercial_id and actif=true limit 1;
 if pid is null or not private.is_commercial_assignable(c.commercial_id) then return; end if;
 offer:=upper(concat_ws(' ',c.formule_code,c.famille_offre,c.formule_nom));
 if offer like '%FLEXIBLE%' then kind:='flexible';
 elsif offer like '%ESSENTIEL%' or offer like '%PALMTERROIR%' then kind:='essentiel';
 elsif offer like '%PALMINVEST%' or offer like '%TERRAPALM%' or offer like '%TERRA PALM%' then kind:='partenaire';
 else kind:='inconnu'; end if;

 if coalesce(p.est_paiement_initial,false) or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
  select id into existing_id from public.commissions where client_id=c.id and type_commission='acquisition' limit 1;
  if existing_id is not null then perform public.recalculer_portefeuilles_commissions(); return; end if;
  if kind='partenaire' and (upper(coalesce(c.famille_offre,''))='PALMINVEST' or upper(coalesce(c.formule_code,'')) like '%PALMINVEST%') then
   base_amount:=coalesce(c.total_hectares,(select sum(a.superficie_ha) from public.acquisitions a where a.client_id=c.id),0);
   select montant into rate from public.grille_remuneration where code_regle='COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA' and actif=true order by updated_at desc limit 1;
   rate:=coalesce(rate,10000); amount:=rate*base_amount;
  else
   base_amount:=coalesce(c.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
   rule_key:=case kind when 'flexible' then 'COMMERCIAL_ACQUISITION_FLEXIBLE' when 'essentiel' then 'COMMERCIAL_ACQUISITION_ESSENTIEL' when 'partenaire' then 'COMMERCIAL_ACQUISITION_PARTENAIRE' else null end;
   if rule_key is not null then select montant into amount from public.grille_remuneration where code_regle=rule_key and actif=true order by updated_at desc limit 1; end if;
   amount:=coalesce(amount,0);
  end if;
  if amount>0 then
   insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,valide_par,date_validation,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
   values(pid,p.plantation_id,'acquisition',base_amount,rate,amount,coalesce(p.date_paiement::date,current_date),'validee',coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),p.id,c.id,rate,1)
   on conflict(client_id) where type_commission='acquisition' and client_id is not null do nothing;
  end if;
  perform public.recalculer_portefeuilles_commissions(); return;
 end if;

 if upper(coalesce(p.type_paiement,''))<>'MENSUALITE' or kind='inconnu' then return; end if;
 select id into existing_id from public.commissions where paiement_id=p.id and type_commission='recouvrement_mensuel' limit 1;
 if existing_id is not null then perform public.recalculer_portefeuilles_commissions(); return; end if;
 if coalesce(p.numero_echeance,0)>0 then yr:=ceil(p.numero_echeance::numeric/12.0)::integer;
 elsif c.contrat_debut_at is not null then yr:=greatest(1,extract(year from age(coalesce(p.date_paiement::date,current_date),c.contrat_debut_at))::integer+1);
 else yr:=1; end if;
 yr:=greatest(1,yr);
 if kind='partenaire' then rule_key:='COMMERCIAL_REC_PARTENAIRE_AN1';
 elsif kind='flexible' then rule_key:='COMMERCIAL_REC_FLEXIBLE';
 else rule_key:='COMMERCIAL_REC_ESSENTIEL'; end if;
 select coalesce(taux_pourcentage,0) into rate from public.grille_remuneration where code_regle=rule_key and actif=true order by updated_at desc limit 1;
 base_amount:=coalesce(p.montant_paye,p.montant,0); amount:=round(base_amount*coalesce(rate,0)/100.0,2);
 if amount>0 then
  insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
  values(pid,p.plantation_id,'recouvrement_mensuel',base_amount,rate,amount,coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,c.id,rate,yr)
  on conflict(paiement_id) where paiement_id is not null do nothing;
 end if;
 perform public.recalculer_portefeuilles_commissions();
end;
$function$;

create or replace view public.v_public_remuneration with (security_barrier=true,security_invoker=false) as
select role_cible,type_remuneration,code_regle,montant,taux_pourcentage,annee_application,description,actif,offre_code,updated_at
from public.grille_remuneration
where code_regle in ('COMMERCIAL_ACQUISITION_PARTENAIRE','COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA','COMMERCIAL_ACQUISITION_ESSENTIEL','COMMERCIAL_ACQUISITION_FLEXIBLE','COMMERCIAL_REC_PARTENAIRE_AN1','COMMERCIAL_REC_FLEXIBLE','COMMERCIAL_BONUS_GLOBAL_PALIER_1','COMMERCIAL_BONUS_GLOBAL_PALIER_2','COMMERCIAL_BONUS_GLOBAL_PALIER_3','COMMERCIAL_BONUS_GLOBAL_PALIER_4','TECHNIQUE_MISE_EN_TERRE','FONCIER_MOBILISATION_PAR_HECTARE','FONCIER_BONUS_MENSUEL_50_HECTARES');
comment on view public.v_public_remuneration is 'Vue publique en lecture seule des seuls barèmes commerciaux, techniques et fonciers autorisés. Exclut les salaires et toutes les données individuelles.';
revoke all on table public.v_public_remuneration from public;
revoke all on table public.v_public_remuneration from anon;
revoke all on table public.v_public_remuneration from authenticated;
grant select on table public.v_public_remuneration to anon,authenticated;
commit;

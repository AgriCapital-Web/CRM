-- Commissions commerciales : barème final (24/12/2026), sans toucher aux commissions déjà calculées.
--  * Fixe par hectare inchangé : PalmInvest/TerraPalm 10 000, Flexible 5 000, Essentielle 15 000 (règles grille_remuneration).
--  * Comptant : le pourcentage PARAM_COMMERCIAL_COMPTANT_TAUX (3 %) du montant encaissé est ajouté à la commission d'acquisition.
--  * Crédit : recouvrement 2,5 % de chaque mensualité encaissée, uniquement jusqu'à la dernière échéance (durée du contrat : 42 ou 36 mois).
--  * Promotion : pendant sa période, le POURCENTAGE de commission est réduit du taux de réduction de la promotion ; le fixe par hectare ne change pas.
create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $function$
declare p record; c record; pid uuid; amount numeric:=0; base_amount numeric:=0; rate numeric:=0; offer text; kind text; existing_id uuid; yr integer:=1; rule_key text;
        ha numeric:=0; fixed_rate numeric:=0; promo_pct numeric:=0; promo_factor numeric:=1; cash_rate numeric:=0; cash_amount numeric:=0; contract_months integer; ref_date date; is_cash boolean:=false;
begin
 select * into p from public.paiements where id=p_paiement_id;
 if not found or lower(coalesce(p.statut,''))<>'valide' then return; end if;
 select id,commercial_id,formule_code,famille_offre,formule_nom,montant_total_contrat,contrat_debut_at,total_hectares,promotion_id,mode_paiement,duree_paiement_mois into c from public.clients where id=p.client_id;
 if not found or c.commercial_id is null then return; end if;
 select id into pid from public.profiles where user_id=c.commercial_id and actif=true limit 1;
 if pid is null or not private.is_commercial_assignable(c.commercial_id) then return; end if;
 offer:=upper(concat_ws(' ',c.formule_code,c.famille_offre,c.formule_nom));
 if offer like '%FLEXIBLE%' then kind:='flexible';
 elsif offer like '%ESSENTIEL%' or offer like '%PALMTERROIR%' then kind:='essentiel';
 elsif offer like '%PALMINVEST%' or offer like '%TERRAPALM%' or offer like '%TERRA PALM%' then kind:='partenaire';
 else kind:='inconnu'; end if;

 -- Promotion en cours à la date du contrat : réduit uniquement les pourcentages.
 ref_date:=coalesce(c.contrat_debut_at::date,p.date_paiement::date,current_date);
 if c.promotion_id is not null then
  select coalesce(pourcentage_reduction,0) into promo_pct from public.promotions
   where id=c.promotion_id and (date_debut is null or date_debut<=ref_date) and (date_fin is null or date_fin>=ref_date) limit 1;
  promo_factor:=greatest(0,1-coalesce(promo_pct,0)/100.0);
 end if;
 is_cash:=lower(coalesce(c.mode_paiement,'')) like 'comptant%' or lower(coalesce(c.mode_paiement,'')) like 'cash%';

 if coalesce(p.est_paiement_initial,false) or upper(coalesce(p.type_paiement,'')) in ('PI','PAIEMENT_INITIAL') then
  select id into existing_id from public.commissions where client_id=c.id and type_commission='acquisition' limit 1;
  if existing_id is not null then perform public.recalculer_portefeuilles_commissions(); return; end if;
  ha:=coalesce(nullif(c.total_hectares,0),(select sum(a.superficie_ha) from public.acquisitions a where a.client_id=c.id),0);
  if kind='partenaire' then
   select montant into fixed_rate from public.grille_remuneration where code_regle='COMMERCIAL_ACQUISITION_PALMINVEST_PAR_HA' and actif=true order by updated_at desc limit 1;
   fixed_rate:=coalesce(fixed_rate,10000);
  elsif kind in ('flexible','essentiel') then
   rule_key:=case kind when 'flexible' then 'COMMERCIAL_ACQUISITION_FLEXIBLE' else 'COMMERCIAL_ACQUISITION_ESSENTIEL' end;
   select montant into fixed_rate from public.grille_remuneration where code_regle=rule_key and actif=true order by updated_at desc limit 1;
   fixed_rate:=coalesce(fixed_rate,0);
  end if;
  base_amount:=ha; rate:=fixed_rate; amount:=fixed_rate*ha;
  -- Comptant : 3 % du montant encaissé (hors Essentielle, qui n'a pas de recouvrement).
  if is_cash and kind in ('partenaire','flexible') then
   select taux_pourcentage into cash_rate from public.grille_remuneration where code_regle='PARAM_COMMERCIAL_COMPTANT_TAUX' and actif=true order by updated_at desc limit 1;
   cash_rate:=coalesce(cash_rate,3)*promo_factor;
   cash_amount:=round(coalesce(p.montant_paye,p.montant,0)*cash_rate/100.0,2);
   amount:=amount+cash_amount;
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
 -- Le recouvrement s'arrête à la dernière échéance du contrat.
 contract_months:=coalesce(nullif(c.duree_paiement_mois,0),case when kind='partenaire' then 42 else 36 end);
 if coalesce(p.numero_echeance,0)>contract_months then perform public.recalculer_portefeuilles_commissions(); return; end if;
 if kind='partenaire' then rule_key:='COMMERCIAL_REC_PARTENAIRE_AN1';
 elsif kind='flexible' then rule_key:='COMMERCIAL_REC_FLEXIBLE';
 else rule_key:='COMMERCIAL_REC_ESSENTIEL'; end if;
 select coalesce(taux_pourcentage,0) into rate from public.grille_remuneration where code_regle=rule_key and actif=true order by updated_at desc limit 1;
 rate:=coalesce(rate,0)*promo_factor;
 base_amount:=coalesce(p.montant_paye,p.montant,0); amount:=round(base_amount*rate/100.0,2);
 if amount>0 then
  insert into public.commissions(profile_id,plantation_id,type_commission,montant_base,taux_commission,montant_commission,periode,statut,date_calcul,paiement_id,client_id,taux_applique,annee_contrat)
  values(pid,p.plantation_id,'recouvrement_mensuel',base_amount,rate,amount,coalesce(p.date_paiement::date,current_date),'calculee',now(),p.id,c.id,rate,yr)
  on conflict(paiement_id) where paiement_id is not null do nothing;
 end if;
 perform public.recalculer_portefeuilles_commissions();
end;
$function$;

-- ARCHIVE HISTORIQUE CRM — sources récupérées depuis supabase_migrations.schema_migrations.
-- NE PAS EXÉCUTER : ces migrations ont déjà été enregistrées dans l'historique de production.

-- MIGRATION 20260928092414 | 20260928095000_pi_activation_client_foncier
create or replace function public.finalize_portal_payment(_paiement_id uuid,_transaction_id text default null,_provider_amount numeric default null,_metadata jsonb default '{}'::jsonb,_validated_at timestamptz default now())
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_payment public.paiements%rowtype; v_plantation public.plantations%rowtype; v_client public.clients%rowtype; v_paid numeric; v_was_valid boolean; v_days integer:=0; v_new_days integer; v_activation_date date:=_validated_at::date;
begin
 select * into v_payment from public.paiements where id=_paiement_id for update;
 if not found then raise exception 'Paiement introuvable'; end if;
 select * into v_client from public.clients where id=v_payment.client_id for update;
 if not found then raise exception 'Client du paiement introuvable'; end if;
 if _provider_amount is not null and abs(_provider_amount-coalesce(v_payment.montant,0))>1 then raise exception 'Montant fournisseur incohérent'; end if;
 if _transaction_id is not null and exists(select 1 from public.paiements where kkiapay_transaction_id=_transaction_id and id<>v_payment.id) then raise exception 'Transaction déjà rattachée à un autre paiement'; end if;
 v_was_valid:=v_payment.statut='valide';
 v_paid:=case when coalesce(v_payment.est_depot_initial,false) and coalesce(v_payment.montant,0)=0 then 0 else coalesce(_provider_amount,v_payment.montant_paye,v_payment.montant,0) end;

 if not v_was_valid then
   update public.paiements set statut='valide',montant_paye=v_paid,date_paiement=coalesce(date_paiement,_validated_at),date_validation=coalesce(date_validation,_validated_at),kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),metadata=coalesce(metadata,'{}'::jsonb)||coalesce(_metadata,'{}'::jsonb),updated_at=now() where id=v_payment.id;
 else
   update public.paiements set kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),metadata=coalesce(metadata,'{}'::jsonb)||coalesce(_metadata,'{}'::jsonb),updated_at=now() where id=v_payment.id;
 end if;

 if coalesce(v_payment.est_depot_initial,false) and v_payment.plantation_id is not null then
   select * into v_plantation from public.plantations where id=v_payment.plantation_id and client_id=v_payment.client_id for update;
   if not found then raise exception 'Plantation du paiement introuvable'; end if;

   -- PI valide = déblocage automatique de la plantation côté client.
   update public.plantations
      set superficie_activee=superficie_ha,
          montant_pi_paye=greatest(coalesce(montant_pi_paye,0),v_paid),
          date_activation=coalesce(date_activation,v_activation_date),
          statut='actif',
          statut_global='actif',
          updated_at=now()
    where id=v_plantation.id;

   -- Si la plantation repose sur une parcelle foncière, son activation est propagée
   -- à la parcelle : le propriétaire foncier bénéficie du même déblocage foncier.
   if v_plantation.parcelle_id is not null then
     update public.parcelles
        set plantation_partagee_activee=true,
            plantation_date_activation=coalesce(plantation_date_activation,v_activation_date),
            statut=case when coalesce(statut,'') in ('','en_attente','reservee','bloquee') then 'active' else statut end,
            updated_at=now()
      where id=v_plantation.parcelle_id;
   end if;

   -- Le compte client est immédiatement rendu actif après PI validé.
   update public.clients
      set compte_actif=true,
          statut=case when coalesce(statut,'') in ('','en_attente_pi','en_attente') then 'actif' else statut end,
          statut_global='actif',
          paiement_initial_paye_at=coalesce(paiement_initial_paye_at,_validated_at),
          pi_paye_at=coalesce(pi_paye_at,_validated_at),
          updated_at=now()
    where id=v_payment.client_id;

   -- Conserver la mécanique existante de provisionnement/schédule.
   begin
     perform public.ensure_client_repayment_schedule(v_payment.client_id);
   exception when undefined_function then null;
   end;

 elsif not v_was_valid and v_payment.plantation_id is not null and v_paid>0 then
   v_days:=public.portal_days_for_amount(v_payment.client_id,v_payment.plantation_id,v_paid);
   v_new_days:=least(coalesce(v_client.jours_contrat_total,2147483647),coalesce(v_client.jours_payes,0)+v_days);
   update public.clients
      set jours_payes=v_new_days,
          taux_journalier_ha=public.portal_client_daily_rate(v_payment.client_id,_validated_at::date),
          prochaine_echeance=case when contrat_debut_at is not null then (contrat_debut_at+v_new_days)::date else prochaine_echeance end,
          jours_retard=case when contrat_debut_at is not null then greatest(0,current_date-(contrat_debut_at+v_new_days)::date) else jours_retard end,
          updated_at=now()
    where id=v_payment.client_id;
 end if;

 if not v_was_valid then
   insert into public.historique_activites(table_name,record_id,action,details,nouvelles_valeurs)
   values(
     'paiements',
     v_payment.id::text,
     case when coalesce(v_payment.est_depot_initial,false) then 'PORTAL_PI_VALIDATED' else 'PORTAL_MONTHLY_PAYMENT_VALIDATED' end,
     case when coalesce(v_payment.est_depot_initial,false)
       then 'PI validé : plantation débloquée automatiquement et activation foncière propagée si une parcelle est liée.'
       else 'Paiement validé et jours couverts crédités automatiquement' end,
     jsonb_build_object(
       'reference',v_payment.reference,
       'transaction_id',_transaction_id,
       'montant_paye',v_paid,
       'jours_credites',v_days,
       'jours_payes_apres',case when coalesce(v_payment.est_depot_initial,false) then v_client.jours_payes else v_new_days end,
       'validated_at',_validated_at,
       'client_id',v_payment.client_id,
       'plantation_id',v_payment.plantation_id,
       'parcelle_id',case when coalesce(v_payment.est_depot_initial,false) then v_plantation.parcelle_id else null end
     )
   );
 end if;

 return jsonb_build_object(
   'success',true,
   'already_validated',v_was_valid,
   'paiement_id',v_payment.id,
   'client_id',v_payment.client_id,
   'plantation_id',v_payment.plantation_id,
   'parcelle_id',case when coalesce(v_payment.est_depot_initial,false) then v_plantation.parcelle_id else null end,
   'montant_paye',v_paid,
   'jours_credites',v_days,
   'jours_payes',case when coalesce(v_payment.est_depot_initial,false) then v_client.jours_payes else coalesce(v_new_days,v_client.jours_payes) end,
   'activated',coalesce(v_payment.est_depot_initial,false),
   'plantation_activee',coalesce(v_payment.est_depot_initial,false),
   'foncier_active',case when coalesce(v_payment.est_depot_initial,false) then v_plantation.parcelle_id is not null else false end
 );
end; $$;

-- MIGRATION 20260928093756 | anstat_rgph2021_districts_regions_departements
begin;
update public.districts set nom='Autonome D''Abidjan',est_actif=true where code='01'; insert into public.districts(nom,code,est_actif) select 'Autonome D''Abidjan','01',true where not exists(select 1 from public.districts where code='01');
update public.districts set nom='Haut-Sassandra-Marahoue',est_actif=true where code='07'; insert into public.districts(nom,code,est_actif) select 'Haut-Sassandra-Marahoue','07',true where not exists(select 1 from public.districts where code='07');
update public.districts set nom='Savanes',est_actif=true where code='11'; insert into public.districts(nom,code,est_actif) select 'Savanes','11',true where not exists(select 1 from public.districts where code='11');
update public.districts set nom='Vallee Du Bandama',est_actif=true where code='12'; insert into public.districts(nom,code,est_actif) select 'Vallee Du Bandama','12',true where not exists(select 1 from public.districts where code='12');
update public.districts set nom='Comoe',est_actif=true where code='04'; insert into public.districts(nom,code,est_actif) select 'Comoe','04',true where not exists(select 1 from public.districts where code='04');
update public.districts set nom='Montagnes',est_actif=true where code='10'; insert into public.districts(nom,code,est_actif) select 'Montagnes','10',true where not exists(select 1 from public.districts where code='10');
update public.districts set nom='Autonome De Yamoussoukro',est_actif=true where code='02'; insert into public.districts(nom,code,est_actif) select 'Autonome De Yamoussoukro','02',true where not exists(select 1 from public.districts where code='02');
update public.districts set nom='Zanzan',est_actif=true where code='14'; insert into public.districts(nom,code,est_actif) select 'Zanzan','14',true where not exists(select 1 from public.districts where code='14');
update public.districts set nom='Bas-Sassandra',est_actif=true where code='03'; insert into public.districts(nom,code,est_actif) select 'Bas-Sassandra','03',true where not exists(select 1 from public.districts where code='03');
update public.districts set nom='Denguele',est_actif=true where code='05'; insert into public.districts(nom,code,est_actif) select 'Denguele','05',true where not exists(select 1 from public.districts where code='05');
update public.districts set nom='Lacs',est_actif=true where code='08'; insert into public.districts(nom,code,est_actif) select 'Lacs','08',true where not exists(select 1 from public.districts where code='08');
update public.districts set nom='Woroba',est_actif=true where code='13'; insert into public.districts(nom,code,est_actif) select 'Woroba','13',true where not exists(select 1 from public.districts where code='13');
update public.districts set nom='Gôh-Djiboua',est_actif=true where code='06'; insert into public.districts(nom,code,est_actif) select 'Gôh-Djiboua','06',true where not exists(select 1 from public.districts where code='06');
update public.districts set nom='Lagunes',est_actif=true where code='09'; insert into public.districts(nom,code,est_actif) select 'Lagunes','09',true where not exists(select 1 from public.districts where code='09');
update public.regions set nom='Abidjan',district_id=(select id from public.districts where code='01' limit 1),est_active=true where code='01'; insert into public.regions(nom,code,district_id,est_active) select 'Abidjan','01',(select id from public.districts where code='01' limit 1),true where not exists(select 1 from public.regions where code='01');
update public.regions set nom='Agneby-Tiassa',district_id=(select id from public.districts where code='09' limit 1),est_active=true where code='16'; insert into public.regions(nom,code,district_id,est_active) select 'Agneby-Tiassa','16',(select id from public.districts where code='09' limit 1),true where not exists(select 1 from public.regions where code='16');
update public.regions set nom='Bafing',district_id=(select id from public.districts where code='13' limit 1),est_active=true where code='19'; insert into public.regions(nom,code,district_id,est_active) select 'Bafing','19',(select id from public.districts where code='13' limit 1),true where not exists(select 1 from public.regions where code='19');
update public.regions set nom='Bagoue',district_id=(select id from public.districts where code='11' limit 1),est_active=true where code='20'; insert into public.regions(nom,code,district_id,est_active) select 'Bagoue','20',(select id from public.districts where code='11' limit 1),true where not exists(select 1 from public.regions where code='20');
update public.regions set nom='Belier',district_id=(select id from public.districts where code='08' limit 1),est_active=true where code='21'; insert into public.regions(nom,code,district_id,est_active) select 'Belier','21',(select id from public.districts where code='08' limit 1),true where not exists(select 1 from public.regions where code='21');
update public.regions set nom='Bere',district_id=(select id from public.districts where code='13' limit 1),est_active=true where code='22'; insert into public.regions(nom,code,district_id,est_active) select 'Bere','22',(select id from public.districts where code='13' limit 1),true where not exists(select 1 from public.regions where code='22');
update public.regions set nom='Bounkani',district_id=(select id from public.districts where code='14' limit 1),est_active=true where code='23'; insert into public.regions(nom,code,district_id,est_active) select 'Bounkani','23',(select id from public.districts where code='14' limit 1),true where not exists(select 1 from public.regions where code='23');
update public.regions set nom='Cavally',district_id=(select id from public.districts where code='10' limit 1),est_active=true where code='18'; insert into public.regions(nom,code,district_id,est_active) select 'Cavally','18',(select id from public.districts where code='10' limit 1),true where not exists(select 1 from public.regions where code='18');
update public.regions set nom='Folon',district_id=(select id from public.districts where code='05' limit 1),est_active=true where code='24'; insert into public.regions(nom,code,district_id,est_active) select 'Folon','24',(select id from public.districts where code='05' limit 1),true where not exists(select 1 from public.regions where code='24');
update public.regions set nom='Gbeke',district_id=(select id from public.districts where code='12' limit 1),est_active=true where code='04'; insert into public.regions(nom,code,district_id,est_active) select 'Gbeke','04',(select id from public.districts where code='12' limit 1),true where not exists(select 1 from public.regions where code='04');
update public.regions set nom='Gbokle',district_id=(select id from public.districts where code='03' limit 1),est_active=true where code='25'; insert into public.regions(nom,code,district_id,est_active) select 'Gbokle','25',(select id from public.districts where code='03' limit 1),true where not exists(select 1 from public.regions where code='25');
update public.regions set nom='Gôh',district_id=(select id from public.districts where code='06' limit 1),est_active=true where code='17'; insert into public.regions(nom,code,district_id,est_active) select 'Gôh','17',(select id from public.districts where code='06' limit 1),true where not exists(select 1 from public.regions where code='17');
update public.regions set nom='Gontougo',district_id=(select id from public.districts where code='14' limit 1),est_active=true where code='08'; insert into public.regions(nom,code,district_id,est_active) select 'Gontougo','08',(select id from public.districts where code='14' limit 1),true where not exists(select 1 from public.regions where code='08');
update public.regions set nom='Grands-Ponts',district_id=(select id from public.districts where code='09' limit 1),est_active=true where code='26'; insert into public.regions(nom,code,district_id,est_active) select 'Grands-Ponts','26',(select id from public.districts where code='09' limit 1),true where not exists(select 1 from public.regions where code='26');
update public.regions set nom='Guemon',district_id=(select id from public.districts where code='10' limit 1),est_active=true where code='27'; insert into public.regions(nom,code,district_id,est_active) select 'Guemon','27',(select id from public.districts where code='10' limit 1),true where not exists(select 1 from public.regions where code='27');
update public.regions set nom='Hambol',district_id=(select id from public.districts where code='12' limit 1),est_active=true where code='28'; insert into public.regions(nom,code,district_id,est_active) select 'Hambol','28',(select id from public.districts where code='12' limit 1),true where not exists(select 1 from public.regions where code='28');
update public.regions set nom='Haut-Sassandra',district_id=(select id from public.districts where code='07' limit 1),est_active=true where code='02'; insert into public.regions(nom,code,district_id,est_active) select 'Haut-Sassandra','02',(select id from public.districts where code='07' limit 1),true where not exists(select 1 from public.regions where code='02');
update public.regions set nom='Iffou',district_id=(select id from public.districts where code='08' limit 1),est_active=true where code='29'; insert into public.regions(nom,code,district_id,est_active) select 'Iffou','29',(select id from public.districts where code='08' limit 1),true where not exists(select 1 from public.regions where code='29');
update public.regions set nom='Indenie-Djuablin',district_id=(select id from public.districts where code='04' limit 1),est_active=true where code='05'; insert into public.regions(nom,code,district_id,est_active) select 'Indenie-Djuablin','05',(select id from public.districts where code='04' limit 1),true where not exists(select 1 from public.regions where code='05');
update public.regions set nom='Kabadougou',district_id=(select id from public.districts where code='05' limit 1),est_active=true where code='10'; insert into public.regions(nom,code,district_id,est_active) select 'Kabadougou','10',(select id from public.districts where code='05' limit 1),true where not exists(select 1 from public.regions where code='10');
update public.regions set nom='La Me',district_id=(select id from public.districts where code='09' limit 1),est_active=true where code='30'; insert into public.regions(nom,code,district_id,est_active) select 'La Me','30',(select id from public.districts where code='09' limit 1),true where not exists(select 1 from public.regions where code='30');
update public.regions set nom='Lôh-Djiboua',district_id=(select id from public.districts where code='06' limit 1),est_active=true where code='15'; insert into public.regions(nom,code,district_id,est_active) select 'Lôh-Djiboua','15',(select id from public.districts where code='06' limit 1),true where not exists(select 1 from public.regions where code='15');
update public.regions set nom='Marahoue',district_id=(select id from public.districts where code='07' limit 1),est_active=true where code='12'; insert into public.regions(nom,code,district_id,est_active) select 'Marahoue','12',(select id from public.districts where code='07' limit 1),true where not exists(select 1 from public.regions where code='12');
update public.regions set nom='Moronou',district_id=(select id from public.districts where code='08' limit 1),est_active=true where code='33'; insert into public.regions(nom,code,district_id,est_active) select 'Moronou','33',(select id from public.districts where code='08' limit 1),true where not exists(select 1 from public.regions where code='33');
update public.regions set nom='Nawa',district_id=(select id from public.districts where code='03' limit 1),est_active=true where code='31'; insert into public.regions(nom,code,district_id,est_active) select 'Nawa','31',(select id from public.districts where code='03' limit 1),true where not exists(select 1 from public.regions where code='31');
update public.regions set nom='N''Zi',district_id=(select id from public.districts where code='08' limit 1),est_active=true where code='11'; insert into public.regions(nom,code,district_id,est_active) select 'N''Zi','11',(select id from public.districts where code='08' limit 1),true where not exists(select 1 from public.regions where code='11');
update public.regions set nom='Poro',district_id=(select id from public.districts where code='11' limit 1),est_active=true where code='03'; insert into public.regions(nom,code,district_id,est_active) select 'Poro','03',(select id from public.districts where code='11' limit 1),true where not exists(select 1 from public.regions where code='03');
update public.regions set nom='San-Pedro',district_id=(select id from public.districts where code='03' limit 1),est_active=true where code='09'; insert into public.regions(nom,code,district_id,est_active) select 'San-Pedro','09',(select id from public.districts where code='03' limit 1),true where not exists(select 1 from public.regions where code='09');
update public.regions set nom='Sud-Comoe',district_id=(select id from public.districts where code='04' limit 1),est_active=true where code='13'; insert into public.regions(nom,code,district_id,est_active) select 'Sud-Comoe','13',(select id from public.districts where code='04' limit 1),true where not exists(select 1 from public.regions where code='13');
update public.regions set nom='Tchologo',district_id=(select id from public.districts where code='11' limit 1),est_active=true where code='32'; insert into public.regions(nom,code,district_id,est_active) select 'Tchologo','32',(select id from public.districts where code='11' limit 1),true where not exists(select 1 from public.regions where code='32');
update public.regions set nom='Tonkpi',district_id=(select id from public.districts where code='10' limit 1),est_active=true where code='06'; insert into public.regions(nom,code,district_id,est_active) select 'Tonkpi','06',(select id from public.districts where code='10' limit 1),true where not exists(select 1 from public.regions where code='06');
update public.regions set nom='Worodougou',district_id=(select id from public.districts where code='13' limit 1),est_active=true where code='14'; insert into public.regions(nom,code,district_id,est_active) select 'Worodougou','14',(select id from public.districts where code='13' limit 1),true where not exists(select 1 from public.regions where code='14');
update public.regions set nom='Yamoussoukro',district_id=(select id from public.districts where code='02' limit 1),est_active=true where code='07'; insert into public.regions(nom,code,district_id,est_active) select 'Yamoussoukro','07',(select id from public.districts where code='02' limit 1),true where not exists(select 1 from public.regions where code='07');
update public.departements set nom='Abengourou',region_id=(select id from public.regions where code='05' limit 1),est_actif=true where code='001'; insert into public.departements(nom,code,region_id,est_actif) select 'Abengourou','001',(select id from public.regions where code='05' limit 1),true where not exists(select 1 from public.departements where code='001');
update public.departements set nom='Abidjan',region_id=(select id from public.regions where code='01' limit 1),est_actif=true where code='002'; insert into public.departements(nom,code,region_id,est_actif) select 'Abidjan','002',(select id from public.regions where code='01' limit 1),true where not exists(select 1 from public.departements where code='002');
update public.departements set nom='Aboisso',region_id=(select id from public.regions where code='13' limit 1),est_actif=true where code='003'; insert into public.departements(nom,code,region_id,est_actif) select 'Aboisso','003',(select id from public.regions where code='13' limit 1),true where not exists(select 1 from public.departements where code='003');
update public.departements set nom='Adiake',region_id=(select id from public.regions where code='13' limit 1),est_actif=true where code='051'; insert into public.departements(nom,code,region_id,est_actif) select 'Adiake','051',(select id from public.regions where code='13' limit 1),true where not exists(select 1 from public.departements where code='051');
update public.departements set nom='Adzope',region_id=(select id from public.regions where code='30' limit 1),est_actif=true where code='004'; insert into public.departements(nom,code,region_id,est_actif) select 'Adzope','004',(select id from public.regions where code='30' limit 1),true where not exists(select 1 from public.departements where code='004');
update public.departements set nom='Agboville',region_id=(select id from public.regions where code='16' limit 1),est_actif=true where code='005'; insert into public.departements(nom,code,region_id,est_actif) select 'Agboville','005',(select id from public.regions where code='16' limit 1),true where not exists(select 1 from public.departements where code='005');
update public.departements set nom='Agnibilekrou',region_id=(select id from public.regions where code='05' limit 1),est_actif=true where code='006'; insert into public.departements(nom,code,region_id,est_actif) select 'Agnibilekrou','006',(select id from public.regions where code='05' limit 1),true where not exists(select 1 from public.departements where code='006');
update public.departements set nom='Akoupe',region_id=(select id from public.regions where code='30' limit 1),est_actif=true where code='060'; insert into public.departements(nom,code,region_id,est_actif) select 'Akoupe','060',(select id from public.regions where code='30' limit 1),true where not exists(select 1 from public.departements where code='060');
update public.departements set nom='Alepe',region_id=(select id from public.regions where code='30' limit 1),est_actif=true where code='052'; insert into public.departements(nom,code,region_id,est_actif) select 'Alepe','052',(select id from public.regions where code='30' limit 1),true where not exists(select 1 from public.departements where code='052');
update public.departements set nom='Arrah',region_id=(select id from public.regions where code='33' limit 1),est_actif=true where code='071'; insert into public.departements(nom,code,region_id,est_actif) select 'Arrah','071',(select id from public.regions where code='33' limit 1),true where not exists(select 1 from public.departements where code='071');
update public.departements set nom='Attiegouakro',region_id=(select id from public.regions where code='07' limit 1),est_actif=true where code='072'; insert into public.departements(nom,code,region_id,est_actif) select 'Attiegouakro','072',(select id from public.regions where code='07' limit 1),true where not exists(select 1 from public.departements where code='072');
update public.departements set nom='Bangolo',region_id=(select id from public.regions where code='27' limit 1),est_actif=true where code='007'; insert into public.departements(nom,code,region_id,est_actif) select 'Bangolo','007',(select id from public.regions where code='27' limit 1),true where not exists(select 1 from public.departements where code='007');
update public.departements set nom='Beoumi',region_id=(select id from public.regions where code='04' limit 1),est_actif=true where code='008'; insert into public.departements(nom,code,region_id,est_actif) select 'Beoumi','008',(select id from public.regions where code='04' limit 1),true where not exists(select 1 from public.departements where code='008');
update public.departements set nom='Bettie',region_id=(select id from public.regions where code='05' limit 1),est_actif=true where code='073'; insert into public.departements(nom,code,region_id,est_actif) select 'Bettie','073',(select id from public.regions where code='05' limit 1),true where not exists(select 1 from public.departements where code='073');
update public.departements set nom='Biankouma',region_id=(select id from public.regions where code='06' limit 1),est_actif=true where code='009'; insert into public.departements(nom,code,region_id,est_actif) select 'Biankouma','009',(select id from public.regions where code='06' limit 1),true where not exists(select 1 from public.departements where code='009');
update public.departements set nom='Blolequin',region_id=(select id from public.regions where code='18' limit 1),est_actif=true where code='059'; insert into public.departements(nom,code,region_id,est_actif) select 'Blolequin','059',(select id from public.regions where code='18' limit 1),true where not exists(select 1 from public.departements where code='059');
update public.departements set nom='Bocanda',region_id=(select id from public.regions where code='11' limit 1),est_actif=true where code='053'; insert into public.departements(nom,code,region_id,est_actif) select 'Bocanda','053',(select id from public.regions where code='11' limit 1),true where not exists(select 1 from public.departements where code='053');
update public.departements set nom='Bondoukou',region_id=(select id from public.regions where code='08' limit 1),est_actif=true where code='010'; insert into public.departements(nom,code,region_id,est_actif) select 'Bondoukou','010',(select id from public.regions where code='08' limit 1),true where not exists(select 1 from public.departements where code='010');
update public.departements set nom='Bongouanou',region_id=(select id from public.regions where code='33' limit 1),est_actif=true where code='011'; insert into public.departements(nom,code,region_id,est_actif) select 'Bongouanou','011',(select id from public.regions where code='33' limit 1),true where not exists(select 1 from public.departements where code='011');
update public.departements set nom='Bonon',region_id=(select id from public.regions where code='12' limit 1),est_actif=true where code='109'; insert into public.departements(nom,code,region_id,est_actif) select 'Bonon','109',(select id from public.regions where code='12' limit 1),true where not exists(select 1 from public.departements where code='109');
update public.departements set nom='Botro',region_id=(select id from public.regions where code='04' limit 1),est_actif=true where code='074'; insert into public.departements(nom,code,region_id,est_actif) select 'Botro','074',(select id from public.regions where code='04' limit 1),true where not exists(select 1 from public.departements where code='074');
update public.departements set nom='Bouafle',region_id=(select id from public.regions where code='12' limit 1),est_actif=true where code='012'; insert into public.departements(nom,code,region_id,est_actif) select 'Bouafle','012',(select id from public.regions where code='12' limit 1),true where not exists(select 1 from public.departements where code='012');
update public.departements set nom='Bouake',region_id=(select id from public.regions where code='04' limit 1),est_actif=true where code='013'; insert into public.departements(nom,code,region_id,est_actif) select 'Bouake','013',(select id from public.regions where code='04' limit 1),true where not exists(select 1 from public.departements where code='013');
update public.departements set nom='Bouna',region_id=(select id from public.regions where code='23' limit 1),est_actif=true where code='014'; insert into public.departements(nom,code,region_id,est_actif) select 'Bouna','014',(select id from public.regions where code='23' limit 1),true where not exists(select 1 from public.departements where code='014');
update public.departements set nom='Boundiali',region_id=(select id from public.regions where code='20' limit 1),est_actif=true where code='015'; insert into public.departements(nom,code,region_id,est_actif) select 'Boundiali','015',(select id from public.regions where code='20' limit 1),true where not exists(select 1 from public.departements where code='015');
update public.departements set nom='Buyo',region_id=(select id from public.regions where code='31' limit 1),est_actif=true where code='096'; insert into public.departements(nom,code,region_id,est_actif) select 'Buyo','096',(select id from public.regions where code='31' limit 1),true where not exists(select 1 from public.departements where code='096');
update public.departements set nom='Dabakala',region_id=(select id from public.regions where code='28' limit 1),est_actif=true where code='016'; insert into public.departements(nom,code,region_id,est_actif) select 'Dabakala','016',(select id from public.regions where code='28' limit 1),true where not exists(select 1 from public.departements where code='016');
update public.departements set nom='Dabou',region_id=(select id from public.regions where code='26' limit 1),est_actif=true where code='054'; insert into public.departements(nom,code,region_id,est_actif) select 'Dabou','054',(select id from public.regions where code='26' limit 1),true where not exists(select 1 from public.departements where code='054');
update public.departements set nom='Daloa',region_id=(select id from public.regions where code='02' limit 1),est_actif=true where code='017'; insert into public.departements(nom,code,region_id,est_actif) select 'Daloa','017',(select id from public.regions where code='02' limit 1),true where not exists(select 1 from public.departements where code='017');
update public.departements set nom='Danane',region_id=(select id from public.regions where code='06' limit 1),est_actif=true where code='018'; insert into public.departements(nom,code,region_id,est_actif) select 'Danane','018',(select id from public.regions where code='06' limit 1),true where not exists(select 1 from public.departements where code='018');
update public.departements set nom='Daoukro',region_id=(select id from public.regions where code='29' limit 1),est_actif=true where code='019'; insert into public.departements(nom,code,region_id,est_actif) select 'Daoukro','019',(select id from public.regions where code='29' limit 1),true where not exists(select 1 from public.departements where code='019');
update public.departements set nom='Dianra',region_id=(select id from public.regions where code='22' limit 1),est_actif=true where code='097'; insert into public.departements(nom,code,region_id,est_actif) select 'Dianra','097',(select id from public.regions where code='22' limit 1),true where not exists(select 1 from public.departements where code='097');
update public.departements set nom='Didievi',region_id=(select id from public.regions where code='21' limit 1),est_actif=true where code='061'; insert into public.departements(nom,code,region_id,est_actif) select 'Didievi','061',(select id from public.regions where code='21' limit 1),true where not exists(select 1 from public.departements where code='061');
update public.departements set nom='Dikodougou',region_id=(select id from public.regions where code='03' limit 1),est_actif=true where code='075'; insert into public.departements(nom,code,region_id,est_actif) select 'Dikodougou','075',(select id from public.regions where code='03' limit 1),true where not exists(select 1 from public.departements where code='075');
update public.departements set nom='Dimbokro',region_id=(select id from public.regions where code='11' limit 1),est_actif=true where code='020'; insert into public.departements(nom,code,region_id,est_actif) select 'Dimbokro','020',(select id from public.regions where code='11' limit 1),true where not exists(select 1 from public.departements where code='020');
update public.departements set nom='Divo',region_id=(select id from public.regions where code='15' limit 1),est_actif=true where code='021'; insert into public.departements(nom,code,region_id,est_actif) select 'Divo','021',(select id from public.regions where code='15' limit 1),true where not exists(select 1 from public.departements where code='021');
update public.departements set nom='Djekanou',region_id=(select id from public.regions where code='21' limit 1),est_actif=true where code='098'; insert into public.departements(nom,code,region_id,est_actif) select 'Djekanou','098',(select id from public.regions where code='21' limit 1),true where not exists(select 1 from public.departements where code='098');
update public.departements set nom='Doropo',region_id=(select id from public.regions where code='23' limit 1),est_actif=true where code='076'; insert into public.departements(nom,code,region_id,est_actif) select 'Doropo','076',(select id from public.regions where code='23' limit 1),true where not exists(select 1 from public.departements where code='076');
update public.departements set nom='Duekoue',region_id=(select id from public.regions where code='27' limit 1),est_actif=true where code='022'; insert into public.departements(nom,code,region_id,est_actif) select 'Duekoue','022',(select id from public.regions where code='27' limit 1),true where not exists(select 1 from public.departements where code='022');
update public.departements set nom='Facobly',region_id=(select id from public.regions where code='27' limit 1),est_actif=true where code='099'; insert into public.departements(nom,code,region_id,est_actif) select 'Facobly','099',(select id from public.regions where code='27' limit 1),true where not exists(select 1 from public.departements where code='099');
update public.departements set nom='Ferkessedougou',region_id=(select id from public.regions where code='32' limit 1),est_actif=true where code='023'; insert into public.departements(nom,code,region_id,est_actif) select 'Ferkessedougou','023',(select id from public.regions where code='32' limit 1),true where not exists(select 1 from public.departements where code='023');
update public.departements set nom='Fresco',region_id=(select id from public.regions where code='25' limit 1),est_actif=true where code='077'; insert into public.departements(nom,code,region_id,est_actif) select 'Fresco','077',(select id from public.regions where code='25' limit 1),true where not exists(select 1 from public.departements where code='077');
update public.departements set nom='Gagnoa',region_id=(select id from public.regions where code='17' limit 1),est_actif=true where code='024'; insert into public.departements(nom,code,region_id,est_actif) select 'Gagnoa','024',(select id from public.regions where code='17' limit 1),true where not exists(select 1 from public.departements where code='024');
update public.departements set nom='Gbeleban',region_id=(select id from public.regions where code='10' limit 1),est_actif=true where code='100'; insert into public.departements(nom,code,region_id,est_actif) select 'Gbeleban','100',(select id from public.regions where code='10' limit 1),true where not exists(select 1 from public.departements where code='100');
update public.departements set nom='Gohitafla',region_id=(select id from public.regions where code='12' limit 1),est_actif=true where code='110'; insert into public.departements(nom,code,region_id,est_actif) select 'Gohitafla','110',(select id from public.regions where code='12' limit 1),true where not exists(select 1 from public.departements where code='110');
update public.departements set nom='Grand-Bassam',region_id=(select id from public.regions where code='13' limit 1),est_actif=true where code='055'; insert into public.departements(nom,code,region_id,est_actif) select 'Grand-Bassam','055',(select id from public.regions where code='13' limit 1),true where not exists(select 1 from public.departements where code='055');
update public.departements set nom='Grand-Lahou',region_id=(select id from public.regions where code='26' limit 1),est_actif=true where code='025'; insert into public.departements(nom,code,region_id,est_actif) select 'Grand-Lahou','025',(select id from public.regions where code='26' limit 1),true where not exists(select 1 from public.departements where code='025');
update public.departements set nom='Gueyo',region_id=(select id from public.regions where code='31' limit 1),est_actif=true where code='078'; insert into public.departements(nom,code,region_id,est_actif) select 'Gueyo','078',(select id from public.regions where code='31' limit 1),true where not exists(select 1 from public.departements where code='078');
update public.departements set nom='Guiglo',region_id=(select id from public.regions where code='18' limit 1),est_actif=true where code='026'; insert into public.departements(nom,code,region_id,est_actif) select 'Guiglo','026',(select id from public.regions where code='18' limit 1),true where not exists(select 1 from public.departements where code='026');
update public.departements set nom='Guitry',region_id=(select id from public.regions where code='15' limit 1),est_actif=true where code='079'; insert into public.departements(nom,code,region_id,est_actif) select 'Guitry','079',(select id from public.regions where code='15' limit 1),true where not exists(select 1 from public.departements where code='079');
update public.departements set nom='Issia',region_id=(select id from public.regions where code='02' limit 1),est_actif=true where code='027'; insert into public.departements(nom,code,region_id,est_actif) select 'Issia','027',(select id from public.regions where code='02' limit 1),true where not exists(select 1 from public.departements where code='027');
update public.departements set nom='Jacqueville',region_id=(select id from public.regions where code='26' limit 1),est_actif=true where code='056'; insert into public.departements(nom,code,region_id,est_actif) select 'Jacqueville','056',(select id from public.regions where code='26' limit 1),true where not exists(select 1 from public.departements where code='056');
update public.departements set nom='Kani',region_id=(select id from public.regions where code='14' limit 1),est_actif=true where code='080'; insert into public.departements(nom,code,region_id,est_actif) select 'Kani','080',(select id from public.regions where code='14' limit 1),true where not exists(select 1 from public.departements where code='080');
update public.departements set nom='Kaniasso',region_id=(select id from public.regions where code='24' limit 1),est_actif=true where code='081'; insert into public.departements(nom,code,region_id,est_actif) select 'Kaniasso','081',(select id from public.regions where code='24' limit 1),true where not exists(select 1 from public.departements where code='081');
update public.departements set nom='Katiola',region_id=(select id from public.regions where code='28' limit 1),est_actif=true where code='028'; insert into public.departements(nom,code,region_id,est_actif) select 'Katiola','028',(select id from public.regions where code='28' limit 1),true where not exists(select 1 from public.departements where code='028');
update public.departements set nom='Kong',region_id=(select id from public.regions where code='32' limit 1),est_actif=true where code='101'; insert into public.departements(nom,code,region_id,est_actif) select 'Kong','101',(select id from public.regions where code='32' limit 1),true where not exists(select 1 from public.departements where code='101');
update public.departements set nom='Korhogo',region_id=(select id from public.regions where code='03' limit 1),est_actif=true where code='029'; insert into public.departements(nom,code,region_id,est_actif) select 'Korhogo','029',(select id from public.regions where code='03' limit 1),true where not exists(select 1 from public.departements where code='029');
update public.departements set nom='Koro',region_id=(select id from public.regions where code='19' limit 1),est_actif=true where code='082'; insert into public.departements(nom,code,region_id,est_actif) select 'Koro','082',(select id from public.regions where code='19' limit 1),true where not exists(select 1 from public.departements where code='082');
update public.departements set nom='Kouassi-Kouassikro',region_id=(select id from public.regions where code='11' limit 1),est_actif=true where code='102'; insert into public.departements(nom,code,region_id,est_actif) select 'Kouassi-Kouassikro','102',(select id from public.regions where code='11' limit 1),true where not exists(select 1 from public.departements where code='102');
update public.departements set nom='Kouibly',region_id=(select id from public.regions where code='27' limit 1),est_actif=true where code='062'; insert into public.departements(nom,code,region_id,est_actif) select 'Kouibly','062',(select id from public.regions where code='27' limit 1),true where not exists(select 1 from public.departements where code='062');
update public.departements set nom='Kounahiri',region_id=(select id from public.regions where code='22' limit 1),est_actif=true where code='069'; insert into public.departements(nom,code,region_id,est_actif) select 'Kounahiri','069',(select id from public.regions where code='22' limit 1),true where not exists(select 1 from public.departements where code='069');
update public.departements set nom='Koun-Fao',region_id=(select id from public.regions where code='08' limit 1),est_actif=true where code='070'; insert into public.departements(nom,code,region_id,est_actif) select 'Koun-Fao','070',(select id from public.regions where code='08' limit 1),true where not exists(select 1 from public.departements where code='070');
update public.departements set nom='Kouto',region_id=(select id from public.regions where code='20' limit 1),est_actif=true where code='083'; insert into public.departements(nom,code,region_id,est_actif) select 'Kouto','083',(select id from public.regions where code='20' limit 1),true where not exists(select 1 from public.departements where code='083');
update public.departements set nom='Lakota',region_id=(select id from public.regions where code='15' limit 1),est_actif=true where code='030'; insert into public.departements(nom,code,region_id,est_actif) select 'Lakota','030',(select id from public.regions where code='15' limit 1),true where not exists(select 1 from public.departements where code='030');
update public.departements set nom='Madinani',region_id=(select id from public.regions where code='10' limit 1),est_actif=true where code='067'; insert into public.departements(nom,code,region_id,est_actif) select 'Madinani','067',(select id from public.regions where code='10' limit 1),true where not exists(select 1 from public.departements where code='067');
update public.departements set nom='Man',region_id=(select id from public.regions where code='06' limit 1),est_actif=true where code='031'; insert into public.departements(nom,code,region_id,est_actif) select 'Man','031',(select id from public.regions where code='06' limit 1),true where not exists(select 1 from public.departements where code='031');
update public.departements set nom='Mankono',region_id=(select id from public.regions where code='22' limit 1),est_actif=true where code='032'; insert into public.departements(nom,code,region_id,est_actif) select 'Mankono','032',(select id from public.regions where code='22' limit 1),true where not exists(select 1 from public.departements where code='032');
update public.departements set nom='M''Bahiakro',region_id=(select id from public.regions where code='29' limit 1),est_actif=true where code='033'; insert into public.departements(nom,code,region_id,est_actif) select 'M''Bahiakro','033',(select id from public.regions where code='29' limit 1),true where not exists(select 1 from public.departements where code='033');
update public.departements set nom='M''Batto',region_id=(select id from public.regions where code='33' limit 1),est_actif=true where code='084'; insert into public.departements(nom,code,region_id,est_actif) select 'M''Batto','084',(select id from public.regions where code='33' limit 1),true where not exists(select 1 from public.departements where code='084');
update public.departements set nom='M''Bengue',region_id=(select id from public.regions where code='03' limit 1),est_actif=true where code='103'; insert into public.departements(nom,code,region_id,est_actif) select 'M''Bengue','103',(select id from public.regions where code='03' limit 1),true where not exists(select 1 from public.departements where code='103');
update public.departements set nom='Meagui',region_id=(select id from public.regions where code='31' limit 1),est_actif=true where code='104'; insert into public.departements(nom,code,region_id,est_actif) select 'Meagui','104',(select id from public.regions where code='31' limit 1),true where not exists(select 1 from public.departements where code='104');
update public.departements set nom='Minignan',region_id=(select id from public.regions where code='24' limit 1),est_actif=true where code='068'; insert into public.departements(nom,code,region_id,est_actif) select 'Minignan','068',(select id from public.regions where code='24' limit 1),true where not exists(select 1 from public.departements where code='068');
update public.departements set nom='Nassian',region_id=(select id from public.regions where code='23' limit 1),est_actif=true where code='063'; insert into public.departements(nom,code,region_id,est_actif) select 'Nassian','063',(select id from public.regions where code='23' limit 1),true where not exists(select 1 from public.departements where code='063');
update public.departements set nom='Niakaramadougou',region_id=(select id from public.regions where code='28' limit 1),est_actif=true where code='085'; insert into public.departements(nom,code,region_id,est_actif) select 'Niakaramadougou','085',(select id from public.regions where code='28' limit 1),true where not exists(select 1 from public.departements where code='085');
update public.departements set nom='Odienne',region_id=(select id from public.regions where code='10' limit 1),est_actif=true where code='034'; insert into public.departements(nom,code,region_id,est_actif) select 'Odienne','034',(select id from public.regions where code='10' limit 1),true where not exists(select 1 from public.departements where code='034');
update public.departements set nom='Ouangolodougou',region_id=(select id from public.regions where code='32' limit 1),est_actif=true where code='086'; insert into public.departements(nom,code,region_id,est_actif) select 'Ouangolodougou','086',(select id from public.regions where code='32' limit 1),true where not exists(select 1 from public.departements where code='086');
update public.departements set nom='Ouaninou',region_id=(select id from public.regions where code='19' limit 1),est_actif=true where code='087'; insert into public.departements(nom,code,region_id,est_actif) select 'Ouaninou','087',(select id from public.regions where code='19' limit 1),true where not exists(select 1 from public.departements where code='087');
update public.departements set nom='Ouelle',region_id=(select id from public.regions where code='29' limit 1),est_actif=true where code='111'; insert into public.departements(nom,code,region_id,est_actif) select 'Ouelle','111',(select id from public.regions where code='29' limit 1),true where not exists(select 1 from public.departements where code='111');
update public.departements set nom='Oume',region_id=(select id from public.regions where code='17' limit 1),est_actif=true where code='035'; insert into public.departements(nom,code,region_id,est_actif) select 'Oume','035',(select id from public.regions where code='17' limit 1),true where not exists(select 1 from public.departements where code='035');
update public.departements set nom='Prikro',region_id=(select id from public.regions where code='29' limit 1),est_actif=true where code='064'; insert into public.departements(nom,code,region_id,est_actif) select 'Prikro','064',(select id from public.regions where code='29' limit 1),true where not exists(select 1 from public.departements where code='064');
update public.departements set nom='Sakassou',region_id=(select id from public.regions where code='04' limit 1),est_actif=true where code='036'; insert into public.departements(nom,code,region_id,est_actif) select 'Sakassou','036',(select id from public.regions where code='04' limit 1),true where not exists(select 1 from public.departements where code='036');
update public.departements set nom='Samatiguila',region_id=(select id from public.regions where code='10' limit 1),est_actif=true where code='088'; insert into public.departements(nom,code,region_id,est_actif) select 'Samatiguila','088',(select id from public.regions where code='10' limit 1),true where not exists(select 1 from public.departements where code='088');
update public.departements set nom='Sandegue',region_id=(select id from public.regions where code='08' limit 1),est_actif=true where code='089'; insert into public.departements(nom,code,region_id,est_actif) select 'Sandegue','089',(select id from public.regions where code='08' limit 1),true where not exists(select 1 from public.departements where code='089');
update public.departements set nom='San-Pedro',region_id=(select id from public.regions where code='09' limit 1),est_actif=true where code='037'; insert into public.departements(nom,code,region_id,est_actif) select 'San-Pedro','037',(select id from public.regions where code='09' limit 1),true where not exists(select 1 from public.departements where code='037');
update public.departements set nom='Sassandra',region_id=(select id from public.regions where code='25' limit 1),est_actif=true where code='038'; insert into public.departements(nom,code,region_id,est_actif) select 'Sassandra','038',(select id from public.regions where code='25' limit 1),true where not exists(select 1 from public.departements where code='038');
update public.departements set nom='Seguela',region_id=(select id from public.regions where code='14' limit 1),est_actif=true where code='039'; insert into public.departements(nom,code,region_id,est_actif) select 'Seguela','039',(select id from public.regions where code='14' limit 1),true where not exists(select 1 from public.departements where code='039');
update public.departements set nom='Seguelon',region_id=(select id from public.regions where code='10' limit 1),est_actif=true where code='105'; insert into public.departements(nom,code,region_id,est_actif) select 'Seguelon','105',(select id from public.regions where code='10' limit 1),true where not exists(select 1 from public.departements where code='105');
update public.departements set nom='Sikensi',region_id=(select id from public.regions where code='16' limit 1),est_actif=true where code='065'; insert into public.departements(nom,code,region_id,est_actif) select 'Sikensi','065',(select id from public.regions where code='16' limit 1),true where not exists(select 1 from public.departements where code='065');
update public.departements set nom='Sinematiali',region_id=(select id from public.regions where code='03' limit 1),est_actif=true where code='090'; insert into public.departements(nom,code,region_id,est_actif) select 'Sinematiali','090',(select id from public.regions where code='03' limit 1),true where not exists(select 1 from public.departements where code='090');
update public.departements set nom='Sinfra',region_id=(select id from public.regions where code='12' limit 1),est_actif=true where code='040'; insert into public.departements(nom,code,region_id,est_actif) select 'Sinfra','040',(select id from public.regions where code='12' limit 1),true where not exists(select 1 from public.departements where code='040');
update public.departements set nom='Sipilou',region_id=(select id from public.regions where code='06' limit 1),est_actif=true where code='106'; insert into public.departements(nom,code,region_id,est_actif) select 'Sipilou','106',(select id from public.regions where code='06' limit 1),true where not exists(select 1 from public.departements where code='106');
update public.departements set nom='Soubre',region_id=(select id from public.regions where code='31' limit 1),est_actif=true where code='041'; insert into public.departements(nom,code,region_id,est_actif) select 'Soubre','041',(select id from public.regions where code='31' limit 1),true where not exists(select 1 from public.departements where code='041');
update public.departements set nom='Taabo',region_id=(select id from public.regions where code='16' limit 1),est_actif=true where code='107'; insert into public.departements(nom,code,region_id,est_actif) select 'Taabo','107',(select id from public.regions where code='16' limit 1),true where not exists(select 1 from public.departements where code='107');
update public.departements set nom='Tabou',region_id=(select id from public.regions where code='09' limit 1),est_actif=true where code='042'; insert into public.departements(nom,code,region_id,est_actif) select 'Tabou','042',(select id from public.regions where code='09' limit 1),true where not exists(select 1 from public.departements where code='042');
update public.departements set nom='Tai',region_id=(select id from public.regions where code='18' limit 1),est_actif=true where code='108'; insert into public.departements(nom,code,region_id,est_actif) select 'Tai','108',(select id from public.regions where code='18' limit 1),true where not exists(select 1 from public.departements where code='108');
update public.departements set nom='Tanda',region_id=(select id from public.regions where code='08' limit 1),est_actif=true where code='043'; insert into public.departements(nom,code,region_id,est_actif) select 'Tanda','043',(select id from public.regions where code='08' limit 1),true where not exists(select 1 from public.departements where code='043');
update public.departements set nom='Tehini',region_id=(select id from public.regions where code='23' limit 1),est_actif=true where code='091'; insert into public.departements(nom,code,region_id,est_actif) select 'Tehini','091',(select id from public.regions where code='23' limit 1),true where not exists(select 1 from public.departements where code='091');
update public.departements set nom='Tengrela',region_id=(select id from public.regions where code='20' limit 1),est_actif=true where code='044'; insert into public.departements(nom,code,region_id,est_actif) select 'Tengrela','044',(select id from public.regions where code='20' limit 1),true where not exists(select 1 from public.departements where code='044');
update public.departements set nom='Tiapoum',region_id=(select id from public.regions where code='13' limit 1),est_actif=true where code='092'; insert into public.departements(nom,code,region_id,est_actif) select 'Tiapoum','092',(select id from public.regions where code='13' limit 1),true where not exists(select 1 from public.departements where code='092');
update public.departements set nom='Tiassale',region_id=(select id from public.regions where code='16' limit 1),est_actif=true where code='045'; insert into public.departements(nom,code,region_id,est_actif) select 'Tiassale','045',(select id from public.regions where code='16' limit 1),true where not exists(select 1 from public.departements where code='045');
update public.departements set nom='Tiebissou',region_id=(select id from public.regions where code='21' limit 1),est_actif=true where code='057'; insert into public.departements(nom,code,region_id,est_actif) select 'Tiebissou','057',(select id from public.regions where code='21' limit 1),true where not exists(select 1 from public.departements where code='057');
update public.departements set nom='Touba',region_id=(select id from public.regions where code='19' limit 1),est_actif=true where code='046'; insert into public.departements(nom,code,region_id,est_actif) select 'Touba','046',(select id from public.regions where code='19' limit 1),true where not exists(select 1 from public.departements where code='046');
update public.departements set nom='Toulepleu',region_id=(select id from public.regions where code='18' limit 1),est_actif=true where code='058'; insert into public.departements(nom,code,region_id,est_actif) select 'Toulepleu','058',(select id from public.regions where code='18' limit 1),true where not exists(select 1 from public.departements where code='058');
update public.departements set nom='Toumodi',region_id=(select id from public.regions where code='21' limit 1),est_actif=true where code='047'; insert into public.departements(nom,code,region_id,est_actif) select 'Toumodi','047',(select id from public.regions where code='21' limit 1),true where not exists(select 1 from public.departements where code='047');
update public.departements set nom='Transua',region_id=(select id from public.regions where code='08' limit 1),est_actif=true where code='093'; insert into public.departements(nom,code,region_id,est_actif) select 'Transua','093',(select id from public.regions where code='08' limit 1),true where not exists(select 1 from public.departements where code='093');
update public.departements set nom='Vavoua',region_id=(select id from public.regions where code='02' limit 1),est_actif=true where code='048'; insert into public.departements(nom,code,region_id,est_actif) select 'Vavoua','048',(select id from public.regions where code='02' limit 1),true where not exists(select 1 from public.departements where code='048');
update public.departements set nom='Yakasse-Attobrou',region_id=(select id from public.regions where code='30' limit 1),est_actif=true where code='094'; insert into public.departements(nom,code,region_id,est_actif) select 'Yakasse-Attobrou','094',(select id from public.regions where code='30' limit 1),true where not exists(select 1 from public.departements where code='094');
update public.departements set nom='Yamoussoukro',region_id=(select id from public.regions where code='07' limit 1),est_actif=true where code='049'; insert into public.departements(nom,code,region_id,est_actif) select 'Yamoussoukro','049',(select id from public.regions where code='07' limit 1),true where not exists(select 1 from public.departements where code='049');
update public.departements set nom='Zouan-Hounien',region_id=(select id from public.regions where code='06' limit 1),est_actif=true where code='066'; insert into public.departements(nom,code,region_id,est_actif) select 'Zouan-Hounien','066',(select id from public.regions where code='06' limit 1),true where not exists(select 1 from public.departements where code='066');
update public.departements set nom='Zoukougbeu',region_id=(select id from public.regions where code='02' limit 1),est_actif=true where code='095'; insert into public.departements(nom,code,region_id,est_actif) select 'Zoukougbeu','095',(select id from public.regions where code='02' limit 1),true where not exists(select 1 from public.departements where code='095');
update public.departements set nom='Zuenoula',region_id=(select id from public.regions where code='12' limit 1),est_actif=true where code='050'; insert into public.departements(nom,code,region_id,est_actif) select 'Zuenoula','050',(select id from public.regions where code='12' limit 1),true where not exists(select 1 from public.departements where code='050');
update public.districts set est_actif=false where code is not null and code not in ('01','07','11','12','04','10','02','14','03','05','08','13','06','09'); update public.regions set est_active=false where code is not null and code not in ('01','16','19','20','21','22','23','18','24','04','25','17','08','26','27','28','02','29','05','10','30','15','12','33','31','11','03','09','13','32','06','14','07'); update public.departements set est_actif=false where code is not null and code not in ('001','002','003','051','004','005','006','060','052','071','072','007','008','073','009','059','053','010','011','109','074','012','013','014','015','096','016','054','017','018','019','097','061','075','020','021','098','076','022','099','023','077','024','100','110','055','025','078','026','079','027','056','080','081','028','101','029','082','102','062','069','070','083','030','067','031','032','033','084','103','104','068','063','085','034','086','087','111','035','064','036','088','089','037','038','039','105','065','090','040','106','041','107','042','108','043','091','044','092','045','057','046','058','047','093','048','094','049','066','095','050'); commit;

-- MIGRATION 20260928131744 | geo_hierarchy_cascade_integrity_v3
-- Canonical geographic hierarchy and downward activation cascade
-- Source of administrative hierarchy: official Côte d'Ivoire / ANStat / Ministry references.
-- Rule: disabling a parent disables every descendant. Re-enabling a parent does NOT
-- automatically re-enable descendants that were previously disabled individually.

create or replace function public.cascade_geo_deactivation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'districts' and (to_jsonb(new)->>'est_actif')::boolean = false and (to_jsonb(old)->>'est_actif')::boolean is distinct from false then
    update public.regions set est_active = false where district_id = new.id;
    update public.departements d set est_actif = false
      where d.region_id in (select r.id from public.regions r where r.district_id = new.id);
    update public.sous_prefectures s set est_active = false
      where s.departement_id in (
        select d.id from public.departements d
        join public.regions r on r.id = d.region_id
        where r.district_id = new.id
      );
    update public.villages v set est_actif = false
      where v.sous_prefecture_id in (
        select s.id from public.sous_prefectures s
        join public.departements d on d.id = s.departement_id
        join public.regions r on r.id = d.region_id
        where r.district_id = new.id
      );
  elsif tg_table_name = 'regions' and (to_jsonb(new)->>'est_active')::boolean = false and (to_jsonb(old)->>'est_active')::boolean is distinct from false then
    update public.departements set est_actif = false where region_id = new.id;
    update public.sous_prefectures s set est_active = false
      where s.departement_id in (select d.id from public.departements d where d.region_id = new.id);
    update public.villages v set est_actif = false
      where v.sous_prefecture_id in (
        select s.id from public.sous_prefectures s
        join public.departements d on d.id = s.departement_id
        where d.region_id = new.id
      );
  elsif tg_table_name = 'departements' and (to_jsonb(new)->>'est_actif')::boolean = false and (to_jsonb(old)->>'est_actif')::boolean is distinct from false then
    update public.sous_prefectures set est_active = false where departement_id = new.id;
    update public.villages v set est_actif = false
      where v.sous_prefecture_id in (select s.id from public.sous_prefectures s where s.departement_id = new.id);
  elsif tg_table_name = 'sous_prefectures' and (to_jsonb(new)->>'est_active')::boolean = false and (to_jsonb(old)->>'est_active')::boolean is distinct from false then
    update public.villages set est_actif = false where sous_prefecture_id = new.id;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_geo_cascade_district on public.districts;
create trigger trg_geo_cascade_district
after update of est_actif on public.districts
for each row execute function public.cascade_geo_deactivation();

drop trigger if exists trg_geo_cascade_region on public.regions;
create trigger trg_geo_cascade_region
after update of est_active on public.regions
for each row execute function public.cascade_geo_deactivation();

drop trigger if exists trg_geo_cascade_departement on public.departements;
create trigger trg_geo_cascade_departement
after update of est_actif on public.departements
for each row execute function public.cascade_geo_deactivation();

drop trigger if exists trg_geo_cascade_sous_prefecture on public.sous_prefectures;
create trigger trg_geo_cascade_sous_prefecture
after update of est_active on public.sous_prefectures
for each row execute function public.cascade_geo_deactivation();

-- Effective status views: a child is usable only when its whole ancestry is active.
create or replace view public.v_geo_regions as
select r.*, d.est_actif as district_actif,
       (coalesce(d.est_actif,false) and coalesce(r.est_active,false)) as est_active_effectif
from public.regions r
join public.districts d on d.id = r.district_id;

create or replace view public.v_geo_departements as
select dep.*, r.est_active as region_actif, d.est_actif as district_actif,
       (coalesce(d.est_actif,false) and coalesce(r.est_active,false) and coalesce(dep.est_actif,false)) as est_actif_effectif
from public.departements dep
join public.regions r on r.id = dep.region_id
join public.districts d on d.id = r.district_id;

create or replace view public.v_geo_sous_prefectures as
select sp.*, dep.est_actif as departement_actif, r.est_active as region_actif,
       d.est_actif as district_actif,
       (coalesce(d.est_actif,false) and coalesce(r.est_active,false)
        and coalesce(dep.est_actif,false) and coalesce(sp.est_active,false)) as est_active_effectif
from public.sous_prefectures sp
join public.departements dep on dep.id = sp.departement_id
join public.regions r on r.id = dep.region_id
join public.districts d on d.id = r.district_id;

create or replace view public.v_geo_villages as
select v.id,
       v.nom,
       v.sous_prefecture_id,
       v.est_actif,
       v.created_at,
       sp.est_active as sous_prefecture_active,
       dep.est_actif as departement_actif,
       r.est_active as region_actif,
       d.est_actif as district_actif,
       (coalesce(d.est_actif,false) and coalesce(r.est_active,false)
        and coalesce(dep.est_actif,false) and coalesce(sp.est_active,false)
        and coalesce(v.est_actif,false)) as est_actif_effectif,
       v.code
from public.villages v
join public.sous_prefectures sp on sp.id = v.sous_prefecture_id
join public.departements dep on dep.id = sp.departement_id
join public.regions r on r.id = dep.region_id
join public.districts d on d.id = r.district_id;

-- Repair duplicate/orphan department rows before enforcing the unique hierarchy.
-- Remove six orphan sub-prefecture duplicates attached to the orphan department rows.
delete from public.sous_prefectures
where id in (
 'd3f3b407-569e-446e-97f6-54a9f811b04b',
 '0a0ac80f-b365-444e-9a35-2e4999341f44',
 '5c17c2d0-708e-4938-97f7-9f76f76ffa47',
 '1318afbb-8ac3-4ac9-b90b-e85b2da5b459',
 'd3132fe8-b29b-4f3b-bfe6-11b95985ae7e',
 '0e9cd15b-935a-4108-b3b6-9f74747b2771'
);

-- Dabakala and Katiola had orphan duplicates with NULL region_id.
update public.account_requests set departement_geo_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_geo_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
update public.client_cotitulaires_mandataires set departement_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
update public.clients set departement_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
update public.parcelles set departement_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
update public.plantations set departement_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
update public.proprietaires_terres set departement_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
update public.sous_prefectures set departement_id = 'ed623e3a-5a42-40ec-96a7-35d097bc9e31'
where departement_id = 'e096eb86-9593-4bf5-afc0-a824e5748758';
delete from public.departements where id = 'e096eb86-9593-4bf5-afc0-a824e5748758';

update public.account_requests set departement_geo_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_geo_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
update public.client_cotitulaires_mandataires set departement_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
update public.clients set departement_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
update public.parcelles set departement_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
update public.plantations set departement_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
update public.proprietaires_terres set departement_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
update public.sous_prefectures set departement_id = 'ea517b5a-056d-469e-ba0b-db8cc5078719'
where departement_id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';
delete from public.departements where id = 'e274b2f3-ff6e-44ea-8ddf-6ebc3daeffc7';

-- Repair known hierarchy defects found in the live database.
-- Moronou is already normalized by the ANStat RGPH 2021 migration.
-- Do not re-parent the legacy duplicate here: the canonical coded row must remain
-- the active reference while legacy rows are preserved for FK safety.

update public.departements dep
set region_id = r.id
from public.regions r
where dep.region_id is null
  and lower(r.nom) = 'hambol'
  and lower(dep.nom) in ('dabakala','katiola','niakaramandougou');

-- Normalize descendants currently marked active under inactive ancestors.
update public.regions r
set est_active = false
where not exists (
  select 1 from public.districts d
  where d.id = r.district_id and d.est_actif = true
);

update public.departements dep
set est_actif = false
where not exists (
  select 1 from public.regions r
  join public.districts d on d.id = r.district_id
  where r.id = dep.region_id and r.est_active = true and d.est_actif = true
);

update public.sous_prefectures sp
set est_active = false
where not exists (
  select 1
  from public.departements dep
  join public.regions r on r.id = dep.region_id
  join public.districts d on d.id = r.district_id
  where dep.id = sp.departement_id
    and dep.est_actif = true and r.est_active = true and d.est_actif = true
);

update public.villages v
set est_actif = false
where not exists (
  select 1
  from public.sous_prefectures sp
  join public.departements dep on dep.id = sp.departement_id
  join public.regions r on r.id = dep.region_id
  join public.districts d on d.id = r.district_id
  where sp.id = v.sous_prefecture_id
    and sp.est_active = true and dep.est_actif = true
    and r.est_active = true and d.est_actif = true
);


-- MIGRATION 20260928153838 | 20260928110000_plantations_automatiques_parcours_technique

begin;

alter table public.interventions_techniques
  add column if not exists client_id uuid references public.clients(id),
  add column if not exists parcelle_id uuid references public.parcelles(id);

create index if not exists idx_interventions_client_parcelle
  on public.interventions_techniques(client_id, parcelle_id);

drop trigger if exists trg_normalize_particular_plantation_shared on public.plantations;

create or replace function public.activate_shared_plantation_from_lot(
  p_lot_id uuid,
  p_client_id uuid,
  p_date_activation date default current_date
) returns jsonb
language plpgsql
security definer
set search_path=public
as $function$
declare
  v_lot public.lots_hectares%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_owner public.proprietaires_terres%rowtype;
  v_client public.clients%rowtype;
  v_activation public.plantation_activations%rowtype;
  v_surface numeric;
  v_agri_share numeric;
  v_allocated numeric;
  v_user uuid := auth.uid();
begin
  if v_user is not null and not public.is_staff(v_user) then
    raise exception 'Accès réservé au personnel AgriCapital';
  end if;

  select * into v_lot from public.lots_hectares where id=p_lot_id for update;
  if v_lot.id is null then raise exception 'Lot introuvable'; end if;
  if v_lot.client_id is distinct from p_client_id then raise exception 'Le lot n''est pas attribué à ce client'; end if;

  select * into v_client from public.clients where id=p_client_id;
  if v_client.id is null then raise exception 'Client introuvable'; end if;

  select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
  if v_parcelle.id is null then raise exception 'Parcelle du lot introuvable'; end if;

  select * into v_owner from public.proprietaires_terres where id=v_parcelle.proprietaire_id;
  if v_owner.id is null then raise exception 'Propriétaire foncier introuvable'; end if;

  v_surface := coalesce(v_lot.surface_ha, v_client.total_hectares, 1);
  v_agri_share := greatest(0, coalesce(v_parcelle.surface_agricapital_ha, v_parcelle.surface_totale_ha/2, 0));

  select coalesce(sum(l.surface_ha),0) into v_allocated
  from public.lots_hectares l
  where l.parcelle_id=v_parcelle.id and l.id<>v_lot.id
    and l.client_id is not null and l.statut='attribue';

  if v_agri_share > 0 and v_allocated + v_surface > v_agri_share then
    raise exception 'La part AgriCapital disponible de la parcelle est insuffisante';
  end if;

  select * into v_activation from public.plantation_activations where lot_id=v_lot.id;
  if v_activation.id is null then
    insert into public.plantation_activations(
      lot_id,parcelle_id,proprietaire_id,client_id,surface_client_ha,surface_proprietaire_ha,
      statut,date_activation,created_by,updated_by
    ) values (
      v_lot.id,v_parcelle.id,v_owner.id,p_client_id,v_surface,v_surface,
      'active',coalesce(p_date_activation,current_date),v_user,v_user
    ) returning * into v_activation;
  else
    update public.plantation_activations
    set client_id=p_client_id,statut='active',
        date_activation=coalesce(p_date_activation,date_activation),
        updated_by=v_user,updated_at=now()
    where id=v_activation.id returning * into v_activation;
  end if;

  update public.lots_hectares
  set statut='attribue',date_attribution=coalesce(date_attribution,p_date_activation)
  where id=v_lot.id;

  update public.parcelles
  set surface_attribuee_ha=(
    select coalesce(sum(l.surface_ha),0) from public.lots_hectares l
    where l.parcelle_id=v_parcelle.id and l.client_id is not null and l.statut='attribue'
  ),
  updated_at=now()
  where id=v_parcelle.id;

  update public.clients
  set parcelle_id=coalesce(parcelle_id,v_parcelle.id),
      compte_actif=true,
      statut=case when lower(coalesce(statut,'')) in ('inactif','en_attente_pi','en_attente_paiement') then 'actif' else statut end,
      statut_global=case when lower(coalesce(statut_global,'')) in ('inactif','en_attente_pi','en_attente_paiement') then 'actif' else statut_global end,
      pi_paye_at=coalesce(pi_paye_at,coalesce(p_date_activation,current_date)::timestamptz),
      updated_at=now()
  where id=p_client_id;

  return jsonb_build_object(
    'activation_id',v_activation.id,
    'lot_id',v_lot.id,
    'parcelle_id',v_parcelle.id,
    'client_id',p_client_id,
    'surface_client_ha',v_surface,
    'plantation_created',false
  );
end;
$function$;

create or replace function public.create_plantation_after_mise_en_terre()
returns trigger
language plpgsql
security definer
set search_path=public
as $function$
declare
  v_client public.clients%rowtype;
  v_parcelle public.parcelles%rowtype;
  v_existing uuid;
  v_surface numeric;
  v_density integer;
  v_date date;
  v_name text;
begin
  if new.type_intervention <> 'mise_en_terre' or new.statut <> 'realisee' then
    return new;
  end if;

  if new.client_id is null then
    raise exception 'La mise en terre doit être rattachée à un client/dossier avant création automatique de la plantation';
  end if;

  select * into v_client from public.clients where id=new.client_id;
  if v_client.id is null then raise exception 'Client du parcours technique introuvable'; end if;

  select * into v_parcelle
  from public.parcelles
  where id=coalesce(new.parcelle_id,v_client.parcelle_id)
  for update;

  if v_parcelle.id is null then
    raise exception 'Parcelle introuvable pour la mise en terre';
  end if;

  v_surface := greatest(0,coalesce(v_client.total_hectares,0));
  if v_surface <= 0 then
    raise exception 'La superficie du dossier client doit être renseignée avant la mise en terre';
  end if;

  v_density := coalesce(v_parcelle.plantation_densite_plants,140);
  v_date := new.date_intervention::date;
  v_name := 'Plantation ' || coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);

  select p.id into v_existing
  from public.plantations p
  where p.client_id=v_client.id
    and p.parcelle_id=v_parcelle.id
  order by p.created_at desc
  limit 1;

  if v_existing is null then
    insert into public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,
      superficie_ha,superficie_activee,nombre_plants,densite_plants,
      district_id,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
      localisation_gps_lat,localisation_gps_lng,latitude,longitude,
      date_plantation,date_activation,statut,statut_global,type_culture,
      notes,created_by,updated_by
    ) values (
      v_client.id,v_parcelle.id,'beneficiaire',v_name,v_name,
      v_surface,v_surface,(v_surface*v_density)::integer,v_density,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
      v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_date,v_date,'active','active',coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      'Créée automatiquement après validation technique de la mise en terre.',
      new.created_by,new.created_by
    ) returning id into v_existing;
  else
    update public.plantations
    set date_plantation=coalesce(date_plantation,v_date),
        date_activation=coalesce(date_activation,v_date),
        statut='active',
        statut_global='active',
        updated_at=now()
    where id=v_existing;
  end if;

  update public.clients
  set parcelle_id=coalesce(parcelle_id,v_parcelle.id),
      nombre_plantations=(
        select count(*) from public.plantations where client_id=v_client.id and statut not in ('archive','supprime')
      ),
      phase_actuelle='plantation',
      updated_at=now()
  where id=v_client.id;

  if exists(select 1 from information_schema.tables where table_schema='public' and table_name='beneficiaire_attributions') then
    insert into public.beneficiaire_attributions(
      client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes
    )
    select v_client.id,v_parcelle.id,v_existing,v_surface,
           'beneficiaire','active',
           'Rattachement automatique de la plantation individuelle à la parcelle.'
    where v_client.type_client='beneficiaire_particulier'
      and not exists(
        select 1 from public.beneficiaire_attributions ba
        where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.plantation_id=v_existing and ba.statut='active'
      );
  end if;

  return new;
end;
$function$;

drop trigger if exists trg_create_plantation_after_mise_en_terre on public.interventions_techniques;
create trigger trg_create_plantation_after_mise_en_terre
after insert or update of statut, type_intervention, client_id, parcelle_id on public.interventions_techniques
for each row execute function public.create_plantation_after_mise_en_terre();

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
begin
  v_client_id := new.client_id;

  if v_client_id is null and new.plantation_id is not null then
    select p.client_id,p.date_plantation,c.formule_code
    into v_client_id,v_plantation_date,v_formula
    from public.plantations p
    join public.clients c on c.id=p.client_id
    where p.id=new.plantation_id;
  else
    select c.formule_code into v_formula
    from public.clients c where c.id=v_client_id;
    if new.parcelle_id is not null then
      select p.date_plantation into v_plantation_date
      from public.plantations p
      where p.client_id=v_client_id and p.parcelle_id=new.parcelle_id
      order by p.date_plantation desc nulls last limit 1;
    end if;
  end if;

  if coalesce(v_formula,'') like 'PALMTERROIR%' and v_plantation_date is not null and new.date_intervention::date >= v_plantation_date then
    if new.type_intervention not in ('suivi_mensuel','autre') then
      raise exception 'Intervention non autorisée pour PalmTerroir après la mise en terre : %',new.type_intervention;
    end if;
  elsif coalesce(v_formula,'') like 'PALMTERROIR%' then
    if new.type_intervention not in ('piquetage','trouaison','mise_en_terre','autre') then
      raise exception 'Intervention non autorisée pour PalmTerroir avant la mise en terre : %',new.type_intervention;
    end if;
  end if;

  return new;
end;
$function$;

-- Corrige les anciennes lignes « plantation partagée » : une plantation distincte par bénéficiaire,
-- tout en conservant la même parcelle foncière.
do $$
declare
  r record;
  v_new_id uuid;
begin
  for r in
    select ba.id attribution_id, ba.client_id, ba.parcelle_id, ba.surface_attribuee_ha,
           ba.plantation_id old_plantation_id
    from public.beneficiaire_attributions ba
    where ba.statut='active' and ba.client_id is not null and ba.parcelle_id is not null
  loop
    select p.id into v_new_id
    from public.plantations p
    where p.client_id=r.client_id and p.parcelle_id=r.parcelle_id
    limit 1;

    if v_new_id is null then
      insert into public.plantations(
        client_id,parcelle_id,role_attribution,nom,nom_plantation,
        superficie_ha,superficie_activee,nombre_plants,densite_plants,
        district_id,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
        localisation_gps_lat,localisation_gps_lng,latitude,longitude,
        date_plantation,date_activation,statut,statut_global,type_culture,notes
      )
      select r.client_id,r.parcelle_id,'beneficiaire',
             'Plantation '||coalesce(c.nom_complet,c.id_unique),
             'Plantation '||coalesce(c.nom_complet,c.id_unique),
             coalesce(r.surface_attribuee_ha,c.total_hectares,1),
             case when oldp.statut in ('active','en_cours','en_production') then coalesce(r.surface_attribuee_ha,c.total_hectares,1) else 0 end,
             (coalesce(r.surface_attribuee_ha,c.total_hectares,1)*coalesce(oldp.densite_plants,140))::integer,
             coalesce(oldp.densite_plants,140),
             oldp.district_id,oldp.region_id,oldp.departement_id,oldp.sous_prefecture_id,oldp.village,oldp.village_nom,oldp.localite,
             oldp.localisation_gps_lat,oldp.localisation_gps_lng,oldp.latitude,oldp.longitude,
             oldp.date_plantation,oldp.date_activation,
             coalesce(oldp.statut,'active'),coalesce(oldp.statut_global,'active'),
             coalesce(oldp.type_culture,'Palmier à huile'),
             'Migration automatique : ancienne plantation partagée séparée par bénéficiaire.'
      from public.clients c
      left join public.plantations oldp on oldp.id=r.old_plantation_id;
    else
      update public.plantations
      set superficie_ha=coalesce(r.surface_attribuee_ha,superficie_ha),
          superficie_activee=case when statut in ('active','en_cours','en_production') then coalesce(r.surface_attribuee_ha,superficie_activee,superficie_ha) else superficie_activee end,
          role_attribution='beneficiaire'
      where id=v_new_id;
    end if;

    select p.id into v_new_id
    from public.plantations p
    where p.client_id=r.client_id and p.parcelle_id=r.parcelle_id
    order by p.created_at desc limit 1;

    update public.beneficiaire_attributions
    set plantation_id=v_new_id, updated_at=now()
    where id=r.attribution_id;
  end loop;

  delete from public.plantations p
  where p.role_attribution='partage'
    and not exists(select 1 from public.beneficiaire_attributions ba where ba.plantation_id=p.id and ba.statut='active');
end $$;

commit;


-- MIGRATION 20260928154506 | 20260928110000_plantation_creation_automatique

create or replace function public.prevent_manual_plantation_creation()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if pg_trigger_depth() <= 1 then
    raise exception 'Une plantation ne peut pas être créée manuellement. Elle est créée automatiquement après validation technique de la mise en terre.';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_prevent_manual_plantation_creation on public.plantations;
create trigger trg_prevent_manual_plantation_creation
before insert on public.plantations
for each row
execute function public.prevent_manual_plantation_creation();


-- MIGRATION 20260928165348 | acquisitions_relations_ids
begin;

create sequence if not exists public.clients_agc_id_seq;

update public.clients
set id_unique = 'AGC-TEMP-' || id::text
where id_unique is null or id_unique like 'AGC-%';

with ordered as (
  select id, row_number() over (order by created_at, id) as rn
  from public.clients
)
update public.clients c
set id_unique = 'AGC-' || lpad(o.rn::text, 6, '0')
from ordered o
where o.id = c.id;

select setval('public.clients_agc_id_seq',
  greatest(coalesce((select max(nullif(substring(id_unique from 5), '')::integer) from public.clients where id_unique like 'AGC-%'),1),1), true);

create or replace function public.generate_client_id()
returns text language plpgsql security definer set search_path=public
as $$
begin return 'AGC-' || lpad(nextval('public.clients_agc_id_seq')::text,6,'0'); end;
$$;

create sequence if not exists public.plantations_plt_id_seq;

update public.plantations
set id_unique = 'PLT-TEMP-' || id::text
where id_unique is null or id_unique like 'PLT-%';

with ordered as (
  select id, row_number() over (order by created_at, id) as rn
  from public.plantations
)
update public.plantations p
set id_unique = 'PLT-' || lpad(o.rn::text, 6, '0')
from ordered o where o.id=p.id;

select setval('public.plantations_plt_id_seq',
  greatest(coalesce((select max(nullif(substring(id_unique from 5), '')::integer) from public.plantations where id_unique like 'PLT-%'),1),1), true);

create or replace function public.generate_plantation_id()
returns text language plpgsql security definer set search_path=public
as $$
begin return 'PLT-' || lpad(nextval('public.plantations_plt_id_seq')::text,6,'0'); end;
$$;

alter table public.plantations alter column client_id set not null, alter column parcelle_id set not null;

create or replace function public.activate_client_lot_from_lot(p_lot_id uuid,p_client_id uuid,p_date_activation date default current_date)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare
 v_lot public.lots_hectares%rowtype; v_parcelle public.parcelles%rowtype; v_owner public.proprietaires_terres%rowtype; v_client public.clients%rowtype;
 v_activation public.plantation_activations%rowtype; v_surface numeric; v_agri_share numeric; v_allocated numeric; v_user uuid:=auth.uid();
begin
 if v_user is not null and not public.is_staff(v_user) then raise exception 'Accès réservé au personnel AgriCapital'; end if;
 select * into v_lot from public.lots_hectares where id=p_lot_id for update;
 if v_lot.id is null then raise exception 'Lot introuvable'; end if;
 if v_lot.client_id is distinct from p_client_id then raise exception 'Le lot n''est pas attribué à ce client'; end if;
 select * into v_client from public.clients where id=p_client_id;
 if v_client.id is null then raise exception 'Client introuvable'; end if;
 select * into v_parcelle from public.parcelles where id=v_lot.parcelle_id for update;
 if v_parcelle.id is null then raise exception 'Parcelle du lot introuvable'; end if;
 select * into v_owner from public.proprietaires_terres where id=v_parcelle.proprietaire_id;
 if v_owner.id is null then raise exception 'Propriétaire foncier introuvable'; end if;
 v_surface:=coalesce(v_lot.surface_ha,v_client.total_hectares,1);
 v_agri_share:=greatest(0,coalesce(v_parcelle.surface_agricapital_ha,v_parcelle.surface_totale_ha/2,0));
 select coalesce(sum(l.surface_ha),0) into v_allocated from public.lots_hectares l
 where l.parcelle_id=v_parcelle.id and l.id<>v_lot.id and l.client_id is not null and l.statut='attribue';
 if v_agri_share>0 and v_allocated+v_surface>v_agri_share then raise exception 'La part AgriCapital disponible de la parcelle est insuffisante'; end if;
 select * into v_activation from public.plantation_activations where lot_id=v_lot.id;
 if v_activation.id is null then
   insert into public.plantation_activations(lot_id,parcelle_id,proprietaire_id,client_id,surface_client_ha,surface_proprietaire_ha,statut,date_activation,created_by,updated_by)
   values(v_lot.id,v_parcelle.id,v_owner.id,p_client_id,v_surface,v_surface,'active',coalesce(p_date_activation,current_date),v_user,v_user) returning * into v_activation;
 else
   update public.plantation_activations set client_id=p_client_id,statut='active',date_activation=coalesce(p_date_activation,date_activation),updated_by=v_user,updated_at=now()
   where id=v_activation.id returning * into v_activation;
 end if;
 update public.lots_hectares set statut='attribue',date_attribution=coalesce(date_attribution,p_date_activation) where id=v_lot.id;
 update public.parcelles set surface_attribuee_ha=(select coalesce(sum(l.surface_ha),0) from public.lots_hectares l where l.parcelle_id=v_parcelle.id and l.client_id is not null and l.statut='attribue'),updated_at=now() where id=v_parcelle.id;
 update public.clients set parcelle_id=coalesce(parcelle_id,v_parcelle.id),compte_actif=true,
 statut=case when lower(coalesce(statut,'')) in ('inactif','en_attente_pi','en_attente_paiement') then 'actif' else statut end,
 statut_global=case when lower(coalesce(statut_global,'')) in ('inactif','en_attente_pi','en_attente_paiement') then 'actif' else statut_global end,
 pi_paye_at=coalesce(pi_paye_at,coalesce(p_date_activation,current_date)::timestamptz),updated_at=now() where id=p_client_id;
 return jsonb_build_object('activation_id',v_activation.id,'lot_id',v_lot.id,'parcelle_id',v_parcelle.id,'client_id',p_client_id,'surface_client_ha',v_surface,'plantation_created',false);
end;
$$;

create or replace function public.trg_activate_client_lot_after_initial_payment()
returns trigger language plpgsql security definer set search_path=public
as $$
declare v_lot record; v_activation jsonb; v_owner_id uuid;
begin
 if coalesce(new.est_paiement_initial,new.est_depot_initial,false)
 and lower(coalesce(new.statut,'')) in ('valide','paye','paid','success','successful','completed')
 and (tg_op='INSERT' or lower(coalesce(old.statut,'')) not in ('valide','paye','paid','success','successful','completed')) then
   for v_lot in
     select l.id,l.client_id,l.parcelle_id,l.surface_ha,l.reference from public.lots_hectares l
     where l.client_id=new.client_id and l.statut='attribue'
     and not exists(select 1 from public.plantation_activations a where a.lot_id=l.id)
     order by l.created_at
   loop
     v_activation:=public.activate_client_lot_from_lot(v_lot.id,v_lot.client_id,coalesce(new.date_paiement::date,current_date));
     select p.proprietaire_id into v_owner_id from public.parcelles p where p.id=v_lot.parcelle_id;
     perform public.notification_emit_event('lot_attribue',jsonb_build_object('lot_id',v_lot.id,'client_id',v_lot.client_id,'parcelle_id',v_lot.parcelle_id,'proprietaire_id',v_owner_id,'surface',coalesce(v_lot.surface_ha,1),'surface_client',coalesce(v_lot.surface_ha,1),'surface_proprietaire',coalesce(v_lot.surface_ha,1),'lot_reference',coalesce(v_lot.reference,v_lot.id::text),'date_activation',coalesce(new.date_paiement::date,current_date)));
   end loop;
 end if;
 return new;
end;
$$;

drop trigger if exists trg_activate_shared_plantation_after_initial_payment on public.paiements;
create trigger trg_activate_client_lot_after_initial_payment after insert or update on public.paiements for each row execute function public.trg_activate_client_lot_after_initial_payment();
drop function if exists public.trg_activate_shared_plantation_after_initial_payment();
drop function if exists public.activate_shared_plantation_from_lot(uuid,uuid,date);

create or replace function public.validate_formula_technical_intervention()
returns trigger language plpgsql security definer set search_path=public
as $$
declare v_formula text; v_plantation_date date; v_client_id uuid;
begin
 if new.plantation_id is not null then
   select p.client_id,p.parcelle_id,p.date_plantation,c.formule_code into v_client_id,new.parcelle_id,v_plantation_date,v_formula
   from public.plantations p join public.clients c on c.id=p.client_id where p.id=new.plantation_id;
   if v_client_id is null then raise exception 'Plantation introuvable pour l’intervention'; end if;
   if new.client_id is null then new.client_id:=v_client_id; end if;
   if new.client_id is distinct from v_client_id then raise exception 'Le Client de l’intervention ne correspond pas à la plantation sélectionnée'; end if;
 else
   v_client_id:=new.client_id;
   if v_client_id is not null then
     select c.formule_code into v_formula from public.clients c where c.id=v_client_id;
     select p.date_plantation into v_plantation_date from public.plantations p where p.client_id=v_client_id and p.parcelle_id=new.parcelle_id order by p.date_plantation desc nulls last limit 1;
   end if;
 end if;
 if new.type_intervention='mise_en_terre' and new.statut='realisee' and (new.client_id is null or new.parcelle_id is null) then
   raise exception 'La mise en terre réalisée doit être rattachée à un Client et à une parcelle';
 end if;
 if coalesce(v_formula,'') like 'PALMTERROIR%' and v_plantation_date is not null and new.date_intervention::date>=v_plantation_date and new.type_intervention not in ('suivi_mensuel','autre') then
   raise exception 'Intervention non autorisée pour PalmTerroir après la mise en terre : %',new.type_intervention;
 elsif coalesce(v_formula,'') like 'PALMTERROIR%' and (v_plantation_date is null or new.date_intervention::date<v_plantation_date) and new.type_intervention not in ('piquetage','trouaison','mise_en_terre','autre') then
   raise exception 'Intervention non autorisée pour PalmTerroir avant la mise en terre : %',new.type_intervention;
 end if;
 return new;
end;
$$;

create or replace function public.create_plantation_after_mise_en_terre()
returns trigger language plpgsql security definer set search_path=public
as $$
declare v_client public.clients%rowtype; v_parcelle public.parcelles%rowtype; v_existing uuid; v_surface numeric; v_density integer; v_date date; v_name text; v_role text;
begin
 if new.type_intervention<>'mise_en_terre' or new.statut<>'realisee' then return new; end if;
 if new.client_id is null or new.parcelle_id is null then raise exception 'La mise en terre doit être rattachée à un Client et à une parcelle'; end if;
 select * into v_client from public.clients where id=new.client_id; if v_client.id is null then raise exception 'Client du parcours technique introuvable'; end if;
 select * into v_parcelle from public.parcelles where id=new.parcelle_id for update; if v_parcelle.id is null then raise exception 'Parcelle introuvable pour la mise en terre'; end if;
 v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
 if v_client.type_client='beneficiaire_particulier' then
   select coalesce(ba.surface_attribuee_ha,0),coalesce(ba.role_attribution,'beneficiaire') into v_surface,v_role
   from public.beneficiaire_attributions ba where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.statut='active' order by ba.created_at limit 1;
 end if;
 if v_surface<=0 then raise exception 'La superficie du dossier Client doit être renseignée avant la mise en terre'; end if;
 v_role:=coalesce(v_role,'beneficiaire'); v_density:=coalesce(v_parcelle.plantation_densite_plants,140); v_date:=new.date_intervention::date; v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);
 select p.id into v_existing from public.plantations p where p.client_id=v_client.id and p.parcelle_id=v_parcelle.id order by p.created_at desc limit 1;
 if v_existing is null then
   insert into public.plantations(client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,nombre_plants,densite_plants,district_id,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,localisation_gps_lat,localisation_gps_lng,latitude,longitude,date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by)
   values(v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,v_surface,(v_surface*v_density)::integer,v_density,v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,v_parcelle.village,v_parcelle.village,v_parcelle.village,v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,v_date,v_date,'active','active',coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),'Créée automatiquement après validation technique de la mise en terre.',new.created_by,new.created_by)
   returning id into v_existing;
 else
   update public.plantations set date_plantation=coalesce(date_plantation,v_date),date_activation=coalesce(date_activation,v_date),statut='active',statut_global='active',updated_at=now() where id=v_existing;
 end if;
 update public.clients set parcelle_id=coalesce(parcelle_id,v_parcelle.id),nombre_plantations=(select count(*) from public.plantations where client_id=v_client.id and statut not in ('archive','supprime')),phase_actuelle='plantation',updated_at=now() where id=v_client.id;
 if v_client.type_client='beneficiaire_particulier' then
   insert into public.beneficiaire_attributions(client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes)
   select v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active','Rattachement automatique de la plantation individuelle à la parcelle.'
   where not exists(select 1 from public.beneficiaire_attributions ba where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.plantation_id=v_existing and ba.statut='active');
 end if;
 return new;
end;
$$;

drop trigger if exists trg_create_plantation_after_mise_en_terre on public.interventions_techniques;
create trigger trg_create_plantation_after_mise_en_terre after insert or update of statut,type_intervention,client_id,parcelle_id on public.interventions_techniques for each row execute function public.create_plantation_after_mise_en_terre();

commit;

-- MIGRATION 20260928165551 | align_plantation_ids_to_client_order
-- Keep current plantation identifiers aligned with the canonical Client/dossier order.
-- Future PLT identifiers continue monotonically from this corrected registry.
begin;

update public.plantations
set id_unique = 'PLT-TEMP-' || id::text
where id_unique is null or id_unique like 'PLT-%';

with ordered as (
  select p.id, row_number() over (order by c.id_unique, p.created_at, p.id) as rn
  from public.plantations p
  join public.clients c on c.id=p.client_id
)
update public.plantations p
set id_unique = 'PLT-' || lpad(o.rn::text,6,'0')
from ordered o
where o.id=p.id;

select setval(
  'public.plantations_plt_id_seq',
  greatest(coalesce((select max(nullif(substring(id_unique from 5),'')::integer) from public.plantations where id_unique like 'PLT-%'),1),1),
  true
);

commit;

-- MIGRATION 20260928165804 | plantation_activation_after_pi
-- Plantation lifecycle: creation follows mise en terre; activation follows valid Payment initial.
begin;

create or replace function public.activate_plantation_after_initial_payment()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
declare
  v_date date;
begin
  if not coalesce(new.est_paiement_initial,new.est_depot_initial,false)
     or lower(coalesce(new.statut,'')) not in ('valide','paye','paid','success','successful','completed')
     or new.plantation_id is null then
    return new;
  end if;

  v_date:=coalesce(new.date_paiement::date,current_date);

  update public.plantations
  set superficie_activee=superficie_ha,
      montant_pi_paye=greatest(coalesce(montant_pi_paye,0),coalesce(new.montant_paye,new.montant,0)),
      date_activation=coalesce(date_activation,v_date),
      statut='actif',
      statut_global='actif',
      updated_at=now()
  where id=new.plantation_id
    and client_id=new.client_id;

  update public.parcelles pa
  set plantation_partagee_activee=true,
      plantation_date_activation=coalesce(plantation_date_activation,v_date),
      statut=case when coalesce(statut,'') in ('','en_attente','reservee','bloquee') then 'active' else statut end,
      updated_at=now()
  from public.plantations p
  where p.id=new.plantation_id
    and p.parcelle_id=pa.id
    and p.client_id=new.client_id;

  update public.clients
  set compte_actif=true,
      statut=case when coalesce(statut,'') in ('','en_attente_pi','en_attente') then 'actif' else statut end,
      statut_global='actif',
      paiement_initial_paye_at=coalesce(paiement_initial_paye_at,now()),
      pi_paye_at=coalesce(pi_paye_at,now()),
      updated_at=now()
  where id=new.client_id;

  return new;
end;
$$;

drop trigger if exists trg_activate_plantation_after_initial_payment on public.paiements;
create trigger trg_activate_plantation_after_initial_payment
after insert or update on public.paiements
for each row execute function public.activate_plantation_after_initial_payment();

-- Reassert the automatic plantation lifecycle with payment-aware activation.
create or replace function public.create_plantation_after_mise_en_terre()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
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
begin
  if new.type_intervention<>'mise_en_terre' or new.statut<>'realisee' then return new; end if;
  if new.client_id is null or new.parcelle_id is null then
    raise exception 'La mise en terre doit être rattachée à un Client et à une parcelle';
  end if;

  select * into v_client from public.clients where id=new.client_id;
  if v_client.id is null then raise exception 'Client du parcours technique introuvable'; end if;
  select * into v_parcelle from public.parcelles where id=new.parcelle_id for update;
  if v_parcelle.id is null then raise exception 'Parcelle introuvable pour la mise en terre'; end if;

  v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
  if v_client.type_client='beneficiaire_particulier' then
    select coalesce(ba.surface_attribuee_ha,0),coalesce(ba.role_attribution,'beneficiaire')
    into v_surface,v_role
    from public.beneficiaire_attributions ba
    where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.statut='active'
    order by ba.created_at limit 1;
  end if;

  if v_surface<=0 then raise exception 'La superficie du dossier Client doit être renseignée avant la mise en terre'; end if;

  v_active:=coalesce(v_client.compte_actif,false)
             or v_client.paiement_initial_paye_at is not null
             or v_client.pi_paye_at is not null;
  v_role:=coalesce(v_role,'beneficiaire');
  v_density:=coalesce(v_parcelle.plantation_densite_plants,140);
  v_date:=new.date_intervention::date;
  v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);

  select p.id into v_existing
  from public.plantations p
  where p.client_id=v_client.id and p.parcelle_id=v_parcelle.id
  order by p.created_at desc limit 1;

  if v_existing is null then
    insert into public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,
      superficie_ha,superficie_activee,nombre_plants,densite_plants,
      district_id,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
      localisation_gps_lat,localisation_gps_lng,latitude,longitude,
      date_plantation,date_activation,statut,statut_global,type_culture,
      notes,created_by,updated_by
    ) values (
      v_client.id,v_parcelle.id,v_role,v_name,v_name,
      v_surface,case when v_active then v_surface else 0 end,(v_surface*v_density)::integer,v_density,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
      v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_date,case when v_active then v_date else null end,
      case when v_active then 'actif' else 'en_attente_pi' end,
      case when v_active then 'actif' else 'en_attente_pi' end,
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      case when v_active
        then 'Créée automatiquement après validation technique de la mise en terre.'
        else 'Créée automatiquement après validation technique de la mise en terre ; activation après validation du paiement initial.'
      end,
      new.created_by,new.created_by
    ) returning id into v_existing;
  else
    update public.plantations
    set date_plantation=coalesce(date_plantation,v_date),
        date_activation=case when v_active then coalesce(date_activation,v_date) else null end,
        superficie_activee=case when v_active then superficie_ha else 0 end,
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
    insert into public.beneficiaire_attributions(
      client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes
    )
    select v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active',
      'Rattachement automatique de la plantation individuelle à la parcelle.'
    where not exists(
      select 1 from public.beneficiaire_attributions ba
      where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id
        and ba.plantation_id=v_existing and ba.statut='active'
    );
  end if;

  return new;
end;
$$;

commit;

-- MIGRATION 20260928165836 | backfill_intervention_relations
-- Complete the technical relation chain for historical interventions.
begin;

update public.interventions_techniques i
set client_id=coalesce(i.client_id,p.client_id),
    parcelle_id=coalesce(i.parcelle_id,p.parcelle_id)
from public.plantations p
where i.plantation_id=p.id
  and (i.client_id is null or i.parcelle_id is null);

create or replace function public.validate_formula_technical_intervention()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
declare
  v_formula text;
  v_plantation_date date;
  v_client_id uuid;
  v_client_parcelle uuid;
begin
  if new.plantation_id is not null then
    select p.client_id,p.parcelle_id,p.date_plantation,c.formule_code
    into v_client_id,new.parcelle_id,v_plantation_date,v_formula
    from public.plantations p
    join public.clients c on c.id=p.client_id
    where p.id=new.plantation_id;

    if v_client_id is null then raise exception 'Plantation introuvable pour l’intervention'; end if;
    if new.client_id is null then new.client_id:=v_client_id; end if;
    if new.client_id is distinct from v_client_id then
      raise exception 'Le Client de l’intervention ne correspond pas à la plantation sélectionnée';
    end if;
  else
    v_client_id:=new.client_id;
    if v_client_id is not null then
      select c.formule_code,c.parcelle_id into v_formula,v_client_parcelle
      from public.clients c where c.id=v_client_id;

      if new.parcelle_id is null and v_client_parcelle is not null then
        new.parcelle_id:=v_client_parcelle;
      elsif new.parcelle_id is not null and v_client_parcelle is not null and new.parcelle_id is distinct from v_client_parcelle then
        raise exception 'La parcelle de l’intervention ne correspond pas au dossier Client';
      end if;

      select p.date_plantation into v_plantation_date
      from public.plantations p
      where p.client_id=v_client_id and p.parcelle_id=new.parcelle_id
      order by p.date_plantation desc nulls last
      limit 1;
    end if;
  end if;

  if new.type_intervention='mise_en_terre' and new.statut='realisee'
     and (new.client_id is null or new.parcelle_id is null) then
    raise exception 'La mise en terre réalisée doit être rattachée à un Client et à une parcelle';
  end if;

  if coalesce(v_formula,'') like 'PALMTERROIR%' and v_plantation_date is not null
     and new.date_intervention::date>=v_plantation_date
     and new.type_intervention not in ('suivi_mensuel','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir après la mise en terre : %',new.type_intervention;
  elsif coalesce(v_formula,'') like 'PALMTERROIR%'
     and (v_plantation_date is null or new.date_intervention::date<v_plantation_date)
     and new.type_intervention not in ('piquetage','trouaison','mise_en_terre','autre') then
    raise exception 'Intervention non autorisée pour PalmTerroir avant la mise en terre : %',new.type_intervention;
  end if;

  return new;
end;
$$;

commit;

-- MIGRATION 20260928170645 | foncier_client_optionnel_proprietaire
-- Foncier : le propriétaire tiers est optionnel.
-- TerraPalm / PalmTerroir utilisent une parcelle appartenant au Client ;
-- PalmInvest utilise le foncier mis à disposition par AgriCapital.
begin;

-- La parcelle reste une relation agricole, mais un propriétaire foncier tiers
-- n'est jamais obligatoire. La suppression d'une parcelle peut laisser une
-- plantation sans parcelle historique si nécessaire.
alter table public.plantations
  alter column parcelle_id drop not null;

-- Le champ historique plantation_partagee_activee ne doit pas être utilisé
-- pour les parcelles propres au Client.
create or replace function public.activate_plantation_after_initial_payment()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
declare
  v_date date;
  v_parcelle_id uuid;
  v_has_external_owner boolean;
begin
  if not coalesce(new.est_paiement_initial,new.est_depot_initial,false)
     or lower(coalesce(new.statut,'')) not in ('valide','paye','paid','success','successful','completed')
     or new.plantation_id is null then
    return new;
  end if;

  v_date:=coalesce(new.date_paiement::date,current_date);

  select p.parcelle_id into v_parcelle_id
  from public.plantations p
  where p.id=new.plantation_id
    and p.client_id=new.client_id;

  update public.plantations
  set superficie_activee=superficie_ha,
      montant_pi_paye=greatest(coalesce(montant_pi_paye,0),coalesce(new.montant_paye,new.montant,0)),
      date_activation=coalesce(date_activation,v_date),
      statut='actif',
      statut_global='actif',
      updated_at=now()
  where id=new.plantation_id
    and client_id=new.client_id;

  if v_parcelle_id is not null then
    select (proprietaire_id is not null) into v_has_external_owner
    from public.parcelles
    where id=v_parcelle_id;

    update public.parcelles
    set plantation_date_activation=coalesce(plantation_date_activation,v_date),
        statut=case when coalesce(statut,'') in ('','en_attente','reservee','bloquee') then 'active' else statut end,
        updated_at=now()
    where id=v_parcelle_id;

    -- Pour une parcelle avec propriétaire tiers, la relation foncière externe
    -- peut être traitée par les mécanismes d'attribution dédiés.
    -- Pour une parcelle propre au Client, aucune attribution/propriétaire
    -- supplémentaire n'est créée ici.
    if coalesce(v_has_external_owner,false)=false then
      null;
    end if;
  end if;

  update public.clients
  set compte_actif=true,
      statut=case when coalesce(statut,'') in ('','en_attente_pi','en_attente') then 'actif' else statut end,
      statut_global='actif',
      paiement_initial_paye_at=coalesce(paiement_initial_paye_at,now()),
      pi_paye_at=coalesce(pi_paye_at,now()),
      updated_at=now()
  where id=new.client_id;

  return new;
end;
$$;

commit;

-- MIGRATION 20260928174430 | geo_sous_prefectures_cleanup_unreferenced_20260928
begin;
delete from public.sous_prefectures sp
where sp.est_active=false
  and not exists (select 1 from public.clients c where c.sous_prefecture_id=sp.id)
  and not exists (select 1 from public.parcelles p where p.sous_prefecture_id=sp.id)
  and not exists (select 1 from public.plantations p where p.sous_prefecture_id=sp.id)
  and not exists (select 1 from public.proprietaires_terres pt where pt.sous_prefecture_id=sp.id)
  and not exists (select 1 from public.conventions_foncieres cf where cf.sous_prefecture_id=sp.id)
  and not exists (select 1 from public.domaines d where d.sous_prefecture_id=sp.id)
  and not exists (select 1 from public.villages v where v.sous_prefecture_id=sp.id)
  and not exists (select 1 from public.campements c where c.sous_prefecture_id=sp.id)
  and not exists (select 1 from public.client_cotitulaires_mandataires ccm where ccm.sous_prefecture_id=sp.id);
commit;

-- MIGRATION 20260928182853 | fix_geo_activation_cascade_and_active_scope

-- 1) Une seule logique de cascade : la désactivation descend.
-- L'activation d'un niveau ne réactive PAS automatiquement ses enfants.
CREATE OR REPLACE FUNCTION public.cascade_geo_status()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  new_status boolean;
  old_status boolean;
BEGIN
  IF TG_TABLE_NAME = 'districts' THEN
    new_status := NEW.est_actif;
    old_status := OLD.est_actif;
    IF new_status IS DISTINCT FROM old_status THEN
      IF new_status = false THEN
        UPDATE public.regions
        SET est_active = false
        WHERE district_id = NEW.id AND est_active = true;
      ELSE
        -- Un district peut être activé sans forcer l'activation de ses régions.
        NULL;
      END IF;
    END IF;

  ELSIF TG_TABLE_NAME = 'regions' THEN
    new_status := NEW.est_active;
    old_status := OLD.est_active;
    IF new_status IS DISTINCT FROM old_status THEN
      IF new_status = false THEN
        UPDATE public.departements
        SET est_actif = false
        WHERE region_id = NEW.id AND est_actif = true;
      ELSE
        IF EXISTS (
          SELECT 1 FROM public.districts
          WHERE id = NEW.district_id AND est_actif = false
        ) THEN
          RAISE EXCEPTION 'Impossible d''activer la région : le district parent est désactivé';
        END IF;
      END IF;
    END IF;

  ELSIF TG_TABLE_NAME = 'departements' THEN
    new_status := NEW.est_actif;
    old_status := OLD.est_actif;
    IF new_status IS DISTINCT FROM old_status THEN
      IF new_status = false THEN
        UPDATE public.sous_prefectures
        SET est_active = false
        WHERE departement_id = NEW.id AND est_active = true;
      ELSE
        IF EXISTS (
          SELECT 1
          FROM public.regions r
          WHERE r.id = NEW.region_id AND r.est_active = false
        ) THEN
          RAISE EXCEPTION 'Impossible d''activer le département : la région parente est désactivée';
        END IF;
      END IF;
    END IF;

  ELSIF TG_TABLE_NAME = 'sous_prefectures' THEN
    new_status := NEW.est_active;
    old_status := OLD.est_active;
    IF new_status IS DISTINCT FROM old_status THEN
      IF new_status = false THEN
        UPDATE public.villages
        SET est_actif = false
        WHERE sous_prefecture_id = NEW.id AND est_actif = true;
      ELSE
        IF EXISTS (
          SELECT 1
          FROM public.departements d
          WHERE d.id = NEW.departement_id AND d.est_actif = false
        ) THEN
          RAISE EXCEPTION 'Impossible d''activer la sous-préfecture : le département parent est désactivé';
        END IF;
      END IF;
    END IF;

  ELSIF TG_TABLE_NAME = 'villages' THEN
    new_status := NEW.est_actif;
    old_status := OLD.est_actif;
    IF new_status IS DISTINCT FROM old_status AND new_status = true THEN
      IF EXISTS (
        SELECT 1
        FROM public.sous_prefectures sp
        WHERE sp.id = NEW.sous_prefecture_id AND sp.est_active = false
      ) THEN
        RAISE EXCEPTION 'Impossible d''activer le village : la sous-préfecture parente est désactivée';
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

-- 2) Supprimer les anciens triggers redondants qui appliquaient une deuxième logique.
DROP TRIGGER IF EXISTS trg_geo_cascade_district ON public.districts;
DROP TRIGGER IF EXISTS trg_geo_cascade_region ON public.regions;
DROP TRIGGER IF EXISTS trg_geo_cascade_departement ON public.departements;
DROP TRIGGER IF EXISTS trg_geo_cascade_sous_prefecture ON public.sous_prefectures;

-- Supprimer aussi les triggers nommés explicitement "activation" s'ils existent.
DROP TRIGGER IF EXISTS trg_cascade_district_activation ON public.districts;
DROP TRIGGER IF EXISTS trg_cascade_region_activation ON public.regions;
DROP TRIGGER IF EXISTS trg_cascade_departement_activation ON public.departements;
DROP TRIGGER IF EXISTS trg_cascade_sous_prefecture_activation ON public.sous_prefectures;

-- Recréer une cascade unique, descendante et cohérente.
DROP TRIGGER IF EXISTS trg_cascade_district_status ON public.districts;
CREATE TRIGGER trg_cascade_district_status
AFTER UPDATE OF est_actif ON public.districts
FOR EACH ROW EXECUTE FUNCTION public.cascade_geo_status();

DROP TRIGGER IF EXISTS trg_cascade_region_status ON public.regions;
CREATE TRIGGER trg_cascade_region_status
AFTER UPDATE OF est_active ON public.regions
FOR EACH ROW EXECUTE FUNCTION public.cascade_geo_status();

DROP TRIGGER IF EXISTS trg_cascade_departement_status ON public.departements;
CREATE TRIGGER trg_cascade_departement_status
AFTER UPDATE OF est_actif ON public.departements
FOR EACH ROW EXECUTE FUNCTION public.cascade_geo_status();

DROP TRIGGER IF EXISTS trg_cascade_sp_status ON public.sous_prefectures;
CREATE TRIGGER trg_cascade_sp_status
AFTER UPDATE OF est_active ON public.sous_prefectures
FOR EACH ROW EXECUTE FUNCTION public.cascade_geo_status();

DROP TRIGGER IF EXISTS trg_cascade_village_status ON public.villages;
CREATE TRIGGER trg_cascade_village_status
BEFORE UPDATE OF est_actif ON public.villages
FOR EACH ROW EXECUTE FUNCTION public.cascade_geo_status();

-- 3) Etat de référence demandé :
-- tout désactiver d'abord.
UPDATE public.villages SET est_actif = false WHERE est_actif = true;
UPDATE public.sous_prefectures SET est_active = false WHERE est_active = true;
UPDATE public.departements SET est_actif = false WHERE est_actif = true;
UPDATE public.regions SET est_active = false WHERE est_active = true;
UPDATE public.districts SET est_actif = false WHERE est_actif = true;

-- 4) Activer uniquement le district officiel et la région Haut-Sassandra.
UPDATE public.districts
SET est_actif = true
WHERE id = 'c552c470-bd75-4985-93f6-7c101251ebc3';

UPDATE public.regions
SET est_active = true
WHERE id = 'd7738144-14cf-43f6-be4d-500f21a9cee5';

-- 5) Réimposer explicitement que tous les descendants restent désactivés.
UPDATE public.departements SET est_actif = false;
UPDATE public.sous_prefectures SET est_active = false;
UPDATE public.villages SET est_actif = false;


-- MIGRATION 20260928183426 | enforce_offer_foncier_coherence
-- Keep the offer as the source of truth for the Client's land mode.
-- TerraPalm / PalmTerroir => Client-owned land (OWN).
-- PalmInvest / PalmInvest+ => AgriCapital/external land (EXT).
begin;

create or replace function public.sync_client_foncier_from_offer()
returns trigger
language plpgsql
security definer
set search_path=public
as $$
declare
  v_need_client_land boolean;
begin
  if new.offre_id is null then
    return new;
  end if;

  select coalesce(o.necessite_foncier_client,false)
    into v_need_client_land
  from public.offres o
  where o.id=new.offre_id;

  if not found then
    raise exception 'Offre % introuvable',new.offre_id;
  end if;

  new.type_client_foncier := case when v_need_client_land then 'OWN' else 'EXT' end;
  new.type_client := case
    when coalesce(new.type_client,'') in ('sans_terre','avec_terre')
      then case when v_need_client_land then 'avec_terre' else 'sans_terre' end
    else new.type_client
  end;

  return new;
end;
$$;

drop trigger if exists trg_sync_client_foncier_from_offer on public.clients;
create trigger trg_sync_client_foncier_from_offer
before insert or update of offre_id
on public.clients
for each row
execute function public.sync_client_foncier_from_offer();

-- Repair existing commercial Client dossiers according to their current offer.
update public.clients c
set type_client_foncier=case when coalesce(o.necessite_foncier_client,false) then 'OWN' else 'EXT' end,
    type_client=case
      when c.type_client in ('sans_terre','avec_terre')
        then case when coalesce(o.necessite_foncier_client,false) then 'avec_terre' else 'sans_terre' end
      else c.type_client
    end,
    updated_at=now()
from public.offres o
where o.id=c.offre_id;

commit;

-- MIGRATION 20260928213710 | add_pdg_role_and_fix_staff_access

insert into public.app_roles (code, nom, court, description, niveau, niveau_label, actif)
select 'pdg','PDG','PDG','Accès total à la plateforme au titre de la Direction Générale',1,'Direction Générale',true
where not exists (select 1 from public.app_roles where code='pdg');

create or replace function private.is_admin(_user_id uuid)
returns boolean
language sql stable security definer set search_path=''
as $$
  select exists (
    select 1 from public.user_roles
    where user_id = _user_id
      and role in ('super_admin','pdg','responsable_operations')
  )
$$;

create or replace function private.is_rh(_user_id uuid)
returns boolean
language sql stable security definer set search_path=''
as $$
  select exists (
    select 1 from public.user_roles
    where user_id = _user_id
      and role in ('super_admin','pdg','responsable_operations')
  )
$$;

create or replace function private.is_staff(_user_id uuid)
returns boolean
language sql stable security definer set search_path=''
as $$
  select exists(
    select 1 from public.user_roles
    where user_id=_user_id and role in (
      'super_admin','pdg','responsable_operations','comptable','commercial','service_client',
      'responsable_commercial','assistant_administratif','chef_equipe_commercial',
      'chef_equipe_technique','technicien','chef_equipe_service_client','associe_actionnaire'
    )
  )
$$;

drop policy if exists cartes_write_admin on public.cartes_personnel;
create policy cartes_write_admin on public.cartes_personnel
for all to authenticated
using (private.is_admin((select auth.uid())))
with check (private.is_admin((select auth.uid())));

delete from public.role_permissions where role_code='pdg';
insert into public.role_permissions (role_code, permission_code)
select 'pdg', rp.permission_code
from public.role_permissions rp
where rp.role_code='super_admin'
on conflict do nothing;


-- MIGRATION 20260929030819 | client_portal_messaging_hardening

create index if not exists idx_portail_messages_client_created_at
  on public.portail_messages (client_id, created_at desc);

create index if not exists idx_portail_messages_plantation_created_at
  on public.portail_messages (plantation_id, created_at desc);

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'portail_messages_message_length_check'
      and conrelid = 'public.portail_messages'::regclass
  ) then
    alter table public.portail_messages
      add constraint portail_messages_message_length_check
      check (char_length(btrim(message)) between 1 and 4000);
  end if;

  if not exists (
    select 1 from pg_constraint
    where conname = 'portail_messages_auteur_type_check'
      and conrelid = 'public.portail_messages'::regclass
  ) then
    alter table public.portail_messages
      add constraint portail_messages_auteur_type_check
      check (auteur_type in ('client','staff','technicien','commercial','system'));
  end if;
end $$;

alter table public.portail_messages enable row level security;


-- MIGRATION 20260929031020 | fix_payment_provider_amount_and_message_indexes
-- Correct provider amount vs client debit amount.
-- KKiaPay may receive a lower widget amount when AgriCapital absorbs Mobile Money fees.
-- Accounting must credit the client for the announced/client-debit amount while
-- validating the provider amount against the amount actually sent to KKiaPay.

create or replace function public.finalize_portal_payment(
  _paiement_id uuid,
  _transaction_id text default null,
  _provider_amount numeric default null,
  _metadata jsonb default '{}'::jsonb,
  _validated_at timestamptz default now()
)
returns jsonb
language plpgsql
security definer
set search_path=public
as $$
declare
  v_payment public.paiements%rowtype;
  v_plantation public.plantations%rowtype;
  v_client public.clients%rowtype;
  v_expected_provider_amount numeric;
  v_client_debit_amount numeric;
  v_was_valid boolean;
  v_days integer:=0;
  v_new_days integer;
begin
  select * into v_payment from public.paiements where id=_paiement_id for update;
  if not found then raise exception 'Paiement introuvable'; end if;

  select * into v_client from public.clients where id=v_payment.client_id for update;
  if not found then raise exception 'Client du paiement introuvable'; end if;

  v_expected_provider_amount := coalesce(
    (_metadata->>'kkiapay_widget_amount')::numeric,
    (v_payment.metadata->>'kkiapay_widget_amount')::numeric,
    v_payment.montant
  );

  if _provider_amount is not null and abs(_provider_amount-v_expected_provider_amount)>1 then
    raise exception 'Montant fournisseur incohérent avec le montant KKiaPay attendu';
  end if;

  if _transaction_id is not null and exists(
    select 1 from public.paiements
    where kkiapay_transaction_id=_transaction_id and id<>v_payment.id
  ) then
    raise exception 'Transaction déjà rattachée à un autre paiement';
  end if;

  v_was_valid:=v_payment.statut='valide';

  v_client_debit_amount := greatest(0, coalesce(
    (_metadata->>'client_debit_amount')::numeric,
    (v_payment.metadata->>'client_debit_amount')::numeric,
    v_payment.montant_paye,
    v_payment.montant,
    0
  ));

  if not v_was_valid then
    update public.paiements
    set statut='valide',
        montant_paye=v_client_debit_amount,
        date_paiement=coalesce(date_paiement,_validated_at),
        date_validation=coalesce(date_validation,_validated_at),
        kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),
        metadata=coalesce(metadata,'{}'::jsonb)
          || coalesce(_metadata,'{}'::jsonb)
          || jsonb_build_object('provider_amount',_provider_amount,'validated_at',_validated_at),
        updated_at=now()
    where id=v_payment.id;
  else
    update public.paiements
    set kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),
        metadata=coalesce(metadata,'{}'::jsonb)
          || coalesce(_metadata,'{}'::jsonb)
          || jsonb_build_object('provider_amount',_provider_amount,'validated_at',_validated_at),
        updated_at=now()
    where id=v_payment.id;
  end if;

  if coalesce(v_payment.est_depot_initial,false) and v_payment.plantation_id is not null then
    select * into v_plantation
    from public.plantations
    where id=v_payment.plantation_id and client_id=v_payment.client_id
    for update;
    if not found then raise exception 'Plantation du paiement introuvable'; end if;

    update public.plantations
    set superficie_activee=superficie_ha,
        montant_pi_paye=greatest(coalesce(montant_pi_paye,0),v_client_debit_amount),
        date_activation=coalesce(date_activation,_validated_at::date),
        statut='active',
        statut_global='actif',
        updated_at=now()
    where id=v_plantation.id;

    update public.clients
    set compte_actif=true,
        statut=case when coalesce(statut,'') in ('','en_attente_pi','en_attente') then 'actif' else statut end,
        statut_global='actif',
        pi_paye_at=coalesce(pi_paye_at,_validated_at),
        updated_at=now()
    where id=v_payment.client_id;

  elsif not v_was_valid and v_payment.plantation_id is not null and v_client_debit_amount>0 then
    v_days:=public.portal_days_for_amount(v_payment.client_id,v_payment.plantation_id,v_client_debit_amount);
    v_new_days:=least(
      coalesce(v_client.jours_contrat_total,2147483647),
      coalesce(v_client.jours_payes,0)+v_days
    );

    update public.clients
    set jours_payes=v_new_days,
        taux_journalier_ha=public.portal_client_daily_rate(v_payment.client_id,_validated_at::date),
        prochaine_echeance=case when contrat_debut_at is not null
          then (contrat_debut_at+v_new_days)::date else prochaine_echeance end,
        jours_retard=case when contrat_debut_at is not null
          then greatest(0,current_date-(contrat_debut_at+v_new_days)::date)
          else jours_retard end,
        updated_at=now()
    where id=v_payment.client_id;
  end if;

  if not v_was_valid then
    insert into public.historique_activites(
      table_name,record_id,action,details,nouvelles_valeurs
    ) values(
      'paiements',
      v_payment.id::text,
      case when coalesce(v_payment.est_depot_initial,false)
        then 'PORTAL_PI_VALIDATED'
        else 'PORTAL_MONTHLY_PAYMENT_VALIDATED' end,
      case when coalesce(v_payment.est_depot_initial,false)
        then 'Paiement initial (PI) validé et activation propagée au compte et à la plantation'
        else 'Paiement validé et jours couverts crédités automatiquement' end,
      jsonb_build_object(
        'reference',v_payment.reference,
        'transaction_id',_transaction_id,
        'montant_client',v_client_debit_amount,
        'montant_fournisseur',_provider_amount,
        'jours_credites',v_days,
        'jours_payes_apres',case when coalesce(v_payment.est_depot_initial,false)
          then v_client.jours_payes else v_new_days end,
        'validated_at',_validated_at,
        'client_id',v_payment.client_id,
        'plantation_id',v_payment.plantation_id
      )
    );
  end if;

  return jsonb_build_object(
    'success',true,
    'already_validated',v_was_valid,
    'paiement_id',v_payment.id,
    'client_id',v_payment.client_id,
    'plantation_id',v_payment.plantation_id,
    'montant_paye',v_client_debit_amount,
    'montant_fournisseur',_provider_amount,
    'jours_credites',v_days,
    'jours_payes',case when coalesce(v_payment.est_depot_initial,false)
      then v_client.jours_payes else coalesce(v_new_days,v_client.jours_payes) end,
    'activated',coalesce(v_payment.est_depot_initial,false)
  );
end;
$$;

revoke execute on function public.finalize_portal_payment(uuid,text,numeric,jsonb,timestamptz) from public,anon,authenticated;
grant execute on function public.finalize_portal_payment(uuid,text,numeric,jsonb,timestamptz) to service_role;

create index if not exists idx_portail_messages_client_created
  on public.portail_messages(client_id, created_at);
create index if not exists idx_portail_messages_client_unread
  on public.portail_messages(client_id, lu, created_at);


-- MIGRATION 20260929031025 | fix_portal_payment_provider_amount_and_client_credit
create or replace function public.finalize_portal_payment(
  _paiement_id uuid,
  _transaction_id text default null,
  _provider_amount numeric default null,
  _metadata jsonb default '{}'::jsonb,
  _validated_at timestamptz default now()
) returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_payment public.paiements%rowtype;
  v_plantation public.plantations%rowtype;
  v_client public.clients%rowtype;
  v_paid numeric;
  v_was_valid boolean;
  v_days integer := 0;
  v_new_days integer;
  v_activation_date date := _validated_at::date;
  v_expected_provider_amount numeric;
begin
  select * into v_payment from public.paiements where id=_paiement_id for update;
  if not found then raise exception 'Paiement introuvable'; end if;

  select * into v_client from public.clients where id=v_payment.client_id for update;
  if not found then raise exception 'Client du paiement introuvable'; end if;

  /*
   * montant = montant annoncé/débité au client.
   * kkiapay_widget_amount = montant réellement envoyé à KKiaPay lorsque
   * AgriCapital absorbe les frais Mobile Money.
   */
  v_expected_provider_amount := coalesce(
    nullif(v_payment.metadata->>'kkiapay_widget_amount','')::numeric,
    v_payment.montant
  );

  if _provider_amount is not null and abs(_provider_amount-coalesce(v_expected_provider_amount,0))>1 then
    raise exception 'Montant fournisseur incohérent';
  end if;

  if _transaction_id is not null and exists(
    select 1 from public.paiements
    where kkiapay_transaction_id=_transaction_id and id<>v_payment.id
  ) then
    raise exception 'Transaction déjà rattachée à un autre paiement';
  end if;

  v_was_valid := v_payment.statut='valide';

  -- La comptabilité client crédite toujours le montant contractuel annoncé.
  -- Les frais absorbés sont conservés dans metadata et ne réduisent pas les jours couverts.
  v_paid := case
    when coalesce(v_payment.est_depot_initial,false) and coalesce(v_payment.montant,0)=0 then 0
    else coalesce(v_payment.montant_paye,v_payment.montant,0)
  end;

  if not v_was_valid then
    update public.paiements
      set statut='valide',
          montant_paye=v_paid,
          date_paiement=coalesce(date_paiement,_validated_at),
          date_validation=coalesce(date_validation,_validated_at),
          kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),
          metadata=coalesce(metadata,'{}'::jsonb)||coalesce(_metadata,'{}'::jsonb)
            || jsonb_build_object('provider_amount',_provider_amount,'client_amount',v_payment.montant),
          updated_at=now()
      where id=v_payment.id;
  else
    update public.paiements
      set kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),
          metadata=coalesce(metadata,'{}'::jsonb)||coalesce(_metadata,'{}'::jsonb)
            || jsonb_build_object('provider_amount',_provider_amount,'client_amount',v_payment.montant),
          updated_at=now()
      where id=v_payment.id;
  end if;

  if coalesce(v_payment.est_depot_initial,false) and v_payment.plantation_id is not null then
    select * into v_plantation
      from public.plantations
      where id=v_payment.plantation_id and client_id=v_payment.client_id
      for update;
    if not found then raise exception 'Plantation du paiement introuvable'; end if;

    update public.plantations
       set superficie_activee=superficie_ha,
           montant_pi_paye=greatest(coalesce(montant_pi_paye,0),v_paid),
           date_activation=coalesce(date_activation,v_activation_date),
           statut='actif',
           statut_global='actif',
           updated_at=now()
     where id=v_plantation.id;

    if v_plantation.parcelle_id is not null then
      update public.parcelles
         set plantation_partagee_activee=true,
             plantation_date_activation=coalesce(plantation_date_activation,v_activation_date),
             statut=case when coalesce(statut,'') in ('','en_attente','reservee','bloquee') then 'active' else statut end,
             updated_at=now()
       where id=v_plantation.parcelle_id;
    end if;

    update public.clients
       set compte_actif=true,
           statut=case when coalesce(statut,'') in ('','en_attente_pi','en_attente') then 'actif' else statut end,
           statut_global='actif',
           paiement_initial_paye_at=coalesce(paiement_initial_paye_at,_validated_at),
           pi_paye_at=coalesce(pi_paye_at,_validated_at),
           updated_at=now()
     where id=v_payment.client_id;

    begin
      perform public.ensure_client_repayment_schedule(v_payment.client_id);
    exception when undefined_function then null;
    end;

  elsif not v_was_valid and v_payment.plantation_id is not null and v_paid>0 then
    v_days := public.portal_days_for_amount(v_payment.client_id,v_payment.plantation_id,v_paid);
    v_new_days := least(
      coalesce(v_client.jours_contrat_total,2147483647),
      coalesce(v_client.jours_payes,0)+v_days
    );

    update public.clients
       set jours_payes=v_new_days,
           taux_journalier_ha=public.portal_client_daily_rate(v_payment.client_id,_validated_at::date),
           prochaine_echeance=case when contrat_debut_at is not null then (contrat_debut_at+v_new_days)::date else prochaine_echeance end,
           jours_retard=case when contrat_debut_at is not null then greatest(0,current_date-(contrat_debut_at+v_new_days)::date) else jours_retard end,
           updated_at=now()
     where id=v_payment.client_id;
  end if;

  if not v_was_valid then
    insert into public.historique_activites(table_name,record_id,action,details,nouvelles_valeurs)
    values(
      'paiements',
      v_payment.id::text,
      case when coalesce(v_payment.est_depot_initial,false) then 'PORTAL_PI_VALIDATED' else 'PORTAL_MONTHLY_PAYMENT_VALIDATED' end,
      case when coalesce(v_payment.est_depot_initial,false)
        then 'PI validé : plantation débloquée automatiquement et activation foncière propagée si une parcelle est liée.'
        else 'Paiement validé et jours couverts crédités automatiquement' end,
      jsonb_build_object(
        'reference',v_payment.reference,
        'transaction_id',_transaction_id,
        'montant_paye',v_paid,
        'provider_amount',_provider_amount,
        'client_amount',v_payment.montant,
        'jours_credites',v_days,
        'jours_payes_apres',case when coalesce(v_payment.est_depot_initial,false) then v_client.jours_payes else v_new_days end,
        'validated_at',_validated_at,
        'client_id',v_payment.client_id,
        'plantation_id',v_payment.plantation_id,
        'parcelle_id',case when coalesce(v_payment.est_depot_initial,false) then v_plantation.parcelle_id else null end
      )
    );
  end if;

  return jsonb_build_object(
    'success',true,
    'already_validated',v_was_valid,
    'paiement_id',v_payment.id,
    'client_id',v_payment.client_id,
    'plantation_id',v_payment.plantation_id,
    'parcelle_id',case when coalesce(v_payment.est_depot_initial,false) then v_plantation.parcelle_id else null end,
    'montant_paye',v_paid,
    'provider_amount',_provider_amount,
    'jours_credites',v_days,
    'jours_payes',case when coalesce(v_payment.est_depot_initial,false) then v_client.jours_payes else coalesce(v_new_days,v_client.jours_payes) end,
    'activated',coalesce(v_payment.est_depot_initial,false),
    'plantation_activee',coalesce(v_payment.est_depot_initial,false),
    'foncier_active',case when coalesce(v_payment.est_depot_initial,false) then v_plantation.parcelle_id is not null else false end
  );
end;
$function$;

-- MIGRATION 20260929031127 | cleanup_portal_message_index_and_access_code_rls
drop index if exists public.idx_portail_messages_client_created_at;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname='public'
      and tablename='client_portal_access_codes'
      and policyname='deny_client_portal_access_codes_api'
  ) then
    create policy deny_client_portal_access_codes_api
      on public.client_portal_access_codes
      for all
      to anon, authenticated
      using (false)
      with check (false);
  end if;
end $$;

-- MIGRATION 20260929031144 | remove_duplicate_portal_messages_client_index
drop index if exists public.idx_portail_messages_client;

-- MIGRATION 20260929033501 | 20260929040000_final_trigger_notification_push_hardening

-- Final notification / trigger hardening.
drop trigger if exists trigger_validate_plantation on public.plantations;
drop trigger if exists validate_plantation_trigger on public.plantations;
drop trigger if exists trg_plantations_update_client_stats on public.plantations;
drop trigger if exists trigger_update_client_stats on public.plantations;
drop trigger if exists trg_set_generated_ids_plantations on public.plantations;

drop trigger if exists trg_check_docs_create_depot on public.documents_acquisition;
drop trigger if exists trigger_calculate_parcelle_surfaces on public.parcelles;
drop trigger if exists trigger_update_proprietaire_stats on public.parcelles;
drop trigger if exists trg_set_generated_ids_parcelles on public.parcelles;
drop trigger if exists trg_set_generated_ids_proprietaires on public.proprietaires_terres;

create table if not exists public.push_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users(id) on delete cascade,
  client_id uuid references public.clients(id) on delete cascade,
  endpoint text not null unique,
  p256dh text not null,
  auth text not null,
  content_encoding text not null default 'aes128gcm',
  user_agent text,
  active boolean not null default true,
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint push_subscriptions_owner_check check (user_id is not null or client_id is not null)
);

alter table public.push_subscriptions enable row level security;

drop policy if exists push_subscriptions_api_deny on public.push_subscriptions;
create policy push_subscriptions_api_deny
  on public.push_subscriptions
  for all to anon, authenticated
  using (false) with check (false);

create index if not exists idx_push_subscriptions_user_active
  on public.push_subscriptions(user_id, active)
  where user_id is not null and active = true;

create index if not exists idx_push_subscriptions_client_active
  on public.push_subscriptions(client_id, active)
  where client_id is not null and active = true;

create index if not exists idx_push_subscriptions_last_seen
  on public.push_subscriptions(last_seen_at desc);

create unique index if not exists uq_notifications_dedupe_key
  on public.notifications(dedupe_key)
  where dedupe_key is not null;

alter table public.notification_event_outbox
  add column if not exists derniere_erreur text;

create or replace function public.trg_notification_push_event()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.notification_event_outbox(event_code, context)
  values (
    'notification_push',
    jsonb_build_object(
      'notification_id', new.id,
      'user_id', new.user_id,
      'dedupe_key', coalesce(new.dedupe_key, new.id::text)
    )
  );
  return new;
exception when others then
  raise warning 'notification push outbox failed: %', sqlerrm;
  return new;
end;
$$;

drop trigger if exists trg_notifications_push_event on public.notifications;
create trigger trg_notifications_push_event
after insert on public.notifications
for each row execute function public.trg_notification_push_event();

create or replace function public.trg_portail_notification_push_event()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.notification_event_outbox(event_code, context)
  values (
    'portail_notification_push',
    jsonb_build_object(
      'portal_notification_id', new.id,
      'client_id', new.client_id,
      'message_id', new.message_id,
      'dedupe_key', new.dedupe_key
    )
  );
  return new;
exception when others then
  raise warning 'portal push outbox failed: %', sqlerrm;
  return new;
end;
$$;

drop trigger if exists trg_portail_notifications_push_event on public.portail_notifications;
create trigger trg_portail_notifications_push_event
after insert on public.portail_notifications
for each row execute function public.trg_portail_notification_push_event();

-- Clean up duplicate legacy client-stat / validation triggers only.
-- Keep the more specific trigger definitions that are already canonical.


-- MIGRATION 20260929231044 | cleanup_verified_duplicate_indexes
drop index if exists public.idx_client_cotit_client;
drop index if exists public.idx_clients_portal_phone;
drop index if exists public.idx_clients_type_client;
drop index if exists public.idx_fk_rapports_visites_techniques_9abdeebb14cf2be4d24c816a9700;
drop index if exists public.idx_rvt_plantation_date;
drop index if exists public.villages_sp_idx;

-- MIGRATION 20260930000445 | remove_global_contract_duration_parameter
delete from public.configurations_systeme where cle='acquisition_duree_contrat_mois';

-- MIGRATION 20260930200335 | client_payment_exceptions_uppercase_v3

alter table public.clients
  add column if not exists paiement_personnalise jsonb not null default '{}'::jsonb,
  add column if not exists profession text,
  add column if not exists nom_pere text,
  add column if not exists nom_mere text,
  add column if not exists contact_urgence_nom text,
  add column if not exists contact_urgence_telephone text,
  add column if not exists lieu_delivrance_piece text,
  add column if not exists piece_validite_at date;

create or replace function public.normalize_person_names()
returns trigger language plpgsql as $$
begin
  if tg_table_name = 'clients' then
    new.nom_famille := upper(trim(coalesce(nullif(new.nom_famille,''), new.nom,'')));
    new.nom := new.nom_famille;
    new.prenoms := upper(trim(coalesce(new.prenoms,'')));
    new.nom_complet := upper(trim(concat_ws(' ', nullif(new.nom_famille,''), nullif(new.prenoms,''))));
    new.profession := nullif(upper(trim(coalesce(new.profession,''))), '');
    new.nom_pere := nullif(upper(trim(coalesce(new.nom_pere,''))), '');
    new.nom_mere := nullif(upper(trim(coalesce(new.nom_mere,''))), '');
    new.contact_urgence_nom := nullif(upper(trim(coalesce(new.contact_urgence_nom,''))), '');
  elsif tg_table_name = 'leads' then
    new.nom := upper(trim(coalesce(new.nom,'')));
    new.prenoms := upper(trim(coalesce(new.prenoms,'')));
  elsif tg_table_name = 'client_cotitulaires_mandataires' then
    new.nom := upper(trim(coalesce(new.nom,'')));
    new.prenoms := upper(trim(coalesce(new.prenoms,'')));
  elsif tg_table_name = 'cotitulaires_mandataires' then
    new.nom := upper(trim(coalesce(new.nom,'')));
    new.prenoms := upper(trim(coalesce(new.prenoms,'')));
  elsif tg_table_name = 'proprietaires_terres' then
    new.nom := upper(trim(coalesce(new.nom,'')));
    new.prenoms := upper(trim(coalesce(new.prenoms,'')));
    new.nom_complet := upper(trim(coalesce(nullif(new.nom_complet,''), concat_ws(' ', nullif(new.nom,''), nullif(new.prenoms,'')))));
    new.nom_pere := nullif(upper(trim(coalesce(new.nom_pere,''))), '');
    new.nom_mere := nullif(upper(trim(coalesce(new.nom_mere,''))), '');
    new.denomination_sociale := nullif(upper(trim(coalesce(new.denomination_sociale,''))), '');
    new.nom_representant := nullif(upper(trim(coalesce(new.nom_representant,''))), '');
  elsif tg_table_name = 'profiles' then
    new.nom_complet := upper(trim(coalesce(new.nom_complet,'')));
    new.contact_urgence_nom := nullif(upper(trim(coalesce(new.contact_urgence_nom,''))), '');
    new.contact_urgence_prenom := nullif(upper(trim(coalesce(new.contact_urgence_prenom,''))), '');
  end if;
  return new;
end;
$$;

drop trigger if exists trg_clients_normalize_person_names on public.clients;
create trigger trg_clients_normalize_person_names before insert or update of nom_famille,nom,prenoms,nom_complet,profession,nom_pere,nom_mere,contact_urgence_nom on public.clients for each row execute function public.normalize_person_names();
drop trigger if exists trg_leads_normalize_person_names on public.leads;
create trigger trg_leads_normalize_person_names before insert or update of nom,prenoms on public.leads for each row execute function public.normalize_person_names();
drop trigger if exists trg_client_cotitulaires_normalize_person_names on public.client_cotitulaires_mandataires;
create trigger trg_client_cotitulaires_normalize_person_names before insert or update of nom,prenoms on public.client_cotitulaires_mandataires for each row execute function public.normalize_person_names();
drop trigger if exists trg_cotitulaires_normalize_person_names on public.cotitulaires_mandataires;
create trigger trg_cotitulaires_normalize_person_names before insert or update of nom,prenoms on public.cotitulaires_mandataires for each row execute function public.normalize_person_names();
drop trigger if exists trg_proprietaires_normalize_person_names on public.proprietaires_terres;
create trigger trg_proprietaires_normalize_person_names before insert or update of nom,prenoms,nom_complet,nom_pere,nom_mere,denomination_sociale,nom_representant on public.proprietaires_terres for each row execute function public.normalize_person_names();
drop trigger if exists trg_profiles_normalize_person_names on public.profiles;
create trigger trg_profiles_normalize_person_names before insert or update of nom_complet,contact_urgence_nom,contact_urgence_prenom on public.profiles for each row execute function public.normalize_person_names();

create or replace function public.ensure_client_repayment_schedule(_client_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $$
declare c record; e record; idx int:=0; start_date date; custom jsonb; monthly jsonb; custom_enabled boolean:=false; monthly_amount numeric:=0; monthly_count integer:=0; defer_months integer:=0;
begin
  select * into c from public.clients where id=_client_id;
  if c is null or c.offre_id is null or coalesce(c.mode_paiement,'echeancier')='comptant' then return; end if;
  custom:=coalesce(c.paiement_personnalise,'{}'::jsonb);
  monthly:=coalesce(custom->'mensualite','{}'::jsonb);
  custom_enabled:=coalesce((monthly->>'active')::boolean,false);
  monthly_amount:=coalesce((monthly->>'montant')::numeric,0);
  monthly_count:=greatest(0,coalesce((monthly->>'nombre')::integer,0));
  defer_months:=greatest(0,coalesce((monthly->>'decalage_mois')::integer,0));
  if custom ? 'mensualite' then
    if not custom_enabled or monthly_amount<=0 or monthly_count<=0 then return; end if;
    if exists(select 1 from public.paiements where client_id=_client_id and type_paiement='REDEVANCE') then return; end if;
    start_date:=coalesce(c.contrat_debut_at::date,current_date);
    for idx in 1..monthly_count loop
      insert into public.paiements(client_id,type_paiement,statut,montant,montant_theorique,numero_echeance,date_echeance,annee,phase,est_depot_initial,est_paiement_initial,metadata)
      values(_client_id,'REDEVANCE','en_attente',monthly_amount,monthly_amount,idx,(start_date+((defer_months+idx)||' months')::interval)::date,greatest(1,ceil(idx/12.0)::int),'personnalise',false,false,jsonb_build_object('echeancier_personnalise',true,'montant',monthly_amount,'numero',idx,'total',monthly_count,'decalage_mois',defer_months));
    end loop;
    return;
  end if;
  if exists(select 1 from public.paiements where client_id=_client_id and type_paiement='REDEVANCE') then return; end if;
  start_date:=coalesce(c.contrat_debut_at::date,current_date);
  for e in select * from public.offre_echeancier_effectif(c.offre_id) loop
    for idx2 in 1..e.mois loop
      idx:=idx+1;
      insert into public.paiements(client_id,type_paiement,statut,montant,montant_theorique,numero_echeance,date_echeance,annee,phase,est_depot_initial,est_paiement_initial)
      values(_client_id,'REDEVANCE','en_attente',e.mensualite_par_ha*coalesce(c.total_hectares,0),e.mensualite_par_ha*coalesce(c.total_hectares,0),idx,(start_date+(idx||' months')::interval)::date,e.annee,'annee_'||e.annee,false,false);
    end loop;
  end loop;
end;
$$;

create or replace function public.portal_client_daily_rate(_client_id uuid,_at_date date default current_date)
returns numeric language plpgsql stable security definer set search_path to 'public' as $$
declare v_client record; v_custom jsonb; v_monthly jsonb; v_start date; v_defer integer; v_amount numeric; v_active boolean; v_contract_day integer; v_cursor integer:=0; v_months integer; v_rate numeric:=0; v_tranche jsonb;
begin
  select c.*,o.tranches_paiement,o.contribution_mensuelle_par_ha into v_client from public.clients c left join public.offres o on o.id=c.offre_id where c.id=_client_id;
  if v_client is null then return 0; end if;
  v_custom:=coalesce(v_client.paiement_personnalise,'{}'::jsonb);
  if v_custom ? 'mensualite' then
    v_monthly:=coalesce(v_custom->'mensualite','{}'::jsonb);
    v_active:=coalesce((v_monthly->>'active')::boolean,false);
    v_amount:=coalesce((v_monthly->>'montant')::numeric,0);
    v_defer:=greatest(0,coalesce((v_monthly->>'decalage_mois')::integer,0));
    v_start:=(coalesce(v_client.contrat_debut_at,current_date)+(v_defer||' months')::interval)::date;
    if not v_active or v_amount<=0 or _at_date<v_start then return 0; end if;
    return greatest(v_amount/coalesce(nullif(v_client.total_hectares,0),1),0)/30;
  end if;
  if v_client.contrat_debut_at is null then return coalesce(v_client.taux_journalier_ha,0); end if;
  v_contract_day:=greatest(0,(_at_date-v_client.contrat_debut_at));
  if jsonb_typeof(v_client.tranches_paiement)='array' then
    for v_tranche in select value from jsonb_array_elements(v_client.tranches_paiement) loop
      v_months:=coalesce((v_tranche->>'mois')::integer,0);
      if coalesce(v_tranche->>'type','')='paiement_initial' then continue; end if;
      if v_months<=0 then continue; end if;
      if v_contract_day<v_cursor+v_months*30 then v_rate:=coalesce((v_tranche->>'mensualite_par_ha')::numeric,0)/30; exit; end if;
      v_cursor:=v_cursor+v_months*30;
    end loop;
  end if;
  if v_rate<=0 then v_rate:=coalesce(v_client.contribution_mensuelle_par_ha,0)/30; end if;
  return greatest(v_rate,0);
end;
$$;

create or replace function public.portal_quote_payment(_client_id uuid,_plantation_id uuid,_days integer)
returns jsonb language plpgsql security definer set search_path to '' as $$
declare v_client record; v_plantation record; v_offer record; v_custom jsonb; v_monthly jsonb; v_start date; v_defer integer; v_amount_monthly numeric; v_count integer; v_active boolean; v_remaining integer; v_offset integer; v_start_date date; v_end_date date; v_amount numeric;
begin
  if _days is null or _days<=0 then raise exception 'Le nombre de jours doit être supérieur à 0'; end if;
  select c.id,c.contrat_debut_at,c.jours_payes,c.jours_contrat_total,c.total_hectares,c.offre_id,c.paiement_personnalise into v_client from public.clients c where c.id=_client_id and c.compte_actif=true and c.statut_global='actif';
  if v_client is null then raise exception 'Client introuvable ou inactif'; end if;
  select p.id,p.client_id,p.superficie_activee,p.date_activation into v_plantation from public.plantations p where p.id=_plantation_id and p.client_id=_client_id and coalesce(p.superficie_activee,0)>0;
  if v_plantation is null then raise exception 'Plantation introuvable ou inactive'; end if;
  v_custom:=coalesce(v_client.paiement_personnalise,'{}'::jsonb);
  if v_custom ? 'mensualite' then
    v_monthly:=coalesce(v_custom->'mensualite','{}'::jsonb);
    v_active:=coalesce((v_monthly->>'active')::boolean,false);
    v_amount_monthly:=coalesce((v_monthly->>'montant')::numeric,0);
    v_count:=greatest(0,coalesce((v_monthly->>'nombre')::integer,0));
    v_defer:=greatest(0,coalesce((v_monthly->>'decalage_mois')::integer,0));
    v_start:=(coalesce(v_client.contrat_debut_at,current_date)+(v_defer||' months')::interval)::date;
    if not v_active or v_amount_monthly<=0 or v_count<=0 then return jsonb_build_object('montant',0,'jours',0,'periode_debut',v_start,'periode_fin',null,'segments','[]'::jsonb,'personnalise',true); end if;
    v_remaining:=least(_days,v_count*30);
    v_start_date:=v_start; v_end_date:=v_start_date+(v_remaining-1); v_amount:=(v_amount_monthly/30)*v_remaining*coalesce(v_plantation.superficie_activee,0);
    return jsonb_build_object('montant',round(v_amount,2),'jours',v_remaining,'periode_debut',v_start_date,'periode_fin',v_end_date,'segments','[]'::jsonb,'personnalise',true);
  end if;
  select o.* into v_offer from public.offres o where o.id=v_client.offre_id;
  if v_offer is null then raise exception 'Offre du client introuvable'; end if;
  v_offset:=greatest(coalesce(v_client.jours_payes,0),0);
  v_remaining:=least(_days,greatest(coalesce(v_client.jours_contrat_total,coalesce(v_offer.duree_paiement_mois,0)*30)-v_offset,0));
  if v_remaining<=0 then return jsonb_build_object('montant',0,'jours',0,'periode_debut',(coalesce(v_client.contrat_debut_at,current_date)+v_offset),'periode_fin',null,'segments','[]'::jsonb); end if;
  v_start_date:=coalesce(v_client.contrat_debut_at,current_date)+v_offset;
  v_end_date:=v_start_date+(v_remaining-1);
  v_amount:=(coalesce(v_offer.contribution_mensuelle_par_ha,0)/30)*v_remaining*coalesce(v_plantation.superficie_activee,0);
  return jsonb_build_object('montant',round(v_amount,2),'jours',v_remaining,'periode_debut',v_start_date,'periode_fin',v_end_date,'segments','[]'::jsonb);
end;
$$;


-- MIGRATION 20260930200734 | fix_plantation_creation_and_personalized_pi_validation

create or replace function public.create_plantation_after_mise_en_terre()
returns trigger
language plpgsql
security definer
set search_path to 'public'
as $$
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
  if new.type_intervention<>'mise_en_terre' or new.statut<>'realisee' then return new; end if;
  if new.client_id is null or new.parcelle_id is null then raise exception 'La mise en terre doit être rattachée à un Client et à une parcelle'; end if;

  select * into v_client from public.clients where id=new.client_id;
  if v_client.id is null then raise exception 'Client du parcours technique introuvable'; end if;
  select * into v_parcelle from public.parcelles where id=new.parcelle_id for update;
  if v_parcelle.id is null then raise exception 'Parcelle introuvable pour la mise en terre'; end if;

  v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
  if v_client.type_client='beneficiaire_particulier' then
    select coalesce(ba.surface_attribuee_ha,0),coalesce(ba.role_attribution,'beneficiaire')
      into v_surface,v_role
    from public.beneficiaire_attributions ba
    where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.statut='active'
    order by ba.created_at limit 1;
  end if;
  if v_surface<=0 then raise exception 'La superficie du dossier Client doit être renseignée avant la mise en terre'; end if;

  v_active:=coalesce(v_client.compte_actif,false)
             or v_client.paiement_initial_paye_at is not null
             or v_client.pi_paye_at is not null;
  v_role:=coalesce(v_role,'beneficiaire');
  v_density:=coalesce(v_parcelle.plantation_densite_plants,140);
  v_date:=new.date_intervention::date;
  v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);
  v_actor:=coalesce(auth.uid(),v_client.created_by);

  select p.id into v_existing
  from public.plantations p
  where p.client_id=v_client.id and p.parcelle_id=v_parcelle.id
  order by p.created_at desc limit 1;

  if v_existing is null then
    insert into public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,
      superficie_ha,superficie_activee,nombre_plants,densite_plants,
      district_id,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,
      localisation_gps_lat,localisation_gps_lng,latitude,longitude,
      date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by
    ) values (
      v_client.id,v_parcelle.id,v_role,v_name,v_name,
      v_surface,case when v_active then v_surface else 0 end,(v_surface*v_density)::integer,v_density,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,
      v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,
      v_date,case when v_active then v_date else null end,
      case when v_active then 'actif' else 'en_attente_pi' end,
      case when v_active then 'actif' else 'en_attente_pi' end,
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      case when v_active then 'Créée automatiquement après validation technique de la mise en terre.'
           else 'Créée automatiquement après validation technique de la mise en terre ; activation après validation du paiement initial.' end,
      v_actor,v_actor
    ) returning id into v_existing;
  else
    update public.plantations
    set date_plantation=coalesce(date_plantation,v_date),
        date_activation=case when v_active then coalesce(date_activation,v_date) else null end,
        superficie_activee=case when v_active then superficie_ha else 0 end,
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
$$;

create or replace function public.finalize_portal_payment(_paiement_id uuid,_transaction_id text default null,_provider_amount numeric default null,_metadata jsonb default '{}'::jsonb,_validated_at timestamptz default now())
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  v_payment public.paiements%rowtype;
  v_plantation public.plantations%rowtype;
  v_client public.clients%rowtype;
  v_paid numeric;
  v_was_valid boolean;
  v_days integer:=0;
  v_new_days integer;
  v_activation_date date:=_validated_at::date;
  v_expected_provider_amount numeric;
  v_custom jsonb;
  v_pi jsonb;
  v_remaining numeric;
begin
  select * into v_payment from public.paiements where id=_paiement_id for update;
  if not found then raise exception 'Paiement introuvable'; end if;
  select * into v_client from public.clients where id=v_payment.client_id for update;
  if not found then raise exception 'Client du paiement introuvable'; end if;

  v_expected_provider_amount:=coalesce(nullif(v_payment.metadata->>'kkiapay_widget_amount','')::numeric,v_payment.montant);
  if _provider_amount is not null and abs(_provider_amount-coalesce(v_expected_provider_amount,0))>1 then raise exception 'Montant fournisseur incohérent'; end if;
  if _transaction_id is not null and exists(select 1 from public.paiements where kkiapay_transaction_id=_transaction_id and id<>v_payment.id) then raise exception 'Transaction déjà rattachée à un autre paiement'; end if;

  v_was_valid:=v_payment.statut='valide';
  v_paid:=case when coalesce(v_payment.est_depot_initial,false) and coalesce(v_payment.montant,0)=0 then 0 else coalesce(v_payment.montant_paye,v_payment.montant,0) end;

  if not v_was_valid then
    update public.paiements set statut='valide',montant_paye=v_paid,date_paiement=coalesce(date_paiement,_validated_at),
      date_validation=coalesce(date_validation,_validated_at),kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),
      metadata=coalesce(metadata,'{}'::jsonb)||coalesce(_metadata,'{}'::jsonb)||jsonb_build_object('provider_amount',_provider_amount,'client_amount',v_payment.montant),
      updated_at=now() where id=v_payment.id;
  else
    update public.paiements set kkiapay_transaction_id=coalesce(_transaction_id,kkiapay_transaction_id),
      metadata=coalesce(metadata,'{}'::jsonb)||coalesce(_metadata,'{}'::jsonb)||jsonb_build_object('provider_amount',_provider_amount,'client_amount',v_payment.montant),
      updated_at=now() where id=v_payment.id;
  end if;

  if coalesce(v_payment.est_depot_initial,false) and v_payment.plantation_id is not null then
    select * into v_plantation from public.plantations where id=v_payment.plantation_id and client_id=v_payment.client_id for update;
    if not found then raise exception 'Plantation du paiement introuvable'; end if;

    update public.plantations set superficie_activee=superficie_ha,montant_pi_paye=greatest(coalesce(montant_pi_paye,0),v_paid),
      date_activation=coalesce(date_activation,v_activation_date),statut='actif',statut_global='actif',updated_at=now()
      where id=v_plantation.id;

    if v_plantation.parcelle_id is not null then
      update public.parcelles set plantation_partagee_activee=true,plantation_date_activation=coalesce(plantation_date_activation,v_activation_date),
        statut=case when coalesce(statut,'') in ('','en_attente','reservee','bloquee') then 'active' else statut end,updated_at=now()
        where id=v_plantation.parcelle_id;
    end if;

    update public.clients set compte_actif=true,statut=case when coalesce(statut,'') in ('','en_attente_pi','en_attente') then 'actif' else statut end,
      statut_global='actif',paiement_initial_paye_at=coalesce(paiement_initial_paye_at,_validated_at),pi_paye_at=coalesce(pi_paye_at,_validated_at),updated_at=now()
      where id=v_payment.client_id;

    v_custom:=coalesce(v_client.paiement_personnalise,'{}'::jsonb);
    if coalesce((v_custom->'actif')::boolean,false) and v_custom ? 'paiement_initial' then
      v_pi:=coalesce(v_custom->'paiement_initial','{}'::jsonb);
      v_remaining:=greatest(0,coalesce((v_pi->>'solde')::numeric,0)-v_paid);
      update public.clients
      set paiement_personnalise=jsonb_set(
        paiement_personnalise,
        '{paiement_initial}',
        coalesce(v_pi,'{}'::jsonb)||jsonb_build_object('solde',v_remaining,'dernier_versement',v_paid,'dernier_versement_at',_validated_at),
        true
      )
      where id=v_payment.client_id;
    end if;

    begin perform public.ensure_client_repayment_schedule(v_payment.client_id); exception when undefined_function then null; end;
  elsif not v_was_valid and v_payment.plantation_id is not null and v_paid>0 then
    v_days:=public.portal_days_for_amount(v_payment.client_id,v_payment.plantation_id,v_paid);
    v_new_days:=least(coalesce(v_client.jours_contrat_total,2147483647),coalesce(v_client.jours_payes,0)+v_days);
    update public.clients set jours_payes=v_new_days,taux_journalier_ha=public.portal_client_daily_rate(v_payment.client_id,_validated_at::date),
      prochaine_echeance=case when contrat_debut_at is not null then (contrat_debut_at+v_new_days)::date else prochaine_echeance end,
      jours_retard=case when contrat_debut_at is not null then greatest(0,current_date-(contrat_debut_at+v_new_days)::date) else jours_retard end,updated_at=now()
      where id=v_payment.client_id;
  end if;

  if not v_was_valid then
    insert into public.historique_activites(table_name,record_id,action,details,nouvelles_valeurs)
    values('paiements',v_payment.id::text,case when coalesce(v_payment.est_depot_initial,false) then 'PORTAL_PI_VALIDATED' else 'PORTAL_MONTHLY_PAYMENT_VALIDATED' end,
      case when coalesce(v_payment.est_depot_initial,false) then 'PI validé : plantation débloquée automatiquement et activation foncière propagée si une parcelle est liée.' else 'Paiement validé et jours couverts crédités automatiquement' end,
      jsonb_build_object('reference',v_payment.reference,'transaction_id',_transaction_id,'montant_paye',v_paid,'provider_amount',_provider_amount,'client_amount',v_payment.montant,'jours_credites',v_days,'jours_payes_apres',case when coalesce(v_payment.est_depot_initial,false) then v_client.jours_payes else v_new_days end,'validated_at',_validated_at,'client_id',v_payment.client_id,'plantation_id',v_payment.plantation_id,'parcelle_id',case when coalesce(v_payment.est_depot_initial,false) then v_plantation.parcelle_id else null end)
    );
  end if;

  return jsonb_build_object('success',true,'already_validated',v_was_valid,'paiement_id',v_payment.id,'client_id',v_payment.client_id,'plantation_id',v_payment.plantation_id,'parcelle_id',case when coalesce(v_payment.est_depot_initial,false) then v_plantation.parcelle_id else null end,'montant_paye',v_paid,'provider_amount',_provider_amount,'jours_credites',v_days,'jours_payes',case when coalesce(v_payment.est_depot_initial,false) then v_client.jours_payes else coalesce(v_new_days,v_client.jours_payes) end,'activated',coalesce(v_payment.est_depot_initial,false),'plantation_activee',coalesce(v_payment.est_depot_initial,false),'foncier_active',case when coalesce(v_payment.est_depot_initial,false) then v_plantation.parcelle_id is not null else false end);
end;
$function$;


-- MIGRATION 20260930200752 | fix_particular_plantation_surface_fallback

create or replace function public.create_plantation_after_mise_en_terre()
returns trigger language plpgsql security definer set search_path to 'public' as $function$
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
  if new.type_intervention<>'mise_en_terre' or new.statut<>'realisee' then return new; end if;
  if new.client_id is null or new.parcelle_id is null then raise exception 'La mise en terre doit être rattachée à un Client et à une parcelle'; end if;
  select * into v_client from public.clients where id=new.client_id;
  if v_client.id is null then raise exception 'Client du parcours technique introuvable'; end if;
  select * into v_parcelle from public.parcelles where id=new.parcelle_id for update;
  if v_parcelle.id is null then raise exception 'Parcelle introuvable pour la mise en terre'; end if;

  v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
  v_role:='beneficiaire';
  if v_client.type_client='beneficiaire_particulier' then
    select coalesce(max(ba.surface_attribuee_ha),v_surface),coalesce(max(ba.role_attribution),'beneficiaire')
      into v_surface,v_role
    from public.beneficiaire_attributions ba
    where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.statut='active';
  end if;
  if v_surface<=0 then raise exception 'La superficie du dossier Client doit être renseignée avant la mise en terre'; end if;

  v_active:=coalesce(v_client.compte_actif,false) or v_client.paiement_initial_paye_at is not null or v_client.pi_paye_at is not null;
  v_density:=coalesce(v_parcelle.plantation_densite_plants,140);
  v_date:=new.date_intervention::date;
  v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);
  v_actor:=coalesce(auth.uid(),v_client.created_by);

  select p.id into v_existing from public.plantations p where p.client_id=v_client.id and p.parcelle_id=v_parcelle.id order by p.created_at desc limit 1;

  if v_existing is null then
    insert into public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,nombre_plants,densite_plants,
      district_id,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,localisation_gps_lat,localisation_gps_lng,
      latitude,longitude,date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by
    ) values (
      v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,case when v_active then v_surface else 0 end,(v_surface*v_density)::integer,v_density,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,v_date,
      case when v_active then v_date else null end,case when v_active then 'actif' else 'en_attente_pi' end,case when v_active then 'actif' else 'en_attente_pi' end,
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      case when v_active then 'Créée automatiquement après validation technique de la mise en terre.' else 'Créée automatiquement après validation technique de la mise en terre ; activation après validation du paiement initial.' end,
      v_actor,v_actor
    ) returning id into v_existing;
  else
    update public.plantations set date_plantation=coalesce(date_plantation,v_date),date_activation=case when v_active then coalesce(date_activation,v_date) else null end,
      superficie_activee=case when v_active then superficie_ha else 0 end,statut=case when v_active then 'actif' else 'en_attente_pi' end,
      statut_global=case when v_active then 'actif' else 'en_attente_pi' end,updated_at=now() where id=v_existing;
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


-- MIGRATION 20260930200820 | fix_stale_payment_commission_trigger

create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  p record;
  v_s record;
  v_com uuid;
  v_taux numeric:=0;
  v_montant numeric:=0;
  v_type text:='recouvrement';
  v_annee int:=1;
  v_mois int;
begin
  select * into p from public.paiements where id=p_paiement_id;
  if not found or coalesce(p.statut,'')<>'valide' then return; end if;

  select s.id,s.created_by,s.total_hectares,s.created_at into v_s
  from public.clients s where s.id=p.client_id;
  if not found or v_s.created_by is null then return; end if;

  if not exists (
    select 1 from public.user_roles ur
    where ur.user_id=v_s.created_by and lower(ur.role::text) like '%commercial%'
  ) then
    return;
  end if;

  v_com:=v_s.created_by;
  v_mois:=greatest(0,(extract(year from age(p.date_paiement,coalesce(v_s.created_at,now())))*12+extract(month from age(p.date_paiement,coalesce(v_s.created_at,now()))))::int);
  if v_mois<12 then v_annee:=1; elsif v_mois<24 then v_annee:=2; else v_annee:=3; end if;

  if lower(coalesce(p.type_paiement,'')) in ('depot_initial','pi') then
    v_type:='signature';
    select montant into v_montant from public.grille_remuneration
      where role_cible='commercial' and type_remuneration='commission_ha_signature' and actif limit 1;
    v_montant:=coalesce(v_montant,10000)*coalesce(v_s.total_hectares,1);
  elsif lower(coalesce(p.type_paiement,''))='cash' then
    v_type:='cash';
    select taux_pourcentage into v_taux from public.grille_remuneration
      where role_cible='commercial' and type_remuneration='commission_cash' and actif limit 1;
    v_montant:=p.montant*coalesce(v_taux,2)/100.0;
  else
    select taux_pourcentage into v_taux from public.grille_remuneration
      where role_cible='commercial' and type_remuneration='commission_recouvrement' and annee_application=v_annee and actif limit 1;
    v_montant:=p.montant*coalesce(v_taux,1)/100.0;
  end if;

  if v_montant>0 then
    insert into public.commissions(commercial_id,paiement_id,client_id,type_commission,montant,taux_applique,annee_contrat,statut)
    values(v_com,p.id,p.client_id,v_type,v_montant,coalesce(v_taux,0),v_annee,'calculee')
    on conflict do nothing;
  end if;
end
$function$;


-- MIGRATION 20260930200853 | align_personalized_schedule_start_after_three_months

create or replace function public.ensure_client_repayment_schedule(_client_id uuid)
returns void language plpgsql security definer set search_path to 'public' as $$
declare c record; e record; idx int:=0; start_date date; custom jsonb; monthly jsonb; custom_enabled boolean:=false; monthly_amount numeric:=0; monthly_count integer:=0; defer_months integer:=0;
begin
  select * into c from public.clients where id=_client_id;
  if c is null or c.offre_id is null or coalesce(c.mode_paiement,'echeancier')='comptant' then return; end if;
  custom:=coalesce(c.paiement_personnalise,'{}'::jsonb);
  monthly:=coalesce(custom->'mensualite','{}'::jsonb);
  custom_enabled:=coalesce((monthly->>'active')::boolean,false);
  monthly_amount:=coalesce((monthly->>'montant')::numeric,0);
  monthly_count:=greatest(0,coalesce((monthly->>'nombre')::integer,0));
  defer_months:=greatest(0,coalesce((monthly->>'decalage_mois')::integer,0));

  if custom ? 'mensualite' then
    if not custom_enabled or monthly_amount<=0 or monthly_count<=0 then return; end if;
    if exists(select 1 from public.paiements where client_id=_client_id and type_paiement='REDEVANCE') then return; end if;
    start_date:=coalesce(c.contrat_debut_at::date,current_date);
    for idx in 1..monthly_count loop
      insert into public.paiements(client_id,type_paiement,statut,montant,montant_theorique,numero_echeance,date_echeance,annee,phase,est_depot_initial,est_paiement_initial,metadata)
      values(_client_id,'REDEVANCE','en_attente',monthly_amount,monthly_amount,idx,
        (start_date+((defer_months+idx-1)||' months')::interval)::date,
        greatest(1,ceil(idx/12.0)::int),'personnalise',false,false,
        jsonb_build_object('echeancier_personnalise',true,'montant',monthly_amount,'numero',idx,'total',monthly_count,'decalage_mois',defer_months));
    end loop;
    return;
  end if;

  if exists(select 1 from public.paiements where client_id=_client_id and type_paiement='REDEVANCE') then return; end if;
  start_date:=coalesce(c.contrat_debut_at::date,current_date);
  for e in select * from public.offre_echeancier_effectif(c.offre_id) loop
    for idx2 in 1..e.mois loop
      idx:=idx+1;
      insert into public.paiements(client_id,type_paiement,statut,montant,montant_theorique,numero_echeance,date_echeance,annee,phase,est_depot_initial,est_paiement_initial)
      values(_client_id,'REDEVANCE','en_attente',e.mensualite_par_ha*coalesce(c.total_hectares,0),e.mensualite_par_ha*coalesce(c.total_hectares,0),idx,(start_date+(idx||' months')::interval)::date,e.annee,'annee_'||e.annee,false,false);
    end loop;
  end loop;
end;
$$;


-- MIGRATION 20260930220502 | 20260930221000_global_access_and_immutable_admins

create schema if not exists private;
create or replace function private.is_global_admin(_user_id uuid)
returns boolean language sql security definer stable set search_path=''
as $$ select exists(select 1 from public.user_roles where user_id=_user_id and role in ('super_admin','pdg')); $$;
revoke all on function private.is_global_admin(uuid) from public;
grant execute on function private.is_global_admin(uuid) to authenticated;
create or replace function private.is_immutable_admin_user(_user_id uuid)
returns boolean language sql security definer stable set search_path=''
as $$ select exists(select 1 from public.profiles where user_id=_user_id and lower(coalesce(email,'')) in ('innocentkoffi1@gmail.com','admin@agricapital.ci')); $$;
revoke all on function private.is_immutable_admin_user(uuid) from public;
grant execute on function private.is_immutable_admin_user(uuid) to authenticated;
drop policy if exists "global_admin_full_access" on public.clients;
create policy "global_admin_full_access" on public.clients for all to authenticated using ((select private.is_global_admin(auth.uid()))) with check ((select private.is_global_admin(auth.uid())));
drop policy if exists "global_admin_full_access" on public.plantations;
create policy "global_admin_full_access" on public.plantations for all to authenticated using ((select private.is_global_admin(auth.uid()))) with check ((select private.is_global_admin(auth.uid())));
drop policy if exists "global_admin_full_access" on public.paiements;
create policy "global_admin_full_access" on public.paiements for all to authenticated using ((select private.is_global_admin(auth.uid()))) with check ((select private.is_global_admin(auth.uid())));
drop policy if exists "global_admin_full_access" on public.beneficiaire_attributions;
create policy "global_admin_full_access" on public.beneficiaire_attributions for all to authenticated using ((select private.is_global_admin(auth.uid()))) with check ((select private.is_global_admin(auth.uid())));
drop policy if exists "global_admin_full_access" on public.interventions_techniques;
create policy "global_admin_full_access" on public.interventions_techniques for all to authenticated using ((select private.is_global_admin(auth.uid()))) with check ((select private.is_global_admin(auth.uid())));
insert into public.role_permissions(role_code,permission_code)
select r.role_code,p.permission_code from (values ('super_admin'),('pdg')) r(role_code)
cross join (values ('clients.view'),('clients.create'),('clients.update'),('clients.archive'),('paiements.view'),('paiements.create'),('paiements.validate'),('plantations.view'),('plantations.create'),('plantations.update'),('commissions.view'),('commissions.manage_payouts'),('portefeuilles.view'),('portefeuilles.manage_payouts'),('parametres.view'),('parametres.manage_users')) p(permission_code)
where not exists(select 1 from public.role_permissions x where x.role_code=r.role_code and x.permission_code=p.permission_code);


-- MIGRATION 20260930220621 | 20260930222500_create_pdg_wallet_for_calculated_commissions
insert into public.portefeuilles(user_id,solde_commissions,total_gagne,total_retire,dernier_versement_montant,total_verse) values('bd9579fd-1d07-4431-9cc4-b57dfeeab593',30000,30000,0,0,0);

-- MIGRATION 20260930220750 | 20260930223000_uppercase_person_names

create or replace function public.uppercase_person_names()
returns trigger language plpgsql set search_path='public' as $$
begin
  if tg_table_name='clients' then
    new.nom_famille=upper(nullif(trim(new.nom_famille),''));
    new.prenoms=upper(nullif(trim(new.prenoms),''));
    new.nom_complet=upper(nullif(trim(new.nom_complet),''));
    new.nom=upper(nullif(trim(new.nom),''));
    new.nom_pere=upper(nullif(trim(new.nom_pere),''));
    new.nom_mere=upper(nullif(trim(new.nom_mere),''));
    new.contact_urgence_nom=upper(nullif(trim(new.contact_urgence_nom),''));
  elsif tg_table_name='profiles' then
    new.nom_complet=upper(nullif(trim(new.nom_complet),''));
  elsif tg_table_name='proprietaires_terres' then
    new.nom=upper(nullif(trim(new.nom),''));
    new.prenoms=upper(nullif(trim(new.prenoms),''));
    new.nom_complet=upper(nullif(trim(new.nom_complet),''));
    new.nom_pere=upper(nullif(trim(new.nom_pere),''));
    new.nom_mere=upper(nullif(trim(new.nom_mere),''));
    new.nom_representant=upper(nullif(trim(new.nom_representant),''));
    new.co_titulaire_nom=upper(nullif(trim(new.co_titulaire_nom),''));
    new.temoin_proprietaire_nom=upper(nullif(trim(new.temoin_proprietaire_nom),''));
    new.representant_agricapital_nom=upper(nullif(trim(new.representant_agricapital_nom),''));
    new.leader_communautaire_nom=upper(nullif(trim(new.leader_communautaire_nom),''));
    new.voisin_1_nom=upper(nullif(trim(new.voisin_1_nom),''));
    new.voisin_2_nom=upper(nullif(trim(new.voisin_2_nom),''));
  else
    new.nom=upper(nullif(trim(new.nom),''));
    new.prenoms=upper(nullif(trim(new.prenoms),''));
  end if;
  return new;
end $$;
drop trigger if exists trg_uppercase_person_names_clients on public.clients;
create trigger trg_uppercase_person_names_clients before insert or update on public.clients for each row execute function public.uppercase_person_names();
drop trigger if exists trg_uppercase_person_names_profiles on public.profiles;
create trigger trg_uppercase_person_names_profiles before insert or update on public.profiles for each row execute function public.uppercase_person_names();
drop trigger if exists trg_uppercase_person_names_proprietaires on public.proprietaires_terres;
create trigger trg_uppercase_person_names_proprietaires before insert or update on public.proprietaires_terres for each row execute function public.uppercase_person_names();
drop trigger if exists trg_uppercase_person_names_cotitulaires on public.cotitulaires_mandataires;
create trigger trg_uppercase_person_names_cotitulaires before insert or update on public.cotitulaires_mandataires for each row execute function public.uppercase_person_names();
drop trigger if exists trg_uppercase_person_names_client_cotitulaires on public.client_cotitulaires_mandataires;
create trigger trg_uppercase_person_names_client_cotitulaires before insert or update on public.client_cotitulaires_mandataires for each row execute function public.uppercase_person_names();
drop trigger if exists trg_uppercase_person_names_leads on public.leads;
create trigger trg_uppercase_person_names_leads before insert or update on public.leads for each row execute function public.uppercase_person_names();
update public.clients set nom_famille=upper(nom_famille),prenoms=upper(prenoms),nom_complet=upper(nom_complet),nom=upper(nom),nom_pere=upper(nom_pere),nom_mere=upper(nom_mere),contact_urgence_nom=upper(contact_urgence_nom);
update public.profiles set nom_complet=upper(nom_complet);
update public.proprietaires_terres set nom=upper(nom),prenoms=upper(prenoms),nom_complet=upper(nom_complet),nom_pere=upper(nom_pere),nom_mere=upper(nom_mere),nom_representant=upper(nom_representant),co_titulaire_nom=upper(co_titulaire_nom),temoin_proprietaire_nom=upper(temoin_proprietaire_nom),representant_agricapital_nom=upper(representant_agricapital_nom),leader_communautaire_nom=upper(leader_communautaire_nom),voisin_1_nom=upper(voisin_1_nom),voisin_2_nom=upper(voisin_2_nom);
update public.cotitulaires_mandataires set nom=upper(nom),prenoms=upper(prenoms);
update public.client_cotitulaires_mandataires set nom=upper(nom),prenoms=upper(prenoms);
update public.leads set nom=upper(nom),prenoms=upper(prenoms);


-- MIGRATION 20260930220821 | 20260930224000_harden_immutable_admin_database_guard

create or replace function private.protect_immutable_admin()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  if coalesce(NEW.id,OLD.id) in ('8d616fdc-6f25-43e9-baaa-51ead746222e'::uuid,'bd9579fd-1d07-4431-9cc4-b57dfeeab593'::uuid) then
    if TG_TABLE_NAME='profiles' and TG_OP='DELETE' then
      raise exception 'Compte administratif permanent protégé';
    end if;
    if TG_TABLE_NAME='profiles' and TG_OP='UPDATE' and coalesce(NEW.actif,true)=false then
      raise exception 'Compte administratif permanent : révocation interdite';
    end if;
    if TG_TABLE_NAME='user_roles' then
      raise exception 'Rôles du compte administratif permanent protégés';
    end if;
  end if;
  return coalesce(NEW,OLD);
end $$;
drop trigger if exists trg_protect_immutable_profiles on public.profiles;
create trigger trg_protect_immutable_profiles before update or delete on public.profiles for each row execute function private.protect_immutable_admin();
drop trigger if exists trg_protect_immutable_user_roles on public.user_roles;
create trigger trg_protect_immutable_user_roles before insert or update or delete on public.user_roles for each row execute function private.protect_immutable_admin();


-- MIGRATION 20260930222912 | commission_initial_payment_rule_20260930_v3
-- Commission d'acquisition déclenchée par la validation du paiement initial.
-- Règle métier canonique : un paiement initial validé génère immédiatement
-- une commission d'acquisition validée, indépendamment de l'activation
-- ou de la plantation. Le bénéficiaire est le créateur du dossier client.

create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  p record;
  v_client record;
  v_profile_id uuid;
  v_montant numeric := 0;
  v_base numeric := 0;
  v_taux numeric := 0;
  v_formule text;
  v_commission_id uuid;
begin
  select *
  into p
  from public.paiements
  where id = p_paiement_id;

  if not found or lower(coalesce(p.statut,'')) <> 'valide' then
    return;
  end if;

  if not (
    coalesce(p.est_paiement_initial,false)
    or coalesce(p.est_depot_initial,false)
    or upper(coalesce(p.type_paiement,'')) in ('PI','DEPOT_INITIAL')
  ) then
    return;
  end if;

  select
    c.id,
    c.created_by,
    c.total_hectares,
    c.formule_code,
    c.montant_total_contrat
  into v_client
  from public.clients c
  where c.id = p.client_id;

  if not found or v_client.created_by is null then
    return;
  end if;

  select pr.id
  into v_profile_id
  from public.profiles pr
  where pr.user_id = v_client.created_by
  limit 1;

  if v_profile_id is null then
    return;
  end if;

  -- Une seule commission d'acquisition par paiement initial validé.
  select cm.id
  into v_commission_id
  from public.commissions cm
  where cm.paiement_id = p.id
    and cm.type_commission = 'acquisition'
  limit 1;

  if v_commission_id is not null then
    update public.commissions
    set profile_id = coalesce(profile_id,v_profile_id),
        client_id = v_client.id,
        montant_base = coalesce(montant_base,v_base),
        montant_commission = greatest(coalesce(montant_commission,0),v_montant),
        statut = 'validee',
        valide_par = coalesce(valide_par,p.valide_par,auth.uid()),
        date_validation = coalesce(date_validation,p.date_validation,now()),
        date_calcul = coalesce(date_calcul,now())
    where id = v_commission_id;
    return;
  end if;

  v_base := coalesce(v_client.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);

  v_formule := upper(coalesce(v_client.formule_code,''));

  -- La grille reste la source des montants de commission.
  -- Les variantes + suivent la grille de leur famille.
  if v_formule = 'PALMTERROIR_ESSENTIELLE' then
    select gr.montant
    into v_montant
    from public.grille_remuneration gr
    where gr.role_cible='commercial'
      and gr.type_remuneration='acquisition'
      and gr.actif
      and lower(coalesce(gr.description,'')) like '%palmterroir%'
      and lower(coalesce(gr.description,'')) like '%essentielle%'
    order by gr.updated_at desc
    limit 1;
  elsif v_formule = 'PALMTERROIR_FLEXIBLE' then
    select gr.montant
    into v_montant
    from public.grille_remuneration gr
    where gr.role_cible='commercial'
      and gr.type_remuneration='acquisition'
      and gr.actif
      and lower(coalesce(gr.description,'')) like '%palmterroir%'
      and lower(coalesce(gr.description,'')) like '%flexible%'
    order by gr.updated_at desc
    limit 1;
  else
    select gr.montant
    into v_montant
    from public.grille_remuneration gr
    where gr.role_cible='commercial'
      and gr.type_remuneration='acquisition'
      and gr.actif
      and (
        lower(coalesce(gr.description,'')) like '%palminvest%'
        or lower(coalesce(gr.description,'')) like '%terrapalm%'
      )
    order by gr.updated_at desc
    limit 1;
  end if;

  v_montant := coalesce(v_montant,0);

  if v_montant <= 0 then
    return;
  end if;

  insert into public.commissions(
    profile_id,
    plantation_id,
    type_commission,
    montant_base,
    taux_commission,
    montant_commission,
    periode,
    statut,
    valide_par,
    date_validation,
    date_calcul,
    paiement_id,
    client_id,
    taux_applique,
    annee_contrat
  )
  values(
    v_profile_id,
    p.plantation_id,
    'acquisition',
    v_base,
    v_taux,
    v_montant,
    coalesce(p.date_paiement::date,current_date),
    'validee',
    coalesce(p.valide_par,auth.uid()),
    coalesce(p.date_validation,now()),
    now(),
    p.id,
    v_client.id,
    v_taux,
    1
  );
end;
$function$;

drop trigger if exists set_updated_at_commissions on public.commissions;

-- Recalcule immédiatement les commissions historiques des paiements initiaux
-- déjà validés mais sans commission, et fait passer les commissions existantes
-- de "calculée" à "validée".
do $$
declare
  r record;
begin
  for r in
    select p.id
    from public.paiements p
    where lower(coalesce(p.statut,''))='valide'
      and (
        coalesce(p.est_paiement_initial,false)
        or coalesce(p.est_depot_initial,false)
        or upper(coalesce(p.type_paiement,'')) in ('PI','DEPOT_INITIAL')
      )
  loop
    perform public.compute_commission_for_paiement(r.id);
  end loop;
end $$;

-- Une commission d'acquisition déjà générée à partir d'un paiement initial
-- validé est considérée comme immédiatement validée.
update public.commissions cm
set statut='validee',
    date_validation=coalesce(cm.date_validation,p.date_validation,now()),
    valide_par=coalesce(cm.valide_par,p.valide_par)
from public.paiements p
where cm.paiement_id=p.id
  and cm.type_commission='acquisition'
  and p.statut='valide'
  and (
    coalesce(p.est_paiement_initial,false)
    or coalesce(p.est_depot_initial,false)
    or upper(coalesce(p.type_paiement,'')) in ('PI','DEPOT_INITIAL')
  );

-- Le portefeuille reflète immédiatement les commissions acquises/validées.
select public.recalculer_portefeuilles_commissions();


-- MIGRATION 20260930223020 | preserve_monthly_commission_rule_20260930
-- Préserve la commission mensuelle de recouvrement tout en appliquant
-- la nouvelle règle : le paiement initial validé génère immédiatement
-- la commission d'acquisition validée, indépendamment de la plantation.

create or replace function public.compute_commission_for_paiement(p_paiement_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $function$
declare
  p record;
  v_client record;
  v_profile_id uuid;
  v_montant numeric := 0;
  v_base numeric := 0;
  v_taux numeric := 0;
  v_formule text;
  v_type text;
  v_commission_id uuid;
begin
  select *
  into p
  from public.paiements
  where id = p_paiement_id;

  if not found or lower(coalesce(p.statut,'')) <> 'valide' then
    return;
  end if;

  select
    c.id,
    c.created_by,
    c.total_hectares,
    c.formule_code,
    c.montant_total_contrat
  into v_client
  from public.clients c
  where c.id = p.client_id;

  if not found or v_client.created_by is null then
    return;
  end if;

  select pr.id
  into v_profile_id
  from public.profiles pr
  where pr.user_id = v_client.created_by
  limit 1;

  if v_profile_id is null then
    return;
  end if;

  if (
    coalesce(p.est_paiement_initial,false)
    or coalesce(p.est_depot_initial,false)
    or upper(coalesce(p.type_paiement,'')) in ('PI','DEPOT_INITIAL')
  ) then
    -- Une seule commission d'acquisition par paiement initial validé.
    select cm.id
    into v_commission_id
    from public.commissions cm
    where cm.paiement_id = p.id
      and cm.type_commission = 'acquisition'
    limit 1;

    v_base := coalesce(v_client.montant_total_contrat,p.montant_theorique,p.montant_paye,p.montant,0);
    v_formule := upper(coalesce(v_client.formule_code,''));

    if v_formule = 'PALMTERROIR_ESSENTIELLE' then
      select gr.montant
      into v_montant
      from public.grille_remuneration gr
      where gr.role_cible='commercial'
        and gr.type_remuneration='acquisition'
        and gr.actif
        and lower(coalesce(gr.description,'')) like '%palmterroir%'
        and lower(coalesce(gr.description,'')) like '%essentielle%'
      order by gr.updated_at desc
      limit 1;
    elsif v_formule = 'PALMTERROIR_FLEXIBLE' then
      select gr.montant
      into v_montant
      from public.grille_remuneration gr
      where gr.role_cible='commercial'
        and gr.type_remuneration='acquisition'
        and gr.actif
        and lower(coalesce(gr.description,'')) like '%palmterroir%'
        and lower(coalesce(gr.description,'')) like '%flexible%'
      order by gr.updated_at desc
      limit 1;
    else
      select gr.montant
      into v_montant
      from public.grille_remuneration gr
      where gr.role_cible='commercial'
        and gr.type_remuneration='acquisition'
        and gr.actif
        and (
          lower(coalesce(gr.description,'')) like '%palminvest%'
          or lower(coalesce(gr.description,'')) like '%terrapalm%'
        )
      order by gr.updated_at desc
      limit 1;
    end if;

    v_montant := coalesce(v_montant,0);

    if v_commission_id is not null then
      update public.commissions
      set profile_id = coalesce(profile_id,v_profile_id),
          client_id = v_client.id,
          montant_base = coalesce(montant_base,v_base),
          montant_commission = greatest(coalesce(montant_commission,0),v_montant),
          statut = 'validee',
          valide_par = coalesce(valide_par,p.valide_par,auth.uid()),
          date_validation = coalesce(date_validation,p.date_validation,now()),
          date_calcul = coalesce(date_calcul,now())
      where id = v_commission_id;
    elsif v_montant > 0 then
      insert into public.commissions(
        profile_id,plantation_id,type_commission,montant_base,taux_commission,
        montant_commission,periode,statut,valide_par,date_validation,date_calcul,
        paiement_id,client_id,taux_applique,annee_contrat
      )
      values(
        v_profile_id,p.plantation_id,'acquisition',v_base,0,v_montant,
        coalesce(p.date_paiement::date,current_date),'validee',
        coalesce(p.valide_par,auth.uid()),coalesce(p.date_validation,now()),now(),
        p.id,v_client.id,0,1
      );
    end if;

    return;
  end if;

  -- Les paiements mensuels de REDEVANCE conservent leur commission
  -- de recouvrement à 2,5 %. Celle-ci reste "calculée" jusqu'au cycle
  -- normal de validation du versement de quinzaine.
  if upper(coalesce(p.type_paiement,'')) <> 'REDEVANCE' then
    return;
  end if;

  select cm.id
  into v_commission_id
  from public.commissions cm
  where cm.paiement_id = p.id
    and cm.type_commission = 'recouvrement_mensuel'
  limit 1;

  if v_commission_id is not null then
    return;
  end if;

  select coalesce(gr.taux_pourcentage,0)
  into v_taux
  from public.grille_remuneration gr
  where gr.role_cible='commercial'
    and gr.type_remuneration='recouvrement_mensuel'
    and gr.actif
  order by gr.updated_at desc
  limit 1;

  v_base := coalesce(p.montant_paye,p.montant,0);
  v_montant := round(v_base * coalesce(v_taux,0) / 100.0,2);

  if v_montant <= 0 then
    return;
  end if;

  insert into public.commissions(
    profile_id,plantation_id,type_commission,montant_base,taux_commission,
    montant_commission,periode,statut,date_calcul,paiement_id,client_id,
    taux_applique,annee_contrat
  )
  values(
    v_profile_id,p.plantation_id,'recouvrement_mensuel',v_base,v_taux,
    v_montant,coalesce(p.date_paiement::date,current_date),'calculee',now(),
    p.id,v_client.id,v_taux,1
  );
end;
$function$;

-- Rejoue les paiements mensuels déjà validés pour créer les commissions
-- de recouvrement manquantes sans toucher aux commissions d'acquisition.
do $$
declare
  r record;
begin
  for r in
    select p.id
    from public.paiements p
    where lower(coalesce(p.statut,''))='valide'
      and upper(coalesce(p.type_paiement,''))='REDEVANCE'
  loop
    perform public.compute_commission_for_paiement(r.id);
  end loop;
end $$;


-- MIGRATION 20260930232332 | 20260930234000_normalize_acquisition_document_status
update public.documents_acquisition
set statut='en_attente'
where statut='soumis';

comment on column public.documents_acquisition.statut is
'Workflow de validation: en_attente, valide, rejete. Les anciennes valeurs soumis sont normalisées en en_attente.';

-- MIGRATION 20260930232351 | 20260930234500_harden_trigger_function_execution
ALTER FUNCTION public.normalize_person_names() SET search_path = public, pg_temp;

REVOKE EXECUTE ON FUNCTION public.protect_root_accounts() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.protect_root_user_roles() FROM PUBLIC, anon, authenticated;


-- MIGRATION 20260930232714 | 20260930235500_restore_bertin_personalized_schedule
UPDATE public.paiements p
SET statut = 'planifie',
    montant = 3500,
    montant_paye = 0,
    date_paiement = NULL,
    date_echeance = (DATE '2026-11-23' + make_interval(months => ((p.metadata->>'numero')::int - 1)))::date
FROM public.clients c
WHERE p.client_id = c.id
  AND c.id_unique = 'AGC-000003'
  AND p.type_paiement = 'REDEVANCE'
  AND p.statut = 'annule'
  AND COALESCE((p.metadata->>'echeancier_personnalise')::boolean, false)
  AND (p.metadata->>'numero') ~ '^[0-9]+$'
  AND (p.metadata->>'numero')::int BETWEEN 1 AND 33;

UPDATE public.clients
SET prochaine_echeance = DATE '2026-11-23'
WHERE id_unique = 'AGC-000003';

-- MIGRATION 20261001000951 | portal_access_support_requests
CREATE TABLE IF NOT EXISTS public.portail_support_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  client_id uuid NOT NULL REFERENCES public.clients(id) ON DELETE CASCADE,
  nom_complet text NOT NULL,
  telephone text NOT NULL,
  objet text NOT NULL DEFAULT 'Espace client inaccessible',
  message text NOT NULL,
  canal text NOT NULL DEFAULT 'portail_public',
  statut text NOT NULL DEFAULT 'ouvert' CHECK (statut IN ('ouvert','en_cours','resolu','ferme')),
  assigne_a uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  resolved_at timestamptz
);
CREATE INDEX IF NOT EXISTS idx_portail_support_requests_client ON public.portail_support_requests(client_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_portail_support_requests_status ON public.portail_support_requests(statut, created_at DESC);
ALTER TABLE public.portail_support_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.portail_support_requests FROM anon;
GRANT SELECT, UPDATE ON public.portail_support_requests TO authenticated;
GRANT ALL ON public.portail_support_requests TO service_role;
DROP POLICY IF EXISTS "staff can view portal support requests" ON public.portail_support_requests;
CREATE POLICY "staff can view portal support requests" ON public.portail_support_requests FOR SELECT TO authenticated USING (public.is_staff(auth.uid()));
DROP POLICY IF EXISTS "staff can update portal support requests" ON public.portail_support_requests;
CREATE POLICY "staff can update portal support requests" ON public.portail_support_requests FOR UPDATE TO authenticated USING (public.is_staff(auth.uid())) WITH CHECK (public.is_staff(auth.uid()));
CREATE OR REPLACE FUNCTION public.touch_portail_support_request() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN NEW.updated_at := now(); IF NEW.statut IN ('resolu','ferme') AND OLD.statut NOT IN ('resolu','ferme') THEN NEW.resolved_at := now(); ELSIF NEW.statut NOT IN ('resolu','ferme') THEN NEW.resolved_at := NULL; END IF; RETURN NEW; END; $$;
DROP TRIGGER IF EXISTS trg_touch_portail_support_request ON public.portail_support_requests;
CREATE TRIGGER trg_touch_portail_support_request BEFORE UPDATE ON public.portail_support_requests FOR EACH ROW EXECUTE FUNCTION public.touch_portail_support_request();
CREATE OR REPLACE FUNCTION public.notify_portail_support_request() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_user_id uuid; v_client_name text;
BEGIN
SELECT COALESCE(NULLIF(nom_complet,''),'Client') INTO v_client_name FROM public.clients WHERE id=NEW.client_id;
IF NEW.statut='ouvert' THEN
FOR v_user_id IN SELECT ur.user_id FROM public.user_roles ur WHERE ur.role IN ('service_client','chef_equipe_service_client') AND ur.user_id IS NOT NULL LOOP
INSERT INTO public.notifications(user_id,type,title,message,data,dedupe_key) VALUES(v_user_id,'support_portail','Demande d''accès au portail',COALESCE(NEW.nom_complet,v_client_name)||' signale un espace client inaccessible.',jsonb_build_object('route','/messagerie','support_request_id',NEW.id,'client_id',NEW.client_id),'support_portail:'||NEW.id::text||':user:'||v_user_id::text) ON CONFLICT (dedupe_key) DO NOTHING;
END LOOP; END IF; RETURN NEW;
END; $$;
DROP TRIGGER IF EXISTS trg_notify_portail_support_request ON public.portail_support_requests;
CREATE TRIGGER trg_notify_portail_support_request AFTER INSERT ON public.portail_support_requests FOR EACH ROW EXECUTE FUNCTION public.notify_portail_support_request();
REVOKE EXECUTE ON FUNCTION public.touch_portail_support_request() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_portail_support_request() FROM PUBLIC, anon, authenticated;

-- MIGRATION 20261001001211 | portal_support_realtime
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_tables
    WHERE pubname='supabase_realtime' AND schemaname='public' AND tablename='portail_support_requests'
  ) THEN
    ALTER PUBLICATION supabase_realtime ADD TABLE public.portail_support_requests;
  END IF;
END;
$$;

-- MIGRATION 20261001011341 | detach_client_owned_intervention_parcels_20261001_v2
ALTER TABLE public.interventions_techniques DROP CONSTRAINT IF EXISTS interventions_techniques_parcelle_id_fkey;
ALTER TABLE public.interventions_techniques DISABLE TRIGGER trg_create_plantation_after_mise_en_terre;
ALTER TABLE public.interventions_techniques DISABLE TRIGGER trg_validate_formula_technical_intervention;
UPDATE public.interventions_techniques
SET parcelle_id = NULL
WHERE parcelle_id IN ('d068576e-6795-42bb-8c1d-28a7826f5267','0270988e-689a-43a0-a819-d4ae83a5d339');
ALTER TABLE public.interventions_techniques ENABLE TRIGGER trg_validate_formula_technical_intervention;
ALTER TABLE public.interventions_techniques ENABLE TRIGGER trg_create_plantation_after_mise_en_terre;
ALTER TABLE public.interventions_techniques
  ADD CONSTRAINT interventions_techniques_parcelle_id_fkey
  FOREIGN KEY (parcelle_id) REFERENCES public.parcelles(id) ON DELETE SET NULL;

-- MIGRATION 20261001011357 | real_data_foncier_cleanup_20261001_v7
UPDATE public.plantations p
SET parcelle_id = NULL, updated_at = now()
FROM public.clients c, public.parcelles pa
WHERE p.client_id = c.id AND pa.id = p.parcelle_id
  AND c.type_client_foncier = 'OWN' AND c.proprietaire_id IS NULL AND pa.proprietaire_id IS NULL;

UPDATE public.beneficiaire_documents d
SET parcelle_id = NULL
WHERE d.parcelle_id IN (
  SELECT pa.id FROM public.parcelles pa
  WHERE pa.proprietaire_id IS NULL
    AND EXISTS (
      SELECT 1 FROM public.clients c
      WHERE c.parcelle_id = pa.id AND c.type_client_foncier = 'OWN' AND c.proprietaire_id IS NULL
    )
);

DELETE FROM public.beneficiaire_attributions a
USING public.clients c
WHERE a.client_id = c.id AND c.type_client_foncier = 'OWN' AND c.proprietaire_id IS NULL;

DELETE FROM public.parcelles pa
WHERE pa.proprietaire_id IS NULL
  AND EXISTS (
    SELECT 1 FROM public.clients c
    WHERE c.parcelle_id = pa.id AND c.type_client_foncier = 'OWN' AND c.proprietaire_id IS NULL
  );

UPDATE public.clients c
SET parcelle_id = NULL,
    type_client = CASE WHEN c.type_client = 'beneficiaire_particulier' THEN 'avec_terre' ELSE c.type_client END,
    updated_at = now()
WHERE c.type_client_foncier = 'OWN' AND c.proprietaire_id IS NULL;

UPDATE public.proprietaires_terres p
SET nombre_parcelles = (SELECT count(*) FROM public.parcelles pa WHERE pa.proprietaire_id = p.id),
    surface_totale_ha = COALESCE((SELECT sum(pa.surface_totale_ha) FROM public.parcelles pa WHERE pa.proprietaire_id = p.id), p.surface_totale_ha),
    updated_at = now()
WHERE EXISTS (SELECT 1 FROM public.parcelles pa WHERE pa.proprietaire_id = p.id)
   OR COALESCE(p.nombre_parcelles,0) <> 0;

-- MIGRATION 20261001011429 | normalize_plantation_status_labels_20261001
UPDATE public.plantations SET statut='actif' WHERE lower(coalesce(statut,''))='active';
UPDATE public.plantations SET statut_global='actif' WHERE lower(coalesce(statut_global,''))='active';

-- MIGRATION 20261001011503 | normalize_plantation_status_functions_20261001
CREATE OR REPLACE FUNCTION public.trg_sync_technical_plantation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
declare p record; target_count integer;
begin
  if new.plantation_id is null or new.statut <> 'realisee' then return new; end if;
  select * into p from public.plantations where id=new.plantation_id;
  if p.id is null then return new; end if;
  if new.type_intervention='mise_en_terre' then
    target_count := coalesce(new.nombre_plants_realises, round(coalesce(p.superficie_ha,0)*coalesce(new.densite_plants,p.densite_cible,143)));
    update public.plantations
      set date_plantation=coalesce(date_plantation,new.date_intervention),
          date_activation=coalesce(date_activation,new.date_intervention),
          statut_global='actif',
          densite_cible=coalesce(new.densite_plants,densite_cible,143),
          densite_plants=coalesce(new.densite_plants,densite_cible,143),
          nombre_plants_prevus=coalesce(new.nombre_plants_prevus,nombre_plants_prevus,round(superficie_ha*coalesce(new.densite_plants,densite_cible,143))),
          nombre_plants_mis_en_terre=target_count,
          nombre_plants=target_count,
          surface_reellement_plantee=coalesce(surface_reellement_plantee,superficie_ha),
          taux_reussite=coalesce(taux_reussite,100),
          updated_at=now()
    where id=new.plantation_id;
  elsif new.type_intervention='remplacement' then
    update public.plantations set nombre_plants_remplaces=coalesce(nombre_plants_remplaces,0)+coalesce(new.nombre_plants_remplaces,0),updated_at=now() where id=new.plantation_id;
  end if;
  return new;
end; $$;

CREATE OR REPLACE FUNCTION public.trg_normalize_particular_plantation_shared()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
declare
  v_type text;
  v_parcelle public.parcelles%rowtype;
  v_beneficiary numeric;
  v_physical numeric;
  v_density integer;
begin
  if new.client_id is null then return new; end if;
  select type_client into v_type from public.clients where id=new.client_id;
  if v_type <> 'beneficiaire_particulier' then return new; end if;
  select * into v_parcelle from public.parcelles where id=new.parcelle_id;
  if v_parcelle.id is null then return new; end if;
  v_beneficiary:=coalesce(new.superficie_ha,0);
  if v_beneficiary<=0 then return new; end if;
  v_physical:=greatest(coalesce(v_parcelle.surface_totale_ha,0),2*v_beneficiary);
  v_density:=coalesce(v_parcelle.plantation_densite_plants,new.densite_plants,140);
  update public.parcelles
  set mode_surface='foncier',
      surface_totale_ha=v_physical,
      surface_proprietaire_ha=v_physical/2,
      surface_agricapital_ha=v_physical/2,
      surface_attribuee_ha=v_beneficiary,
      surface_disponible_ha=greatest(0,v_physical/2-v_beneficiary),
      plantation_partagee_activee=true,
      plantation_surface_cible_ha=v_physical,
      plantation_type_culture=coalesce(plantation_type_culture,'Palmier à huile'),
      plantation_densite_plants=v_density,
      updated_at=now()
  where id=v_parcelle.id;
  update public.plantations
  set client_id=null,
      role_attribution='partage',
      superficie_ha=v_physical,
      superficie_activee=v_physical,
      nombre_plants=(v_physical*v_density)::integer,
      densite_plants=v_density,
      statut=coalesce(nullif(statut,''),'actif'),
      statut_global=coalesce(nullif(statut_global,''),'actif'),
      updated_at=now()
  where id=new.id;
  if not exists(
    select 1 from public.beneficiaire_attributions
    where client_id=new.client_id and parcelle_id=new.parcelle_id and statut='active'
  ) then
    insert into public.beneficiaire_attributions(
      client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes
    ) values(
      new.client_id,new.parcelle_id,new.id,v_beneficiary,'beneficiaire','active',
      'Quote-part bénéficiaire particulier dans un actif agricole partagé. Aucun paiement requis.'
    );
  end if;
  return new;
end; $$;

-- MIGRATION 20261001012111 | normalize_plantation_status_20261001_final
UPDATE public.plantations SET statut='actif' WHERE lower(coalesce(statut,''))='active'; UPDATE public.plantations SET statut_global='actif' WHERE lower(coalesce(statut_global,''))='active';

-- MIGRATION 20261001012149 | fix_plantation_status_sync_20261001
UPDATE public.plantations SET statut_global=statut WHERE statut='en_attente_pi' AND statut_global='actif';

CREATE OR REPLACE FUNCTION public.trg_sync_technical_plantation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
declare p record; target_count integer;
begin
  if new.plantation_id is null or new.statut <> 'realisee' then return new; end if;
  select * into p from public.plantations where id=new.plantation_id;
  if p.id is null then return new; end if;
  if new.type_intervention='mise_en_terre' then
    target_count := coalesce(new.nombre_plants_realises, round(coalesce(p.superficie_ha,0)*coalesce(new.densite_plants,p.densite_cible,143)));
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
          taux_reussite=coalesce(taux_reussite,100),
          updated_at=now()
    where id=new.plantation_id;
  elsif new.type_intervention='remplacement' then
    update public.plantations set nombre_plants_remplaces=coalesce(nombre_plants_remplaces,0)+coalesce(new.nombre_plants_remplaces,0),updated_at=now() where id=new.plantation_id;
  end if;
  return new;
end; $$;

-- MIGRATION 20261001144955 | profile_phone_components_and_username_flexible_20261001

alter table public.profiles
  add column if not exists telephone_indicatif text,
  add column if not exists telephone_local text,
  add column if not exists whatsapp_indicatif text,
  add column if not exists whatsapp_local text,
  add column if not exists telephone_secondaire_indicatif text,
  add column if not exists telephone_secondaire_local text,
  add column if not exists contact_urgence_telephone1_indicatif text,
  add column if not exists contact_urgence_telephone1_local text,
  add column if not exists contact_urgence_telephone2_indicatif text,
  add column if not exists contact_urgence_telephone2_local text;

update public.profiles
set telephone_indicatif = case when telephone like '+225%' then '+225' else telephone_indicatif end,
    telephone_local = case when telephone like '+225%' then regexp_replace(substr(telephone,5),'\D','','g') else telephone_local end,
    whatsapp_indicatif = case when whatsapp like '+225%' then '+225' else whatsapp_indicatif end,
    whatsapp_local = case when whatsapp like '+225%' then regexp_replace(substr(whatsapp,5),'\D','','g') else whatsapp_local end
where telephone like '+225%' or whatsapp like '+225%';

comment on column public.profiles.telephone_local is 'Numéro local sans indicatif pays; pour la Côte d''Ivoire: 10 chiffres.';
comment on column public.profiles.whatsapp_local is 'Numéro WhatsApp local sans indicatif pays; pour la Côte d''Ivoire: 10 chiffres.';


-- MIGRATION 20261002104312 | repair_clients_agc_id_sequence_20261002

DO $$
DECLARE
  v_max integer;
BEGIN
  SELECT max((substring(id_unique from 5))::integer)
  INTO v_max
  FROM public.clients
  WHERE id_unique ~ '^AGC-[0-9]{6}$';

  PERFORM setval(
    'public.clients_agc_id_seq',
    COALESCE(v_max, 1),
    v_max IS NOT NULL
  );
END $$;


-- MIGRATION 20261002114802 | profile_photo_permissions_fix_20261002
-- Corrige l'accès aux photos de profil : chaque utilisateur gère sa propre photo,
-- tandis que les administrateurs autorisés peuvent gérer les photos de tous les utilisateurs.

DROP POLICY IF EXISTS "Auth upload own profile photo" ON storage.objects;
DROP POLICY IF EXISTS "Users read own profile photo" ON storage.objects;
DROP POLICY IF EXISTS "Users update own profile photo" ON storage.objects;
DROP POLICY IF EXISTS "Users delete own profile photo" ON storage.objects;

CREATE POLICY "Users upload own profile photo"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (
  bucket_id = 'photos-profils'
  AND auth.uid() IS NOT NULL
  AND (
    (storage.foldername(name))[1] = auth.uid()::text
    OR (storage.foldername(name))[2] = auth.uid()::text
  )
);

CREATE POLICY "Users read own profile photo"
ON storage.objects FOR SELECT TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND (
    (storage.foldername(name))[1] = auth.uid()::text
    OR (storage.foldername(name))[2] = auth.uid()::text
    OR private.is_admin(auth.uid())
  )
);

CREATE POLICY "Users update own profile photo"
ON storage.objects FOR UPDATE TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND (
    (storage.foldername(name))[1] = auth.uid()::text
    OR (storage.foldername(name))[2] = auth.uid()::text
    OR private.is_admin(auth.uid())
  )
)
WITH CHECK (
  bucket_id = 'photos-profils'
  AND (
    (storage.foldername(name))[1] = auth.uid()::text
    OR (storage.foldername(name))[2] = auth.uid()::text
    OR private.is_admin(auth.uid())
  )
);

CREATE POLICY "Users delete own profile photo"
ON storage.objects FOR DELETE TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND (
    (storage.foldername(name))[1] = auth.uid()::text
    OR (storage.foldername(name))[2] = auth.uid()::text
    OR private.is_admin(auth.uid())
  )
);

-- Toute modification de profil par son propriétaire reste autorisée ;
-- les administrateurs peuvent modifier les profils des autres utilisateurs.


-- MIGRATION 20261002114810 | rbac_profile_photo_and_client_surface_clean_20261002

BEGIN;

-- 1) Super admin + PDG : accès total aux tables métier exposées.
DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT n.nspname AS schema_name, c.relname AS table_name
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind = 'r'
      AND c.relrowsecurity = true
  LOOP
    IF NOT EXISTS (
      SELECT 1
      FROM pg_policies
      WHERE schemaname = r.schema_name
        AND tablename = r.table_name
        AND policyname = 'global_admin_total_access'
    ) THEN
      EXECUTE format(
        'CREATE POLICY global_admin_total_access ON %I.%I FOR ALL TO authenticated USING ((select private.is_global_admin(auth.uid()))) WITH CHECK ((select private.is_global_admin(auth.uid())))',
        r.schema_name, r.table_name
      );
    END IF;
  END LOOP;
END $$;

-- 2) Photos de profil : chaque utilisateur peut gérer sa propre photo.
--    On accepte les deux conventions de chemin utilisées couramment par l'application :
--    <uid>/photo.ext  ou  profiles/<uid>/photo.ext / avatars/<uid>/photo.ext.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname='storage' AND tablename='objects'
      AND policyname='Users manage own profile photo paths'
  ) THEN
    CREATE POLICY "Users manage own profile photo paths"
      ON storage.objects
      FOR ALL
      TO authenticated
      USING (
        bucket_id = 'photos-profils'
        AND (
          (storage.foldername(name))[1] = (select auth.uid()::text)
          OR (
            (storage.foldername(name))[1] IN ('profiles','avatars')
            AND (storage.foldername(name))[2] = (select auth.uid()::text)
          )
        )
      )
      WITH CHECK (
        bucket_id = 'photos-profils'
        AND (
          (storage.foldername(name))[1] = (select auth.uid()::text)
          OR (
            (storage.foldername(name))[1] IN ('profiles','avatars')
            AND (storage.foldername(name))[2] = (select auth.uid()::text)
          )
        )
      );
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname='storage' AND tablename='objects'
      AND policyname='Global admins manage all profile photos'
  ) THEN
    CREATE POLICY "Global admins manage all profile photos"
      ON storage.objects
      FOR ALL
      TO authenticated
      USING (
        bucket_id = 'photos-profils'
        AND (select private.is_global_admin(auth.uid()))
      )
      WITH CHECK (
        bucket_id = 'photos-profils'
        AND (select private.is_global_admin(auth.uid()))
      );
  END IF;
END $$;

-- 3) Données propres pour le classement des clients par superficie.
CREATE OR REPLACE VIEW public.v_clients_par_superficie AS
WITH categories AS (
  SELECT 1 ordre, '1 ha' libelle, 1::numeric min_ha, 1::numeric max_ha
  UNION ALL SELECT 2, '2 ha', 2, 2
  UNION ALL SELECT 3, '3 ha', 3, 3
  UNION ALL SELECT 4, '5–10 ha', 5, 9.999999
  UNION ALL SELECT 5, '10–50 ha', 10, 49.999999
  UNION ALL SELECT 6, '50–100 ha', 50, 99.999999
  UNION ALL SELECT 7, '100+ ha', 100, NULL
),
counts AS (
  SELECT
    CASE
      WHEN c.total_hectares = 1 THEN 1
      WHEN c.total_hectares = 2 THEN 2
      WHEN c.total_hectares = 3 THEN 3
      WHEN c.total_hectares >= 5 AND c.total_hectares < 10 THEN 4
      WHEN c.total_hectares >= 10 AND c.total_hectares < 50 THEN 5
      WHEN c.total_hectares >= 50 AND c.total_hectares < 100 THEN 6
      WHEN c.total_hectares >= 100 THEN 7
      ELSE NULL
    END ordre,
    count(*)::integer nombre_clients
  FROM public.clients c
  WHERE coalesce(c.statut_global,'actif') <> 'archive'
  GROUP BY 1
)
SELECT
  k.ordre,
  k.libelle,
  coalesce(c.nombre_clients,0)::integer AS nombre_clients
FROM categories k
LEFT JOIN counts c USING (ordre)
ORDER BY k.ordre;

-- 4) Exposer aussi la tranche sur la synthèse client, sans texte technique/interne.
DROP VIEW IF EXISTS public.v_client_synthese;
CREATE VIEW public.v_client_synthese AS
SELECT
  s.id AS client_id,
  s.id_unique,
  s.nom_complet,
  s.offre_id,
  o.nom AS offre_nom,
  o.gestion_type,
  o.pourcentage_revenus_reverses,
  s.total_hectares,
  CASE
    WHEN s.total_hectares = 1 THEN '1 ha'
    WHEN s.total_hectares = 2 THEN '2 ha'
    WHEN s.total_hectares = 3 THEN '3 ha'
    WHEN s.total_hectares >= 5 AND s.total_hectares < 10 THEN '5–10 ha'
    WHEN s.total_hectares >= 10 AND s.total_hectares < 50 THEN '10–50 ha'
    WHEN s.total_hectares >= 50 AND s.total_hectares < 100 THEN '50–100 ha'
    WHEN s.total_hectares >= 100 THEN '100+ ha'
    ELSE NULL
  END AS tranche_superficie,
  s.compte_actif,
  s.phase_actuelle,
  s.contrat_debut_at,
  s.contrat_fin_at,
  s.montant_total_contrat,
  s.taux_journalier_ha,
  s.prochaine_echeance,
  s.jours_retard,
  COALESCE(o.duree_paiement_mois, 34) AS duree_paiement_mois,
  (SELECT count(*) FROM public.paiements p
   WHERE p.client_id=s.id AND p.type_paiement='REDEVANCE' AND p.statut='valide') AS mois_payes,
  (SELECT count(*) FROM public.paiements p
   WHERE p.client_id=s.id AND p.type_paiement='REDEVANCE' AND p.statut <> 'valide') AS mois_restants,
  COALESCE((SELECT sum(COALESCE(p.montant_paye,p.montant))
            FROM public.paiements p WHERE p.client_id=s.id AND p.statut='valide'),0) AS total_paye,
  GREATEST(
    0,
    COALESCE(s.montant_total_contrat,0) -
    COALESCE((SELECT sum(COALESCE(p.montant_paye,p.montant))
              FROM public.paiements p WHERE p.client_id=s.id AND p.statut='valide'),0)
  ) AS reste_a_payer,
  CASE
    WHEN COALESCE(s.montant_total_contrat,0) > 0
    THEN round(
      COALESCE((SELECT sum(COALESCE(p.montant_paye,p.montant))
                FROM public.paiements p WHERE p.client_id=s.id AND p.statut='valide'),0)
      * 100.0 / s.montant_total_contrat, 2)
    ELSE 0
  END AS pourcentage_avancement
FROM public.clients s
LEFT JOIN public.offres o ON o.id=s.offre_id;

COMMIT;


-- MIGRATION 20261002114850 | dashboard_clients_superficie_view_20261002_v2
DROP VIEW IF EXISTS public.v_clients_par_superficie;
CREATE VIEW public.v_clients_par_superficie AS
WITH client_surfaces AS (
  SELECT c.id,
    GREATEST(
      COALESCE(c.total_hectares, 0),
      COALESCE((SELECT SUM(p.superficie_ha) FROM public.plantations p WHERE p.client_id = c.id), 0)
    ) AS superficie_ha
  FROM public.clients c
),
classes AS (
  SELECT 1 ordre, '1 ha' libelle, 1::numeric min_ha, 1::numeric max_ha
  UNION ALL SELECT 2, '2 ha', 2, 2
  UNION ALL SELECT 3, '3 ha', 3, 3
  UNION ALL SELECT 4, '4 ha', 4, 4
  UNION ALL SELECT 5, '5–10 ha', 5, 10
  UNION ALL SELECT 6, '10–50 ha', 10, 50
  UNION ALL SELECT 7, '50–100 ha', 50, 100
  UNION ALL SELECT 8, '100+ ha', 100, NULL
)
SELECT c.ordre,c.libelle,COUNT(cs.id)::integer AS nombre_clients
FROM classes c
LEFT JOIN client_surfaces cs ON (
  (c.max_ha IS NULL AND cs.superficie_ha >= c.min_ha)
  OR (c.max_ha IS NOT NULL AND c.min_ha <> c.max_ha AND cs.superficie_ha >= c.min_ha AND cs.superficie_ha < c.max_ha)
  OR (c.min_ha = c.max_ha AND cs.superficie_ha = c.min_ha)
)
GROUP BY c.ordre,c.libelle
ORDER BY c.ordre;

-- MIGRATION 20261002115004 | super_admin_full_permissions_20261002
INSERT INTO public.role_permissions (role_code, permission_code)
SELECT 'super_admin', rp.permission_code
FROM public.role_permissions rp
WHERE rp.role_code = 'pdg'
  AND NOT EXISTS (
    SELECT 1 FROM public.role_permissions x
    WHERE x.role_code='super_admin' AND x.permission_code=rp.permission_code
  );

-- MIGRATION 20261002120908 | crm_profile_access_and_superficie_cleanup_20261002
BEGIN;

-- Rôles à accès administratif complet : Super Admin, PDG et responsable des opérations.
CREATE OR REPLACE FUNCTION public.is_admin(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_roles
    WHERE user_id = _user_id
      AND role IN ('super_admin','pdg','responsable_operations')
  );
$$;

CREATE OR REPLACE FUNCTION public.is_rh(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_roles
    WHERE user_id = _user_id
      AND role IN ('super_admin','pdg','responsable_operations')
  );
$$;

CREATE OR REPLACE FUNCTION public.is_staff(_user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'public'
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.user_roles
    WHERE user_id = _user_id
      AND role IN (
        'super_admin','pdg','responsable_operations','comptable','commercial',
        'service_client','responsable_commercial','assistant_administratif',
        'chef_equipe_commercial','chef_equipe_technique','technicien',
        'chef_equipe_service_client','associe_actionnaire'
      )
  );
$$;

-- Les photos de profil : chacun gère la sienne ; la gestion des photos
-- des autres est réservée aux rôles administratifs autorisés.
DROP POLICY IF EXISTS "Staff update photos-profils" ON storage.objects;
CREATE POLICY "Authorized admins update profile photos"
ON storage.objects
FOR UPDATE
TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND private.is_admin(auth.uid())
)
WITH CHECK (
  bucket_id = 'photos-profils'
  AND private.is_admin(auth.uid())
);

DROP POLICY IF EXISTS "Staff delete photos-profils" ON storage.objects;
CREATE POLICY "Authorized admins delete profile photos"
ON storage.objects
FOR DELETE
TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND private.is_admin(auth.uid())
);

-- Référentiel d'affichage des clients par superficie.
-- On conserve exactement les tranches demandées.
CREATE OR REPLACE VIEW public.v_clients_par_superficie AS
WITH client_surfaces AS (
  SELECT
    c.id,
    GREATEST(
      COALESCE(c.total_hectares, 0),
      COALESCE((
        SELECT SUM(p.superficie_ha)
        FROM public.plantations p
        WHERE p.client_id = c.id
      ), 0)
    ) AS superficie_ha
  FROM public.clients c
),
classes AS (
  SELECT 1 ordre, '1 ha'::text libelle, 1::numeric min_ha, 1::numeric max_ha
  UNION ALL SELECT 2, '2 ha', 2, 2
  UNION ALL SELECT 3, '3 ha', 3, 3
  UNION ALL SELECT 4, '5–10 ha', 5, 10
  UNION ALL SELECT 5, '10–50 ha', 10, 50
  UNION ALL SELECT 6, '50–100 ha', 50, 100
  UNION ALL SELECT 7, '100+ ha', 100, NULL
)
SELECT
  c.ordre,
  c.libelle,
  COUNT(cs.id)::integer AS nombre_clients
FROM classes c
LEFT JOIN client_surfaces cs
  ON (
    (c.max_ha IS NULL AND cs.superficie_ha >= c.min_ha)
    OR
    (c.max_ha IS NOT NULL AND c.min_ha <> c.max_ha
      AND cs.superficie_ha >= c.min_ha
      AND cs.superficie_ha < c.max_ha)
    OR
    (c.min_ha = c.max_ha AND cs.superficie_ha = c.min_ha)
  )
GROUP BY c.ordre, c.libelle
ORDER BY c.ordre;

COMMIT;

-- MIGRATION 20261002121940 | 20261002_dashboard_profile_global_admin_access

BEGIN;

-- Super-admin / PDG: accès global à toutes les tables publiques protégées par RLS.
DO $$
DECLARE
  r record;
BEGIN
  FOR r IN
    SELECT schemaname, tablename
    FROM pg_tables
    WHERE schemaname = 'public'
      AND rowsecurity = true
  LOOP
    EXECUTE format(
      'DROP POLICY IF EXISTS "global_admin_full_access" ON %I.%I',
      r.schemaname, r.tablename
    );
    EXECUTE format(
      'CREATE POLICY "global_admin_full_access" ON %I.%I
       AS PERMISSIVE FOR ALL TO authenticated
       USING ((SELECT private.is_global_admin(auth.uid())))
       WITH CHECK ((SELECT private.is_global_admin(auth.uid())))',
      r.schemaname, r.tablename
    );
  END LOOP;
END $$;

-- Les utilisateurs peuvent gérer leur propre photo dans les chemins
-- historiques et le nouveau chemin profiles/<uid>/...
DROP POLICY IF EXISTS "Users manage own profile photo paths v2" ON storage.objects;
CREATE POLICY "Users manage own profile photo paths v2"
ON storage.objects
AS PERMISSIVE
FOR ALL TO authenticated
USING (
  bucket_id = 'photos-profils'
  AND (
    (storage.foldername(name))[1] = (SELECT auth.uid()::text)
    OR (
      (storage.foldername(name))[1] IN ('profiles','avatars','profile')
      AND (storage.foldername(name))[2] = (SELECT auth.uid()::text)
    )
  )
)
WITH CHECK (
  bucket_id = 'photos-profils'
  AND (
    (storage.foldername(name))[1] = (SELECT auth.uid()::text)
    OR (
      (storage.foldername(name))[1] IN ('profiles','avatars','profile')
      AND (storage.foldername(name))[2] = (SELECT auth.uid()::text)
    )
  )
);

-- Vue simple pour le graphique/tableau "Clients par superficie".
DROP VIEW IF EXISTS public.v_clients_par_superficie;
CREATE VIEW public.v_clients_par_superficie
WITH (security_invoker = true)
AS
WITH buckets AS (
  SELECT * FROM (VALUES
    (1, '1 ha', 1),
    (2, '2 ha', 2),
    (3, '3 ha', 3),
    (4, '5–10 ha', 5),
    (5, '10–50 ha', 10),
    (6, '50–100 ha', 50),
    (7, '100+ ha', 100)
  ) AS b(ordre, libelle, borne)
),
counts AS (
  SELECT
    CASE
      WHEN total_hectares = 1 THEN 1
      WHEN total_hectares = 2 THEN 2
      WHEN total_hectares = 3 THEN 3
      WHEN total_hectares >= 5 AND total_hectares < 10 THEN 4
      WHEN total_hectares >= 10 AND total_hectares < 50 THEN 5
      WHEN total_hectares >= 50 AND total_hectares < 100 THEN 6
      WHEN total_hectares >= 100 THEN 7
      ELSE NULL
    END AS ordre,
    count(*)::integer AS nombre_clients
  FROM public.clients
  WHERE coalesce(statut_global, statut) <> 'supprime'
    AND total_hectares IS NOT NULL
    AND total_hectares > 0
  GROUP BY 1
)
SELECT b.ordre, b.libelle, coalesce(c.nombre_clients, 0)::integer AS nombre_clients
FROM buckets b
LEFT JOIN counts c ON c.ordre = b.ordre
ORDER BY b.ordre;

GRANT SELECT ON public.v_clients_par_superficie TO authenticated;

COMMIT;


-- MIGRATION 20261002164707 | finance_commissions_dg_20261002

-- Direction générale
insert into public.role_permissions (role_code, permission_code)
select 'dg', permission_code
from public.role_permissions
where role_code='super_admin'
on conflict (role_code, permission_code) do nothing;

-- Profil métier du technicien terrain, en attente de rattachement à son compte d'authentification.
do $$
declare
  v_technicien uuid;
begin
  select id into v_technicien
  from public.profiles
  where lower(trim(nom_complet)) = lower('YAO KONAN JEAN-MARIE')
  limit 1;

  if v_technicien is null then
    insert into public.profiles (nom_complet, poste, relation_rh, actif)
    values ('YAO KONAN JEAN-MARIE', 'Technicien', 'Employé', true)
    returning id into v_technicien;
  end if;

  -- Les interventions techniques réalisées ont déjà été payées,
  -- sauf TIONON MADOU : sa commission reste à payer.
  insert into public.commissions
    (profile_id, plantation_id, client_id, type_commission, montant_base, taux_commission,
     montant_commission, periode, date_calcul, statut)
  select
    v_technicien,
    p.id,
    p.client_id,
    'technique',
    5000,
    0,
    5000,
    coalesce(p.date_plantation, current_date),
    now(),
    case when upper(trim(c.nom_complet)) = 'TIONON MADOU' then 'validee' else 'payee' end
  from public.plantations p
  join public.clients c on c.id=p.client_id
  where upper(trim(c.nom_complet)) in (
    'DADODOUE DARIUS',
    'YAO KONAN EMMANUEL',
    'ZAGBLE BOLOU JEAN-JACQUES',
    'TIONON MADOU'
  )
  and exists (
    select 1
    from public.interventions_techniques i
    where i.client_id=p.client_id
      and i.statut='realisee'
      and i.type_intervention='mise_en_terre'
  )
  and not exists (
    select 1
    from public.commissions cx
    where cx.profile_id=v_technicien
      and cx.client_id=p.client_id
      and cx.type_commission='technique'
      and cx.plantation_id=p.id
  );
end $$;

create index if not exists idx_commissions_profile_type_statut
  on public.commissions(profile_id, type_commission, statut);

create index if not exists idx_interventions_techniques_client_statut_type
  on public.interventions_techniques(client_id, statut, type_intervention);


-- MIGRATION 20261002164843 | auto_commission_technique_mise_en_terre_20261002

create or replace function public.generer_commission_technique_mise_en_terre()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_client_id uuid;
  v_plantation_id uuid;
  v_profile_id uuid;
begin
  if new.statut <> 'realisee' or new.type_intervention <> 'mise_en_terre' then
    return new;
  end if;

  v_client_id := new.client_id;
  v_plantation_id := new.plantation_id;

  if v_plantation_id is null and v_client_id is not null then
    select p.id into v_plantation_id
    from public.plantations p
    where p.client_id = v_client_id
    order by p.date_plantation desc nulls last, p.created_at desc
    limit 1;
  end if;

  if new.agent_technique_id is not null then
    v_profile_id := new.agent_technique_id;
  else
    select id into v_profile_id
    from public.profiles
    where lower(trim(nom_complet)) = lower('YAO KONAN JEAN-MARIE')
    limit 1;
  end if;

  if v_profile_id is null or v_client_id is null then
    return new;
  end if;

  if not exists (
    select 1 from public.commissions c
    where c.profile_id = v_profile_id
      and c.client_id = v_client_id
      and c.type_commission = 'technique'
      and (
        (v_plantation_id is not null and c.plantation_id = v_plantation_id)
        or (v_plantation_id is null and c.plantation_id is null)
      )
  ) then
    insert into public.commissions
      (profile_id, plantation_id, client_id, type_commission, montant_base,
       taux_commission, montant_commission, periode, date_calcul, statut)
    values
      (v_profile_id, v_plantation_id, v_client_id, 'technique', 5000,
       0, 5000, coalesce(new.date_intervention, current_date), now(), 'validee');
  end if;

  return new;
end;
$$;

create or replace function public.generer_commission_technique_a_la_creation_plantation()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_profile_id uuid;
  v_client_id uuid;
begin
  v_client_id := new.client_id;
  if v_client_id is null then return new; end if;

  select i.agent_technique_id into v_profile_id
  from public.interventions_techniques i
  where i.client_id = v_client_id
    and i.type_intervention = 'mise_en_terre'
    and i.statut = 'realisee'
  order by i.date_intervention desc nulls last, i.created_at desc
  limit 1;

  if v_profile_id is null then
    select id into v_profile_id
    from public.profiles
    where lower(trim(nom_complet)) = lower('YAO KONAN JEAN-MARIE')
    limit 1;
  end if;

  if v_profile_id is null then return new; end if;

  if not exists (
    select 1 from public.commissions c
    where c.profile_id = v_profile_id
      and c.client_id = v_client_id
      and c.type_commission = 'technique'
      and c.plantation_id = new.id
  ) then
    insert into public.commissions
      (profile_id, plantation_id, client_id, type_commission, montant_base,
       taux_commission, montant_commission, periode, date_calcul, statut)
    values
      (v_profile_id, new.id, v_client_id, 'technique', 5000,
       0, 5000, coalesce(new.date_plantation, current_date), now(), 'validee');
  end if;

  return new;
end;
$$;

drop trigger if exists trg_commission_technique_mise_en_terre on public.interventions_techniques;
create trigger trg_commission_technique_mise_en_terre
after insert or update of statut, type_intervention, plantation_id, agent_technique_id
on public.interventions_techniques
for each row execute function public.generer_commission_technique_mise_en_terre();

drop trigger if exists trg_commission_technique_creation_plantation on public.plantations;
create trigger trg_commission_technique_creation_plantation
after insert or update of client_id
on public.plantations
for each row execute function public.generer_commission_technique_a_la_creation_plantation();


-- MIGRATION 20261002174413 | 20261002_forms_validation_geo_cascade_hardening

BEGIN;

-- 1) Référentiel géographique canonique : réactiver uniquement les entités
-- portant le code officiel canonique. Les anciennes lignes sans code restent inactives.
UPDATE public.districts
SET est_actif = true
WHERE code IS NOT NULL;

UPDATE public.regions
SET est_active = true
WHERE code IS NOT NULL;

UPDATE public.departements
SET est_actif = true
WHERE code IS NOT NULL;

UPDATE public.sous_prefectures
SET est_active = true,
    sp_assigned_at = COALESCE(sp_assigned_at, now())
WHERE code_sp IS NOT NULL;

-- 2) Normalisation des valeurs venant des formulaires.
CREATE OR REPLACE FUNCTION public.normalize_lead_form_values()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  NEW.nom := NULLIF(btrim(NEW.nom), '');
  NEW.prenoms := NULLIF(btrim(NEW.prenoms), '');
  NEW.telephone := NULLIF(btrim(NEW.telephone), '');
  NEW.whatsapp := NULLIF(btrim(NEW.whatsapp), '');
  NEW.email := NULLIF(lower(btrim(NEW.email)), '');

  IF NEW.source IS NULL OR btrim(NEW.source) = '' THEN
    NEW.source := 'formulaire_public';
  ELSE
    NEW.source := CASE lower(regexp_replace(btrim(NEW.source), '[[:space:]-]+', '_', 'g'))
      WHEN 'formulaire_public' THEN 'formulaire_public'
      WHEN 'site_web' THEN 'site_web'
      WHEN 'landing' THEN 'landing'
      WHEN 'reseaux_sociaux' THEN 'reseaux_sociaux'
      WHEN 'commercial_terrain' THEN 'commercial_terrain'
      WHEN 'reference' THEN 'reference'
      WHEN 'referral' THEN 'reference'
      WHEN 'autre' THEN 'autre'
      ELSE 'autre'
    END;
  END IF;

  IF NEW.mode_contact_prefere IS NOT NULL THEN
    NEW.mode_contact_prefere := CASE lower(regexp_replace(btrim(NEW.mode_contact_prefere), '[[:space:]-]+', '_', 'g'))
      WHEN 'appel' THEN 'appel'
      WHEN 'telephone' THEN 'appel'
      WHEN 'whatsapp' THEN 'whatsapp'
      WHEN 'peu_importe' THEN 'peu_importe'
      WHEN 'nimporte' THEN 'peu_importe'
      ELSE 'peu_importe'
    END;
  END IF;

  IF NEW.creneau_prefere IS NOT NULL THEN
    NEW.creneau_prefere := CASE lower(
      translate(regexp_replace(btrim(NEW.creneau_prefere), '[[:space:]-]+', '_', 'g'),
        'ÀÂÄÇÉÈÊËÎÏÔÖÙÛÜŸàâäçéèêëîïôöùûüÿ',
        'AAACEEEEIIOOUUUYaaaceeeeiioouuu y')
    )
      WHEN '08_10' THEN '08_10'
      WHEN '10_12' THEN '10_12'
      WHEN '12_14' THEN '12_14'
      WHEN '14_16' THEN '14_16'
      WHEN '16_18' THEN '16_18'
      WHEN 'matin' THEN 'matin'
      WHEN 'apres_midi' THEN 'apres_midi'
      WHEN 'apres_midi_' THEN 'apres_midi'
      WHEN 'soir' THEN 'soir'
      ELSE NEW.creneau_prefere
    END;
  END IF;

  IF NEW.delai_demarrage IS NOT NULL THEN
    NEW.delai_demarrage := CASE lower(regexp_replace(btrim(NEW.delai_demarrage), '[[:space:]-]+', '_', 'g'))
      WHEN 'immediat' THEN 'immediat'
      WHEN 'des_que_possible' THEN 'immediat'
      WHEN '3_mois' THEN '3_mois'
      WHEN '1_3_mois' THEN '3_mois'
      WHEN '6_mois' THEN '6_mois'
      WHEN '3_6_mois' THEN '6_mois'
      WHEN '12_mois' THEN '12_mois'
      WHEN '6_12_mois' THEN '12_mois'
      WHEN 'plus_tard' THEN 'plus_tard'
      WHEN 'rappel' THEN 'rappel'
      ELSE 'plus_tard'
    END;
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_normalize_lead_form_values ON public.leads;
CREATE TRIGGER trg_normalize_lead_form_values
BEFORE INSERT OR UPDATE ON public.leads
FOR EACH ROW
EXECUTE FUNCTION public.normalize_lead_form_values();

-- 3) Les valeurs réellement utilisées par l'interface sont acceptées.
ALTER TABLE public.leads DROP CONSTRAINT IF EXISTS leads_creneau_prefere_check;
ALTER TABLE public.leads ADD CONSTRAINT leads_creneau_prefere_check
CHECK (
  creneau_prefere IS NULL OR
  creneau_prefere = ANY (ARRAY[
    '08_10','10_12','12_14','14_16','16_18',
    'matin','apres_midi','soir'
  ])
);

ALTER TABLE public.leads DROP CONSTRAINT IF EXISTS leads_delai_demarrage_check;
ALTER TABLE public.leads ADD CONSTRAINT leads_delai_demarrage_check
CHECK (
  delai_demarrage IS NULL OR
  delai_demarrage = ANY (ARRAY[
    'immediat','3_mois','6_mois','12_mois','plus_tard','rappel'
  ])
);

ALTER TABLE public.leads DROP CONSTRAINT IF EXISTS leads_mode_contact_prefere_check;
ALTER TABLE public.leads ADD CONSTRAINT leads_mode_contact_prefere_check
CHECK (
  mode_contact_prefere IS NULL OR
  mode_contact_prefere = ANY (ARRAY['appel','whatsapp','peu_importe'])
);

-- 4) Le formulaire public ne doit pas être rejeté simplement parce qu'une
-- valeur source légitime est envoyée par l'interface.
DROP POLICY IF EXISTS "Anon can insert leads" ON public.leads;
CREATE POLICY "Anon can insert leads"
ON public.leads
FOR INSERT
TO anon
WITH CHECK (
  statut = 'nouveau'
  AND assigned_to IS NULL
  AND client_id IS NULL
  AND converti_at IS NULL
  AND created_by IS NULL
  AND prochaine_relance_at IS NULL
  AND nom IS NOT NULL
  AND length(btrim(nom)) BETWEEN 2 AND 120
  AND prenoms IS NOT NULL
  AND length(btrim(prenoms)) BETWEEN 2 AND 120
  AND telephone IS NOT NULL
  AND length(btrim(telephone)) BETWEEN 6 AND 30
  AND (email IS NULL OR email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}$')
  AND source = ANY (ARRAY[
    'formulaire_public','reseaux_sociaux','site_web',
    'commercial_terrain','reference','autre'
  ])
);

COMMIT;


-- MIGRATION 20261002174436 | 20261002_fix_lead_label_normalization
CREATE OR REPLACE FUNCTION public.normalize_lead_form_values()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  NEW.nom := NULLIF(btrim(NEW.nom), '');
  NEW.prenoms := NULLIF(btrim(NEW.prenoms), '');
  NEW.telephone := NULLIF(btrim(NEW.telephone), '');
  NEW.whatsapp := NULLIF(btrim(NEW.whatsapp), '');
  NEW.email := NULLIF(lower(btrim(NEW.email)), '');

  NEW.source := CASE lower(btrim(COALESCE(NEW.source, 'formulaire_public')))
    WHEN 'formulaire_public' THEN 'formulaire_public'
    WHEN 'site_web' THEN 'site_web'
    WHEN 'landing' THEN 'landing'
    WHEN 'reseaux_sociaux' THEN 'reseaux_sociaux'
    WHEN 'réseaux sociaux' THEN 'reseaux_sociaux'
    WHEN 'commercial_terrain' THEN 'commercial_terrain'
    WHEN 'commercial terrain' THEN 'commercial_terrain'
    WHEN 'reference' THEN 'reference'
    WHEN 'référence' THEN 'reference'
    WHEN 'referral' THEN 'reference'
    WHEN 'autre' THEN 'autre'
    ELSE 'autre'
  END;

  IF NEW.mode_contact_prefere IS NOT NULL THEN
    NEW.mode_contact_prefere := CASE lower(btrim(NEW.mode_contact_prefere))
      WHEN 'appel' THEN 'appel'
      WHEN 'téléphone' THEN 'appel'
      WHEN 'telephone' THEN 'appel'
      WHEN 'whatsapp' THEN 'whatsapp'
      WHEN 'peu importe' THEN 'peu_importe'
      WHEN 'peu_importe' THEN 'peu_importe'
      ELSE 'peu_importe'
    END;
  END IF;

  IF NEW.creneau_prefere IS NOT NULL THEN
    NEW.creneau_prefere := CASE lower(btrim(NEW.creneau_prefere))
      WHEN '08_10' THEN '08_10'
      WHEN '08-10' THEN '08_10'
      WHEN '08h-10h' THEN '08_10'
      WHEN '10_12' THEN '10_12'
      WHEN '10-12' THEN '10_12'
      WHEN '10h-12h' THEN '10_12'
      WHEN '12_14' THEN '12_14'
      WHEN '12-14' THEN '12_14'
      WHEN '12h-14h' THEN '12_14'
      WHEN '14_16' THEN '14_16'
      WHEN '14-16' THEN '14_16'
      WHEN '14h-16h' THEN '14_16'
      WHEN '16_18' THEN '16_18'
      WHEN '16-18' THEN '16_18'
      WHEN '16h-18h' THEN '16_18'
      WHEN 'matin' THEN 'matin'
      WHEN 'après-midi' THEN 'apres_midi'
      WHEN 'apres-midi' THEN 'apres_midi'
      WHEN 'apres_midi' THEN 'apres_midi'
      WHEN 'soir' THEN 'soir'
      ELSE NEW.creneau_prefere
    END;
  END IF;

  IF NEW.delai_demarrage IS NOT NULL THEN
    NEW.delai_demarrage := CASE lower(btrim(NEW.delai_demarrage))
      WHEN 'immediat' THEN 'immediat'
      WHEN 'immédiat' THEN 'immediat'
      WHEN 'dès que possible' THEN 'immediat'
      WHEN 'des que possible' THEN 'immediat'
      WHEN 'des_que_possible' THEN 'immediat'
      WHEN '3 mois' THEN '3_mois'
      WHEN '3_mois' THEN '3_mois'
      WHEN '1 à 3 mois' THEN '3_mois'
      WHEN '1_3_mois' THEN '3_mois'
      WHEN '6 mois' THEN '6_mois'
      WHEN '6_mois' THEN '6_mois'
      WHEN '3 à 6 mois' THEN '6_mois'
      WHEN '3_6_mois' THEN '6_mois'
      WHEN '12 mois' THEN '12_mois'
      WHEN '12_mois' THEN '12_mois'
      WHEN '6 à 12 mois' THEN '12_mois'
      WHEN '6_12_mois' THEN '12_mois'
      WHEN 'plus tard' THEN 'plus_tard'
      WHEN 'plus_tard' THEN 'plus_tard'
      WHEN 'rappel' THEN 'rappel'
      ELSE 'plus_tard'
    END;
  END IF;

  RETURN NEW;
END;
$function$;

-- MIGRATION 20261002175515 | crm_coherence_monnaie_permissions_20261002

-- 1) DG = administrateur global au niveau DB/RLS
create or replace function private.is_global_admin(_user_id uuid)
returns boolean language sql stable security definer set search_path to ''
as $$ select exists(
  select 1 from public.user_roles
  where user_id=_user_id and role in ('super_admin','pdg','dg')
); $$;

create or replace function private.is_admin(_user_id uuid)
returns boolean language sql stable security definer set search_path to ''
as $$ select exists(
  select 1 from public.user_roles
  where user_id=_user_id and role in ('super_admin','pdg','dg','responsable_operations')
); $$;

create or replace function private.is_staff(_user_id uuid)
returns boolean language sql stable security definer set search_path to ''
as $$ select exists(
  select 1 from public.user_roles
  where user_id=_user_id and role in (
    'super_admin','pdg','dg','responsable_operations','comptable','commercial',
    'service_client','responsable_commercial','assistant_administratif',
    'chef_equipe_commercial','chef_equipe_technique','technicien',
    'chef_equipe_service_client','associe_actionnaire'
  )
); $$;

-- 2) Leads : tout membre du personnel peut créer son propre prospect,
-- l'affectation peut rester vide jusqu'à une affectation ultérieure.
drop policy if exists "Staff create owned leads" on public.leads;
create policy "Staff create owned leads" on public.leads
for insert to authenticated
with check (
  private.is_staff(auth.uid())
  and created_by = auth.uid()
  and (assigned_to is null or assigned_to = auth.uid() or private.can_supervise_leads(auth.uid()))
);

-- 3) Monnaie client : journal comptable des crédits/débits internes.
create table if not exists public.client_monnaie_mouvements (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.clients(id) on delete cascade,
  paiement_source_id uuid references public.paiements(id) on delete set null,
  paiement_rachats_id uuid references public.paiements(id) on delete set null,
  type_mouvement text not null check (type_mouvement in ('credit','debit')),
  montant numeric(14,2) not null check (montant > 0),
  taux_journalier numeric(14,4) not null check (taux_journalier > 0),
  jours_equivalents integer not null default 0 check (jours_equivalents >= 0),
  motif text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create index if not exists idx_client_monnaie_client_created
on public.client_monnaie_mouvements(client_id, created_at desc);

create unique index if not exists uq_client_monnaie_credit_payment
on public.client_monnaie_mouvements(paiement_source_id)
where type_mouvement='credit' and paiement_source_id is not null;

create or replace view public.v_monnaie_clients as
select
  c.id as client_id,
  coalesce(sum(case when m.type_mouvement='credit' then m.montant else -m.montant end),0)::numeric(14,2) as monnaie_client
from public.clients c
left join public.client_monnaie_mouvements m on m.client_id=c.id
group by c.id;

create or replace function public.calculer_monnaie_client_paiement()
returns trigger language plpgsql set search_path=public
as $$
declare
  v_rate numeric;
  v_amount numeric;
  v_days integer;
  v_surplus numeric;
begin
  if new.statut <> 'valide' then return new; end if;
  if coalesce(new.est_paiement_initial,false) then return new; end if;
  if coalesce(new.est_depot_initial,false) then return new; end if;
  if exists(select 1 from public.client_monnaie_mouvements where paiement_source_id=new.id and type_mouvement='credit') then return new; end if;

  select coalesce(
    nullif(cl.taux_journalier_ha,0),
    case when coalesce(cl.mensualite_montant,0)>0 then cl.mensualite_montant/30 else 0 end
  ) into v_rate
  from public.clients cl where cl.id=new.client_id;

  v_amount := coalesce(new.montant_paye,new.montant,0);
  if v_rate is null or v_rate <= 0 or v_amount <= 0 then return new; end if;

  v_days := floor(v_amount / v_rate);
  v_surplus := round(v_amount - (v_days * v_rate), 2);

  if v_surplus > 0 then
    insert into public.client_monnaie_mouvements
      (client_id,paiement_source_id,type_mouvement,montant,taux_journalier,jours_equivalents,motif,created_by)
    values
      (new.client_id,new.id,'credit',v_surplus,v_rate,0,'Surplus de paiement',new.created_by);
  end if;

  return new;
end $$;

drop trigger if exists trg_calcul_monnaie_client on public.paiements;
create trigger trg_calcul_monnaie_client
after insert or update of statut,montant,montant_paye,est_paiement_initial,est_depot_initial
on public.paiements
for each row execute function public.calculer_monnaie_client_paiement();

-- 4) Fonction de rachat de monnaie : convertit la monnaie en jours de couverture.
create or replace function public.rachater_monnaie_client(
  p_client_id uuid,
  p_jours integer
)
returns jsonb
language plpgsql
security definer
set search_path=public
as $$
declare
  v_rate numeric;
  v_balance numeric;
  v_debit numeric;
  v_days integer;
begin
  if p_jours is null or p_jours <= 0 then
    raise exception 'Nombre de jours invalide';
  end if;

  select coalesce(nullif(c.taux_journalier_ha,0),
                  case when coalesce(c.mensualite_montant,0)>0 then c.mensualite_montant/30 else 0 end)
    into v_rate
  from public.clients c where c.id=p_client_id;

  if v_rate is null or v_rate <= 0 then raise exception 'Taux journalier indisponible pour ce client'; end if;

  select coalesce(monnaie_client,0) into v_balance
  from public.v_monnaie_clients where client_id=p_client_id;

  v_debit := round(p_jours*v_rate,2);
  if v_debit > v_balance then raise exception 'Monnaie client insuffisante'; end if;

  insert into public.client_monnaie_mouvements
    (client_id,type_mouvement,montant,taux_journalier,jours_equivalents,motif,created_by)
  values
    (p_client_id,'debit',v_debit,v_rate,p_jours,'Rachat de monnaie client',auth.uid());

  return jsonb_build_object(
    'client_id',p_client_id,
    'jours',p_jours,
    'taux_journalier',v_rate,
    'montant_utilise',v_debit,
    'monnaie_restante',round(v_balance-v_debit,2)
  );
end $$;

-- 5) RLS monnaie : le client lui-même lit son solde ; le personnel peut gérer le suivi.
alter table public.client_monnaie_mouvements enable row level security;
drop policy if exists "Client monnaie read own" on public.client_monnaie_mouvements;
create policy "Client monnaie read own" on public.client_monnaie_mouvements
for select to authenticated
using (
  exists(select 1 from public.clients c where c.id=client_id and c.user_id=auth.uid())
  or private.is_staff(auth.uid())
);
drop policy if exists "Staff manage client monnaie" on public.client_monnaie_mouvements;
create policy "Staff manage client monnaie" on public.client_monnaie_mouvements
for all to authenticated
using (private.is_admin(auth.uid()) or private.is_finance_staff(auth.uid()))
with check (private.is_admin(auth.uid()) or private.is_finance_staff(auth.uid()));

-- 6) Permissions métiers manquantes dans la base.
insert into public.role_permissions(role_code,permission_code)
select r.role_code,p.permission_code
from (values
  ('service_client'),('chef_equipe_service_client'),('commercial'),('chef_equipe_commercial'),
  ('technicien'),('chef_equipe_technique'),('responsable_commercial'),('responsable_operations'),
  ('comptable'),('assistant_administratif'),('associe_actionnaire')
) r(role_code)
cross join (values
  ('leads.create'),('leads.view'),('leads.update'),
  ('clients.view'),('clients.create'),('clients.update'),
  ('plantations.view'),('documents.view'),('documents.upload'),
  ('tickets.view'),('tickets.create'),('tickets.update'),
  ('paiements.view'),('paiements.record'),
  ('commissions.view'),('portefeuilles.view')
) p(permission_code)
where
  (r.role_code='service_client' and p.permission_code in ('leads.create','leads.view','clients.view','clients.update','tickets.view','tickets.create','tickets.update','paiements.view','paiements.record'))
  or (r.role_code='chef_equipe_service_client')
  or (r.role_code='commercial' and p.permission_code in ('leads.create','leads.view','leads.update','clients.view','clients.create','clients.update','plantations.view','documents.view','documents.upload','commissions.view','portefeuilles.view'))
  or (r.role_code='chef_equipe_commercial')
  or (r.role_code='technicien' and p.permission_code in ('clients.view','plantations.view','documents.view','documents.upload','tickets.view','tickets.create','tickets.update','commissions.view','portefeuilles.view'))
  or (r.role_code='chef_equipe_technique')
  or (r.role_code='responsable_commercial')
  or (r.role_code='responsable_operations')
  or (r.role_code='comptable')
  or (r.role_code='assistant_administratif' and p.permission_code in ('leads.create','leads.view','clients.view','clients.create','clients.update','documents.view','documents.upload'))
  or (r.role_code='associe_actionnaire' and p.permission_code in ('leads.view','clients.view','plantations.view','paiements.view','documents.view','commissions.view','portefeuilles.view'))
on conflict (role_code,permission_code) do nothing;


-- MIGRATION 20261002175520 | monnaie_client_security_and_alias_20261002
alter view public.v_monnaie_clients set (security_invoker=true);
create or replace function public.racheter_monnaie_client(p_client_id uuid,p_jours integer)
returns jsonb language sql security definer set search_path=public
as $$ select public.rachater_monnaie_client(p_client_id,p_jours); $$;

-- MIGRATION 20261002175553 | client_status_business_20261002

update public.clients set statut_global='a_jour' where statut_global='actif';

create or replace function public.actualiser_statut_client(p_client_id uuid)
returns text language plpgsql set search_path=public as $$
declare v_status text; v_reste numeric; v_retard integer; v_compte boolean;
begin
  select compte_actif, coalesce(reste_a_payer,0), coalesce(jours_retard,0)
  into v_compte,v_reste,v_retard
  from public.v_client_synthese where client_id=p_client_id;

  if coalesce(v_compte,false)=false then v_status:='ferme';
  elsif exists(select 1 from public.clients where id=p_client_id and statut_global='suspendu') then v_status:='suspendu';
  elsif v_retard>0 then v_status:='retard';
  else v_status:='a_jour';
  end if;

  update public.clients set statut_global=v_status where id=p_client_id;
  return v_status;
end $$;

create or replace function public.trg_actualiser_statut_client()
returns trigger language plpgsql set search_path=public as $$
begin
  perform public.actualiser_statut_client(coalesce(new.client_id,old.client_id));
  return coalesce(new,old);
end $$;

drop trigger if exists trg_actualiser_statut_client_paiement on public.paiements;
create trigger trg_actualiser_statut_client_paiement
after insert or update of statut,montant,montant_paye,date_paiement,date_echeance
on public.paiements for each row execute function public.trg_actualiser_statut_client();


-- MIGRATION 20261002175615 | client_financial_parameters_20261002

create or replace function public.recalculer_parametres_financiers_client(p_client_id uuid)
returns void language plpgsql set search_path=public as $$
declare
  v_initial numeric := 0;
  v_monthly numeric := 0;
  v_duration integer := 36;
  v_ha numeric := 0;
  v_total numeric := 0;
  v_daily numeric := 0;
begin
  select
    coalesce(c.paiement_initial_montant,0),
    coalesce(c.mensualite_montant,0),
    coalesce(nullif(o.duree_paiement_mois,0),36),
    coalesce(c.total_hectares,0)
  into v_initial,v_monthly,v_duration,v_ha
  from public.clients c
  left join public.offres o on o.id=c.offre_id
  where c.id=p_client_id;

  v_total := v_initial + (v_monthly * v_duration);
  if v_monthly > 0 and v_ha > 0 then
    v_daily := v_monthly / (30 * v_ha);
  else
    v_daily := 0;
  end if;

  update public.clients
  set montant_total_contrat=case when v_total>0 then v_total else coalesce(montant_total_contrat,0) end,
      taux_journalier_ha=v_daily,
      jours_contrat_total=case when v_total>0 and v_daily>0 then floor(v_total/v_daily) else jours_contrat_total end
  where id=p_client_id;
end $$;

select public.recalculer_parametres_financiers_client(id) from public.clients;

-- Données personnalisées déjà convenues pour les dossiers existants.
update public.clients
set montant_total_contrat=356000,
    taux_journalier_ha=116.6666667
where id_unique in ('AGC-000003','AGC-000004');

update public.clients
set montant_total_contrat=200000,
    taux_journalier_ha=0
where id_unique='AGC-000005';

update public.clients
set montant_total_contrat=317000,
    taux_journalier_ha=233.3333333
where id_unique='AGC-000006';


-- MIGRATION 20261002175619 | client_financial_parameters_trigger_20261002
create or replace function public.trg_recalculer_parametres_financiers_client()
returns trigger language plpgsql set search_path=public as $$
begin perform public.recalculer_parametres_financiers_client(new.id); return new; end $$;
drop trigger if exists trg_recalculer_parametres_financiers_client on public.clients;
create trigger trg_recalculer_parametres_financiers_client
after insert or update of offre_id,total_hectares,paiement_initial_montant,mensualite_montant
on public.clients for each row execute function public.trg_recalculer_parametres_financiers_client();

-- MIGRATION 20261002175815 | leads_create_all_staff_20261002

insert into public.role_permissions(role_code,permission_code)
select distinct role,'leads.create'
from public.user_roles
where role is not null
on conflict (role_code,permission_code) do nothing;


-- MIGRATION 20261002175824 | role_scoped_commissions_portfolios_20261002

create or replace function private.can_read_commission(_user_id uuid,_profile_id uuid,_type text)
returns boolean language sql stable security definer set search_path=''
as $$
  select
    private.is_global_admin(_user_id)
    or exists(select 1 from public.user_roles where user_id=_user_id and role in ('comptable','responsable_operations'))
    or exists(
      select 1
      from public.profiles viewer
      join public.profiles target on target.id=_profile_id
      where viewer.user_id=_user_id
        and (
          (viewer.id=target.id)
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
        )
    );
$$;

drop policy if exists "Commission scoped read" on public.commissions;
create policy "Commission scoped read" on public.commissions
for select to authenticated
using (private.can_read_commission(auth.uid(),profile_id,type_commission));

drop policy if exists "Portfolio scoped read" on public.portefeuilles;
create policy "Portfolio scoped read" on public.portefeuilles
for select to authenticated
using (
  private.is_global_admin(auth.uid())
  or exists(select 1 from public.user_roles where user_id=auth.uid() and role in ('comptable','responsable_operations'))
  or user_id=auth.uid()
  or exists(
    select 1 from public.profiles viewer join public.profiles target on target.user_id=portefeuilles.user_id
    where viewer.user_id=auth.uid()
      and viewer.equipe_id is not null
      and viewer.equipe_id=target.equipe_id
      and exists(select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('chef_equipe_commercial','chef_equipe_technique','chef_equipe_service_client'))
  )
  or exists(
    select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role='responsable_commercial'
  ) and exists(
    select 1 from public.user_roles ur where ur.user_id=portefeuilles.user_id and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial')
  )
);


-- MIGRATION 20261002175946 | technical_zone_assignment_20261002

create or replace function public.resolve_technicien_zone(p_plantation_id uuid)
returns uuid language sql stable security definer set search_path=public
as $$
  select p.id
  from public.profiles p
  join public.zone_assignments za on za.user_id=p.user_id
  where p.actif=true
    and exists(select 1 from public.user_roles ur where ur.user_id=p.user_id and ur.role='technicien')
    and (
      (za.zone_type='sous_prefecture' and za.zone_id=(select sous_prefecture_id from public.plantations where id=p_plantation_id))
      or (za.zone_type='departement' and za.zone_id=(select departement_id from public.plantations where id=p_plantation_id))
      or (za.zone_type='region' and za.zone_id=(select region_id from public.plantations where id=p_plantation_id))
      or (za.zone_type='district' and za.zone_id=(select district_id from public.plantations where id=p_plantation_id))
    )
  order by
    case za.zone_type
      when 'sous_prefecture' then 1
      when 'departement' then 2
      when 'region' then 3
      when 'district' then 4
      else 9
    end,
    p.nom_complet
  limit 1;
$$;

create or replace function public.auto_assigner_technicien_intervention()
returns trigger language plpgsql set search_path=public
as $$
declare v_agent uuid;
begin
  if new.agent_technique_id is not null then return new; end if;
  if new.plantation_id is not null then
    v_agent := public.resolve_technicien_zone(new.plantation_id);
    if v_agent is not null then new.agent_technique_id := v_agent; end if;
  end if;
  return new;
end $$;

drop trigger if exists trg_auto_assigner_technicien_intervention on public.interventions_techniques;
create trigger trg_auto_assigner_technicien_intervention
before insert on public.interventions_techniques
for each row execute function public.auto_assigner_technicien_intervention();


-- MIGRATION 20261002175958 | security_monnaie_views_functions_20261002

alter view public.v_client_synthese set (security_invoker=true);

create or replace function public.rachater_monnaie_client(p_client_id uuid,p_jours integer)
returns jsonb language plpgsql security definer set search_path=public
as $$
declare
  v_rate numeric; v_balance numeric; v_debit numeric;
begin
  if auth.uid() is null then raise exception 'Authentification requise'; end if;
  if not (
    exists(select 1 from public.clients c where c.id=p_client_id and c.user_id=auth.uid())
    or private.is_admin(auth.uid())
    or exists(select 1 from public.user_roles ur where ur.user_id=auth.uid() and ur.role in ('comptable','responsable_operations'))
  ) then
    raise exception 'Accès non autorisé';
  end if;
  if p_jours is null or p_jours <= 0 then raise exception 'Nombre de jours invalide'; end if;

  select coalesce(nullif(c.taux_journalier_ha,0),
                  case when coalesce(c.mensualite_montant,0)>0 then c.mensualite_montant/30 else 0 end)
  into v_rate from public.clients c where c.id=p_client_id;
  if v_rate is null or v_rate<=0 then raise exception 'Taux journalier indisponible pour ce client'; end if;

  select coalesce(monnaie_client,0) into v_balance from public.v_monnaie_clients where client_id=p_client_id;
  v_debit:=round(p_jours*v_rate,2);
  if v_debit>v_balance then raise exception 'Monnaie client insuffisante'; end if;

  insert into public.client_monnaie_mouvements
    (client_id,type_mouvement,montant,taux_journalier,jours_equivalents,motif,created_by)
  values(p_client_id,'debit',v_debit,v_rate,p_jours,'Rachat de monnaie client',auth.uid());

  return jsonb_build_object('client_id',p_client_id,'jours',p_jours,'taux_journalier',v_rate,'montant_utilise',v_debit,'monnaie_restante',round(v_balance-v_debit,2));
end $$;

revoke all on function public.rachater_monnaie_client(uuid,integer) from anon;
revoke all on function public.racheter_monnaie_client(uuid,integer) from anon;
revoke all on function public.resolve_technicien_zone(uuid) from anon;
grant execute on function public.rachater_monnaie_client(uuid,integer) to authenticated;
grant execute on function public.racheter_monnaie_client(uuid,integer) to authenticated;
grant execute on function public.resolve_technicien_zone(uuid) to authenticated;

create index if not exists idx_client_monnaie_created_by on public.client_monnaie_mouvements(created_by);
create index if not exists idx_client_monnaie_rachats_payment on public.client_monnaie_mouvements(paiement_rachats_id);
create index if not exists idx_portail_support_requests_assigne_a on public.portail_support_requests(assigne_a);


-- MIGRATION 20261002193329 | 20261002190000_global_access_scope_money_contracts

create or replace function private.can_access_client(_user_id uuid, _client_id uuid)
returns boolean language plpgsql security definer set search_path='' stable as $$
declare c record; p record;
begin
 if _user_id is null or _client_id is null then return false; end if;
 if private.is_global_admin(_user_id) or private.has_role(_user_id,'responsable_operations') or private.has_role(_user_id,'service_client') or private.has_role(_user_id,'chef_equipe_service_client') or private.has_role(_user_id,'comptable') then return true; end if;
 select * into c from public.clients where id=_client_id; if not found then return false; end if;
 if c.user_id=_user_id or c.created_by=_user_id then return true; end if;
 select * into p from public.profiles where user_id=_user_id limit 1; if not found then return false; end if;
 if c.district_id is not null and p.district_id=c.district_id then return true; end if;
 if c.region_id is not null and p.region_id=c.region_id then return true; end if;
 if exists(select 1 from public.zone_assignments z where z.user_id=_user_id and ((z.zone_type='district' and z.zone_id=c.district_id) or (z.zone_type='region' and z.zone_id=c.region_id) or (z.zone_type='departement' and z.zone_id=c.departement_id) or (z.zone_type='sous_prefecture' and z.zone_id=c.sous_prefecture_id))) then return true; end if;
 if p.equipe_id is not null and (private.has_role(_user_id,'chef_equipe_commercial') or private.has_role(_user_id,'chef_equipe_technique') or private.has_role(_user_id,'responsable_commercial')) then
   if exists(select 1 from public.profiles member where member.equipe_id=p.equipe_id and (member.user_id=c.created_by or (c.region_id is not null and member.region_id=c.region_id) or (c.district_id is not null and member.district_id=c.district_id) or exists(select 1 from public.zone_assignments z where z.user_id=member.user_id and ((z.zone_type='district' and z.zone_id=c.district_id) or (z.zone_type='region' and z.zone_id=c.region_id) or (z.zone_type='departement' and z.zone_id=c.departement_id) or (z.zone_type='sous_prefecture' and z.zone_id=c.sous_prefecture_id))))) then return true; end if;
 end if;
 return false;
end; $$;
revoke execute on function private.can_access_client(uuid,uuid) from public,anon; grant execute on function private.can_access_client(uuid,uuid) to authenticated;

create or replace function private.can_manage_client_money(_user_id uuid)
returns boolean language sql security definer set search_path='' stable as $$
select _user_id is not null and (private.is_global_admin(_user_id) or private.has_role(_user_id,'responsable_operations') or private.has_role(_user_id,'service_client') or private.has_role(_user_id,'chef_equipe_service_client') or private.has_role(_user_id,'comptable')); $$;
revoke execute on function private.can_manage_client_money(uuid) from public,anon; grant execute on function private.can_manage_client_money(uuid) to authenticated;

drop policy if exists "Client monnaie read own" on public.client_monnaie_mouvements;
drop policy if exists "Staff manage client monnaie" on public.client_monnaie_mouvements;
create policy "Client monnaie internal read" on public.client_monnaie_mouvements for select to authenticated using ((select private.can_manage_client_money((select auth.uid()))));
create policy "Client monnaie internal manage" on public.client_monnaie_mouvements for all to authenticated using ((select private.can_manage_client_money((select auth.uid())))) with check ((select private.can_manage_client_money((select auth.uid()))));
alter view public.v_monnaie_clients set (security_invoker=true);

drop function if exists public.rachater_monnaie_client(uuid,integer);
drop function if exists public.racheter_monnaie_client(uuid,integer);
create function public.rachater_monnaie_client(p_client_id uuid,p_jours integer)
returns numeric language plpgsql security definer set search_path='' as $$
declare rate numeric; balance numeric; amount numeric; uid uuid:=auth.uid();
begin
 if not private.can_manage_client_money(uid) then raise exception 'Opération non autorisée'; end if;
 if p_client_id is null or p_jours is null or p_jours<=0 then raise exception 'Paramètres invalides'; end if;
 select coalesce(taux_journalier_ha,0) into rate from public.clients where id=p_client_id;
 if coalesce(rate,0)<=0 then raise exception 'Tarif journalier indisponible'; end if;
 select coalesce(monnaie_client,0) into balance from public.v_monnaie_clients where client_id=p_client_id;
 amount:=rate*p_jours;
 if amount>coalesce(balance,0) then raise exception 'Monnaie client insuffisante'; end if;
 insert into public.client_monnaie_mouvements(client_id,type_mouvement,montant,taux_journalier,jours_equivalents,motif,created_by) values(p_client_id,'debit',amount,rate,p_jours,'Rachat de monnaie client',uid);
 return greatest(0,coalesce(balance,0)-amount);
end; $$;
create function public.racheter_monnaie_client(p_client_id uuid,p_jours integer)
returns numeric language sql security definer set search_path='' as $$ select public.rachater_monnaie_client(p_client_id,p_jours); $$;
revoke execute on function public.rachater_monnaie_client(uuid,integer) from public,anon; revoke execute on function public.racheter_monnaie_client(uuid,integer) from public,anon;
grant execute on function public.rachater_monnaie_client(uuid,integer) to authenticated; grant execute on function public.racheter_monnaie_client(uuid,integer) to authenticated;

drop policy if exists "Staff can view clients" on public.clients;
drop policy if exists "Staff can update clients" on public.clients;
create policy "Scoped staff can view clients" on public.clients for select to authenticated using ((select private.can_access_client((select auth.uid()),id)));
create policy "Scoped staff can update clients" on public.clients for update to authenticated using ((select private.can_access_client((select auth.uid()),id))) with check ((select private.can_access_client((select auth.uid()),id)));

drop policy if exists "Staff can view plantations" on public.plantations;
drop policy if exists "Staff can update plantations" on public.plantations;
create policy "Scoped staff can view plantations" on public.plantations for select to authenticated using ((select private.can_access_client((select auth.uid()),client_id)));
create policy "Scoped staff can update plantations" on public.plantations for update to authenticated using ((select private.can_access_client((select auth.uid()),client_id))) with check ((select private.can_access_client((select auth.uid()),client_id)));

drop policy if exists "Staff can view paiements" on public.paiements;
drop policy if exists "Staff can update paiements" on public.paiements;
create policy "Scoped staff can view paiements" on public.paiements for select to authenticated using ((select private.can_access_client((select auth.uid()),client_id)));
create policy "Scoped staff can update paiements" on public.paiements for update to authenticated using ((select private.can_access_client((select auth.uid()),client_id))) with check ((select private.can_access_client((select auth.uid()),client_id)) and ((statut is distinct from 'valide') or private.is_finance_staff((select auth.uid()))));

insert into public.districts(nom,code,est_actif) select 'Diaspora','15',true where not exists(select 1 from public.districts where lower(nom)=lower('Diaspora'));

update public.clients c set offre_id=o.id,famille_offre=o.famille_offre,formule_code=o.formule_code,formule_nom=o.formule_nom,paiement_initial_montant=o.montant_pi_par_ha*c.total_hectares,mensualite_montant=o.contribution_mensuelle_par_ha*c.total_hectares,montant_total_contrat=o.montant_total_par_ha*c.total_hectares,taux_journalier_ha=case when c.total_hectares>0 then (o.montant_total_par_ha*c.total_hectares)/(36*30*c.total_hectares) else 0 end,jours_contrat_total=36*30,updated_at=now()
from public.offres o where c.id_unique in('AGC-000001','AGC-000002') and o.formule_code='PALMINVEST' and coalesce(c.montant_total_contrat,0)=0;

drop function if exists public.recalculer_parametres_financiers_client(uuid);
create function public.recalculer_parametres_financiers_client(_client_id uuid)
returns void language plpgsql security definer set search_path='' as $$
declare c record;o record;months integer;total numeric;initial numeric;monthly numeric;daily numeric;
begin
 select * into c from public.clients where id=_client_id;if not found then return;end if; select * into o from public.offres where id=c.offre_id;
 months:=greatest(1,coalesce(o.duree_paiement_mois,36)); initial:=coalesce(c.paiement_initial_montant,0); monthly:=coalesce(c.mensualite_montant,0);
 if o.id is not null and coalesce(c.paiement_personnalise,'{}'::jsonb)='{}'::jsonb and monthly=coalesce(o.contribution_mensuelle_par_ha,0)*coalesce(c.total_hectares,0) and initial=coalesce(o.montant_pi_par_ha,0)*coalesce(c.total_hectares,0) and coalesce(o.montant_total_par_ha,0)>0 then total:=o.montant_total_par_ha*coalesce(c.total_hectares,0); else total:=initial+monthly*months; end if;
 daily:=case when coalesce(c.total_hectares,0)>0 and total>0 then total/(greatest(months,1)*30*coalesce(c.total_hectares,0)) else 0 end;
 update public.clients set montant_total_contrat=round(total,2),taux_journalier_ha=round(daily,6),jours_contrat_total=greatest(months,1)*30,updated_at=now() where id=_client_id;
end; $$;
revoke execute on function public.recalculer_parametres_financiers_client(uuid) from public,anon; grant execute on function public.recalculer_parametres_financiers_client(uuid) to authenticated;
select public.recalculer_parametres_financiers_client(id) from public.clients where coalesce(montant_total_contrat,0)=0 and offre_id is not null;

create or replace view public.v_cycle_installation_dashboard with(security_invoker=true) as select i.type_intervention,count(distinct i.client_id) filter(where lower(coalesce(i.statut,'')) in('realisee','terminee','termine','validee','valide','complete','complet','realise','achevee','acheve')) clients_realises,count(distinct i.client_id) clients_concernes from public.interventions_techniques i where i.client_id is not null group by i.type_intervention;

create index if not exists idx_clients_scope_geo on public.clients(district_id,region_id,departement_id,sous_prefecture_id);
create index if not exists idx_clients_created_by on public.clients(created_by);
create index if not exists idx_profiles_scope_geo on public.profiles(district_id,region_id,equipe_id);
create index if not exists idx_zone_assignments_user_zone on public.zone_assignments(user_id,zone_type,zone_id);
create index if not exists idx_paiements_client_scope on public.paiements(client_id,created_at desc);


-- MIGRATION 20261002193803 | 20261002193000_leads_geography
alter table public.leads add column if not exists district_id uuid references public.districts(id);
alter table public.leads add column if not exists region_id uuid references public.regions(id);
alter table public.leads add column if not exists departement_id uuid references public.departements(id);
alter table public.leads add column if not exists sous_prefecture_id uuid references public.sous_prefectures(id);
alter table public.leads add column if not exists village_id uuid references public.villages(id);
create index if not exists idx_leads_geo on public.leads(district_id,region_id,departement_id,sous_prefecture_id,village_id);

-- MIGRATION 20261002194441 | 20261002194500_geo_chain_validation
create or replace function private.validate_geo_chain(
  p_district_id uuid,p_region_id uuid,p_departement_id uuid,p_sous_prefecture_id uuid,p_village_id uuid
) returns void language plpgsql security definer set search_path='' as $$
begin
  if p_district_id is null then
    if p_region_id is not null or p_departement_id is not null or p_sous_prefecture_id is not null or p_village_id is not null then
      raise exception 'Localisation administrative invalide : le district est requis avant ses éléments enfants';
    end if;
    return;
  end if;
  if not exists(select 1 from public.v_geo_districts d where d.id=p_district_id and d.est_actif_effectif=true) then
    raise exception 'District inactif ou introuvable';
  end if;
  if p_region_id is not null and not exists(select 1 from public.v_geo_regions r where r.id=p_region_id and r.district_id=p_district_id and r.est_active_effectif=true) then
    raise exception 'Région incompatible avec le district sélectionné';
  end if;
  if p_departement_id is not null and (p_region_id is null or not exists(select 1 from public.v_geo_departements d where d.id=p_departement_id and d.region_id=p_region_id and d.est_actif_effectif=true)) then
    raise exception 'Département incompatible avec la région sélectionnée';
  end if;
  if p_sous_prefecture_id is not null and (p_departement_id is null or not exists(select 1 from public.v_geo_sous_prefectures s where s.id=p_sous_prefecture_id and s.departement_id=p_departement_id and s.est_active_effectif=true)) then
    raise exception 'Sous-préfecture incompatible avec le département sélectionné';
  end if;
  if p_village_id is not null and (p_sous_prefecture_id is null or not exists(select 1 from public.v_geo_villages v where v.id=p_village_id and v.sous_prefecture_id=p_sous_prefecture_id and v.est_actif_effectif=true)) then
    raise exception 'Village incompatible avec la sous-préfecture sélectionnée';
  end if;
end; $$;

create or replace function private.trg_validate_clients_geo() returns trigger language plpgsql security definer set search_path='' as $$ begin perform private.validate_geo_chain(new.district_id,new.region_id,new.departement_id,new.sous_prefecture_id,new.village_id); return new; end; $$;
create or replace function private.trg_validate_leads_geo() returns trigger language plpgsql security definer set search_path='' as $$ begin perform private.validate_geo_chain(new.district_id,new.region_id,new.departement_id,new.sous_prefecture_id,new.village_id); return new; end; $$;
create or replace function private.trg_validate_parcelles_geo() returns trigger language plpgsql security definer set search_path='' as $$ begin perform private.validate_geo_chain(new.district_id,new.region_id,new.departement_id,new.sous_prefecture_id,null); return new; end; $$;
create or replace function private.trg_validate_plantations_geo() returns trigger language plpgsql security definer set search_path='' as $$ begin perform private.validate_geo_chain(new.district_id,new.region_id,new.departement_id,new.sous_prefecture_id,null); return new; end; $$;
create or replace function private.trg_validate_proprietaires_geo() returns trigger language plpgsql security definer set search_path='' as $$ begin perform private.validate_geo_chain(new.district_id,new.region_id,new.departement_id,new.sous_prefecture_id,null); return new; end; $$;

drop trigger if exists trg_validate_clients_geo on public.clients;
create trigger trg_validate_clients_geo before insert or update of district_id,region_id,departement_id,sous_prefecture_id,village_id on public.clients for each row execute function private.trg_validate_clients_geo();
drop trigger if exists trg_validate_leads_geo on public.leads;
create trigger trg_validate_leads_geo before insert or update of district_id,region_id,departement_id,sous_prefecture_id,village_id on public.leads for each row execute function private.trg_validate_leads_geo();
drop trigger if exists trg_validate_parcelles_geo on public.parcelles;
create trigger trg_validate_parcelles_geo before insert or update of district_id,region_id,departement_id,sous_prefecture_id on public.parcelles for each row execute function private.trg_validate_parcelles_geo();
drop trigger if exists trg_validate_plantations_geo on public.plantations;
create trigger trg_validate_plantations_geo before insert or update of district_id,region_id,departement_id,sous_prefecture_id on public.plantations for each row execute function private.trg_validate_plantations_geo();
drop trigger if exists trg_validate_proprietaires_geo on public.proprietaires_terres;
create trigger trg_validate_proprietaires_geo before insert or update of district_id,region_id,departement_id,sous_prefecture_id on public.proprietaires_terres for each row execute function private.trg_validate_proprietaires_geo();

-- MIGRATION 20261002194505 | 20261002195000_public_lead_geo_policy
drop policy if exists "Anon can insert leads" on public.leads;
create policy "Anon can insert leads" on public.leads for insert to anon with check (
 statut='nouveau' and assigned_to is null and client_id is null and converti_at is null and created_by is null and prochaine_relance_at is null
 and district_id is not null
 and exists(select 1 from public.v_geo_districts d where d.id=leads.district_id and d.est_actif_effectif=true)
 and (region_id is null or exists(select 1 from public.v_geo_regions r where r.id=leads.region_id and r.district_id=leads.district_id and r.est_active_effectif=true))
 and (departement_id is null or exists(select 1 from public.v_geo_departements d where d.id=leads.departement_id and d.region_id=leads.region_id and d.est_actif_effectif=true))
 and (sous_prefecture_id is null or exists(select 1 from public.v_geo_sous_prefectures s where s.id=leads.sous_prefecture_id and s.departement_id=leads.departement_id and s.est_active_effectif=true))
 and (village_id is null or exists(select 1 from public.v_geo_villages v where v.id=leads.village_id and v.sous_prefecture_id=leads.sous_prefecture_id and v.est_actif_effectif=true))
 and nom is not null and length(btrim(nom)) between 2 and 120
 and prenoms is not null and length(btrim(prenoms)) between 2 and 120
 and telephone is not null and length(btrim(telephone)) between 6 and 30
 and ((email is null) or (email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\\.[A-Z]{2,}$'))
 and source=any(array['formulaire_public','reseaux_sociaux','site_web','commercial_terrain','reference','autre'])
);

-- MIGRATION 20261002194557 | 20261002200000_team_performance_scope
create or replace function private.can_view_team_performance(_user_id uuid,_team_id uuid,_team_type text)
returns boolean language plpgsql security definer set search_path='' stable as $$
declare p record;
begin
 if _user_id is null then return false; end if;
 if private.is_global_admin(_user_id) or private.has_role(_user_id,'responsable_operations') then return true; end if;
 select * into p from public.profiles where user_id=_user_id limit 1;
 if private.has_role(_user_id,'responsable_commercial') and lower(coalesce(_team_type,''))='commercial' then return true; end if;
 if p.equipe_id=_team_id and (
   (private.has_role(_user_id,'chef_equipe_commercial') and lower(coalesce(_team_type,''))='commercial') or
   (private.has_role(_user_id,'chef_equipe_technique') and lower(coalesce(_team_type,''))='technique')
 ) then return true; end if;
 return false;
end; $$;
create or replace view public.v_performance_equipes with(security_barrier=true) as
select e.id,e.nom,e.type_equipe,e.region_id,
       case when lower(coalesce(e.type_equipe,'')) like '%commercial%' then
         (select count(*) from public.clients c join public.profiles p on p.user_id=c.created_by where p.equipe_id=e.id)
       else 0 end as clients,
       case when lower(coalesce(e.type_equipe,'')) like '%commercial%' then
         coalesce((select sum(coalesce(c.total_hectares,0)) from public.clients c join public.profiles p on p.user_id=c.created_by where p.equipe_id=e.id),0)
       else 0 end as hectares,
       case when lower(coalesce(e.type_equipe,'')) like '%technique%' then
         (select count(*) from public.interventions_techniques i join public.profiles p on p.id=i.agent_technique_id where p.equipe_id=e.id)
       else 0 end as interventions
from public.equipes e
where e.actif=true and private.can_view_team_performance(auth.uid(),e.id,e.type_equipe);
grant select on public.v_performance_equipes to authenticated;

-- MIGRATION 20261002194646 | 20261002201500_technical_intervention_scope
drop policy if exists "Technical staff read interventions" on public.interventions_techniques;
create policy "Technical staff read scoped interventions" on public.interventions_techniques for select to authenticated using (
  private.is_global_admin(auth.uid())
  or private.has_role(auth.uid(),'responsable_operations')
  or (
    (private.has_role(auth.uid(),'technicien') or private.has_role(auth.uid(),'chef_equipe_technique'))
    and (
      (agent_technique_id is not null and exists(select 1 from public.profiles p where p.id=interventions_techniques.agent_technique_id and p.user_id=auth.uid()))
      or (client_id is not null and private.can_access_client(auth.uid(),client_id))
    )
  )
);

-- MIGRATION 20261002195134 | 20261002195500_profile_access_identity_storage_hardening
-- 20261002195500: verrouillage des profils utilisateurs, identité recto/verso et stockage administré
alter table public.profiles
  add column if not exists piece_identite_recto_url text,
  add column if not exists piece_identite_verso_url text,
  add column if not exists piece_identite_page_principale_url text;

update public.profiles
set piece_identite_recto_url = coalesce(piece_identite_recto_url, piece_identite_url)
where piece_identite_url is not null
  and piece_identite_recto_url is null;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values
  ('photos-profils','photos-profils',false,5242880,array['image/jpeg','image/png','image/webp']),
  ('pieces-identite','pieces-identite',false,10485760,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict(id) do update set
  public=false,
  file_size_limit=excluded.file_size_limit,
  allowed_mime_types=excluded.allowed_mime_types;

-- Un utilisateur connecté ne modifie jamais son propre profil.
drop policy if exists "Users update own profile" on public.profiles;
create policy "Admins update profiles"
on public.profiles for update to authenticated
using (private.is_admin((select auth.uid())))
with check (private.is_admin((select auth.uid())));

-- Les photos de profil sont administrées uniquement par les rôles administratifs.
drop policy if exists "Users manage own profile photo paths" on storage.objects;
drop policy if exists "Users manage own profile photo paths v2" on storage.objects;
drop policy if exists "Users upload own profile photo" on storage.objects;
drop policy if exists "Users update own profile photo" on storage.objects;
drop policy if exists "Users delete own profile photo" on storage.objects;
drop policy if exists "Authenticated upload own business files" on storage.objects;
drop policy if exists "Owners update business files" on storage.objects;
drop policy if exists "Owners delete business files" on storage.objects;
drop policy if exists "Staff read business files" on storage.objects;

create policy "Admin upload profile photos"
on storage.objects for insert to authenticated
with check (
  bucket_id='photos-profils'
  and private.is_admin((select auth.uid()))
);

create policy "Admin update profile photos"
on storage.objects for update to authenticated
using (bucket_id='photos-profils' and private.is_admin((select auth.uid())))
with check (bucket_id='photos-profils' and private.is_admin((select auth.uid())));

create policy "Admin delete profile photos"
on storage.objects for delete to authenticated
using (bucket_id='photos-profils' and private.is_admin((select auth.uid())));

create policy "Staff read business files excluding profile photos"
on storage.objects for select to authenticated
using (
  bucket_id = any(array['documents','documents-fonciers','photos-plantations','pieces-identite','preuves-paiement'])
  and private.is_staff((select auth.uid()))
);

create policy "Staff upload business files excluding profile photos"
on storage.objects for insert to authenticated
with check (
  bucket_id = any(array['documents','documents-fonciers','photos-plantations','pieces-identite','preuves-paiement'])
  and private.is_staff((select auth.uid()))
  and not (bucket_id='pieces-identite' and (storage.foldername(name))[1]='profiles')
);

create policy "Staff update business files excluding profile photos"
on storage.objects for update to authenticated
using (
  bucket_id = any(array['documents','documents-fonciers','photos-plantations','pieces-identite','preuves-paiement'])
  and private.is_staff((select auth.uid()))
  and not (bucket_id='pieces-identite' and (storage.foldername(name))[1]='profiles')
)
with check (
  bucket_id = any(array['documents','documents-fonciers','photos-plantations','pieces-identite','preuves-paiement'])
  and private.is_staff((select auth.uid()))
  and not (bucket_id='pieces-identite' and (storage.foldername(name))[1]='profiles')
);

create policy "Staff delete business files excluding profile photos"
on storage.objects for delete to authenticated
using (
  bucket_id = any(array['documents','documents-fonciers','photos-plantations','pieces-identite','preuves-paiement'])
  and private.is_staff((select auth.uid()))
  and not (bucket_id='pieces-identite' and (storage.foldername(name))[1]='profiles')
);

-- Pièces d'identité des comptes utilisateurs : administration uniquement.
create policy "Admin profile identity read"
on storage.objects for select to authenticated
using (
  bucket_id='pieces-identite'
  and (storage.foldername(name))[1]='profiles'
  and private.is_admin((select auth.uid()))
);

create policy "Admin profile identity upload"
on storage.objects for insert to authenticated
with check (
  bucket_id='pieces-identite'
  and (storage.foldername(name))[1]='profiles'
  and private.is_admin((select auth.uid()))
);

create policy "Admin profile identity update"
on storage.objects for update to authenticated
using (
  bucket_id='pieces-identite'
  and (storage.foldername(name))[1]='profiles'
  and private.is_admin((select auth.uid()))
)
with check (
  bucket_id='pieces-identite'
  and (storage.foldername(name))[1]='profiles'
  and private.is_admin((select auth.uid()))
);

create policy "Admin profile identity delete"
on storage.objects for delete to authenticated
using (
  bucket_id='pieces-identite'
  and (storage.foldername(name))[1]='profiles'
  and private.is_admin((select auth.uid()))
);

create policy "Users read own profile identity"
on storage.objects for select to authenticated
using (
  bucket_id='pieces-identite'
  and (storage.foldername(name))[1]='profiles'
  and (storage.foldername(name))[2]=(select auth.uid())::text
);

-- Les anciens chemins de pièces d'identité restent lisibles par le personnel,
-- mais ne peuvent plus être écrits via la politique générique lorsqu'ils ciblent profiles/.
drop policy if exists "Staff read private identity docs" on storage.objects;
drop policy if exists "Staff upload private identity docs" on storage.objects;
drop policy if exists "Staff update private identity docs" on storage.objects;
drop policy if exists "Staff delete private identity docs" on storage.objects;

create policy "Staff read private identity docs"
on storage.objects for select to authenticated
using (
  bucket_id='pieces-identite'
  and private.is_staff((select auth.uid()))
  and (storage.foldername(name))[1] <> 'profiles'
);

create policy "Staff upload private identity docs"
on storage.objects for insert to authenticated
with check (
  bucket_id='pieces-identite'
  and private.is_staff((select auth.uid()))
  and (storage.foldername(name))[1] <> 'profiles'
);

create policy "Staff update private identity docs"
on storage.objects for update to authenticated
using (
  bucket_id='pieces-identite'
  and private.is_staff((select auth.uid()))
  and (storage.foldername(name))[1] <> 'profiles'
)
with check (
  bucket_id='pieces-identite'
  and private.is_staff((select auth.uid()))
  and (storage.foldername(name))[1] <> 'profiles'
);

create policy "Staff delete private identity docs"
on storage.objects for delete to authenticated
using (
  bucket_id='pieces-identite'
  and private.is_staff((select auth.uid()))
  and (storage.foldername(name))[1] <> 'profiles'
);


-- MIGRATION 20261002195508 | 20261002200500_service_client_lead_assignment
-- Service Client may create a lead for a commercial terrain.
create or replace function private.can_service_assign_lead(_actor uuid, _target uuid)
returns boolean
language sql
stable
security definer
set search_path=''
as $$
  select
    exists (
      select 1
      from public.user_roles ur
      where ur.user_id=_actor
        and ur.role in ('service_client','chef_equipe_service_client')
    )
    and exists (
      select 1
      from public.user_roles ur
      where ur.user_id=_target
        and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial','super_admin')
    );
$$;

revoke all on function private.can_service_assign_lead(uuid,uuid) from public;
grant execute on function private.can_service_assign_lead(uuid,uuid) to authenticated;

drop policy if exists "Staff create owned leads" on public.leads;
create policy "Staff create owned leads"
on public.leads for insert to authenticated
with check (
  private.is_staff(auth.uid())
  and created_by=auth.uid()
  and (
    assigned_to is null
    or assigned_to=auth.uid()
    or private.can_supervise_leads(auth.uid())
    or private.can_service_assign_lead(auth.uid(), assigned_to)
  )
);

-- MIGRATION 20261003170238 | add_client_commercial_assignment_and_default

-- Attribution commerciale du Client : le responsable commercial est une relation métier
-- persistante, distincte de created_by.
alter table public.clients
  add column if not exists commercial_id uuid;

create index if not exists idx_clients_commercial_id
  on public.clients(commercial_id);

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'clients_commercial_id_fkey'
      and conrelid = 'public.clients'::regclass
  ) then
    alter table public.clients
      add constraint clients_commercial_id_fkey
      foreign key (commercial_id) references public.profiles(user_id)
      on delete set null;
  end if;
end $$;

-- Réutilise l'affectation d'un lead lorsqu'une conversion est déjà tracée.
update public.clients c
set commercial_id = l.assigned_to
from public.leads l
where l.client_id = c.id
  and l.assigned_to is not null
  and c.commercial_id is null;

create or replace function private.is_commercial_assignable(_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    where p.user_id = _user_id
      and p.actif = true
      and exists (
        select 1 from public.user_roles ur
        where ur.user_id = p.user_id
          and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial','super_admin')
      )
  );
$$;

create or replace function public.get_default_commercial_for_client(_current_user uuid default auth.uid())
returns uuid
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_default uuid;
begin
  if _current_user is null then
    return null;
  end if;

  -- Un Commercial ou Chef d'équipe Commercial est automatiquement
  -- responsable du dossier qu'il ouvre.
  if private.has_role(_current_user,'commercial')
     or private.has_role(_current_user,'chef_equipe_commercial') then
    if private.is_commercial_assignable(_current_user) then
      return _current_user;
    end if;
  end if;

  -- Pour les autres profils autorisés à ouvrir un dossier Client,
  -- proposer dynamiquement le commercial ayant la plus forte valeur
  -- de contrats attribués, puis le plus grand nombre de Clients,
  -- puis le plus grand nombre de leads convertis.
  select p.user_id
  into v_default
  from public.profiles p
  where p.user_id is not null
    and p.actif = true
    and exists (
      select 1
      from public.user_roles ur
      where ur.user_id = p.user_id
        and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial')
    )
  order by
    coalesce((select sum(coalesce(c.montant_total_contrat,0))
              from public.clients c
              where c.commercial_id = p.user_id),0) desc,
    coalesce((select count(*)
              from public.clients c
              where c.commercial_id = p.user_id),0) desc,
    coalesce((select count(*)
              from public.leads l
              where l.assigned_to = p.user_id
                and l.statut = 'converti'),0) desc,
    p.nom_complet asc
  limit 1;

  return v_default;
end;
$$;

grant execute on function public.get_default_commercial_for_client(uuid) to authenticated;

create or replace function private.validate_client_commercial()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.commercial_id is not null
     and not private.is_commercial_assignable(new.commercial_id) then
    raise exception 'Le commercial sélectionné est inactif ou non autorisé à recevoir un Client.';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_validate_client_commercial on public.clients;
create trigger trg_validate_client_commercial
before insert or update of commercial_id on public.clients
for each row execute function private.validate_client_commercial();

create or replace function private.can_access_client(_user_id uuid, _client_id uuid)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $function$
declare c record; p record;
begin
 if _user_id is null or _client_id is null then return false; end if;
 if private.is_global_admin(_user_id)
    or private.has_role(_user_id,'responsable_operations')
    or private.has_role(_user_id,'service_client')
    or private.has_role(_user_id,'chef_equipe_service_client')
    or private.has_role(_user_id,'comptable') then return true; end if;

 select * into c from public.clients where id=_client_id;
 if not found then return false; end if;

 -- Le commercial explicitement responsable doit toujours accéder à son Client.
 if c.commercial_id=_user_id then return true; end if;
 if c.user_id=_user_id or c.created_by=_user_id then return true; end if;

 select * into p from public.profiles where user_id=_user_id limit 1;
 if not found then return false; end if;

 if c.district_id is not null and p.district_id=c.district_id then return true; end if;
 if c.region_id is not null and p.region_id=c.region_id then return true; end if;

 if exists(
   select 1 from public.zone_assignments z
   where z.user_id=_user_id
     and ((z.zone_type='district' and z.zone_id=c.district_id)
       or (z.zone_type='region' and z.zone_id=c.region_id)
       or (z.zone_type='departement' and z.zone_id=c.departement_id)
       or (z.zone_type='sous_prefecture' and z.zone_id=c.sous_prefecture_id))
 ) then return true; end if;

 if p.equipe_id is not null
    and (private.has_role(_user_id,'chef_equipe_commercial')
      or private.has_role(_user_id,'chef_equipe_technique')
      or private.has_role(_user_id,'responsable_commercial')) then
   if exists(
     select 1 from public.profiles member
     where member.equipe_id=p.equipe_id
       and (member.user_id=c.commercial_id
         or member.user_id=c.created_by
         or (c.region_id is not null and member.region_id=c.region_id)
         or (c.district_id is not null and member.district_id=c.district_id)
         or exists(
           select 1 from public.zone_assignments z
           where z.user_id=member.user_id
             and ((z.zone_type='district' and z.zone_id=c.district_id)
               or (z.zone_type='region' and z.zone_id=c.region_id)
               or (z.zone_type='departement' and z.zone_id=c.departement_id)
               or (z.zone_type='sous_prefecture' and z.zone_id=c.sous_prefecture_id))
         )
       )
   ) then return true; end if;
 end if;

 return false;
end;
$function$;


-- MIGRATION 20261003171502 | strict_commercial_visibility_scope
create or replace function private.is_commercial_scope_member(_manager uuid, _commercial uuid)
returns boolean
language sql
stable
security definer
set search_path=''
as $$
  select
    _manager = _commercial
    or exists (
      select 1
      from public.user_roles ur
      where ur.user_id = _manager and ur.role = 'chef_equipe_commercial'
        and exists (
          select 1 from public.profiles pm
          where pm.user_id = _manager and pm.equipe_id is not null
            and pm.equipe_id = (select p.equipe_id from public.profiles p where p.user_id=_commercial limit 1)
        )
    )
    or exists (
      select 1
      from public.user_roles ur
      where ur.user_id = _manager and ur.role = 'responsable_commercial'
        and exists (
          select 1
          from public.profiles pm
          join public.equipes e on e.id = pm.equipe_id
          where pm.user_id = _commercial
            and e.actif = true
            and (e.responsable_id = _manager or e.superviseur_id = _manager)
        )
    );
$$;

create or replace function private.can_access_client(_user_id uuid, _client_id uuid)
returns boolean
language plpgsql stable security definer set search_path=''
as $$
declare c record;
begin
 if _user_id is null or _client_id is null then return false; end if;

 if private.is_global_admin(_user_id)
    or private.has_role(_user_id,'responsable_operations')
    or private.has_role(_user_id,'service_client')
    or private.has_role(_user_id,'chef_equipe_service_client')
    or private.has_role(_user_id,'comptable') then return true; end if;

 select * into c from public.clients where id=_client_id;
 if not found then return false; end if;

 -- La visibilité commerciale repose d'abord sur le commercial de la vente.
 if c.commercial_id is not null and private.is_commercial_scope_member(_user_id,c.commercial_id) then
   return true;
 end if;

 -- Fallback historique uniquement pour les dossiers encore sans commercial.
 if c.commercial_id is null and c.created_by=_user_id then return true; end if;

 return false;
end;
$$;

create or replace function private.can_access_lead(_user_id uuid, _lead_id uuid)
returns boolean
language plpgsql stable security definer set search_path=''
as $$
declare v_assigned uuid; v_created uuid;
begin
 if _user_id is null or _lead_id is null then return false; end if;
 if private.is_global_admin(_user_id)
    or private.has_role(_user_id,'responsable_operations')
    or private.has_role(_user_id,'service_client')
    or private.has_role(_user_id,'chef_equipe_service_client') then return true; end if;

 select assigned_to,created_by into v_assigned,v_created from public.leads where id=_lead_id;
 if not found then return false; end if;

 if private.is_commercial_scope_member(_user_id,v_assigned) then return true; end if;
 if v_assigned is null and v_created=_user_id then return true; end if;
 return false;
end;
$$;

drop policy if exists "Owners and supervisors view leads" on public.leads;
create policy "Scoped staff view leads" on public.leads
for select using (private.can_access_lead(auth.uid(), id));

drop policy if exists "Owners and supervisors update leads" on public.leads;
create policy "Scoped staff update leads" on public.leads
for update using (private.can_access_lead(auth.uid(), id))
with check (
  private.can_access_lead(auth.uid(), id)
  or private.can_supervise_leads(auth.uid())
);

create or replace function private.validate_client_commercial()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  if new.commercial_id is not null and not private.is_commercial_assignable(new.commercial_id) then
    raise exception 'Le commercial sélectionné est inactif ou non autorisé à recevoir un Client.';
  end if;

  if new.commercial_id is not null
     and not (
       private.is_global_admin(auth.uid())
       or private.has_role(auth.uid(),'responsable_operations')
       or private.has_role(auth.uid(),'service_client')
       or private.has_role(auth.uid(),'chef_equipe_service_client')
       or private.has_role(auth.uid(),'comptable')
       or private.is_commercial_scope_member(auth.uid(),new.commercial_id)
     ) then
    raise exception 'Vous ne pouvez pas attribuer ce Client à ce commercial.';
  end if;
  return new;
end;
$$;

-- MIGRATION 20261003171513 | harden_lead_assignment_scope
create or replace function private.can_assign_lead_to(_actor uuid,_target uuid)
returns boolean language sql stable security definer set search_path=''
as $$
 select
   _target is not null
   and private.is_commercial_assignable(_target)
   and (
     private.is_global_admin(_actor)
     or private.has_role(_actor,'responsable_operations')
     or private.has_role(_actor,'service_client')
     or private.has_role(_actor,'chef_equipe_service_client')
     or private.has_role(_actor,'comptable')
     or private.is_commercial_scope_member(_actor,_target)
   );
$$;

drop policy if exists "Scoped staff update leads" on public.leads;
create policy "Scoped staff update leads" on public.leads
for update using (private.can_access_lead(auth.uid(), id))
with check (
  (assigned_to is null and created_by=auth.uid())
  or private.can_assign_lead_to(auth.uid(),assigned_to)
  or private.is_global_admin(auth.uid())
);

create or replace function private.validate_lead_assignment()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  if new.assigned_to is not null and not private.can_assign_lead_to(auth.uid(),new.assigned_to) then
    raise exception 'Vous ne pouvez pas attribuer ce lead à ce commercial.';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_validate_lead_assignment on public.leads;
create trigger trg_validate_lead_assignment
before insert or update of assigned_to on public.leads
for each row execute function private.validate_lead_assignment();

-- MIGRATION 20261003171615 | scope_default_commercial_to_user_perimeter
create or replace function public.get_default_commercial_for_client(_current_user uuid default auth.uid())
returns uuid
language plpgsql stable security definer set search_path=''
as $$
declare v_default uuid;
begin
  if _current_user is null then return null; end if;

  if private.has_role(_current_user,'commercial')
     or private.has_role(_current_user,'chef_equipe_commercial') then
    if private.is_commercial_assignable(_current_user) then return _current_user; end if;
  end if;

  select p.user_id into v_default
  from public.profiles p
  where p.user_id is not null
    and p.actif = true
    and exists (
      select 1 from public.user_roles ur
      where ur.user_id=p.user_id
        and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial')
    )
    and (
      private.is_global_admin(_current_user)
      or private.has_role(_current_user,'responsable_operations')
      or private.has_role(_current_user,'service_client')
      or private.has_role(_current_user,'chef_equipe_service_client')
      or private.has_role(_current_user,'comptable')
      or private.is_commercial_scope_member(_current_user,p.user_id)
    )
  order by
    coalesce((select sum(coalesce(c.montant_total_contrat,0)) from public.clients c where c.commercial_id=p.user_id),0) desc,
    coalesce((select count(*) from public.clients c where c.commercial_id=p.user_id),0) desc,
    coalesce((select count(*) from public.leads l where l.assigned_to=p.user_id and l.statut='converti'),0) desc,
    p.nom_complet asc
  limit 1;

  return v_default;
end;
$$;

-- MIGRATION 20261003171640 | finalize_sales_role_precedence_and_lead_scope
create or replace function public.get_default_commercial_for_client(_current_user uuid default auth.uid())
returns uuid
language plpgsql stable security definer set search_path=''
as $$
declare v_default uuid;
begin
  if _current_user is null then return null; end if;

  -- Les profils de management / service client ne prennent jamais
  -- automatiquement leur propre compte, même s'ils possèdent aussi
  -- un rôle commercial.
  if not (
    private.has_role(_current_user,'responsable_commercial')
    or private.has_role(_current_user,'service_client')
    or private.has_role(_current_user,'chef_equipe_service_client')
  ) then
    if private.has_role(_current_user,'commercial')
       or private.has_role(_current_user,'chef_equipe_commercial') then
      if private.is_commercial_assignable(_current_user) then return _current_user; end if;
    end if;
  end if;

  select p.user_id into v_default
  from public.profiles p
  where p.user_id is not null
    and p.actif = true
    and exists (
      select 1 from public.user_roles ur
      where ur.user_id=p.user_id
        and ur.role in ('commercial','chef_equipe_commercial','responsable_commercial')
    )
    and (
      private.is_global_admin(_current_user)
      or private.has_role(_current_user,'responsable_operations')
      or private.has_role(_current_user,'service_client')
      or private.has_role(_current_user,'chef_equipe_service_client')
      or private.has_role(_current_user,'comptable')
      or private.is_commercial_scope_member(_current_user,p.user_id)
    )
    and not (
      p.user_id = _current_user
      and private.has_role(_current_user,'responsable_commercial')
    )
  order by
    coalesce((select sum(coalesce(c.montant_total_contrat,0)) from public.clients c where c.commercial_id=p.user_id),0) desc,
    coalesce((select count(*) from public.clients c where c.commercial_id=p.user_id),0) desc,
    coalesce((select count(*) from public.leads l where l.assigned_to=p.user_id and l.statut='converti'),0) desc,
    p.nom_complet asc
  limit 1;

  return v_default;
end;
$$;

drop policy if exists "Supervisors delete leads" on public.leads;
create policy "Scoped staff delete leads" on public.leads
for delete using (private.can_access_lead(auth.uid(), id));

-- MIGRATION 20261003175449 | allow_staff_lead_creation_and_fix_lead_assignment

-- Fix lead creation/assignment for all internal staff roles.
-- Keep commercial visibility scoped while allowing non-commercial staff (notably technicians)
-- to create and retain their own leads.

CREATE OR REPLACE FUNCTION private.can_access_lead(_user_id uuid, _lead_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_assigned uuid;
  v_created uuid;
BEGIN
  IF _user_id IS NULL OR _lead_id IS NULL THEN RETURN false; END IF;

  IF private.is_global_admin(_user_id)
     OR private.has_role(_user_id,'responsable_operations')
     OR private.has_role(_user_id,'service_client')
     OR private.has_role(_user_id,'chef_equipe_service_client') THEN
    RETURN true;
  END IF;

  SELECT assigned_to, created_by
    INTO v_assigned, v_created
  FROM public.leads
  WHERE id = _lead_id;

  IF NOT FOUND THEN RETURN false; END IF;

  -- Any internal staff member keeps access to a lead they personally created.
  IF v_created = _user_id THEN RETURN true; END IF;

  -- Commercial visibility remains strictly scoped by commercial hierarchy.
  IF private.is_commercial_scope_member(_user_id, v_assigned) THEN RETURN true; END IF;

  RETURN false;
END;
$function$;

CREATE OR REPLACE FUNCTION private.can_assign_lead_to(_actor uuid, _target uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT
    _target IS NOT NULL
    AND private.is_commercial_assignable(_target)
    AND (
      private.is_global_admin(_actor)
      OR private.has_role(_actor,'responsable_operations')
      OR private.has_role(_actor,'service_client')
      OR private.has_role(_actor,'chef_equipe_service_client')
      OR private.has_role(_actor,'comptable')
      OR private.is_commercial_scope_member(_actor,_target)
    );
$function$;

CREATE OR REPLACE FUNCTION private.validate_lead_assignment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  -- Unassigned leads are valid; the INSERT/UPDATE policy controls who may create them.
  IF NEW.assigned_to IS NULL THEN
    RETURN NEW;
  END IF;

  -- A staff member may create a lead assigned to themselves, including technicians.
  IF auth.uid() IS NOT NULL
     AND NEW.created_by = auth.uid()
     AND NEW.assigned_to = auth.uid()
     AND private.is_staff(auth.uid()) THEN
    RETURN NEW;
  END IF;

  -- Any other assignment must target an assignable commercial inside the actor's scope.
  IF auth.uid() IS NULL OR NOT private.can_assign_lead_to(auth.uid(), NEW.assigned_to) THEN
    RAISE EXCEPTION 'Affectation du prospect non autorisée'
      USING ERRCODE = '42501';
  END IF;

  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION private.reassign_lead_secure(
  _lead_id uuid,
  _new_owner uuid,
  _motif text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_old uuid;
BEGIN
  IF auth.uid() IS NULL
     OR NOT (
       private.is_global_admin(auth.uid())
       OR private.has_role(auth.uid(),'responsable_operations')
       OR private.can_assign_lead_to(auth.uid(), _new_owner)
     ) THEN
    RAISE EXCEPTION 'Vous n''êtes pas autorisé à réaffecter ce prospect'
      USING ERRCODE = '42501';
  END IF;

  IF _new_owner IS NULL OR NOT private.is_commercial_assignable(_new_owner) THEN
    RAISE EXCEPTION 'Le nouveau responsable doit être un commercial autorisé'
      USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.user_id = _new_owner AND COALESCE(p.actif, false) = true
  ) THEN
    RAISE EXCEPTION 'Le nouveau responsable est inactif ou introuvable'
      USING ERRCODE = '22023';
  END IF;

  IF NOT private.can_access_lead(auth.uid(), _lead_id) THEN
    RAISE EXCEPTION 'Vous n''avez pas accès à ce prospect'
      USING ERRCODE = '42501';
  END IF;

  SELECT assigned_to INTO v_old
  FROM public.leads
  WHERE id = _lead_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Prospect introuvable'
      USING ERRCODE = 'P0002';
  END IF;

  UPDATE public.leads
     SET assigned_to = _new_owner,
         updated_at = now()
   WHERE id = _lead_id;

  INSERT INTO public.lead_historique(
    lead_id, action, champ, ancienne_valeur, nouvelle_valeur, commentaire, acteur_id
  )
  VALUES (
    _lead_id, 'reaffectation', 'assigned_to',
    v_old::text, _new_owner::text, left(_motif, 1000), auth.uid()
  );
END;
$function$;

-- Persist the permissions used by the CRM ProtectedRoute.
INSERT INTO public.role_permissions (role_code, permission_code)
SELECT x.role_code, x.permission_code
FROM (VALUES
  ('service_client','clients.create'),
  ('technicien','leads.create')
) AS x(role_code, permission_code)
WHERE NOT EXISTS (
  SELECT 1
  FROM public.role_permissions rp
  WHERE rp.role_code = x.role_code
    AND rp.permission_code = x.permission_code
);



-- MIGRATION 20261003175651 | support_client_owned_parcel_surface_mode

CREATE OR REPLACE FUNCTION public.calculate_parcelle_surfaces()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF coalesce(NEW.mode_surface,'foncier') = 'actif_agricole' THEN
    NEW.surface_proprietaire_ha := NEW.surface_totale_ha;
    NEW.surface_agricapital_ha := NEW.surface_totale_ha;
    NEW.surface_disponible_ha := greatest(NEW.surface_agricapital_ha - coalesce(NEW.surface_attribuee_ha,0),0);
  ELSIF lower(coalesce(NEW.mode_surface,'')) IN ('propriete_client','propriete','client') THEN
    -- Client-owned parcel: the full surface belongs to the Client.
    NEW.surface_proprietaire_ha := NEW.surface_totale_ha;
    NEW.surface_agricapital_ha := 0;
    NEW.surface_attribuee_ha := least(coalesce(NEW.surface_attribuee_ha,0), NEW.surface_totale_ha);
    NEW.surface_disponible_ha := 0;
  ELSE
    -- AgriCapital/shared foncier keeps the existing 50/50 allocation rule.
    NEW.surface_proprietaire_ha := NEW.surface_totale_ha / 2;
    NEW.surface_agricapital_ha := NEW.surface_totale_ha / 2;
    NEW.surface_disponible_ha := NEW.surface_agricapital_ha - coalesce(NEW.surface_attribuee_ha,0);
    IF NEW.surface_disponible_ha < 0 THEN
      RAISE EXCEPTION 'Surface disponible insuffisante sur cette parcelle';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;


-- MIGRATION 20261003175826 | allow_parcel_validation_before_palmterroir_planting

CREATE OR REPLACE FUNCTION public.validate_formula_technical_intervention()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_formula text;
  v_plantation_date date;
  v_client_id uuid;
  v_client_parcelle uuid;
BEGIN
  IF NEW.plantation_id IS NOT NULL THEN
    SELECT p.client_id,p.parcelle_id,p.date_plantation,c.formule_code
      INTO v_client_id,NEW.parcelle_id,v_plantation_date,v_formula
    FROM public.plantations p
    JOIN public.clients c ON c.id=p.client_id
    WHERE p.id=NEW.plantation_id;

    IF v_client_id IS NULL THEN RAISE EXCEPTION 'Plantation introuvable pour l’intervention'; END IF;
    IF NEW.client_id IS NULL THEN NEW.client_id:=v_client_id; END IF;
    IF NEW.client_id IS DISTINCT FROM v_client_id THEN
      RAISE EXCEPTION 'Le Client de l’intervention ne correspond pas à la plantation sélectionnée';
    END IF;
  ELSE
    v_client_id:=NEW.client_id;
    IF v_client_id IS NOT NULL THEN
      SELECT c.formule_code,c.parcelle_id INTO v_formula,v_client_parcelle
      FROM public.clients c WHERE c.id=v_client_id;

      IF NEW.parcelle_id IS NULL AND v_client_parcelle IS NOT NULL THEN
        NEW.parcelle_id:=v_client_parcelle;
      ELSIF NEW.parcelle_id IS NOT NULL AND v_client_parcelle IS NOT NULL
        AND NEW.parcelle_id IS DISTINCT FROM v_client_parcelle THEN
        RAISE EXCEPTION 'La parcelle de l’intervention ne correspond pas au dossier Client';
      END IF;

      SELECT p.date_plantation INTO v_plantation_date
      FROM public.plantations p
      WHERE p.client_id=v_client_id AND p.parcelle_id=NEW.parcelle_id
      ORDER BY p.date_plantation DESC NULLS LAST
      LIMIT 1;
    END IF;
  END IF;

  IF NEW.type_intervention='mise_en_terre' AND NEW.statut='realisee'
     AND (NEW.client_id IS NULL OR NEW.parcelle_id IS NULL) THEN
    RAISE EXCEPTION 'La mise en terre réalisée doit être rattachée à un Client et à une parcelle';
  END IF;

  IF coalesce(v_formula,'') LIKE 'PALMTERROIR%' AND v_plantation_date IS NOT NULL
     AND NEW.date_intervention::date>=v_plantation_date
     AND NEW.type_intervention NOT IN ('suivi_mensuel','autre') THEN
    RAISE EXCEPTION 'Intervention non autorisée pour PalmTerroir après la mise en terre : %',NEW.type_intervention;
  ELSIF coalesce(v_formula,'') LIKE 'PALMTERROIR%'
     AND (v_plantation_date IS NULL OR NEW.date_intervention::date<v_plantation_date)
     AND NEW.type_intervention NOT IN ('validation_parcelle','piquetage','trouaison','mise_en_terre','autre') THEN
    RAISE EXCEPTION 'Intervention non autorisée pour PalmTerroir avant la mise en terre : %',NEW.type_intervention;
  END IF;

  RETURN NEW;
END;
$function$;


-- MIGRATION 20261003180317 | auto_create_client_owned_parcel_on_client_creation
CREATE OR REPLACE FUNCTION public.ensure_client_owned_parcel()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_parcelle uuid;
BEGIN
  IF NEW.parcelle_id IS NULL
     AND coalesce(NEW.type_client_foncier,'')='OWN'
     AND coalesce(NEW.total_hectares,0)>0 THEN
    INSERT INTO public.parcelles (
      nom,surface_totale_ha,surface_attribuee_ha,district_id,region_id,departement_id,
      sous_prefecture_id,village,localisation_gps_lat,localisation_gps_lng,statut,
      mode_surface,notes,plantation_partagee_activee,plantation_surface_cible_ha,
      plantation_type_culture,plantation_densite_plants,plantation_date_activation,
      created_by,updated_by
    )
    VALUES (
      coalesce(nullif(trim(NEW.localite),''),nullif(trim(NEW.nom_complet),''),'Parcelle client'),
      NEW.total_hectares,0,NEW.district_id,NEW.region_id,NEW.departement_id,
      NEW.sous_prefecture_id,NEW.localite,
      NEW.parcelle_latitude,NEW.parcelle_longitude,'a_valider','propriete_client',
      'Parcelle créée automatiquement avec le dossier Client. Validation technique requise avant activation de la plantation.',
      false,NEW.total_hectares,'Palmier à huile',140,NULL,NEW.created_by,NEW.updated_by
    )
    RETURNING id INTO v_parcelle;
    NEW.parcelle_id:=v_parcelle;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_ensure_client_owned_parcel ON public.clients;
CREATE TRIGGER trg_ensure_client_owned_parcel
BEFORE INSERT ON public.clients
FOR EACH ROW
EXECUTE FUNCTION public.ensure_client_owned_parcel();


-- MIGRATION 20261003180422 | fix_auto_client_owned_parcel_gps_columns
CREATE OR REPLACE FUNCTION public.ensure_client_owned_parcel()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE v_parcelle uuid;
BEGIN
  IF NEW.parcelle_id IS NULL
     AND coalesce(NEW.type_client_foncier,'')='OWN'
     AND coalesce(NEW.total_hectares,0)>0 THEN
    INSERT INTO public.parcelles(
      nom,surface_totale_ha,surface_attribuee_ha,district_id,region_id,departement_id,
      sous_prefecture_id,village,localisation_gps_lat,localisation_gps_lng,statut,
      mode_surface,notes,plantation_partagee_activee,plantation_surface_cible_ha,
      plantation_type_culture,plantation_densite_plants,plantation_date_activation,created_by,updated_by
    )
    VALUES(
      coalesce(nullif(trim(NEW.localite),''),nullif(trim(NEW.nom_complet),''),'Parcelle client'),
      NEW.total_hectares,0,NEW.district_id,NEW.region_id,NEW.departement_id,
      NEW.sous_prefecture_id,NEW.localite,NULL,NULL,'a_valider','propriete_client',
      'Parcelle créée automatiquement avec le dossier Client. Validation technique requise avant activation de la plantation.',
      false,NEW.total_hectares,'Palmier à huile',140,NULL,NEW.created_by,NEW.updated_by
    )
    RETURNING id INTO v_parcelle;
    NEW.parcelle_id:=v_parcelle;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_ensure_client_owned_parcel ON public.clients;
CREATE TRIGGER trg_ensure_client_owned_parcel
BEFORE INSERT ON public.clients
FOR EACH ROW EXECUTE FUNCTION public.ensure_client_owned_parcel();

-- MIGRATION 20261003182343 | enforce_geo_activation_cascade
CREATE OR REPLACE FUNCTION public.enforce_geo_effective_activation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
  IF TG_TABLE_NAME='regions' THEN
    IF NOT EXISTS (SELECT 1 FROM public.districts d WHERE d.id=NEW.district_id AND d.est_actif) THEN NEW.est_active:=false; END IF;
  ELSIF TG_TABLE_NAME='departements' THEN
    IF NOT EXISTS (SELECT 1 FROM public.regions r WHERE r.id=NEW.region_id AND r.est_active) THEN NEW.est_actif:=false; END IF;
  ELSIF TG_TABLE_NAME='sous_prefectures' THEN
    IF NOT EXISTS (SELECT 1 FROM public.departements d WHERE d.id=NEW.departement_id AND d.est_actif) THEN NEW.est_active:=false; END IF;
  ELSIF TG_TABLE_NAME='villages' THEN
    IF NOT EXISTS (SELECT 1 FROM public.sous_prefectures s WHERE s.id=NEW.sous_prefecture_id AND s.est_active) THEN NEW.est_actif:=false; END IF;
  ELSIF TG_TABLE_NAME='campements' THEN
    IF NEW.village_noyau_id IS NOT NULL THEN
      IF NOT EXISTS (SELECT 1 FROM public.villages v WHERE v.id=NEW.village_noyau_id AND v.est_actif) THEN NEW.est_actif:=false; END IF;
    ELSIF NOT EXISTS (SELECT 1 FROM public.sous_prefectures s WHERE s.id=NEW.sous_prefecture_id AND s.est_active) THEN NEW.est_actif:=false; END IF;
  END IF;
  RETURN NEW;
END; $$;

CREATE OR REPLACE FUNCTION public.cascade_geo_deactivation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
  IF TG_TABLE_NAME='districts' AND NEW.est_actif=false AND OLD.est_actif=true THEN
    UPDATE public.regions SET est_active=false WHERE district_id=NEW.id AND est_active=true;
  ELSIF TG_TABLE_NAME='regions' AND NEW.est_active=false AND OLD.est_active=true THEN
    UPDATE public.departements SET est_actif=false WHERE region_id=NEW.id AND est_actif=true;
  ELSIF TG_TABLE_NAME='departements' AND NEW.est_actif=false AND OLD.est_actif=true THEN
    UPDATE public.sous_prefectures SET est_active=false WHERE departement_id=NEW.id AND est_active=true;
  ELSIF TG_TABLE_NAME='sous_prefectures' AND NEW.est_active=false AND OLD.est_active=true THEN
    UPDATE public.villages SET est_actif=false WHERE sous_prefecture_id=NEW.id AND est_actif=true;
    UPDATE public.campements SET est_actif=false WHERE sous_prefecture_id=NEW.id AND est_actif=true;
  ELSIF TG_TABLE_NAME='villages' AND NEW.est_actif=false AND OLD.est_actif=true THEN
    UPDATE public.campements SET est_actif=false WHERE village_noyau_id=NEW.id AND est_actif=true;
  END IF;
  RETURN NEW;
END; $$;

DROP TRIGGER IF EXISTS trg_geo_effective_activation_regions ON public.regions;
CREATE TRIGGER trg_geo_effective_activation_regions BEFORE INSERT OR UPDATE OF est_active,district_id ON public.regions FOR EACH ROW EXECUTE FUNCTION public.enforce_geo_effective_activation();
DROP TRIGGER IF EXISTS trg_geo_effective_activation_departements ON public.departements;
CREATE TRIGGER trg_geo_effective_activation_departements BEFORE INSERT OR UPDATE OF est_actif,region_id ON public.departements FOR EACH ROW EXECUTE FUNCTION public.enforce_geo_effective_activation();
DROP TRIGGER IF EXISTS trg_geo_effective_activation_sous_prefectures ON public.sous_prefectures;
CREATE TRIGGER trg_geo_effective_activation_sous_prefectures BEFORE INSERT OR UPDATE OF est_active,departement_id ON public.sous_prefectures FOR EACH ROW EXECUTE FUNCTION public.enforce_geo_effective_activation();
DROP TRIGGER IF EXISTS trg_geo_effective_activation_villages ON public.villages;
CREATE TRIGGER trg_geo_effective_activation_villages BEFORE INSERT OR UPDATE OF est_actif,sous_prefecture_id ON public.villages FOR EACH ROW EXECUTE FUNCTION public.enforce_geo_effective_activation();
DROP TRIGGER IF EXISTS trg_geo_effective_activation_campements ON public.campements;
CREATE TRIGGER trg_geo_effective_activation_campements BEFORE INSERT OR UPDATE OF est_actif,sous_prefecture_id,village_noyau_id ON public.campements FOR EACH ROW EXECUTE FUNCTION public.enforce_geo_effective_activation();

DROP TRIGGER IF EXISTS trg_geo_cascade_deactivation_districts ON public.districts;
CREATE TRIGGER trg_geo_cascade_deactivation_districts AFTER UPDATE OF est_actif ON public.districts FOR EACH ROW EXECUTE FUNCTION public.cascade_geo_deactivation();
DROP TRIGGER IF EXISTS trg_geo_cascade_deactivation_regions ON public.regions;
CREATE TRIGGER trg_geo_cascade_deactivation_regions AFTER UPDATE OF est_active ON public.regions FOR EACH ROW EXECUTE FUNCTION public.cascade_geo_deactivation();
DROP TRIGGER IF EXISTS trg_geo_cascade_deactivation_departements ON public.departements;
CREATE TRIGGER trg_geo_cascade_deactivation_departements AFTER UPDATE OF est_actif ON public.departements FOR EACH ROW EXECUTE FUNCTION public.cascade_geo_deactivation();
DROP TRIGGER IF EXISTS trg_geo_cascade_deactivation_sous_prefectures ON public.sous_prefectures;
CREATE TRIGGER trg_geo_cascade_deactivation_sous_prefectures AFTER UPDATE OF est_active ON public.sous_prefectures FOR EACH ROW EXECUTE FUNCTION public.cascade_geo_deactivation();
DROP TRIGGER IF EXISTS trg_geo_cascade_deactivation_villages ON public.villages;
CREATE TRIGGER trg_geo_cascade_deactivation_villages AFTER UPDATE OF est_actif ON public.villages FOR EACH ROW EXECUTE FUNCTION public.cascade_geo_deactivation();

-- MIGRATION 20261003182351 | fix_geo_activation_parent_guard
CREATE OR REPLACE FUNCTION public.enforce_geo_effective_activation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE v_parent_active boolean;
BEGIN
  IF TG_TABLE_NAME='regions' THEN
    SELECT d.est_actif INTO v_parent_active FROM public.districts d WHERE d.id=NEW.district_id;
    IF coalesce(v_parent_active,false)=false THEN NEW.est_active:=false; END IF;
  ELSIF TG_TABLE_NAME='departements' THEN
    SELECT r.est_active INTO v_parent_active FROM public.regions r WHERE r.id=NEW.region_id;
    IF coalesce(v_parent_active,false)=false THEN NEW.est_actif:=false; END IF;
  ELSIF TG_TABLE_NAME='sous_prefectures' THEN
    SELECT d.est_actif INTO v_parent_active FROM public.departements d WHERE d.id=NEW.departement_id;
    IF coalesce(v_parent_active,false)=false THEN NEW.est_active:=false; END IF;
  ELSIF TG_TABLE_NAME='villages' THEN
    SELECT s.est_active INTO v_parent_active FROM public.sous_prefectures s WHERE s.id=NEW.sous_prefecture_id;
    IF coalesce(v_parent_active,false)=false THEN NEW.est_actif:=false; END IF;
  ELSIF TG_TABLE_NAME='campements' THEN
    IF NEW.village_noyau_id IS NOT NULL THEN
      SELECT v.est_actif INTO v_parent_active FROM public.villages v WHERE v.id=NEW.village_noyau_id;
    ELSE
      SELECT s.est_active INTO v_parent_active FROM public.sous_prefectures s WHERE s.id=NEW.sous_prefecture_id;
    END IF;
    IF coalesce(v_parent_active,false)=false THEN NEW.est_actif:=false; END IF;
  END IF;
  RETURN NEW;
END; $$;

-- MIGRATION 20261003182356 | remove_duplicate_geo_cascade_trigger
DROP TRIGGER IF EXISTS trg_geo_cascade_deactivation_districts ON public.districts;
DROP TRIGGER IF EXISTS trg_geo_cascade_deactivation_regions ON public.regions;
DROP TRIGGER IF EXISTS trg_geo_cascade_deactivation_departements ON public.departements;
DROP TRIGGER IF EXISTS trg_geo_cascade_deactivation_sous_prefectures ON public.sous_prefectures;
DROP TRIGGER IF EXISTS trg_geo_cascade_deactivation_villages ON public.villages;
DROP FUNCTION IF EXISTS public.cascade_geo_deactivation();

-- MIGRATION 20261003182453 | lock_geo_activation_trigger_function
REVOKE EXECUTE ON FUNCTION public.enforce_geo_effective_activation() FROM PUBLIC, anon, authenticated;

-- MIGRATION 20261003184359 | v2_land_parcel_lots_and_143_density

-- AgriCapital land/lot model v2:
-- 143 plants/ha is the default; technical validation creates client-owned parcels;
-- owner conventions can define a percentage split and generate 1-ha AgriCapital lots.

ALTER TABLE public.conventions_foncieres
  ADD COLUMN IF NOT EXISTS nombre_lots_agricapital integer NOT NULL DEFAULT 0;

ALTER TABLE public.proprietaires_terres
  ADD COLUMN IF NOT EXISTS nombre_lots_agricapital integer NOT NULL DEFAULT 0;

ALTER TABLE public.parcelles
  ALTER COLUMN plantation_densite_plants SET DEFAULT 143;

ALTER TABLE public.interventions_techniques
  ALTER COLUMN densite_plants SET DEFAULT 143;

UPDATE public.parcelles
SET plantation_densite_plants=143
WHERE plantation_densite_plants IS NULL OR plantation_densite_plants=140;

-- Existing own-land parcels are not shared plantations.
UPDATE public.parcelles
SET plantation_partagee_activee=false
WHERE mode_surface='propriete_client';

CREATE OR REPLACE FUNCTION public.calculate_convention_parts_and_lots()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_parcelle public.parcelles%ROWTYPE;
  v_lot integer;
  v_agri_ha numeric;
  v_owner_ha numeric;
  v_prefix text;
BEGIN
  IF NEW.type_convention IN ('achat','vente') THEN
    NEW.part_agricapital_pct:=100;
    NEW.part_proprietaire_pct:=0;
  ELSE
    NEW.type_convention:=coalesce(nullif(NEW.type_convention,''),'plante_partage');
    IF NEW.part_agricapital_pct IS NULL THEN NEW.part_agricapital_pct:=50; END IF;
    IF NEW.part_agricapital_pct < 0 OR NEW.part_agricapital_pct > 100 THEN
      RAISE EXCEPTION 'Le pourcentage AgriCapital doit être compris entre 0 et 100';
    END IF;
    NEW.part_proprietaire_pct:=100-NEW.part_agricapital_pct;
  END IF;

  NEW.part_agricapital_ha:=round((coalesce(NEW.surface_totale_ha,0)*NEW.part_agricapital_pct/100)::numeric,6);
  NEW.part_proprietaire_ha:=round((coalesce(NEW.surface_totale_ha,0)*NEW.part_proprietaire_pct/100)::numeric,6);

  IF NEW.nombre_lots_agricapital < 0 THEN
    RAISE EXCEPTION 'Le nombre de lots AgriCapital ne peut pas être négatif';
  END IF;

  IF NEW.nombre_lots_agricapital > floor(NEW.part_agricapital_ha) THEN
    RAISE EXCEPTION 'Le nombre de lots AgriCapital (%) dépasse la part AgriCapital disponible (%) ha',
      NEW.nombre_lots_agricapital, NEW.part_agricapital_ha;
  END IF;

  IF NEW.parcelle_id IS NOT NULL THEN
    SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id FOR UPDATE;
    IF FOUND THEN
      NEW.proprietaire_id:=coalesce(NEW.proprietaire_id,v_parcelle.proprietaire_id);
      UPDATE public.parcelles
      SET convention_id=NEW.id,
          surface_totale_ha=coalesce(NEW.surface_totale_ha,surface_totale_ha),
          surface_proprietaire_ha=NEW.part_proprietaire_ha,
          surface_agricapital_ha=NEW.part_agricapital_ha,
          plantation_partagee_activee=(NEW.type_convention='plante_partage'),
          plantation_densite_plants=143,
          updated_at=now()
      WHERE id=NEW.parcelle_id;
    END IF;
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_calculate_convention_parts_and_lots ON public.conventions_foncieres;
CREATE TRIGGER trg_calculate_convention_parts_and_lots
BEFORE INSERT OR UPDATE ON public.conventions_foncieres
FOR EACH ROW EXECUTE FUNCTION public.calculate_convention_parts_and_lots();

CREATE OR REPLACE FUNCTION public.generate_convention_lots()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_prefix text;
  v_lot integer;
  v_existing integer;
BEGIN
  IF NEW.parcelle_id IS NULL OR NEW.nombre_lots_agricapital <= 0 THEN
    RETURN NEW;
  END IF;

  SELECT coalesce(id_unique,code_parc,'PAR-'||substr(id::text,1,8))
  INTO v_prefix
  FROM public.parcelles WHERE id=NEW.parcelle_id;

  SELECT count(*) INTO v_existing
  FROM public.lots_hectares
  WHERE convention_id=NEW.id AND statut='attribue';

  IF v_existing > NEW.nombre_lots_agricapital THEN
    RAISE EXCEPTION 'Impossible de réduire le nombre de lots: % lot(s) déjà attribué(s)',v_existing;
  END IF;

  FOR v_lot IN 1..NEW.nombre_lots_agricapital LOOP
    INSERT INTO public.lots_hectares(
      reference,convention_id,parcelle_id,numero_h,surface_ha,statut,notes
    )
    SELECT
      v_prefix||'-L'||lpad(v_lot::text,2,'0'),
      NEW.id,NEW.parcelle_id,v_lot,1,'disponible',
      'Lot de 1 ha — part AgriCapital'
    WHERE NOT EXISTS (
      SELECT 1 FROM public.lots_hectares
      WHERE convention_id=NEW.id AND numero_h=v_lot
    );
  END LOOP;

  UPDATE public.proprietaires_terres
  SET nombre_lots_agricapital=NEW.nombre_lots_agricapital,updated_at=now()
  WHERE id=NEW.proprietaire_id;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_generate_convention_lots ON public.conventions_foncieres;
CREATE TRIGGER trg_generate_convention_lots
AFTER INSERT OR UPDATE OF nombre_lots_agricapital,parcelle_id,proprietaire_id ON public.conventions_foncieres
FOR EACH ROW EXECUTE FUNCTION public.generate_convention_lots();

-- A client-owned PalmTerroir/TerraPalm parcel is created automatically at the first
-- realised technical pre-planting operation. It is never treated as AgriCapital shared land.
CREATE OR REPLACE FUNCTION public.ensure_client_parcel_from_technical()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_client public.clients%ROWTYPE;
  v_parcelle uuid;
BEGIN
  IF NEW.client_id IS NULL
     OR NEW.type_intervention NOT IN ('validation_parcelle','piquetage','trouaison')
     OR NEW.statut <> 'realisee' THEN
    RETURN NEW;
  END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF NOT FOUND THEN RETURN NEW; END IF;

  -- PalmInvest uses AgriCapital-owned/shared land; do not create a client-owned parcel here.
  IF upper(coalesce(v_client.formule_code,'')) LIKE 'PALMINVEST%' THEN
    RETURN NEW;
  END IF;

  v_parcelle:=v_client.parcelle_id;

  IF v_parcelle IS NULL THEN
    INSERT INTO public.parcelles(
      nom,surface_totale_ha,surface_attribuee_ha,
      district_id,region_id,departement_id,sous_prefecture_id,village,
      localisation_gps_lat,localisation_gps_lng,statut,mode_surface,
      notes,plantation_partagee_activee,plantation_surface_cible_ha,
      plantation_type_culture,plantation_densite_plants,plantation_date_activation,
      created_by,updated_by
    )
    VALUES(
      coalesce(nullif(v_client.localite,''),v_client.nom_complet,'Parcelle client'),
      coalesce(v_client.total_hectares,0),0,
      v_client.district_id,v_client.region_id,v_client.departement_id,v_client.sous_prefecture_id,
      v_client.localite,
      null,null,
      CASE WHEN NEW.type_intervention='validation_parcelle' THEN 'validee' ELSE 'a_valider' END,
      'propriete_client',
      'Parcelle créée automatiquement lors de la validation technique. Propriété déclarée du Client.',
      false,coalesce(v_client.total_hectares,0),'Palmier à huile',143,
      CASE WHEN NEW.type_intervention='validation_parcelle' THEN NEW.date_intervention::date ELSE NULL END,
      v_client.created_by,v_client.updated_by
    )
    RETURNING id INTO v_parcelle;

    UPDATE public.clients
    SET parcelle_id=v_parcelle,updated_at=now()
    WHERE id=v_client.id;
  ELSE
    UPDATE public.parcelles
    SET statut=CASE WHEN NEW.type_intervention='validation_parcelle' THEN 'validee' ELSE statut END,
        plantation_partagee_activee=false,
        plantation_surface_cible_ha=coalesce(v_client.total_hectares,plantation_surface_cible_ha),
        plantation_type_culture='Palmier à huile',
        plantation_densite_plants=143,
        plantation_date_activation=CASE WHEN NEW.type_intervention='validation_parcelle' THEN NEW.date_intervention::date ELSE plantation_date_activation END,
        updated_at=now()
    WHERE id=v_parcelle;
  END IF;

  NEW.parcelle_id:=v_parcelle;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_ensure_client_parcel_from_technical ON public.interventions_techniques;
CREATE TRIGGER trg_ensure_client_parcel_from_technical
BEFORE INSERT ON public.interventions_techniques
FOR EACH ROW EXECUTE FUNCTION public.ensure_client_parcel_from_technical();

-- Remove the old "create parcel on client creation" behaviour: parcel creation is now
-- tied to the first realised technical validation/work.
DROP TRIGGER IF EXISTS trg_ensure_client_owned_parcel ON public.clients;

-- Public helper for lead conversion: only an actual commercial may be inherited.
CREATE OR REPLACE FUNCTION public.get_lead_commercial_for_conversion(_lead_id uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT CASE
    WHEN l.assigned_to IS NOT NULL AND private.is_commercial_assignable(l.assigned_to)
    THEN l.assigned_to
    ELSE NULL
  END
  FROM public.leads l
  WHERE l.id=_lead_id;
$function$;

-- Keep the existing technical default in plantations at 143 and update new defaults.
ALTER TABLE public.plantations
  ALTER COLUMN densite_cible SET DEFAULT 143;


-- MIGRATION 20261003184448 | fix_convention_lot_generation_trigger_order
CREATE OR REPLACE FUNCTION public.calculate_convention_parts_and_lots()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF NEW.type_convention IN ('achat','vente') THEN
    NEW.part_agricapital_pct:=100;
    NEW.part_proprietaire_pct:=0;
  ELSE
    NEW.type_convention:=coalesce(nullif(NEW.type_convention,''),'plante_partage');
    IF NEW.part_agricapital_pct IS NULL THEN NEW.part_agricapital_pct:=50; END IF;
    IF NEW.part_agricapital_pct<0 OR NEW.part_agricapital_pct>100 THEN
      RAISE EXCEPTION 'Le pourcentage AgriCapital doit être compris entre 0 et 100';
    END IF;
    NEW.part_proprietaire_pct:=100-NEW.part_agricapital_pct;
  END IF;
  NEW.part_agricapital_ha:=round((coalesce(NEW.surface_totale_ha,0)*NEW.part_agricapital_pct/100)::numeric,6);
  NEW.part_proprietaire_ha:=round((coalesce(NEW.surface_totale_ha,0)*NEW.part_proprietaire_pct/100)::numeric,6);
  IF NEW.nombre_lots_agricapital<0 THEN RAISE EXCEPTION 'Le nombre de lots AgriCapital ne peut pas être négatif'; END IF;
  IF NEW.nombre_lots_agricapital>floor(NEW.part_agricapital_ha) THEN
    RAISE EXCEPTION 'Le nombre de lots AgriCapital dépasse la part AgriCapital disponible (% ha)',NEW.part_agricapital_ha;
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.generate_convention_lots()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE v_prefix text; v_lot integer; v_existing integer;
BEGIN
  IF NEW.parcelle_id IS NULL THEN RETURN NEW; END IF;

  UPDATE public.parcelles
  SET convention_id=NEW.id,
      surface_totale_ha=coalesce(NEW.surface_totale_ha,surface_totale_ha),
      surface_proprietaire_ha=NEW.part_proprietaire_ha,
      surface_agricapital_ha=NEW.part_agricapital_ha,
      plantation_partagee_activee=(NEW.type_convention='plante_partage'),
      plantation_densite_plants=143,
      updated_at=now()
  WHERE id=NEW.parcelle_id;

  IF NEW.nombre_lots_agricapital<=0 THEN RETURN NEW; END IF;

  SELECT coalesce(id_unique,code_parc,'PAR-'||substr(id::text,1,8)) INTO v_prefix
  FROM public.parcelles WHERE id=NEW.parcelle_id;

  SELECT count(*) INTO v_existing FROM public.lots_hectares
  WHERE convention_id=NEW.id AND statut='attribue';
  IF v_existing>NEW.nombre_lots_agricapital THEN
    RAISE EXCEPTION 'Impossible de réduire le nombre de lots: % lot(s) déjà attribué(s)',v_existing;
  END IF;

  FOR v_lot IN 1..NEW.nombre_lots_agricapital LOOP
    INSERT INTO public.lots_hectares(reference,convention_id,parcelle_id,numero_h,surface_ha,statut,notes)
    SELECT v_prefix||'-L'||lpad(v_lot::text,2,'0'),NEW.id,NEW.parcelle_id,v_lot,1,'disponible','Lot de 1 ha — part AgriCapital'
    WHERE NOT EXISTS (
      SELECT 1 FROM public.lots_hectares WHERE convention_id=NEW.id AND numero_h=v_lot
    );
  END LOOP;

  UPDATE public.proprietaires_terres
  SET nombre_lots_agricapital=NEW.nombre_lots_agricapital,updated_at=now()
  WHERE id=NEW.proprietaire_id;

  RETURN NEW;
END;
$function$;

-- MIGRATION 20261003184613 | preserve_custom_land_split_modes
CREATE OR REPLACE FUNCTION public.calculate_parcelle_surfaces()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  IF coalesce(NEW.mode_surface,'foncier')='actif_agricole' THEN
    NEW.surface_proprietaire_ha:=NEW.surface_totale_ha;
    NEW.surface_agricapital_ha:=NEW.surface_totale_ha;
    NEW.surface_disponible_ha:=greatest(NEW.surface_agricapital_ha-coalesce(NEW.surface_attribuee_ha,0),0);
  ELSIF lower(coalesce(NEW.mode_surface,'')) IN ('propriete_client','propriete','client') THEN
    NEW.surface_proprietaire_ha:=NEW.surface_totale_ha;
    NEW.surface_agricapital_ha:=0;
    NEW.surface_attribuee_ha:=least(coalesce(NEW.surface_attribuee_ha,0),NEW.surface_totale_ha);
    NEW.surface_disponible_ha:=0;
  ELSIF lower(coalesce(NEW.mode_surface,'')) IN ('plante_partage','achat') THEN
    -- Values are calculated from the convention and must not be overwritten by the legacy 50/50 rule.
    NEW.surface_proprietaire_ha:=greatest(coalesce(NEW.surface_proprietaire_ha,0),0);
    NEW.surface_agricapital_ha:=greatest(coalesce(NEW.surface_agricapital_ha,0),0);
    NEW.surface_attribuee_ha:=least(coalesce(NEW.surface_attribuee_ha,0),NEW.surface_agricapital_ha);
    NEW.surface_disponible_ha:=greatest(NEW.surface_agricapital_ha-NEW.surface_attribuee_ha,0);
  ELSE
    NEW.surface_proprietaire_ha:=NEW.surface_totale_ha/2;
    NEW.surface_agricapital_ha:=NEW.surface_totale_ha/2;
    NEW.surface_disponible_ha:=NEW.surface_agricapital_ha-coalesce(NEW.surface_attribuee_ha,0);
    IF NEW.surface_disponible_ha<0 THEN RAISE EXCEPTION 'Surface disponible insuffisante sur cette parcelle'; END IF;
  END IF;
  RETURN NEW;
END;
$function$;

-- MIGRATION 20261003184808 | scope_lead_conversion_commercial_helper
CREATE OR REPLACE FUNCTION public.get_lead_commercial_for_conversion(_lead_id uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT CASE
    WHEN private.can_access_lead(auth.uid(),l.id)
      AND l.assigned_to IS NOT NULL
      AND private.is_commercial_assignable(l.assigned_to)
    THEN l.assigned_to
    ELSE NULL
  END
  FROM public.leads l
  WHERE l.id=_lead_id;
$function$;

-- MIGRATION 20261003185043 | automatic_palminvest_lot_activation_pairing
CREATE OR REPLACE FUNCTION public.sync_palminvest_lot_activation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_formula text;
  v_parcelle public.parcelles%ROWTYPE;
  v_client public.clients%ROWTYPE;
  v_units integer;
  v_lot record;
  v_activation uuid;
  v_done integer:=0;
BEGIN
  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF NOT FOUND THEN RETURN NEW; END IF;
  v_formula:=upper(coalesce(v_client.formule_code,''));
  IF v_formula NOT LIKE 'PALMINVEST%' OR NEW.parcelle_id IS NULL THEN RETURN NEW; END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
  IF NOT FOUND OR v_parcelle.convention_id IS NULL OR NOT v_parcelle.plantation_partagee_activee THEN
    RAISE EXCEPTION 'La plantation PalmInvest doit être rattachée à une parcelle AgriCapital sous convention active';
  END IF;

  IF mod(coalesce(NEW.superficie_ha,0)::numeric,2)<>0 THEN
    RAISE EXCEPTION 'Une activation partagée doit être composée de 1 ha Client + 1 ha propriétaire. La superficie totale de la plantation doit donc être un multiple de 2 ha.';
  END IF;

  v_units:=floor(coalesce(NEW.superficie_ha,0)/2);
  IF v_units<=0 THEN RAISE EXCEPTION 'Superficie PalmInvest invalide pour une activation partagée'; END IF;

  FOR v_lot IN
    SELECT lh.*
    FROM public.lots_hectares lh
    WHERE lh.parcelle_id=NEW.parcelle_id
      AND lh.convention_id=v_parcelle.convention_id
      AND lh.surface_ha=1
      AND (lh.client_id=NEW.client_id OR lh.statut='disponible')
      AND NOT EXISTS (
        SELECT 1 FROM public.plantation_activations pa
        WHERE pa.lot_id=lh.id AND pa.client_id=NEW.client_id AND pa.statut='active'
      )
    ORDER BY CASE WHEN lh.client_id=NEW.client_id THEN 0 ELSE 1 END,lh.numero_h
    LIMIT v_units
  LOOP
    UPDATE public.lots_hectares
    SET client_id=NEW.client_id,statut='attribue',date_attribution=coalesce(date_attribution,current_date),
        notes=concat_ws(' ',notes,'Activation PalmInvest rattachée automatiquement.')
    WHERE id=v_lot.id;

    INSERT INTO public.acquisition_lots(client_id,lot_id,date_attribution,surface_ha,notes)
    VALUES(NEW.client_id,v_lot.id,current_date,1,'Attribution automatique : 1 ha Client + 1 ha propriétaire.')
    ON CONFLICT (client_id,lot_id) DO NOTHING;

    INSERT INTO public.plantation_activations(
      lot_id,parcelle_id,proprietaire_id,client_id,surface_client_ha,surface_proprietaire_ha,
      statut,date_activation,notes,created_by
    )
    VALUES(
      v_lot.id,NEW.parcelle_id,v_parcelle.proprietaire_id,NEW.client_id,1,1,
      'active',coalesce(NEW.date_activation::date,current_date),
      'Activation automatique : 1 ha pour le Client + 1 ha correspondant pour le propriétaire.',
      NEW.created_by
    )
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_activation;

    v_done:=v_done+1;
    IF v_activation IS NOT NULL AND NEW.activation_id IS NULL THEN NEW.activation_id:=v_activation; END IF;
  END LOOP;

  IF v_done<v_units THEN
    RAISE EXCEPTION 'Lots AgriCapital insuffisants sur la parcelle % : % lot(s) requis, % disponible(s).',
      v_parcelle.id_unique,v_units,v_done;
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_sync_palminvest_lot_activation ON public.plantations;
CREATE TRIGGER trg_sync_palminvest_lot_activation
BEFORE INSERT OR UPDATE OF client_id,parcelle_id,superficie_ha,date_activation,statut ON public.plantations
FOR EACH ROW EXECUTE FUNCTION public.sync_palminvest_lot_activation();

-- MIGRATION 20261003185111 | fix_existing_palminvest_activation_trigger
CREATE OR REPLACE FUNCTION public.sync_palminvest_lot_activation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_formula text;
  v_parcelle public.parcelles%ROWTYPE;
  v_client public.clients%ROWTYPE;
  v_units integer;
  v_existing integer;
  v_lot record;
  v_activation uuid;
  v_done integer:=0;
BEGIN
  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF NOT FOUND THEN RETURN NEW; END IF;
  v_formula:=upper(coalesce(v_client.formule_code,''));
  IF v_formula NOT LIKE 'PALMINVEST%' OR NEW.parcelle_id IS NULL THEN RETURN NEW; END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
  IF NOT FOUND OR v_parcelle.convention_id IS NULL OR NOT v_parcelle.plantation_partagee_activee THEN
    RAISE EXCEPTION 'La plantation PalmInvest doit être rattachée à une parcelle AgriCapital sous convention active';
  END IF;

  IF mod(coalesce(NEW.superficie_ha,0)::numeric,2)<>0 THEN
    RAISE EXCEPTION 'Une activation partagée doit être composée de 1 ha Client + 1 ha propriétaire. La superficie totale de la plantation doit donc être un multiple de 2 ha.';
  END IF;

  v_units:=floor(coalesce(NEW.superficie_ha,0)/2);
  IF v_units<=0 THEN RAISE EXCEPTION 'Superficie PalmInvest invalide pour une activation partagée'; END IF;

  SELECT count(*),min(id) INTO v_existing,v_activation
  FROM public.plantation_activations
  WHERE client_id=NEW.client_id AND parcelle_id=NEW.parcelle_id AND statut='active';

  IF v_existing>=v_units THEN
    IF NEW.activation_id IS NULL THEN NEW.activation_id:=v_activation; END IF;
    RETURN NEW;
  END IF;

  FOR v_lot IN
    SELECT lh.*
    FROM public.lots_hectares lh
    WHERE lh.parcelle_id=NEW.parcelle_id
      AND lh.convention_id=v_parcelle.convention_id
      AND lh.surface_ha=1
      AND (lh.client_id=NEW.client_id OR lh.statut='disponible')
      AND NOT EXISTS (
        SELECT 1 FROM public.plantation_activations pa
        WHERE pa.lot_id=lh.id AND pa.client_id=NEW.client_id AND pa.statut='active'
      )
    ORDER BY CASE WHEN lh.client_id=NEW.client_id THEN 0 ELSE 1 END,lh.numero_h
    LIMIT (v_units-v_existing)
  LOOP
    UPDATE public.lots_hectares
    SET client_id=NEW.client_id,statut='attribue',date_attribution=coalesce(date_attribution,current_date),
        notes=concat_ws(' ',notes,'Activation PalmInvest rattachée automatiquement.')
    WHERE id=v_lot.id;

    INSERT INTO public.acquisition_lots(client_id,lot_id,date_attribution,surface_ha,notes)
    VALUES(NEW.client_id,v_lot.id,current_date,1,'Attribution automatique : 1 ha Client + 1 ha propriétaire.')
    ON CONFLICT (client_id,lot_id) DO NOTHING;

    INSERT INTO public.plantation_activations(
      lot_id,parcelle_id,proprietaire_id,client_id,surface_client_ha,surface_proprietaire_ha,
      statut,date_activation,notes,created_by
    )
    VALUES(
      v_lot.id,NEW.parcelle_id,v_parcelle.proprietaire_id,NEW.client_id,1,1,'active',
      coalesce(NEW.date_activation::date,current_date),
      'Activation automatique : 1 ha pour le Client + 1 ha correspondant pour le propriétaire.',
      NEW.created_by
    )
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_activation;

    v_done:=v_done+1;
    IF v_activation IS NOT NULL AND NEW.activation_id IS NULL THEN NEW.activation_id:=v_activation; END IF;
  END LOOP;

  IF v_existing+v_done<v_units THEN
    RAISE EXCEPTION 'Lots AgriCapital insuffisants sur la parcelle % : % requis, % disponible(s).',
      v_parcelle.id_unique,v_units,v_existing+v_done;
  END IF;

  RETURN NEW;
END;
$function$;

-- MIGRATION 20261003185146 | fix_uuid_existing_activation_lookup
CREATE OR REPLACE FUNCTION public.sync_palminvest_lot_activation()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE
  v_formula text; v_parcelle public.parcelles%ROWTYPE; v_client public.clients%ROWTYPE;
  v_units integer; v_existing integer; v_lot record; v_activation uuid; v_done integer:=0;
BEGIN
  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF NOT FOUND THEN RETURN NEW; END IF;
  v_formula:=upper(coalesce(v_client.formule_code,''));
  IF v_formula NOT LIKE 'PALMINVEST%' OR NEW.parcelle_id IS NULL THEN RETURN NEW; END IF;
  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
  IF NOT FOUND OR v_parcelle.convention_id IS NULL OR NOT v_parcelle.plantation_partagee_activee THEN
    RAISE EXCEPTION 'La plantation PalmInvest doit être rattachée à une parcelle AgriCapital sous convention active';
  END IF;
  IF mod(coalesce(NEW.superficie_ha,0)::numeric,2)<>0 THEN
    RAISE EXCEPTION 'Une activation partagée doit être composée de 1 ha Client + 1 ha propriétaire. La superficie totale doit donc être un multiple de 2 ha.';
  END IF;
  v_units:=floor(coalesce(NEW.superficie_ha,0)/2);
  IF v_units<=0 THEN RAISE EXCEPTION 'Superficie PalmInvest invalide pour une activation partagée'; END IF;
  SELECT count(*) INTO v_existing
  FROM public.plantation_activations
  WHERE client_id=NEW.client_id AND parcelle_id=NEW.parcelle_id AND statut='active';
  IF v_existing>=v_units THEN
    IF NEW.activation_id IS NULL THEN
      SELECT id INTO v_activation FROM public.plantation_activations
      WHERE client_id=NEW.client_id AND parcelle_id=NEW.parcelle_id AND statut='active'
      ORDER BY date_activation,id LIMIT 1;
      NEW.activation_id:=v_activation;
    END IF;
    RETURN NEW;
  END IF;
  FOR v_lot IN
    SELECT lh.* FROM public.lots_hectares lh
    WHERE lh.parcelle_id=NEW.parcelle_id AND lh.convention_id=v_parcelle.convention_id
      AND lh.surface_ha=1 AND (lh.client_id=NEW.client_id OR lh.statut='disponible')
      AND NOT EXISTS (SELECT 1 FROM public.plantation_activations pa WHERE pa.lot_id=lh.id AND pa.client_id=NEW.client_id AND pa.statut='active')
    ORDER BY CASE WHEN lh.client_id=NEW.client_id THEN 0 ELSE 1 END,lh.numero_h
    LIMIT (v_units-v_existing)
  LOOP
    UPDATE public.lots_hectares SET client_id=NEW.client_id,statut='attribue',date_attribution=coalesce(date_attribution,current_date),
      notes=concat_ws(' ',notes,'Activation PalmInvest rattachée automatiquement.') WHERE id=v_lot.id;
    INSERT INTO public.acquisition_lots(client_id,lot_id,date_attribution,surface_ha,notes)
    VALUES(NEW.client_id,v_lot.id,current_date,1,'Attribution automatique : 1 ha Client + 1 ha propriétaire.')
    ON CONFLICT (client_id,lot_id) DO NOTHING;
    INSERT INTO public.plantation_activations(lot_id,parcelle_id,proprietaire_id,client_id,surface_client_ha,surface_proprietaire_ha,statut,date_activation,notes,created_by)
    VALUES(v_lot.id,NEW.parcelle_id,v_parcelle.proprietaire_id,NEW.client_id,1,1,'active',coalesce(NEW.date_activation::date,current_date),
      'Activation automatique : 1 ha pour le Client + 1 ha correspondant pour le propriétaire.',NEW.created_by)
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_activation;
    v_done:=v_done+1;
    IF v_activation IS NOT NULL AND NEW.activation_id IS NULL THEN NEW.activation_id:=v_activation; END IF;
  END LOOP;
  IF v_existing+v_done<v_units THEN
    RAISE EXCEPTION 'Lots AgriCapital insuffisants sur la parcelle % : % requis, % disponible(s).',v_parcelle.id_unique,v_units,v_existing+v_done;
  END IF;
  RETURN NEW;
END;
$function$;

-- MIGRATION 20261003185328 | restrict_client_creation_to_client_sales_roles
DROP POLICY IF EXISTS "Staff can insert clients" ON public.clients;
CREATE POLICY "Authorized staff can insert clients"
ON public.clients
FOR INSERT
TO authenticated
WITH CHECK (
  private.is_global_admin(auth.uid())
  OR private.has_role(auth.uid(),'responsable_operations')
  OR private.has_role(auth.uid(),'responsable_commercial')
  OR private.has_role(auth.uid(),'chef_equipe_commercial')
  OR private.has_role(auth.uid(),'commercial')
  OR private.has_role(auth.uid(),'service_client')
  OR private.has_role(auth.uid(),'chef_equipe_service_client')
);

-- MIGRATION 20261003185531 | enforce_paired_shared_lot_capacity
CREATE OR REPLACE FUNCTION public.calculate_convention_parts_and_lots()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_max_lots numeric;
BEGIN
  IF NEW.type_convention IN ('achat','vente') THEN
    NEW.part_agricapital_pct:=100; NEW.part_proprietaire_pct:=0;
  ELSE
    NEW.type_convention:=coalesce(nullif(NEW.type_convention,''),'plante_partage');
    IF NEW.part_agricapital_pct IS NULL THEN NEW.part_agricapital_pct:=50; END IF;
    IF NEW.part_agricapital_pct<0 OR NEW.part_agricapital_pct>100 THEN
      RAISE EXCEPTION 'Le pourcentage AgriCapital doit être compris entre 0 et 100';
    END IF;
    NEW.part_proprietaire_pct:=100-NEW.part_agricapital_pct;
  END IF;
  NEW.part_agricapital_ha:=round((coalesce(NEW.surface_totale_ha,0)*NEW.part_agricapital_pct/100)::numeric,6);
  NEW.part_proprietaire_ha:=round((coalesce(NEW.surface_totale_ha,0)*NEW.part_proprietaire_pct/100)::numeric,6);
  IF NEW.nombre_lots_agricapital<0 THEN RAISE EXCEPTION 'Le nombre de lots AgriCapital ne peut pas être négatif'; END IF;
  v_max_lots:=floor(NEW.part_agricapital_ha);
  IF NEW.type_convention='plante_partage' THEN
    v_max_lots:=least(floor(NEW.part_agricapital_ha),floor(NEW.part_proprietaire_ha));
  END IF;
  IF NEW.nombre_lots_agricapital>v_max_lots THEN
    RAISE EXCEPTION 'Le nombre de lots AgriCapital (%) dépasse la surface appariable disponible (%) ha.',NEW.nombre_lots_agricapital,v_max_lots;
  END IF;
  RETURN NEW;
END;
$function$;

-- MIGRATION 20261003185803 | restore_dg_role_and_regional_client_scope
INSERT INTO public.app_roles(code,nom,court,description,niveau,niveau_label,actif)
VALUES('dg','DG','DG','Direction Générale — accès global à la plateforme, distinct du PDG.',1,'Direction Générale',true)
ON CONFLICT (code) DO UPDATE SET nom=excluded.nom,court=excluded.court,description=excluded.description,niveau=excluded.niveau,niveau_label=excluded.niveau_label,actif=true;

CREATE OR REPLACE FUNCTION private.can_access_client(_user_id uuid, _client_id uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path=''
AS $function$
DECLARE c record; p record;
BEGIN
 IF _user_id IS NULL OR _client_id IS NULL THEN RETURN false; END IF;

 IF private.is_global_admin(_user_id)
    OR private.has_role(_user_id,'responsable_operations')
    OR private.has_role(_user_id,'service_client')
    OR private.has_role(_user_id,'chef_equipe_service_client')
    OR private.has_role(_user_id,'comptable') THEN
   RETURN true;
 END IF;

 SELECT * INTO c FROM public.clients WHERE id=_client_id;
 IF NOT FOUND THEN RETURN false; END IF;

 -- Le commercial explicitement responsable voit toujours son Client.
 IF c.commercial_id=_user_id THEN RETURN true; END IF;
 IF c.user_id=_user_id OR c.created_by=_user_id THEN RETURN true; END IF;

 SELECT * INTO p FROM public.profiles WHERE user_id=_user_id LIMIT 1;
 IF NOT FOUND THEN RETURN false; END IF;

 -- Une affectation directe du profil ou une affectation territoriale donne accès
 -- à tous les dossiers du même périmètre.
 IF c.district_id IS NOT NULL AND p.district_id=c.district_id THEN RETURN true; END IF;
 IF c.region_id IS NOT NULL AND p.region_id=c.region_id THEN RETURN true; END IF;

 IF EXISTS(
   SELECT 1 FROM public.zone_assignments z
   WHERE z.user_id=_user_id
     AND ((z.zone_type='district' AND z.zone_id=c.district_id)
       OR (z.zone_type='region' AND z.zone_id=c.region_id)
       OR (z.zone_type='departement' AND z.zone_id=c.departement_id)
       OR (z.zone_type='sous_prefecture' AND z.zone_id=c.sous_prefecture_id))
 ) THEN RETURN true; END IF;

 IF p.equipe_id IS NOT NULL
    AND (private.has_role(_user_id,'chef_equipe_commercial')
      OR private.has_role(_user_id,'chef_equipe_technique')
      OR private.has_role(_user_id,'responsable_commercial')) THEN
   IF EXISTS(
     SELECT 1 FROM public.profiles member
     WHERE member.equipe_id=p.equipe_id
       AND (member.user_id=c.commercial_id
         OR member.user_id=c.created_by
         OR (c.region_id IS NOT NULL AND member.region_id=c.region_id)
         OR (c.district_id IS NOT NULL AND member.district_id=c.district_id)
         OR EXISTS(
           SELECT 1 FROM public.zone_assignments z
           WHERE z.user_id=member.user_id
             AND ((z.zone_type='district' AND z.zone_id=c.district_id)
               OR (z.zone_type='region' AND z.zone_id=c.region_id)
               OR (z.zone_type='departement' AND z.zone_id=c.departement_id)
               OR (z.zone_type='sous_prefecture' AND z.zone_id=c.sous_prefecture_id))
         )
       )
   ) THEN RETURN true; END IF;
 END IF;

 RETURN false;
END;
$function$;

-- MIGRATION 20261003190129 | finalize_technical_parcel_and_palminvest_idempotency
CREATE OR REPLACE FUNCTION public.trg_prepare_parcelle_plante_partage()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
BEGIN
  NEW.plantation_partagee_activee := CASE
    WHEN lower(coalesce(NEW.mode_surface,'')) IN ('propriete_client','propriete','client') THEN false
    ELSE coalesce(NEW.plantation_partagee_activee,true)
  END;
  NEW.plantation_surface_cible_ha := coalesce(NEW.plantation_surface_cible_ha,NEW.surface_totale_ha);
  NEW.plantation_type_culture := coalesce(nullif(NEW.plantation_type_culture,''),'Palmier à huile');
  NEW.plantation_densite_plants := coalesce(NEW.plantation_densite_plants,143);
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_plantation_after_mise_en_terre()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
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
BEGIN
  IF NEW.type_intervention<>'mise_en_terre' OR NEW.statut<>'realisee' THEN RETURN NEW; END IF;
  IF NEW.client_id IS NULL OR NEW.parcelle_id IS NULL THEN
    RAISE EXCEPTION 'La mise en terre doit être rattachée à un Client et à une parcelle';
  END IF;
  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF v_client.id IS NULL THEN RAISE EXCEPTION 'Client du parcours technique introuvable'; END IF;
  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id FOR UPDATE;
  IF v_parcelle.id IS NULL THEN RAISE EXCEPTION 'Parcelle introuvable pour la mise en terre'; END IF;

  v_surface:=greatest(0,coalesce(v_client.total_hectares,0));
  v_role:='beneficiaire';
  IF v_client.type_client='beneficiaire_particulier' THEN
    SELECT coalesce(max(ba.surface_attribuee_ha),v_surface),coalesce(max(ba.role_attribution),'beneficiaire')
      INTO v_surface,v_role
    FROM public.beneficiaire_attributions ba
    WHERE ba.client_id=v_client.id AND ba.parcelle_id=v_parcelle.id AND ba.statut='active';
  END IF;
  IF v_surface<=0 THEN RAISE EXCEPTION 'La superficie du dossier Client doit être renseignée avant la mise en terre'; END IF;

  v_active:=coalesce(v_client.compte_actif,false) OR v_client.paiement_initial_paye_at IS NOT NULL OR v_client.pi_paye_at IS NOT NULL;
  v_density:=coalesce(v_parcelle.plantation_densite_plants,143);
  v_date:=NEW.date_intervention::date;
  v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique);
  v_actor:=coalesce(auth.uid(),v_client.created_by);

  SELECT p.id INTO v_existing
  FROM public.plantations p
  WHERE p.client_id=v_client.id AND p.parcelle_id=v_parcelle.id
  ORDER BY p.created_at DESC LIMIT 1;

  IF v_existing IS NULL THEN
    INSERT INTO public.plantations(
      client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,nombre_plants,densite_plants,
      district_id,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,localisation_gps_lat,localisation_gps_lng,
      latitude,longitude,date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by
    ) VALUES (
      v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,case when v_active then v_surface else 0 end,(v_surface*v_density)::integer,v_density,
      v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,v_parcelle.village,v_parcelle.village,v_parcelle.village,
      v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,v_date,
      case when v_active then v_date else null end,case when v_active then 'actif' else 'en_attente_pi' end,case when v_active then 'actif' else 'en_attente_pi' end,
      coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),
      case when v_active then 'Créée automatiquement après validation technique de la mise en terre.' else 'Créée automatiquement après validation technique de la mise en terre ; activation après validation du paiement initial.' end,
      v_actor,v_actor
    ) RETURNING id INTO v_existing;
  ELSE
    UPDATE public.plantations
    SET date_plantation=coalesce(date_plantation,v_date),
        date_activation=case when v_active then coalesce(date_activation,v_date) else null end,
        superficie_activee=case when v_active then superficie_ha else 0 end,
        nombre_plants=coalesce(nombre_plants,(superficie_ha*v_density)::integer),
        densite_plants=coalesce(densite_plants,v_density),
        statut=case when v_active then 'actif' else 'en_attente_pi' end,
        statut_global=case when v_active then 'actif' else 'en_attente_pi' end,
        updated_at=now()
    WHERE id=v_existing;
  END IF;

  UPDATE public.clients SET parcelle_id=coalesce(parcelle_id,v_parcelle.id),
    nombre_plantations=(select count(*) from public.plantations where client_id=v_client.id and statut not in ('archive','supprime')),
    phase_actuelle='plantation',updated_at=now() WHERE id=v_client.id;

  IF v_client.type_client='beneficiaire_particulier' THEN
    INSERT INTO public.beneficiaire_attributions(client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes)
    SELECT v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active','Rattachement automatique de la plantation individuelle à la parcelle.'
    WHERE NOT EXISTS(select 1 from public.beneficiaire_attributions ba where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.plantation_id=v_existing and ba.statut='active');
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.ensure_client_parcel_from_technical()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_client public.clients%rowtype;
  v_parcelle uuid;
  v_formula text;
BEGIN
  IF NEW.client_id IS NULL OR NEW.statut<>'realisee' THEN RETURN NEW; END IF;

  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF NOT FOUND THEN RETURN NEW; END IF;
  v_formula:=upper(coalesce(v_client.formule_code,''));

  -- The client-owned automatic parcel model applies to TerraPalm/PalmTerroir.
  IF v_formula NOT LIKE 'PALMTERROIR%' AND v_formula NOT LIKE 'TERRAPALM%' THEN RETURN NEW; END IF;

  v_parcelle:=v_client.parcelle_id;

  IF v_parcelle IS NULL THEN
    INSERT INTO public.parcelles(
      nom,surface_totale_ha,surface_attribuee_ha,district_id,region_id,departement_id,sous_prefecture_id,village,
      localisation_gps_lat,localisation_gps_lng,statut,mode_surface,notes,plantation_partagee_activee,
      plantation_surface_cible_ha,plantation_type_culture,plantation_densite_plants,plantation_date_activation,created_by,updated_by
    )
    VALUES(
      coalesce(nullif(v_client.localite,''),v_client.nom_complet,'Parcelle client'),
      coalesce(v_client.total_hectares,0),0,v_client.district_id,v_client.region_id,v_client.departement_id,v_client.sous_prefecture_id,v_client.localite,
      null,null,'a_valider','propriete_client',
      'Parcelle créée automatiquement lors de la réalisation d’une intervention technique. Propriété déclarée du Client.',
      false,coalesce(v_client.total_hectares,0),'Palmier à huile',143,null,v_client.created_by,v_client.updated_by
    )
    RETURNING id INTO v_parcelle;

    UPDATE public.clients SET parcelle_id=v_parcelle,updated_at=now() WHERE id=v_client.id;
  ELSE
    UPDATE public.parcelles
    SET statut=case when NEW.type_intervention='validation_parcelle' then 'validee' else statut end,
        mode_surface='propriete_client',
        plantation_partagee_activee=false,
        plantation_surface_cible_ha=coalesce(v_client.total_hectares,plantation_surface_cible_ha),
        plantation_type_culture='Palmier à huile',
        plantation_densite_plants=143,
        plantation_date_activation=case when NEW.type_intervention='validation_parcelle' then NEW.date_intervention::date else plantation_date_activation end,
        updated_at=now()
    WHERE id=v_parcelle;
  END IF;

  NEW.parcelle_id:=v_parcelle;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_ensure_client_parcel_from_technical ON public.interventions_techniques;
CREATE TRIGGER trg_ensure_client_parcel_from_technical
BEFORE INSERT OR UPDATE OF statut,type_intervention,client_id ON public.interventions_techniques
FOR EACH ROW EXECUTE FUNCTION public.ensure_client_parcel_from_technical();

CREATE OR REPLACE FUNCTION public.sync_palminvest_lot_activation()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_formula text;
  v_parcelle public.parcelles%rowtype;
  v_client public.clients%rowtype;
  v_units integer;
  v_existing_units integer;
  v_lot record;
  v_activation uuid;
  v_done integer:=0;
BEGIN
  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF NOT FOUND THEN RETURN NEW; END IF;
  v_formula:=upper(coalesce(v_client.formule_code,''));
  IF v_formula NOT LIKE 'PALMINVEST%' OR NEW.parcelle_id IS NULL THEN RETURN NEW; END IF;

  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
  IF NOT FOUND OR v_parcelle.convention_id IS NULL OR NOT v_parcelle.plantation_partagee_activee THEN
    RAISE EXCEPTION 'La plantation PalmInvest doit être rattachée à une parcelle AgriCapital sous convention active';
  END IF;

  -- PalmInvest stores 2 ha per Client plantation: 1 ha Client + 1 ha propriétaire.
  IF mod(coalesce(NEW.superficie_ha,0)::numeric,2)<>0 THEN
    RAISE EXCEPTION 'Une activation PalmInvest doit représenter un multiple de 2 ha : 1 ha Client + 1 ha propriétaire.';
  END IF;
  v_units:=floor(coalesce(NEW.superficie_ha,0)/2);
  IF v_units<=0 THEN RAISE EXCEPTION 'Superficie PalmInvest invalide pour une activation partagée'; END IF;

  SELECT count(*) INTO v_existing_units
  FROM public.plantation_activations pa
  WHERE pa.client_id=NEW.client_id AND pa.parcelle_id=NEW.parcelle_id AND pa.statut='active';

  IF v_existing_units>=v_units THEN
    RETURN NEW;
  END IF;

  FOR v_lot IN
    SELECT lh.* FROM public.lots_hectares lh
    WHERE lh.parcelle_id=NEW.parcelle_id AND lh.convention_id=v_parcelle.convention_id AND lh.surface_ha=1
      AND (lh.client_id=NEW.client_id OR lh.statut='disponible')
      AND NOT EXISTS (SELECT 1 FROM public.plantation_activations pa WHERE pa.lot_id=lh.id AND pa.client_id=NEW.client_id AND pa.statut='active')
    ORDER BY CASE WHEN lh.client_id=NEW.client_id THEN 0 ELSE 1 END,lh.numero_h
    LIMIT (v_units-v_existing_units)
  LOOP
    UPDATE public.lots_hectares SET client_id=NEW.client_id,statut='attribue',date_attribution=coalesce(date_attribution,current_date),
      notes=concat_ws(' ',notes,'Activation PalmInvest rattachée automatiquement.') WHERE id=v_lot.id;
    INSERT INTO public.acquisition_lots(client_id,lot_id,date_attribution,surface_ha,notes)
      VALUES(NEW.client_id,v_lot.id,current_date,1,'Attribution automatique : 1 ha Client + 1 ha propriétaire.')
      ON CONFLICT (client_id,lot_id) DO NOTHING;
    INSERT INTO public.plantation_activations(
      lot_id,parcelle_id,proprietaire_id,client_id,surface_client_ha,surface_proprietaire_ha,statut,date_activation,notes,created_by
    ) VALUES(
      v_lot.id,NEW.parcelle_id,v_parcelle.proprietaire_id,NEW.client_id,1,1,'active',coalesce(NEW.date_activation::date,current_date),
      'Activation automatique : 1 ha pour le Client + 1 ha correspondant pour le propriétaire.',NEW.created_by
    ) ON CONFLICT DO NOTHING RETURNING id INTO v_activation;
    v_done:=v_done+1;
    IF v_activation IS NOT NULL AND NEW.activation_id IS NULL THEN NEW.activation_id:=v_activation; END IF;
  END LOOP;

  IF v_existing_units+v_done<v_units THEN
    RAISE EXCEPTION 'Lots AgriCapital insuffisants sur la parcelle % : % lot(s) requis, % disponible(s).',v_parcelle.id_unique,v_units,v_existing_units+v_done;
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_sync_palminvest_lot_activation ON public.plantations;
CREATE TRIGGER trg_sync_palminvest_lot_activation
BEFORE INSERT OR UPDATE OF client_id,parcelle_id,superficie_ha,date_activation,statut ON public.plantations
FOR EACH ROW EXECUTE FUNCTION public.sync_palminvest_lot_activation();

UPDATE public.parcelles SET mode_surface='plante_partage',plantation_partagee_activee=true,plantation_densite_plants=143 WHERE id='6d00d15d-f7aa-4b31-ad6f-2b7d4a14c9e4';
UPDATE public.parcelles SET plantation_densite_plants=143 WHERE mode_surface='propriete_client';


-- MIGRATION 20261003190304 | finalize_remaining_density_default_143
CREATE OR REPLACE FUNCTION public.trg_normalize_particular_plantation_shared()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_type text; v_parcelle public.parcelles%rowtype; v_beneficiary numeric; v_physical numeric; v_density integer;
BEGIN
  IF NEW.client_id IS NULL THEN RETURN NEW; END IF;
  SELECT type_client INTO v_type FROM public.clients WHERE id=NEW.client_id;
  IF v_type <> 'beneficiaire_particulier' THEN RETURN NEW; END IF;
  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id;
  IF v_parcelle.id IS NULL THEN RETURN NEW; END IF;
  v_beneficiary:=coalesce(NEW.superficie_ha,0);
  IF v_beneficiary<=0 THEN RETURN NEW; END IF;
  v_physical:=greatest(coalesce(v_parcelle.surface_totale_ha,0),2*v_beneficiary);
  v_density:=coalesce(v_parcelle.plantation_densite_plants,NEW.densite_plants,143);
  UPDATE public.parcelles SET mode_surface='foncier',surface_totale_ha=v_physical,surface_proprietaire_ha=v_physical/2,
    surface_agricapital_ha=v_physical/2,surface_attribuee_ha=v_beneficiary,surface_disponible_ha=greatest(0,v_physical/2-v_beneficiary),
    plantation_partagee_activee=true,plantation_surface_cible_ha=v_physical,plantation_type_culture=coalesce(plantation_type_culture,'Palmier à huile'),
    plantation_densite_plants=v_density,updated_at=now() WHERE id=v_parcelle.id;
  UPDATE public.plantations SET client_id=null,role_attribution='partage',superficie_ha=v_physical,superficie_activee=v_physical,
    nombre_plants=(v_physical*v_density)::integer,densite_plants=v_density,statut=coalesce(nullif(statut,''),'actif'),
    statut_global=coalesce(nullif(statut_global,''),'actif'),updated_at=now() WHERE id=NEW.id;
  IF NOT EXISTS(select 1 from public.beneficiaire_attributions where client_id=NEW.client_id and parcelle_id=NEW.parcelle_id and statut='active') THEN
    INSERT INTO public.beneficiaire_attributions(client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes)
    VALUES(NEW.client_id,NEW.parcelle_id,NEW.id,v_beneficiary,'beneficiaire','active','Quote-part bénéficiaire particulier dans un actif agricole partagé. Aucun paiement requis.');
  END IF;
  RETURN NEW;
END;
$function$;

-- MIGRATION 20261003190419 | restore_beneficiary_plantation_sync_with_density_143
CREATE OR REPLACE FUNCTION public.create_plantation_after_mise_en_terre()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
DECLARE v_client public.clients%rowtype; v_parcelle public.parcelles%rowtype; v_existing uuid; v_surface numeric; v_density integer; v_date date; v_name text; v_role text; v_active boolean; v_actor uuid;
BEGIN
  IF NEW.type_intervention<>'mise_en_terre' OR NEW.statut<>'realisee' THEN RETURN NEW; END IF;
  IF NEW.client_id IS NULL OR NEW.parcelle_id IS NULL THEN RAISE EXCEPTION 'La mise en terre doit être rattachée à un Client et à une parcelle'; END IF;
  SELECT * INTO v_client FROM public.clients WHERE id=NEW.client_id;
  IF v_client.id IS NULL THEN RAISE EXCEPTION 'Client du parcours technique introuvable'; END IF;
  SELECT * INTO v_parcelle FROM public.parcelles WHERE id=NEW.parcelle_id FOR UPDATE;
  IF v_parcelle.id IS NULL THEN RAISE EXCEPTION 'Parcelle introuvable pour la mise en terre'; END IF;
  v_surface:=greatest(0,coalesce(v_client.total_hectares,0)); v_role:='beneficiaire';
  IF v_client.type_client='beneficiaire_particulier' THEN
    SELECT coalesce(max(ba.surface_attribuee_ha),v_surface),coalesce(max(ba.role_attribution),'beneficiaire')
    INTO v_surface,v_role FROM public.beneficiaire_attributions ba
    WHERE ba.client_id=v_client.id AND ba.parcelle_id=v_parcelle.id AND ba.statut='active';
  END IF;
  IF v_surface<=0 THEN RAISE EXCEPTION 'La superficie du dossier Client doit être renseignée avant la mise en terre'; END IF;
  v_active:=coalesce(v_client.compte_actif,false) OR v_client.paiement_initial_paye_at IS NOT NULL OR v_client.pi_paye_at IS NOT NULL;
  v_density:=coalesce(v_parcelle.plantation_densite_plants,143); v_date:=NEW.date_intervention::date;
  v_name:='Plantation '||coalesce(nullif(v_client.nom_complet,''),v_client.id_unique); v_actor:=coalesce(auth.uid(),v_client.created_by);
  SELECT p.id INTO v_existing FROM public.plantations p WHERE p.client_id=v_client.id AND p.parcelle_id=v_parcelle.id ORDER BY p.created_at DESC LIMIT 1;
  IF v_existing IS NULL THEN
    INSERT INTO public.plantations(client_id,parcelle_id,role_attribution,nom,nom_plantation,superficie_ha,superficie_activee,nombre_plants,densite_plants,district_id,region_id,departement_id,sous_prefecture_id,village,village_nom,localite,localisation_gps_lat,localisation_gps_lng,latitude,longitude,date_plantation,date_activation,statut,statut_global,type_culture,notes,created_by,updated_by)
    VALUES(v_client.id,v_parcelle.id,v_role,v_name,v_name,v_surface,case when v_active then v_surface else 0 end,(v_surface*v_density)::integer,v_density,v_parcelle.district_id,v_parcelle.region_id,v_parcelle.departement_id,v_parcelle.sous_prefecture_id,v_parcelle.village,v_parcelle.village,v_parcelle.village,v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,v_parcelle.localisation_gps_lat,v_parcelle.localisation_gps_lng,v_date,case when v_active then v_date else null end,case when v_active then 'actif' else 'en_attente_pi' end,case when v_active then 'actif' else 'en_attente_pi' end,coalesce(v_parcelle.plantation_type_culture,'Palmier à huile'),case when v_active then 'Créée automatiquement après validation technique de la mise en terre.' else 'Créée automatiquement après validation technique de la mise en terre ; activation après validation du paiement initial.' end,v_actor,v_actor)
    RETURNING id INTO v_existing;
  ELSE
    UPDATE public.plantations SET date_plantation=coalesce(date_plantation,v_date),date_activation=case when v_active then coalesce(date_activation,v_date) else null end,superficie_activee=case when v_active then superficie_ha else 0 end,nombre_plants=coalesce(nombre_plants,(superficie_ha*v_density)::integer),densite_plants=coalesce(densite_plants,v_density),statut=case when v_active then 'actif' else 'en_attente_pi' end,statut_global=case when v_active then 'actif' else 'en_attente_pi' end,updated_at=now() WHERE id=v_existing;
  END IF;
  UPDATE public.clients SET parcelle_id=coalesce(parcelle_id,v_parcelle.id),nombre_plantations=(select count(*) from public.plantations where client_id=v_client.id and statut not in ('archive','supprime')),phase_actuelle='plantation',updated_at=now() WHERE id=v_client.id;
  IF v_client.type_client='beneficiaire_particulier' THEN
    INSERT INTO public.beneficiaire_attributions(client_id,parcelle_id,plantation_id,surface_attribuee_ha,role_attribution,statut,notes)
    SELECT v_client.id,v_parcelle.id,v_existing,v_surface,v_role,'active','Rattachement automatique de la plantation individuelle à la parcelle.'
    WHERE NOT EXISTS(select 1 from public.beneficiaire_attributions ba where ba.client_id=v_client.id and ba.parcelle_id=v_parcelle.id and ba.plantation_id=v_existing and ba.statut='active');
  END IF;
  RETURN NEW;
END;
$function$;


-- Import du Journal des opérations AgriCapital (déc. 2024 – mai 2026) : sorties uniquement, comme le formulaire de sortie.
do $import$
declare
  r record; v_exp uuid; v_tx uuid; v_ts timestamptz;
begin
  if exists (select 1 from public.finance_expenses where reference ~ '^JO-D[0-9]{2}$') then
    raise exception 'Import déjà effectué';
  end if;
  perform set_config('app.audit_suppress','true',true);
  for r in select * from (values
($q$D05$q$,$q$2024-12-01$q$::date,$q$FOURNITURES AGRICOLES$q$,$q$Achat sachets pépinière (lot initial — 21 000 unités)$q$,210000,$q$Achat / Approv.$q$,$q$Fournitures pépinière$q$),
($q$D06$q$,$q$2024-12-05$q$::date,$q$FOURNITURES AGRICOLES$q$,$q$Achat terre végétale et compost pour remplissage sachets$q$,80000,$q$Achat / Approv.$q$,$q$Fournitures pépinière$q$),
($q$D07$q$,$q$2024-12-10$q$::date,$q$SEMENCES ET MATÉRIEL VÉGÉTAL$q$,$q$Achat semences / noix sélectionnées palmier à huile$q$,800000,$q$Achat / Approv.$q$,$q$Semences agricoles$q$),
($q$D08$q$,$q$2024-12-15$q$::date,$q$MAIN-D’ŒUVRE$q$,$q$Main-d'œuvre remplissage sachets et mise en place plants$q$,280000,$q$Dépense opérationnelle$q$,$q$Main-d'œuvre pépinière$q$),
($q$D09$q$,$q$2024-12-20$q$::date,$q$IRRIGATION ET POMPAGE$q$,$q$Motopompe irrigation + accessoires (vannes, raccords)$q$,480000,$q$Achat / Approv.$q$,$q$Équipement irrigation$q$),
($q$D10$q$,$q$2024-12-22$q$::date,$q$IRRIGATION ET POMPAGE$q$,$q$Tuyauterie et citerne de stockage d'eau$q$,220000,$q$Achat / Approv.$q$,$q$Équipement irrigation$q$),
($q$D11$q$,$q$2024-12-28$q$::date,$q$MAIN-D’ŒUVRE$q$,$q$Installation système d'irrigation — main-d'œuvre$q$,70000,$q$Dépense opérationnelle$q$,$q$Main-d'œuvre pépinière$q$),
($q$D12$q$,$q$2025-01-05$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière — désherbage et arrosage (janvier 2025)$q$,60000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D13$q$,$q$2025-01-10$q$::date,$q$INTRANTS AGRICOLES$q$,$q$Engrais NPK et produits phytosanitaires — phase pépinière$q$,85000,$q$Achat / Approv.$q$,$q$Intrants agricoles$q$),
($q$D14$q$,$q$2025-01-20$q$::date,$q$CARBURANT$q$,$q$Carburant motopompe + déplacements terrain (janvier)$q$,45000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D15$q$,$q$2025-02-05$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière — désherbage et arrosage (février 2025)$q$,60000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D16$q$,$q$2025-02-15$q$::date,$q$INTRANTS AGRICOLES$q$,$q$Produits phytosanitaires complémentaires$q$,35000,$q$Achat / Approv.$q$,$q$Intrants agricoles$q$),
($q$D17$q$,$q$2025-02-20$q$::date,$q$CARBURANT$q$,$q$Carburant motopompe + déplacements terrain (février)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D18$q$,$q$2025-03-05$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière — désherbage et arrosage (mars 2025)$q$,60000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D19$q$,$q$2025-03-15$q$::date,$q$INTRANTS AGRICOLES$q$,$q$Engrais complémentaires + tuteurs bambou$q$,45000,$q$Achat / Approv.$q$,$q$Intrants agricoles$q$),
($q$D20$q$,$q$2025-03-25$q$::date,$q$CARBURANT$q$,$q$Carburant motopompe + déplacements terrain (mars)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D21$q$,$q$2025-04-01$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière — suivi technique (avril 2025)$q$,60000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D22$q$,$q$2025-04-10$q$::date,$q$PUBLICITÉ ET SUPPORTS DE COMMUNICATION$q$,$q$Impression flyers AgriCapital — lot 1 (500 ex.)$q$,80000,$q$Achat / Approv.$q$,$q$Communication$q$),
($q$D23$q$,$q$2025-04-15$q$::date,$q$PUBLICITÉ ET SUPPORTS DE COMMUNICATION$q$,$q$Conception supports visuels + branding (flyers, affiches)$q$,150000,$q$Achat / Approv.$q$,$q$Communication$q$),
($q$D24$q$,$q$2025-04-20$q$::date,$q$CARBURANT$q$,$q$Carburant + déplacements terrain (avril)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D25$q$,$q$2025-04-25$q$::date,$q$MARKETING$q$,$q$Prospection commerciale — mobilisation prospects Daloa$q$,80000,$q$Dépense opérationnelle$q$,$q$Prospection commerciale$q$),
($q$D26$q$,$q$2025-04-30$q$::date,$q$FOURNITURES DE BUREAU$q$,$q$Fournitures bureau et frais impression dossiers$q$,40000,$q$Achat / Approv.$q$,$q$Fournitures bureau$q$),
($q$D27$q$,$q$2025-05-05$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière + suivi technique (mai 2025)$q$,55000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D28$q$,$q$2025-05-15$q$::date,$q$FRAIS DE MISSION$q$,$q$Déplacement mission prospection foncière — zone Taureau$q$,50000,$q$Dépense opérationnelle$q$,$q$Prospection foncière$q$),
($q$D29$q$,$q$2025-05-20$q$::date,$q$CARBURANT$q$,$q$Carburant + logistique terrain (mai)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D30$q$,$q$2025-06-01$q$::date,$q$MARKETING$q$,$q$Prospection commerciale — campagne de sensibilisation$q$,60000,$q$Dépense opérationnelle$q$,$q$Prospection commerciale$q$),
($q$D31$q$,$q$2025-06-10$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière + suivi technique (juin 2025)$q$,55000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D32$q$,$q$2025-06-20$q$::date,$q$FRAIS DE REPRÉSENTATION$q$,$q$Préparation lancement — logistique, communication$q$,120000,$q$Dépense opérationnelle$q$,$q$Lancement officiel$q$),
($q$D33$q$,$q$2025-06-28$q$::date,$q$FRAIS DE REPRÉSENTATION$q$,$q$Lancement officiel — Foyer des Jeunes, Gonaté (location, sono, chaises, déco)$q$,600000,$q$Dépense opérationnelle$q$,$q$Lancement officiel$q$),
($q$D34$q$,$q$2025-06-28$q$::date,$q$RESTAURATION$q$,$q$Restauration & rafraîchissements — Lancement Gonaté$q$,250000,$q$Dépense opérationnelle$q$,$q$Lancement officiel$q$),
($q$D35$q$,$q$2025-06-28$q$::date,$q$LOGISTIQUE$q$,$q$Transport & logistique — Lancement Gonaté$q$,100000,$q$Dépense opérationnelle$q$,$q$Lancement officiel$q$),
($q$D36$q$,$q$2025-07-10$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière + suivi technique (juillet 2025)$q$,55000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D37$q$,$q$2025-07-20$q$::date,$q$CARBURANT$q$,$q$Carburant + déplacements terrain (juillet)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D38$q$,$q$2025-07-25$q$::date,$q$MARKETING$q$,$q$Prospection commerciale et sensibilisation (juillet)$q$,60000,$q$Dépense opérationnelle$q$,$q$Prospection commerciale$q$),
($q$D39$q$,$q$2025-08-10$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière + suivi technique (août 2025)$q$,55000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D40$q$,$q$2025-08-20$q$::date,$q$CARBURANT$q$,$q$Carburant + déplacements terrain (août)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D41$q$,$q$2025-09-05$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière + suivi technique (septembre 2025)$q$,55000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D42$q$,$q$2025-09-15$q$::date,$q$FRAIS DE MISSION$q$,$q$Prospection foncière — suivi convention 25 ha$q$,50000,$q$Dépense opérationnelle$q$,$q$Prospection foncière$q$),
($q$D43$q$,$q$2025-09-20$q$::date,$q$CARBURANT$q$,$q$Carburant + déplacements (septembre)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D44$q$,$q$2025-10-10$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière + suivi technique (octobre 2025)$q$,55000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D45$q$,$q$2025-10-20$q$::date,$q$PUBLICITÉ ET SUPPORTS DE COMMUNICATION$q$,$q$Préparation 2e lancement — impression supports & logistique$q$,150000,$q$Dépense opérationnelle$q$,$q$Lancement officiel$q$),
($q$D46$q$,$q$2025-10-25$q$::date,$q$CARBURANT$q$,$q$Carburant + déplacements terrain (octobre)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D47$q$,$q$2025-11-05$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière + suivi technique (novembre 2025)$q$,55000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D48$q$,$q$2025-11-19$q$::date,$q$FRAIS DE REPRÉSENTATION$q$,$q$2e Lancement — Démarrage pépinière site Taureau (sono, mobilisation communautaire)$q$,400000,$q$Dépense opérationnelle$q$,$q$Lancement officiel$q$),
($q$D49$q$,$q$2025-11-19$q$::date,$q$RESTAURATION$q$,$q$Restauration & rafraîchissements — Lancement Taureau$q$,200000,$q$Dépense opérationnelle$q$,$q$Lancement officiel$q$),
($q$D50$q$,$q$2025-11-19$q$::date,$q$LOGISTIQUE$q$,$q$Transport & logistique — Lancement Taureau$q$,100000,$q$Dépense opérationnelle$q$,$q$Lancement officiel$q$),
($q$D51$q$,$q$2025-12-01$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière — décembre 2025$q$,55000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D52$q$,$q$2025-12-10$q$::date,$q$CARBURANT$q$,$q$Carburant + déplacements terrain (décembre 2025)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D53$q$,$q$2025-12-20$q$::date,$q$FOURNITURES DE BUREAU$q$,$q$Fournitures et consommables bureau (déc 2025)$q$,30000,$q$Achat / Approv.$q$,$q$Fournitures bureau$q$),
($q$D54$q$,$q$2025-12-25$q$::date,$q$MARKETING$q$,$q$Prospection commerciale — fin d'année$q$,50000,$q$Dépense opérationnelle$q$,$q$Prospection commerciale$q$),
($q$D01$q$,$q$2026-01-03$q$::date,$q$FRAIS DE MISSION$q$,$q$Mission opérationnelle à Vavoua — Équipe terrain$q$,100000,$q$Dépense opérationnelle$q$,$q$Mission Équipe Vavoua$q$),
($q$D02$q$,$q$2026-01-07$q$::date,$q$SEMENCES ET MATÉRIEL VÉGÉTAL$q$,$q$140 ha de graines germées — 7 000 000 FCFA avancé sur 14 000 000 FCFA$q$,7000000,$q$Achat / Approv.$q$,$q$140 ha graines germées$q$),
($q$D55$q$,$q$2026-02-10$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière — février 2026$q$,55000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D56$q$,$q$2026-02-15$q$::date,$q$CARBURANT$q$,$q$Carburant motopompe + déplacements (février 2026)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D57$q$,$q$2026-03-01$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière — mars 2026$q$,55000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D58$q$,$q$2026-03-10$q$::date,$q$MARKETING$q$,$q$Prospection commerciale — relance souscripteurs$q$,60000,$q$Dépense opérationnelle$q$,$q$Prospection commerciale$q$),
($q$D59$q$,$q$2026-03-20$q$::date,$q$CARBURANT$q$,$q$Carburant + déplacements terrain (mars 2026)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D60$q$,$q$2026-04-05$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière — avril 2026$q$,55000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D61$q$,$q$2026-04-15$q$::date,$q$CARBURANT$q$,$q$Carburant + déplacements terrain (avril 2026)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D03$q$,$q$2026-04-24$q$::date,$q$PRODUITS PHYTOSANITAIRES$q$,$q$Achat d'herbicides pour la pépinière$q$,2000,$q$Achat / Approv.$q$,$q$Achats herbicides$q$),
($q$D62$q$,$q$2026-05-05$q$::date,$q$ENTRETIEN$q$,$q$Entretien pépinière — mai 2026$q$,55000,$q$Dépense opérationnelle$q$,$q$Entretien pépinière$q$),
($q$D63$q$,$q$2026-05-15$q$::date,$q$CARBURANT$q$,$q$Carburant + déplacements terrain (mai 2026)$q$,40000,$q$Dépense opérationnelle$q$,$q$Carburant / transport$q$),
($q$D04$q$,$q$2026-05-16$q$::date,$q$FRAIS DE MISSION$q$,$q$Mission Vavoua — DG & M. DIDO$q$,20000,$q$Dépense opérationnelle$q$,$q$Mission opérationnelle Vavoua$q$),
($q$D64$q$,$q$2026-05-25$q$::date,$q$INTRANTS AGRICOLES$q$,$q$Achat engrais et intrants — mai 2026$q$,60000,$q$Achat / Approv.$q$,$q$Intrants agricoles$q$)
  ) as t(ref,d,cat,descr,amt,typ,src) order by d, ref
  loop
    v_ts := (r.d::timestamp + time '12:00') at time zone 'Africa/Abidjan';
    if r.ref = 'D02' then
      -- 7 000 000 FCFA avancés sur 14 000 000 FCFA : sortie partielle, comme les règlements partiels du CRM
      insert into public.finance_expenses(expense_category,description,is_direct_cost,expense_date,total_amount,paid_amount,status,reference,notes)
      values (r.cat, r.descr, false, r.d, 14000000, 7000000, 'partial', 'JO-'||r.ref, 'Journal des opérations — '||r.typ||' · '||r.src)
      returning id into v_exp;
      insert into public.finance_transactions(direction,category,label,amount,gross_amount,fee_rate,fee_amount,fee_applied,transaction_date,reference,status,source_type,source_id,notes)
      values ('sortie', r.cat, r.cat||' — '||r.descr, 7000000, 7000000, 0, 0, false, v_ts, 'JO-'||r.ref, 'valide', 'finance_expense', v_exp, r.descr)
      returning id into v_tx;
      insert into public.finance_expense_payments(expense_id,transaction_id,amount,paid_at,gross_amount,fee_rate,fee_amount,fee_applied,status)
      values (v_exp, v_tx, 7000000, v_ts, 7000000, 0, 0, false, 'valide');
    else
      insert into public.finance_expenses(expense_category,description,is_direct_cost,expense_date,total_amount,paid_amount,status,reference,notes)
      values (r.cat, r.descr, false, r.d, r.amt, r.amt, 'paid', 'JO-'||r.ref, 'Journal des opérations — '||r.typ||' · '||r.src)
      returning id into v_exp;
      insert into public.finance_transactions(direction,category,label,amount,gross_amount,fee_rate,fee_amount,fee_applied,transaction_date,reference,status,source_type,source_id,notes)
      values ('sortie','DEPENSE', r.cat, r.amt, r.amt, 0, 0, false, v_ts, 'JO-'||r.ref, 'valide', 'finance_expense', v_exp, r.descr)
      returning id into v_tx;
      update public.finance_expenses set transaction_id = v_tx where id = v_exp;
    end if;
  end loop;
end
$import$;

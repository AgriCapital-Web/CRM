-- Tarifs 2027 versionnés, historique des offres/promotions et liaison aux contrats.
begin;
create table if not exists public.offre_tarif_versions (
 id uuid primary key default gen_random_uuid(), offre_id uuid not null references public.offres(id) on delete restrict,
 version_code text not null, valide_du timestamptz not null, valide_jusquau timestamptz,
 instantane jsonb not null, created_at timestamptz not null default now(),
 unique(offre_id,version_code), check(valide_jusquau is null or valide_jusquau>valide_du));
create index if not exists idx_offre_tarif_versions_validity on public.offre_tarif_versions(offre_id,valide_du,valide_jusquau);
alter table public.offre_tarif_versions enable row level security;
insert into public.offre_tarif_versions(offre_id,version_code,valide_du,valide_jusquau,instantane)
select o.id,'2026','2000-01-01 00:00:00+00','2027-01-01 00:00:00+00',
 jsonb_build_object('offer',to_jsonb(o),'tarifs',jsonb_build_object(
 'montant_pi_par_ha',o.montant_pi_par_ha,'mensualite_par_ha',o.mensualite_par_ha,
 'duree_paiement_mois',o.duree_paiement_mois,'montant_total_par_ha',o.montant_total_par_ha,
 'montant_cash_par_ha',o.montant_cash_par_ha,'tranches_paiement',o.tranches_paiement,
 'formules_configuration',o.formules_configuration)) from public.offres o
on conflict(offre_id,version_code) do nothing;
insert into public.offre_tarif_versions(offre_id,version_code,valide_du,instantane)
select o.id,'2027','2027-01-01 00:00:00+00',
case upper(coalesce(o.famille_offre,''))
when 'PALMINVEST' then jsonb_build_object('version','2027','offer_id',o.id,'code',o.code,'nom',o.nom,
 'montant_pi_par_ha',319900,'mensualite_par_ha',59900,'duree_paiement_mois',42,'montant_total_par_ha',2835700,'montant_cash_par_ha',2609100,
 'tranches_paiement',jsonb_build_array(jsonb_build_object('type','mensualite','mois',42,'mois_debut',1,'mois_fin',42,'mensualite_par_ha',59900,'total_periode_par_ha',2515800)),
 'formules_configuration',(select jsonb_agg(f.value||jsonb_build_object('montant_pi_par_ha',319900,'mensualite_par_ha',59900,'duree_paiement_mois',42,'montant_total_par_ha',2835700,'montant_cash_par_ha',2609100,'tranches_paiement',jsonb_build_array(jsonb_build_object('type','mensualite','mois',42,'mois_debut',1,'mois_fin',42,'mensualite_par_ha',59900,'total_periode_par_ha',2515800))) order by f.ordinality from jsonb_array_elements(o.formules_configuration) with ordinality f(value,ordinality)))
when 'TERRAPALM' then jsonb_build_object('version','2027','offer_id',o.id,'code',o.code,'nom',o.nom,
 'montant_pi_par_ha',179900,'mensualite_par_ha',39900,'duree_paiement_mois',42,'montant_total_par_ha',1855700,'montant_cash_par_ha',1672900,
 'tranches_paiement',jsonb_build_array(jsonb_build_object('type','mensualite','mois',42,'mois_debut',1,'mois_fin',42,'mensualite_par_ha',39900,'total_periode_par_ha',1675800)),
 'formules_configuration',(select jsonb_agg(f.value||jsonb_build_object('montant_pi_par_ha',179900,'mensualite_par_ha',39900,'duree_paiement_mois',42,'montant_total_par_ha',1855700,'montant_cash_par_ha',1672900,'tranches_paiement',jsonb_build_array(jsonb_build_object('type','mensualite','mois',42,'mois_debut',1,'mois_fin',42,'mensualite_par_ha',39900,'total_periode_par_ha',1675800))) order by f.ordinality from jsonb_array_elements(o.formules_configuration) with ordinality f(value,ordinality)))
when 'PALMTERROIR' then jsonb_build_object('version','2027','offer_id',o.id,'code',o.code,'nom',o.nom,'formules_configuration',jsonb_build_array(
 jsonb_build_object('nom','Essentielle','code','PALMTERROIR_ESSENTIELLE','montant_pi_par_ha',259600,'mensualite_par_ha',3500,'duree_paiement_mois',36,'montant_total_par_ha',385600,'utilise_tarif_commun',false,'tranches_paiement',jsonb_build_array(jsonb_build_object('type','mensualite','mois',36,'mois_debut',1,'mois_fin',36,'mensualite_par_ha',3500,'total_periode_par_ha',126000))),
 jsonb_build_object('nom','Flexible','code','PALMTERROIR_FLEXIBLE_PLUS','montant_pi_par_ha',89600,'mensualite_par_ha',11900,'duree_paiement_mois',36,'montant_total_par_ha',518000,'utilise_tarif_commun',false,'tranches_paiement',jsonb_build_array(jsonb_build_object('type','mensualite','mois',36,'mois_debut',1,'mois_fin',36,'mensualite_par_ha',11900,'total_periode_par_ha',428400)))))
end
from public.offres o where upper(coalesce(o.famille_offre,'')) in ('PALMINVEST','TERRAPALM','PALMTERROIR')
on conflict(offre_id,version_code) do nothing;

alter table public.clients add column if not exists offre_tarif_version_id uuid references public.offre_tarif_versions(id) on delete restrict;
update public.clients c set offre_tarif_version_id=v.id from public.offre_tarif_versions v
where c.offre_id=v.offre_id and c.offre_tarif_version_id is null and c.created_at>=v.valide_du
and (v.valide_jusquau is null or c.created_at<v.valide_jusquau);
create or replace function public.lier_version_tarif_client() returns trigger language plpgsql security definer set search_path=public as $$
begin
 if new.offre_id is not null and new.offre_tarif_version_id is null then
  select v.id into new.offre_tarif_version_id from public.offre_tarif_versions v where v.offre_id=new.offre_id
   and v.valide_du<=coalesce(new.created_at,now()) and (v.valide_jusquau is null or coalesce(new.created_at,now())<v.valide_jusquau)
   order by v.valide_du desc limit 1;
 end if; return new;
end $$;
drop trigger if exists trg_lier_version_tarif_client on public.clients;
create trigger trg_lier_version_tarif_client before insert or update of offre_id,offre_tarif_version_id on public.clients
for each row execute function public.lier_version_tarif_client();

create table if not exists public.offres_promotions_historique(
 id bigint generated always as identity primary key, entite text not null check(entite in ('offre','promotion')),
 entite_id uuid not null, evenement text not null, instantane jsonb not null,enregistre_le timestamptz not null default now());
create index if not exists idx_offres_promotions_historique_lookup on public.offres_promotions_historique(entite,entite_id,enregistre_le desc);
alter table public.offres_promotions_historique enable row level security;
insert into public.offres_promotions_historique(entite,entite_id,evenement,instantane)
select 'promotion',p.id,'initial_snapshot',to_jsonb(p) from public.promotions p
where not exists(select 1 from public.offres_promotions_historique h where h.entite='promotion' and h.entite_id=p.id);
create or replace function public.archiver_offre_promotion() returns trigger language plpgsql security definer set search_path=public as $$
begin
 insert into public.offres_promotions_historique(entite,entite_id,evenement,instantane)
 values(case when tg_table_name='offres' then 'offre' else 'promotion' end,
 case when tg_op='DELETE' then old.id else new.id end,lower(tg_op),
 case when tg_op='DELETE' then to_jsonb(old) else to_jsonb(new) end);
 if tg_op='DELETE' then return old; end if; return new;
end $$;
drop trigger if exists trg_archiver_offre on public.offres;
create trigger trg_archiver_offre after update or delete on public.offres for each row execute function public.archiver_offre_promotion();
drop trigger if exists trg_archiver_promotion on public.promotions;
create trigger trg_archiver_promotion after update or delete on public.promotions for each row execute function public.archiver_offre_promotion();

create or replace function public.activer_tarifs_agricapital_2027() returns void language plpgsql security definer set search_path=public as $$
declare v_pi uuid; v_tp uuid; v_pt uuid;
begin
 select id into v_pi from public.offres where upper(coalesce(famille_offre,''))='PALMINVEST' and actif=true order by ordre limit 1;
 select id into v_tp from public.offres where upper(coalesce(famille_offre,''))='TERRAPALM' and actif=true order by ordre limit 1;
 select id into v_pt from public.offres where upper(coalesce(famille_offre,''))='PALMTERROIR' and actif=true order by ordre limit 1;
 if v_pi is not null then update public.offres set montant_pi_par_ha=319900,mensualite_par_ha=59900,duree_paiement_mois=42,montant_total_par_ha=2835700,montant_cash_par_ha=2609100,
 tranches_paiement=jsonb_build_array(jsonb_build_object('type','mensualite','mois',42,'mois_debut',1,'mois_fin',42,'mensualite_par_ha',59900,'total_periode_par_ha',2515800)),
 formules_configuration=(select jsonb_agg(f.value||jsonb_build_object('montant_pi_par_ha',319900,'mensualite_par_ha',59900,'duree_paiement_mois',42,'montant_total_par_ha',2835700,'montant_cash_par_ha',2609100,'tranches_paiement',jsonb_build_array(jsonb_build_object('type','mensualite','mois',42,'mois_debut',1,'mois_fin',42,'mensualite_par_ha',59900,'total_periode_par_ha',2515800))) order by f.ordinality from jsonb_array_elements(formules_configuration) with ordinality f(value,ordinality)),updated_at=now() where id=v_pi; end if;
 if v_tp is not null then update public.offres set montant_pi_par_ha=179900,mensualite_par_ha=39900,duree_paiement_mois=42,montant_total_par_ha=1855700,montant_cash_par_ha=1672900,
 tranches_paiement=jsonb_build_array(jsonb_build_object('type','mensualite','mois',42,'mois_debut',1,'mois_fin',42,'mensualite_par_ha',39900,'total_periode_par_ha',1675800)),
 formules_configuration=(select jsonb_agg(f.value||jsonb_build_object('montant_pi_par_ha',179900,'mensualite_par_ha',39900,'duree_paiement_mois',42,'montant_total_par_ha',1855700,'montant_cash_par_ha',1672900,'tranches_paiement',jsonb_build_array(jsonb_build_object('type','mensualite','mois',42,'mois_debut',1,'mois_fin',42,'mensualite_par_ha',39900,'total_periode_par_ha',1675800))) order by f.ordinality from jsonb_array_elements(formules_configuration) with ordinality f(value,ordinality)),updated_at=now() where id=v_tp; end if;
 if v_pt is not null then update public.offres set montant_pi_par_ha=259600,mensualite_par_ha=3500,duree_paiement_mois=36,montant_total_par_ha=385600,montant_cash_par_ha=0,
 tranches_paiement=jsonb_build_array(jsonb_build_object('type','mensualite','mois',36,'mois_debut',1,'mois_fin',36,'mensualite_par_ha',3500,'total_periode_par_ha',126000)),
 formules_configuration=jsonb_build_array(
 jsonb_build_object('nom','Essentielle','code','PALMTERROIR_ESSENTIELLE','montant_pi_par_ha',259600,'mensualite_par_ha',3500,'duree_paiement_mois',36,'montant_total_par_ha',385600,'utilise_tarif_commun',false,'tranches_paiement',jsonb_build_array(jsonb_build_object('type','mensualite','mois',36,'mois_debut',1,'mois_fin',36,'mensualite_par_ha',3500,'total_periode_par_ha',126000))),
 jsonb_build_object('nom','Flexible','code','PALMTERROIR_FLEXIBLE_PLUS','montant_pi_par_ha',89600,'mensualite_par_ha',11900,'duree_paiement_mois',36,'montant_total_par_ha',518000,'utilise_tarif_commun',false,'tranches_paiement',jsonb_build_array(jsonb_build_object('type','mensualite','mois',36,'mois_debut',1,'mois_fin',36,'mensualite_par_ha',11900,'total_periode_par_ha',428400)))),updated_at=now() where id=v_pt; end if;
end $$;
do $$ begin if not exists(select 1 from cron.job where jobname='agricapital_tarifs_2027') then
 perform cron.schedule('agricapital_tarifs_2027','0 0 1 1 *','select public.activer_tarifs_agricapital_2027();');
end if; end $$;
commit;

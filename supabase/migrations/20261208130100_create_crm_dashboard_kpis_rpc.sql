create or replace function public.crm_dashboard_kpis()
returns jsonb
language plpgsql
stable
security invoker
set search_path = public, pg_temp
as $function$
declare
  v_uid uuid := auth.uid();
  v_today date := current_date;
  v_result jsonb;
begin
  if v_uid is null then raise exception 'Authentification requise'; end if;
  with commercial_clients as (
    select c.* from public.clients c
    where coalesce(c.is_internal,false)=false
      and lower(coalesce(c.type_client,'')) not in ('proprietaire_foncier','beneficiaire_particulier','associe','associe_actionnaire','partenaire')
      and coalesce(c.id_unique,'') ilike 'AC_C%'
      and lower(coalesce(c.nom_complet,c.nom,'')) not like '%agricapital%'
  ),
  leads_rollup as (
    select count(*) filter (where coalesce(etape_pipeline,'lead')='lead') as leads,
      count(*) filter (where etape_pipeline='prospect') as prospects,
      count(*) filter (where coalesce(etape_pipeline,'lead')='lead' and statut='nouveau') as leads_new,
      count(*) filter (where (etape_pipeline='converti' or statut='converti' or converti_at is not null) and coalesce(etape_conversion,'')<>'prospect') as leads_converted,
      count(*) filter (where (etape_pipeline='converti' or statut='converti' or converti_at is not null) and etape_conversion='prospect') as prospects_converted,
      count(*) filter (where coalesce(etape_pipeline,'lead') in ('lead','prospect') and prochaine_relance_at<=now()) as leads_followup
    from public.leads
  ),
  client_rollup as (
    select count(*) as clients,
      count(*) filter (where lower(coalesce(statut,'')) in ('actif','active') or lower(coalesce(statut_global,'')) in ('actif','active')) as clients_active,
      count(*) filter (where lower(coalesce(statut,'')) in ('en_retard','retard','impaye') or lower(coalesce(statut_global,'')) in ('en_retard','retard','impaye')) as clients_overdue,
      count(*) filter (where lower(coalesce(statut,statut_global,'')) in ('suspendu','suspendue','suspended')) as clients_suspended,
      count(*) filter (where coalesce(validation_statut,'') in ('a_valider','modification_demandee')) as clients_pending,
      coalesce(sum(greatest(coalesce(total_hectares,0),0)),0) as engaged_ha
    from commercial_clients
  ),
  payment_rollup as (
    select coalesce(sum(coalesce(p.montant_paye,p.montant,0)) filter (where p.statut='valide' and coalesce(p.montant_paye,p.montant,0)>0),0) as collected,
      coalesce(sum(coalesce(p.montant_paye,p.montant,0)) filter (
        where p.statut='valide' and coalesce(p.montant_paye,p.montant,0)>0
          and coalesce(p.date_paiement,p.created_at)>=date_trunc('month',current_date)
          and coalesce(p.date_paiement,p.created_at)<date_trunc('month',current_date)+interval '1 month'
          and upper(coalesce(p.type_paiement,''))='MENSUALITE' and coalesce(p.est_paiement_initial,false)=false
      ),0) as monthly_collected,
      count(*) filter (where coalesce(p.statut,'') not in ('valide','annule','planifie') and p.date_echeance is not null and p.date_echeance<=v_today and coalesce(p.montant_paye,0)<coalesce(p.montant,0)) as overdue_count,
      coalesce(sum(greatest(coalesce(p.montant,0)-coalesce(p.montant_paye,0),0)) filter (
        where coalesce(p.statut,'') not in ('valide','annule','planifie') and p.date_echeance is not null and p.date_echeance<=v_today and coalesce(p.montant_paye,0)<coalesce(p.montant,0)
      ),0) as overdue_amount
    from public.paiements p join commercial_clients c on c.id=p.client_id
  ),
  plantation_rollup as (
    select count(*) as plantations,
      coalesce(sum(greatest(coalesce(p.surface_reellement_plantee,p.superficie_activee,0),0)),0) as planted_ha,
      count(*) filter (where p.statut_global='en_production') as production
    from public.plantations p join public.clients c on c.id=p.client_id
    where coalesce(c.is_internal,false)=false and lower(coalesce(c.type_client,''))<>'proprietaire_foncier'
      and lower(coalesce(c.nom_complet,c.nom,'')) not like '%agricapital%'
  )
  select jsonb_build_object(
    'clients',coalesce((select clients from client_rollup),0),
    'commercialClients',coalesce((select clients from client_rollup),0),
    'clientsActive',coalesce((select clients_active from client_rollup),0),
    'clientsOverdue',coalesce((select clients_overdue from client_rollup),0),
    'clientsSuspended',coalesce((select clients_suspended from client_rollup),0),
    'clientsPendingValidation',coalesce((select clients_pending from client_rollup),0),
    'leads',coalesce((select leads from leads_rollup),0),
    'prospects',coalesce((select prospects from leads_rollup),0),
    'leadsNew',coalesce((select leads_new from leads_rollup),0),
    'leadsConverted',coalesce((select leads_converted from leads_rollup),0),
    'prospectsConverted',coalesce((select prospects_converted from leads_rollup),0),
    'leadsFollowup',coalesce((select leads_followup from leads_rollup),0),
    'conversionRate',case when coalesce((select leads from leads_rollup),0)+coalesce((select leads_converted from leads_rollup),0)>0 then round(100.0*coalesce((select leads_converted from leads_rollup),0)/(coalesce((select leads from leads_rollup),0)+coalesce((select leads_converted from leads_rollup),0))) else 0 end,
    'prospectsConversionRate',case when coalesce((select prospects from leads_rollup),0)+coalesce((select prospects_converted from leads_rollup),0)>0 then round(100.0*coalesce((select prospects_converted from leads_rollup),0)/(coalesce((select prospects from leads_rollup),0)+coalesce((select prospects_converted from leads_rollup),0))) else 0 end,
    'engagedHa',coalesce((select engaged_ha from client_rollup),0),
    'plantations',coalesce((select plantations from plantation_rollup),0),
    'plantedHa',coalesce((select planted_ha from plantation_rollup),0),
    'production',coalesce((select production from plantation_rollup),0),
    'collected',coalesce((select collected from payment_rollup),0),
    'monthlyCollected',coalesce((select monthly_collected from payment_rollup),0),
    'overdueCount',coalesce((select overdue_count from payment_rollup),0),
    'overdueAmount',coalesce((select overdue_amount from payment_rollup),0),
    'proprietaires',(select count(*) from public.proprietaires_terres),
    'parcelles',(select count(*) from public.parcelles),
    'independentCustomers',(select count(*) from public.independent_service_customers where archived_at is null),
    'independentProformas',(select count(*) from public.independent_service_proformas where archived_at is null),
    'independentAcceptedProformas',(select count(*) from public.independent_service_proformas where archived_at is null and lower(status) in ('acceptee','en_cours','terminee')),
    'independentServicePipelineAmount',(select coalesce(sum(greatest(total_amount,0)),0) from public.independent_service_proformas where archived_at is null and lower(status) in ('acceptee','en_cours','terminee'))
  ) into v_result;
  return v_result;
end
$function$;
revoke all on function public.crm_dashboard_kpis() from public, anon;
grant execute on function public.crm_dashboard_kpis() to authenticated;
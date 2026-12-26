begin;

-- Keep the configured credit price on each formula. When an older formula lacks
-- the explicit field, derive it once from the initial payment and instalments.
update public.offres o
set formules_configuration = (
  select jsonb_agg(
    case
      when coalesce(nullif(f.value->>'montant_total_par_ha','')::numeric,0) > 0 then f.value
      else f.value || jsonb_build_object(
        'montant_total_par_ha',
        coalesce(nullif(f.value->>'montant_pi_par_ha','')::numeric,0)
        + coalesce(nullif(f.value->>'mensualite_par_ha','')::numeric,0)
          * coalesce(nullif(f.value->>'duree_paiement_mois','')::numeric,o.duree_paiement_mois,0)
      )
    end order by f.ordinality
  )
  from jsonb_array_elements(case when jsonb_typeof(o.formules_configuration)='array' then o.formules_configuration else '[]'::jsonb end) with ordinality as f(value,ordinality)
)
where jsonb_typeof(coalesce(o.formules_configuration,'[]'::jsonb))='array'
  and jsonb_array_length(case when jsonb_typeof(o.formules_configuration)='array' then o.formules_configuration else '[]'::jsonb end) > 0;

update public.offres o
set montant_total_par_ha = coalesce(
  nullif(o.montant_total_par_ha,0),
  (
    select nullif(f.value->>'montant_total_par_ha','')::numeric
    from jsonb_array_elements(case when jsonb_typeof(o.formules_configuration)='array' then o.formules_configuration else '[]'::jsonb end) with ordinality as f(value,ordinality)
    order by case when upper(coalesce(f.value->>'code','')||' '||coalesce(f.value->>'nom','')) like '%ESSENTIEL%' then 0 else 1 end, f.ordinality
    limit 1
  ),
  coalesce(o.montant_pi_par_ha,0)+coalesce(o.mensualite_par_ha,0)*coalesce(o.duree_paiement_mois,0)
)
where coalesce(o.montant_total_par_ha,0)<=0;

create or replace view public.v_public_offre_prix
with (security_barrier = true, security_invoker = false) as
select
  o.id,
  o.code,
  o.nom,
  o.famille_offre,
  o.montant_total_par_ha,
  o.montant_pi_par_ha,
  o.montant_cash_par_ha,
  o.mensualite_par_ha,
  o.duree_paiement_mois,
  coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'code', f.value->>'code',
        'nom', f.value->>'nom',
        'montant_total_par_ha', coalesce(
          nullif(f.value->>'montant_total_par_ha','')::numeric,
          coalesce(nullif(f.value->>'montant_pi_par_ha','')::numeric,0)
          + coalesce(nullif(f.value->>'mensualite_par_ha','')::numeric,0)
            * coalesce(nullif(f.value->>'duree_paiement_mois','')::numeric,o.duree_paiement_mois,0)
        ),
        'montant_pi_par_ha', f.value->'montant_pi_par_ha',
        'mensualite_par_ha', f.value->'mensualite_par_ha',
        'duree_paiement_mois', coalesce(f.value->'duree_paiement_mois',to_jsonb(o.duree_paiement_mois))
      ) order by f.ordinality
    )
    from jsonb_array_elements(case when jsonb_typeof(o.formules_configuration)='array' then o.formules_configuration else '[]'::jsonb end) with ordinality as f(value,ordinality)
  ), '[]'::jsonb) as formules_prix
from public.offres o
where o.actif = true;

revoke all on table public.v_public_offre_prix from public;
grant select on table public.v_public_offre_prix to anon, authenticated;

commit;

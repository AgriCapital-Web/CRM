begin;

-- Public read-only projection of the current credit prices. Pricing stays in
-- the offers catalogue; this view exposes only the fields needed by /remuneration.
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

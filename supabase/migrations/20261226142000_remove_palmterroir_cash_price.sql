update public.offres o
   set montant_cash_par_ha = 0,
       formules_configuration = coalesce((
         select jsonb_agg(f.formula - 'montant_cash_par_ha' order by f.ordinality)
           from jsonb_array_elements(o.formules_configuration) with ordinality as f(formula, ordinality)
       ), '[]'::jsonb)
 where upper(coalesce(o.famille_offre, '')) = 'PALMTERROIR';

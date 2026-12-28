-- actualiser_statut_client n'écrit plus (et ne déclenche plus ~40 triggers) quand rien n'a changé.
do $$
declare
  v_def text; v_new text;
  v_pat text := 'WHERE\s+id\s*=\s*p_client_id\s*;\s*RETURN\s+v_status\s*;\s*END\s*;';
begin
  v_def := pg_get_functiondef('public.actualiser_statut_client'::regproc);
  if v_def !~* v_pat then raise exception 'motif introuvable dans actualiser_statut_client'; end if;
  v_new := regexp_replace(v_def, v_pat,
    E'WHERE id=p_client_id\n AND (statut_global IS DISTINCT FROM v_status\n  OR jours_retard IS DISTINCT FROM v_retard\n  OR prochaine_echeance IS DISTINCT FROM coalesce(v_acquisition_next_due,prochaine_echeance)\n  OR (contrat_solde_at IS NULL) IS DISTINCT FROM NOT (v_total>0 AND v_reste<=0));\n RETURN v_status; END;', 'i');
  execute v_new;
end $$;

-- Correctif : lors d'une modification, seul le différentiel était conservé, donc l'identifiant et le nom
-- de la fiche modifiée manquaient. L'identifiant et le libellé sont maintenant lus sur la ligne complète.
do $$
declare v_def text;
begin
  select pg_get_functiondef('public.audit_row_change'::regproc) into v_def;
  if v_def like '%v_full%' then return; end if;
  v_def := replace(v_def, E'  v_row jsonb;\nbegin', E'  v_row jsonb;\n  v_full jsonb;\nbegin');
  v_def := replace(v_def, E'  if tg_op <> ''INSERT'' then\n    v_row := to_jsonb(old);', E'  v_full := case when tg_op = ''DELETE'' then to_jsonb(old) else to_jsonb(new) end;\n\n  if tg_op <> ''INSERT'' then\n    v_row := to_jsonb(old);');
  v_def := replace(v_def, E'  v_id := coalesce(v_new->>''id'', v_old->>''id'');', E'  v_id := v_full->>''id'';');
  v_def := replace(v_def, E'    v_new->>''nom_complet'',\n    v_new->>''nom'',\n    v_new->>''numero_client'',\n    v_new->>''reference'',\n    v_old->>''nom_complet'',\n    v_old->>''nom'',\n    v_old->>''numero_client'',\n    v_old->>''reference'',\n    v_id', E'    nullif(v_full->>''nom_complet'',''''),\n    nullif(v_full->>''nom'',''''),\n    nullif(v_full->>''numero_client'',''''),\n    nullif(v_full->>''reference'',''''),\n    nullif(v_full->>''title'',''''),\n    v_id');
  execute v_def;
end $$;

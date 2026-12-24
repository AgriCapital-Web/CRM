-- Une restauration doit produire un seul événement métier "Restauration",
-- et non une double ligne "Modification" + "Restauration".

do $migration$
declare
  v_definition text;
  v_original text;
  v_replacement text;
begin
  select pg_get_functiondef('public.audit_row_change()'::regprocedure)
  into v_definition;

  v_original := E'begin\n  -- Une écriture sans identité authentifiée';
  v_replacement := E'begin\n  if current_setting(''app.audit_suppress'', true) = ''true'' then\n    if tg_op = ''DELETE'' then return old; end if;\n    return new;\n  end if;\n\n  -- Une écriture sans identité authentifiée';

  if position('app.audit_suppress' in v_definition)=0 then
    if position(v_original in v_definition)=0 then
      raise exception 'Impossible de localiser le point d''insertion du contrôle anti-doublon.';
    end if;
    v_definition := replace(v_definition,v_original,v_replacement);
    execute v_definition;
  end if;

  select pg_get_functiondef('public.activity_journal_restore(uuid)'::regprocedure)
  into v_definition;

  v_original := E'  execute format(''update public.%I set %s where id::text = $3'', v_table, v_set_clause)\n    using v_before, auth.uid(), v_id;';
  v_replacement := E'  perform set_config(''app.audit_suppress'',''true'',true);\n  execute format(''update public.%I set %s where id::text = $3'', v_table, v_set_clause)\n    using v_before, auth.uid(), v_id;\n  perform set_config(''app.audit_suppress'',''false'',true);';

  if position('app.audit_suppress' in v_definition)=0 then
    if position(v_original in v_definition)=0 then
      raise exception 'Impossible de localiser la mise à jour dans la fonction de restauration.';
    end if;
    v_definition := replace(v_definition,v_original,v_replacement);
    execute v_definition;
  end if;
end;
$migration$;

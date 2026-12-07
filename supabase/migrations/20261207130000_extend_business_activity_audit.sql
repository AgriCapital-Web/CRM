-- Étendre la traçabilité aux principaux objets métier qui n'avaient pas encore de déclencheur d'audit.
-- Les données détaillées restent dans admin_audit_logs, soumis aux permissions existantes.
do $$
declare
  v_table text;
  v_tables text[] := array[
    'acquisitions','client_contracts','documents_acquisition','documents_convention',
    'interventions_techniques','rapports_visites_techniques','rapports_visites_medias',
    'tickets_techniques','tickets','equipes','internal_meetings','internal_meeting_participants',
    'internal_conversations','internal_messages','workspace_projects','workspace_tasks',
    'workspace_job_assignments','workspace_task_participants','workspace_events',
    'workspace_event_participants','workspace_documents','workspace_document_members',
    'workspace_document_comments','portail_messages','portail_support_requests',
    'portail_notifications','beneficiaire_attributions','cotitulaires_mandataires',
    'client_cotitulaires_mandataires','crm_parties','prospects','lead_relances',
    'acremap_imports','acremap_measurements','acremap_morcellement_plans',
    'independent_service_events','finance_payout_batches','finance_payout_beneficiaries',
    'finance_payout_sms_templates','finance_payroll_items','historique_actions',
    'photos_plantation','offre_formulaire_etapes','offre_formulaire_documents',
    'offre_formulaire_contrats'
  ];
begin
  foreach v_table in array v_tables loop
    if to_regclass(format('public.%I', v_table)) is null then continue; end if;
    if exists (
      select 1 from pg_trigger t
      join pg_class c on c.oid=t.tgrelid
      join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='public' and c.relname=v_table and not t.tgisinternal
        and (t.tgname ilike '%audit%' or t.tgfoid = 'public.audit_row_change()'::regprocedure)
    ) then continue; end if;
    execute format(
      'create trigger %I after insert or update or delete on public.%I for each row execute function public.audit_row_change()',
      left('trg_audit_generic_' || v_table, 63), v_table
    );
  end loop;
end $$;
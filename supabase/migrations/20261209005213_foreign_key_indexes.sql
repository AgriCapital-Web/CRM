-- Indexes manquants sur les clés étrangères des tables métier publiques.
-- Les schémas gérés par Supabase (auth/storage) restent administrés par la plateforme.

create index if not exists idx_acremap_imports_created_by_fk
  on public.acremap_imports (created_by);
create index if not exists idx_acremap_measurements_created_by_fk
  on public.acremap_measurements (created_by);
create index if not exists idx_acremap_measurements_validated_by_fk
  on public.acremap_measurements (validated_by);
create index if not exists idx_acremap_morcellement_plans_convention_id_fk
  on public.acremap_morcellement_plans (convention_id);
create index if not exists idx_acremap_morcellement_plans_created_by_fk
  on public.acremap_morcellement_plans (created_by);
create index if not exists idx_acremap_parcelle_photos_created_by_fk
  on public.acremap_parcelle_photos (created_by);
create index if not exists idx_acremap_partages_created_by_fk
  on public.acremap_partages (created_by);
create index if not exists idx_acremap_voies_created_by_fk
  on public.acremap_voies (created_by);
create index if not exists idx_client_acquisition_change_audit_acquisition_id_fk
  on public.client_acquisition_change_audit (acquisition_id);
create index if not exists idx_finance_expense_request_approvals_approver_user_id_fk
  on public.finance_expense_request_approvals (approver_user_id);
create index if not exists idx_finance_expense_requests_accounting_expense_id_fk
  on public.finance_expense_requests (accounting_expense_id);
create index if not exists idx_finance_expense_requests_accounting_transaction_id_fk
  on public.finance_expense_requests (accounting_transaction_id);
create index if not exists idx_finance_expense_requests_beneficiary_profile_id_fk
  on public.finance_expense_requests (beneficiary_profile_id);
create index if not exists idx_finance_expense_requests_requester_profile_id_fk
  on public.finance_expense_requests (requester_profile_id);
create index if not exists idx_lots_hectares_assignee_owner_id_fk
  on public.lots_hectares (assignee_owner_id);
create index if not exists idx_mail_drafts_mailbox_id_fk
  on public.mail_drafts (mailbox_id);
create index if not exists idx_mail_drafts_owner_user_id_fk
  on public.mail_drafts (owner_user_id);
create index if not exists idx_mail_scheduled_messages_mailbox_id_fk
  on public.mail_scheduled_messages (mailbox_id);
create index if not exists idx_mailbox_connections_owner_profile_id_fk
  on public.mailbox_connections (owner_profile_id);
create index if not exists idx_mailbox_sync_cursors_owner_user_id_fk
  on public.mailbox_sync_cursors (owner_user_id);
create index if not exists idx_workspace_job_descriptions_reports_to_role_fk
  on public.workspace_job_descriptions (reports_to_role);

analyze public.acremap_imports;
analyze public.acremap_measurements;
analyze public.acremap_morcellement_plans;
analyze public.finance_expense_requests;
analyze public.finance_expense_request_approvals;
analyze public.mail_drafts;
analyze public.mail_scheduled_messages;

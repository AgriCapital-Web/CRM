revoke execute on function public.auto_validate_initial_payment_for_validated_sale() from public, anon;
revoke execute on function public.validate_pending_initial_payments_for_approved_sale() from public, anon;

create index if not exists idx_account_requests_auth_user_id on public.account_requests(auth_user_id);
create index if not exists idx_contract_signature_log_generated_by on public.contract_signature_log(generated_by);
create index if not exists idx_foncier_parcelle_litiges_convention_id on public.foncier_parcelle_litiges(convention_id);
create index if not exists idx_foncier_parcelle_litiges_created_by on public.foncier_parcelle_litiges(created_by);
create index if not exists idx_foncier_parcelle_litiges_resolved_by on public.foncier_parcelle_litiges(resolved_by);
create index if not exists idx_inspiration_display_history_displayed_to on public.inspiration_display_history(displayed_to);
create index if not exists idx_inspiration_messages_updated_by on public.inspiration_messages(updated_by);
create index if not exists idx_parcelles_archived_by on public.parcelles(archived_by);
create index if not exists idx_zone_assignments_created_by on public.zone_assignments(created_by);

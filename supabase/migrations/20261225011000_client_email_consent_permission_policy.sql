drop policy if exists notification_client_preferences_email_consent_manage on public.notification_client_preferences;
create policy notification_client_preferences_email_consent_manage
on public.notification_client_preferences
for all to authenticated
using (private.crm_is_global_admin((select auth.uid())) or public.crm_user_has_app_permission((select auth.uid()), 'clients.update'))
with check (private.crm_is_global_admin((select auth.uid())) or public.crm_user_has_app_permission((select auth.uid()), 'clients.update'));

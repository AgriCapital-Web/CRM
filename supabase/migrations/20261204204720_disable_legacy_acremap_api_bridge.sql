begin;

-- The CRM-native AcreMap module now writes to the CRM database directly.
-- Disable the old external API bridge without deleting its credentials or history,
-- so rollback remains possible until the integrated module is fully validated.
update public.acremap_integration_settings
set enabled = false,
    updated_at = now()
where enabled is distinct from false;

comment on table public.acremap_integration_settings is
  'Legacy AcreMap API bridge settings. Bridge disabled after native AcreMap CRM integration; retained temporarily for rollback history.';

commit;

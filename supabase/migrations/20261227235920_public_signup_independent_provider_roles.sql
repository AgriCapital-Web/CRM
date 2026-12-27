-- Distinguish independent field-service roles from internal employee roles.
-- The public account request form reads this catalogue dynamically.
alter table public.app_roles
  add column if not exists public_signup_independent boolean not null default false;

update public.app_roles
set public_signup_independent = true,
    updated_at = now()
where code in (
  'commercial',
  'technicien',
  'mobilisateur_foncier',
  'chef_equipe_commercial',
  'superviseur_mobilisation_fonciere',
  'chef_equipe_technique'
);

create or replace view public.v_public_signup_roles as
select
  r.code,
  case when r.code = 'service_client' then 'Chargé Relation Client & Support' else r.nom end as nom,
  r.niveau_couverture,
  r.actif,
  r.niveau
from public.app_roles r
where r.actif is true
  and r.public_signup_independent is true;

comment on column public.app_roles.public_signup_independent is
  'Inclure ce rôle dans le formulaire public de demande de compte prestataire indépendant.';

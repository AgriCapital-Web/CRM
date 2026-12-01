alter table public.workspace_job_descriptions
  add column if not exists role_code text;

do $$
begin
  if not exists (select 1 from pg_constraint where conname='workspace_job_descriptions_role_code_fkey') then
    alter table public.workspace_job_descriptions
      add constraint workspace_job_descriptions_role_code_fkey
      foreign key (role_code) references public.app_roles(code) on update cascade on delete set null;
  end if;
  if not exists (select 1 from pg_constraint where conname='workspace_job_descriptions_role_code_key') then
    alter table public.workspace_job_descriptions
      add constraint workspace_job_descriptions_role_code_key unique (role_code);
  end if;
  if not exists (select 1 from pg_constraint where conname='workspace_job_descriptions_reports_to_role_fkey') then
    alter table public.workspace_job_descriptions
      add constraint workspace_job_descriptions_reports_to_role_fkey
      foreign key (reports_to_role) references public.app_roles(code) on update cascade on delete set null;
  end if;
end $$;

update public.app_roles set actif=true, updated_at=now() where actif=false;

insert into public.workspace_job_descriptions
  (title, department, purpose, responsibilities, required_skills, objectives, reports_to_role, role_code,
   access_profile, status, version, created_by_profile_id, updated_by_profile_id)
select
  r.nom,
  case
    when r.code in ('pdg','dg','associe_actionnaire') then 'Direction générale'
    when r.code in ('comptable','assistant_comptable','responsable_financier','controleur_interne') then 'Finance & contrôle'
    when r.code in ('ressources_humaines','assistant_rh') then 'Ressources humaines'
    when r.code in ('responsable_foncier','superviseur_mobilisation_fonciere','mobilisateur_foncier') then 'Mobilisation foncière'
    when r.code in ('manager_commercial_national','responsable_commercial','chef_equipe_commercial','commercial','responsable_marketing','responsable_investisseurs','responsable_export_negoce') then 'Commercial & développement'
    when r.code in ('manager_technique_national','responsable_technique_zone','technicien','responsable_agronomie','responsable_pepinieres','chef_pepiniere','chef_plantation','superviseur_recolte','charge_formation_producteurs') then 'Technique & exploitation'
    when r.code in ('responsable_operations','responsable_logistique','gestionnaire_stocks') then 'Opérations & logistique'
    when r.code in ('responsable_juridique_conformite','responsable_qualite_durabilite') then 'Juridique, qualité & conformité'
    when r.code='responsable_si_data' then 'Systèmes d’information & digital'
    else 'Administration & support'
  end,
  coalesce(nullif(trim(r.description),''),'Fiche de poste liée au rôle « '||r.nom||' ».'),
  '[]'::jsonb, '[]'::jsonb, '[]'::jsonb,
  case
    when r.code='pdg' then null
    when r.code='associe_actionnaire' then 'pdg'
    when r.niveau=2 then 'pdg'
    when r.niveau=3 then 'dg'
    when r.code in ('responsable_commercial','responsable_marketing','responsable_investisseurs','responsable_export_negoce') then 'manager_commercial_national'
    when r.code in ('responsable_technique_zone','responsable_agronomie','responsable_pepinieres') then 'manager_technique_national'
    when r.code='chef_equipe_commercial' then 'responsable_commercial'
    when r.code in ('chef_equipe_technique','chef_pepiniere','chef_plantation','superviseur_recolte','charge_formation_producteurs') then 'responsable_technique_zone'
    when r.code='mobilisateur_foncier' then 'superviseur_mobilisation_fonciere'
    when r.code='assistant_comptable' then 'comptable'
    when r.code='assistant_rh' then 'ressources_humaines'
    when r.code='gestionnaire_stocks' then 'responsable_logistique'
    when r.niveau=4 then 'responsable_operations'
    when r.niveau=5 then 'responsable_district'
    when r.niveau=6 then 'responsable_district'
    when r.niveau=7 then 'chef_equipe_service_client'
    else 'dg'
  end,
  r.code, 'private', 'draft', 1,
  (select p.id from public.profiles p join public.user_roles ur on ur.user_id=p.user_id where ur.role='pdg' and p.actif=true order by ur.is_primary desc limit 1),
  (select p.id from public.profiles p join public.user_roles ur on ur.user_id=p.user_id where ur.role='pdg' and p.actif=true order by ur.is_primary desc limit 1)
from public.app_roles r
on conflict (role_code) do nothing;

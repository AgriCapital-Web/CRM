-- Renommage du poste « Superviseur de zone foncière » en « Chef d’équipe mobilisation foncière ».
-- Le code technique reste inchangé : aucun impact sur les comptes ni sur les droits existants.
update public.app_roles
set nom = 'Chef d’équipe mobilisation foncière', updated_at = now()
where code = 'superviseur_mobilisation_fonciere';

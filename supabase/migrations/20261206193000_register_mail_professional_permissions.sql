-- Mail professionnel : déclarer les permissions réellement contrôlées par l'API et l'interface.
-- Chaque utilisateur ne peut agir que sur ses propres boîtes (RLS + owner_user_id).
begin;
insert into public.app_permissions (code, module, action, libelle, description, actif, created_at, updated_at)
values
  ('mail_professionnel.view', 'mail_professionnel', 'view', 'Consulter Mail professionnel', 'Accès à la boîte professionnelle personnelle.', true, now(), now()),
  ('mail_professionnel.send', 'mail_professionnel', 'send', 'Envoyer des e-mails', 'Rédiger, enregistrer et envoyer des e-mails depuis sa boîte personnelle.', true, now(), now()),
  ('mail_professionnel.manage_mailboxes', 'mail_professionnel', 'manage_mailboxes', 'Gérer sa boîte professionnelle', 'Connecter et gérer ses propres boîtes professionnelles.', true, now(), now()),
  ('mail_professionnel.manage_signatures', 'mail_professionnel', 'manage_signatures', 'Gérer sa signature', 'Modifier la signature de sa propre boîte professionnelle.', true, now(), now()),
  ('mail_professionnel.manage_folders', 'mail_professionnel', 'manage_folders', 'Gérer ses dossiers e-mail', 'Organiser et supprimer les messages de sa propre boîte professionnelle.', true, now(), now())
on conflict (code) do update set module=excluded.module, action=excluded.action, libelle=excluded.libelle, description=excluded.description, actif=true, updated_at=now();
insert into public.role_permissions (role_code, permission_code, created_at)
select r.code, p.permission_code, now()
from public.app_roles r
cross join (values ('mail_professionnel.view'),('mail_professionnel.send'),('mail_professionnel.manage_mailboxes'),('mail_professionnel.manage_signatures'),('mail_professionnel.manage_folders')) as p(permission_code)
where r.actif is true and r.code <> 'associe_actionnaire'
on conflict (role_code, permission_code) do nothing;
commit;

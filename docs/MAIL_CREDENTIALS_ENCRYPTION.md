# Diagnostic et récupération des identifiants Mail

## Paramètres TPeCloud — fournis pour la messagerie

Ces paramètres sont ceux du serveur de messagerie, et non ceux du chiffrement interne du CRM :

- Hôte : `mail.agricapital.ci`
- IMAP entrant : port `993`, TLS
- SMTP sortant : port `465`, SSL/TLS
- Adresse IP utilisée comme connexion directe : `91.204.209.51`

Le CRM utilise IMAP pour lire et synchroniser les messages, et SMTP pour envoyer les messages. POP3 n'est pas utilisé par le parcours Mail professionnel.

## Clé interne du CRM — à ne pas confondre avec TPeCloud

Les mots de passe des boîtes sont chiffrés côté serveur avec AES-256-GCM avant leur stockage dans `mailbox_connections`.

- `MAIL_CREDENTIALS_ENCRYPTION_KEY` est une clé technique interne du CRM. Elle n'est ni fournie par TPeCloud, ni un mot de passe de boîte mail.
- Cette variable a été ajoutée au projet Vercel CRM le 21 décembre 2026 pendant une intervention technique.
- `MAIL_CREDENTIALS_ENCRYPTION_KEY_LEGACY` est un mécanisme de compatibilité introduit ensuite dans le code pour une éventuelle migration. Ce n'est pas un paramètre TPeCloud et l'utilisateur n'a jamais eu à le fournir.

## Réinitialisation complète effectuée le 23 décembre 2026

Les trois connexions Mail qui étaient enregistrées dans le CRM ont été supprimées à la demande de l'administrateur. La vérification SQL confirme qu'il ne reste aucune ligne dans `mailbox_connections`.

La suppression a également effacé, par les relations de dépendance de la base, les curseurs de synchronisation, brouillons internes liés aux boîtes, messages programmés, journaux de réponses automatiques, partages de pièces jointes et journaux de transfert associés. Les contenus présents dans les boîtes TPeCloud elles-mêmes n'ont pas été supprimés.

Il n'est donc plus nécessaire de récupérer l'ancienne clé pour reconnecter les comptes. Les nouvelles connexions seront chiffrées avec la clé serveur principale `MAIL_CREDENTIALS_ENCRYPTION_KEY`, puis chaque utilisateur pourra reconnecter sa boîte depuis le formulaire sécurisé du CRM. Ne jamais demander à l'utilisateur de communiquer ses mots de passe dans une conversation.

## Connexion réseau et DNS

Le code Mail utilise déjà les valeurs suivantes par défaut :

- Connexion directe SMTP : `91.204.209.51`
- Nom TLS/SNI : `mail.agricapital.ci`
- IMAP : essaie le nom d'hôte de la boîte, puis `mail.agricapital.ci`, puis l'adresse IP directe.

La zone DNS de `agricapital.ci` est gérée chez TPeCloud (`dns1.tpecloud.top`, `dns2.tpecloud.top`). Le projet Vercel CRM ne possède que le domaine applicatif `app.agricapital.ci`. Le sous-domaine `mail.agricapital.ci` ne doit pas être ajouté à Vercel : il doit pointer vers le serveur mail TPeCloud.

Si l'enregistrement A de `mail.agricapital.ci` a été supprimé, le restaurer chez TPeCloud avec l'hôte `mail` et la valeur `91.204.209.51`. Conserver l'enregistrement MX existant s'il pointe déjà vers `mail.agricapital.ci` ; ne pas inventer ni remplacer sa priorité sans vérifier la configuration TPeCloud.

## Règles de sécurité

- Conserver `MAIL_CREDENTIALS_ENCRYPTION_KEY` dans Vercel : elle chiffre les nouvelles connexions.
- Ne pas réintroduire d'anciens identifiants chiffrés ni restaurer une clé historique devenue inutile après la réinitialisation.
- Chaque utilisateur reconnecte sa boîte depuis le formulaire sécurisé du CRM ; les mots de passe ne doivent jamais être transmis dans une conversation.
- Après reconnexion, vérifier les connexions IMAP 993/TLS et SMTP 465/SSL-TLS réelles.

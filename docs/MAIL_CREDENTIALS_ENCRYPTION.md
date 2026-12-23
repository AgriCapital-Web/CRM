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

## État constaté le 23 décembre 2026

Trois boîtes sont toujours présentes dans la base et leurs champs chiffrés n'ont pas été supprimés :

- `inocent.koffi@agricapital.ci`
- `larissa.konan@agricapital.ci`
- `pierre.koffi@agricapital.ci`

Leurs lignes portent encore `credential_key_version = 0`. La clé interne actuellement enregistrée dans Vercel a été testée contre les trois valeurs chiffrées : elle ne les déchiffre pas. Aucune reconnexion, suppression ou modification de mot de passe n'a été exécutée.

La priorité est de retrouver la clé qui était utilisée au moment où les boîtes ont été enregistrées, puis de migrer les trois valeurs chiffrées vers la clé interne active. Si cette ancienne clé ne peut pas être récupérée, la seule solution de secours est une nouvelle saisie des mots de passe directement dans le formulaire sécurisé du CRM ou une réinitialisation chez TPeCloud. Ne jamais demander à l'utilisateur de communiquer ses mots de passe dans une conversation.

## Connexion réseau et DNS

Le code Mail utilise déjà les valeurs suivantes par défaut :

- Connexion directe SMTP : `91.204.209.51`
- Nom TLS/SNI : `mail.agricapital.ci`
- IMAP : essaie le nom d'hôte de la boîte, puis `mail.agricapital.ci`, puis l'adresse IP directe.

La zone DNS de `agricapital.ci` est gérée chez TPeCloud (`dns1.tpecloud.top`, `dns2.tpecloud.top`). Le projet Vercel CRM ne possède que le domaine applicatif `app.agricapital.ci`. Le sous-domaine `mail.agricapital.ci` ne doit pas être ajouté à Vercel : il doit pointer vers le serveur mail TPeCloud.

Si l'enregistrement A de `mail.agricapital.ci` a été supprimé, le restaurer chez TPeCloud avec l'hôte `mail` et la valeur `91.204.209.51`. Conserver l'enregistrement MX existant s'il pointe déjà vers `mail.agricapital.ci` ; ne pas inventer ni remplacer sa priorité sans vérifier la configuration TPeCloud.

## Règles de sécurité

- Ne jamais générer une nouvelle clé en espérant déchiffrer les anciennes boîtes.
- Ne jamais effacer les lignes `mailbox_connections` ni leurs champs chiffrés.
- Ne jamais imposer une reconnexion tant que la récupération de la clé d'origine n'a pas été examinée.
- Après récupération, vérifier le déchiffrement, la migration en version 1, puis les connexions IMAP et SMTP réelles.

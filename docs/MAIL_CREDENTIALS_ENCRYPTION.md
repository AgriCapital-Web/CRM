# Récupération et rotation des identifiants Mail

## Ce qui s'est passé

La migration 20261221214209_add_mail_credential_key_version.sql a introduit credential_key_version et a marqué les anciennes boîtes avec la version 0. Le code déployé à ce moment-là refusait volontairement ces lignes et demandait une reconnexion. Cette décision était incorrecte : les données chiffrées n'étaient pas perdues, et il fallait conserver la clé précédente comme clé de secours.

La migration corrective 20261222041000_restore_mail_credentials_without_reconnect.sql retire uniquement le message de reconnexion ajouté par cette migration et corrige le commentaire de la colonne. Elle ne modifie aucun mot de passe chiffré et ne supprime aucune boîte.

## Clés attendues

- MAIL_CREDENTIALS_ENCRYPTION_KEY : clé AES-256-GCM principale, Base64 de 32 octets. Toutes les nouvelles connexions sont chiffrées avec cette clé.
- MAIL_CREDENTIALS_ENCRYPTION_KEY_LEGACY : ancienne clé AES-256-GCM, Base64 de 32 octets. Elle doit être conservée jusqu'à ce que toutes les boîtes de version 0 soient migrées et vérifiées.

La clé historique doit être récupérée depuis le déploiement Vercel antérieur à la rotation du 21 décembre 2026. Ne jamais remplacer la clé principale par une valeur aléatoire et ne jamais supprimer la clé historique avant la fin des vérifications.

## Comportement de récupération

1. L'API essaie la clé correspondant à la version de la boîte, puis l'autre clé configurée.
2. Si la clé historique déchiffre une boîte, le mot de passe est immédiatement rechiffré avec la clé principale.
3. La mise à jour de password_ciphertext, password_iv, password_tag et credential_key_version = 1 est persistée en base.
4. Le worker Mail applique la même migration lors du traitement des réponses automatiques, du transfert Direction et des envois programmés.
5. Si aucune clé ne fonctionne, la boîte et son texte chiffré restent intacts. Le message indique qu'il faut restaurer la clé serveur ; il ne demande jamais de reconnecter la boîte.

L'action status tente la migration des boîtes du propriétaire à chaque chargement de Mail. Le mot de passe, les vecteurs et les tags ne sont jamais renvoyés au navigateur.

## Vérifications avant retrait de la clé historique

Ne retirer MAIL_CREDENTIALS_ENCRYPTION_KEY_LEGACY que lorsque :
- aucune ligne de mailbox_connections n'a credential_key_version = 0 ;
- les trois boîtes historiques ont été ouvertes avec succès ;
- les tests IMAP et SMTP d'envoi et de réception sont concluants ;
- les tâches automatiques Mail n'ont plus de dépendance à la clé historique.
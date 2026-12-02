# Sources Edge Functions récupérées depuis Supabase — AgriCapital 360

Date de récupération : 2 décembre 2026. Projet source : AgriCapital 360 (projet Supabase principal).

Ces fichiers sont des instantanés des sources actuellement déployées, récupérés via l'API de gestion des Edge Functions. Ils ont été ajoutés au dépôt car ils n'existaient pas dans les 30 dossiers du dépôt CRM alors que les fonctions correspondantes étaient actives en production.

- Fonctions manquantes récupérées : 22.
- Fonctions actives totales du projet : 52.
- Dossiers déjà présents dans le dépôt CRM : 30.
- Fichiers récupérés : 24 (la fonction `agriplan-portal` inclut deux modules `_shared`).
- Analyse automatique sommaire des motifs de secrets codés en dur : aucun motif détecté dans les vérifications effectuées. Cela ne remplace pas une revue de sécurité manuelle.
- Plusieurs sources sont des stubs courts ou des versions anciennes ; elles doivent être comparées à leur usage frontend, leurs logs et leurs appels avant tout portage. La récupération ne signifie pas que la fonction est encore fonctionnellement nécessaire.

| Fonction | Version déployée | JWT vérifié | Fichiers |
|---|---:|---|---|
| `agriplan-portal` | 10 | non | 3 |
| `analyze-id-document` | 2 | oui | 1 |
| `anstat-geo-import-once` | 3 | oui | 1 |
| `anstat-rgph2021-import` | 3 | oui | 1 |
| `create-super-admin` | 24 | oui | 1 |
| `create-user` | 89 | oui | 1 |
| `generate-receipt` | 37 | non | 1 |
| `independent-service-portal` | 5 | non | 1 |
| `portal-api` | 38 | non | 1 |
| `portal-contact-support` | 4 | non | 1 |
| `portal-message-upload` | 2 | non | 1 |
| `portal-messages` | 10 | non | 1 |
| `portal-messaging` | 8 | non | 1 |
| `push-subscriptions` | 4 | non | 1 |
| `seed-demo-account` | 23 | oui | 1 |
| `send-otp` | 44 | non | 1 |
| `sync-geography` | 3 | non | 1 |
| `upload-account-request-photo` | 5 | non | 1 |
| `verify-independent-service-payment` | 1 | oui | 1 |
| `wave-notification` | 11 | non | 1 |
| `wave-reconciliation` | 11 | non | 1 |
| `wave-verification` | 11 | non | 1 |

Les fichiers sont conservés sous `migration/recovered-edge-functions/app/` avec leur structure de fichiers renvoyée par Supabase. Ne pas redéployer directement ces snapshots sur Supabase ni les convertir mécaniquement en API Node.js : leurs dépendances, autorisations, variables d'environnement, appels aux schémas et comportements doivent être audités.


## Vérification des migrations SQL historiques

La base Supabase principale conserve les instructions SQL historiques dans `supabase_migrations.schema_migrations.statements`. Les 939 versions de l'historique qui n'avaient pas de fichier correspondant dans le dépôt ont été récupérées en lecture seule et archivées sous `migration/recovered-sql-history/app/`. Ces archives ne doivent jamais être rejouées.

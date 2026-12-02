# Réconciliation des migrations Supabase — état initial

**Date du relevé : 2 décembre 2026**  
**Méthode :** comparaison exacte du préfixe de version des fichiers `.sql` présents dans GitHub avec la colonne `version` de l'historique `supabase_migrations.schema_migrations` renvoyé par chaque projet. Il s'agit d'un rapprochement mécanique des identifiants, pas encore d'une comparaison sémantique des opérations SQL.

## 1. AgriCapital 360 — projet principal

| Mesure | Résultat |
|---|---:|
| Fichiers SQL dans `AgriCapital-Web/CRM/supabase/migrations` | 630 |
| Préfixes de version uniques dans Git | 601 |
| Entrées dans l'historique Supabase | 1 148 |
| Versions présentes des deux côtés | 209 |
| Versions de l'historique absentes du répertoire Git actuel | 939 |
| Versions Git uniques absentes de l'historique Supabase actuel | 392 |
| Occurrences de préfixes supplémentaires dues aux doublons Git | 29 |

Le répertoire Git actuel commence par `20261006170000` et se termine par `20261202161000`. L'historique de production commence par `20260216170851` et se termine par `20261202144551`.

## 2. Vitrine

| Mesure | Résultat |
|---|---:|
| Fichiers SQL dans `AgriCapital-Web/Vitrine/supabase/migrations` | 77 |
| Préfixes de version uniques dans Git | 76 |
| Entrées dans l'historique Supabase | 47 |
| Versions présentes des deux côtés | 23 |
| Versions de l'historique absentes du répertoire Git actuel | 24 |
| Versions Git uniques absentes de l'historique Supabase actuel | 53 |
| Occurrences de préfixes supplémentaires dues aux doublons Git | 1 |

## 3. Vérification de la source des écarts

La table `supabase_migrations.schema_migrations` contient les colonnes `version`, `name`, `statements`, `created_by`, `idempotency_key` et `rollback`. Les requêtes de production confirment que le SQL historique est encore stocké dans la colonne `statements`.

- CRM : les 939 versions présentes dans l'historique mais sans fichier Git ont toutes un contenu SQL récupérable. Elles ont été exportées depuis la base principale dans 10 fichiers d'archive sous `migration/recovered-sql-history/app/` (939 entrées, environ 3,6 MB archivés). Le projet principal contient 1 148 entrées ; 2 entrées n'ont pas de `statements` en base (`20261130230000_agricapital_360_professional_modules` et `20261130230500_agricapital_mail_dispatch_cron`), mais les deux fichiers SQL correspondants sont présents dans Git.
- Vitrine : les 24 versions de l'historique absentes du dépôt disposent toutes d'un SQL récupérable. Elles ont été exportées dans `migration/recovered-sql-history/vitrine/part-001.sql`. Les 47 entrées de l'historique disposent toutes d'un contenu SQL (`statements` non nul).
- Les 392 versions Git-only du CRM et 53 versions Git-only de Vitrine n'apparaissent pas dans l'historique courant. Elles ne sont pas supprimées : elles peuvent être en attente, avoir été appliquées manuellement ou être remplacées par une autre migration. Leur effet doit être comparé au schéma réel avant toute décision.
- Les fichiers Git comportent 29 doublons de préfixe CRM et 1 doublon Vitrine. Les historiques Supabase ne comportent pas de version dupliquée.

Les archives SQL récupérées sont des pièces de traçabilité et ne sont **pas** des migrations à rejouer. Elles sont volontairement hors de `supabase/migrations/`.

## 4. Interprétation prudente

Ces écarts ne permettent pas, à eux seuls, de conclure qu'une migration est manquante en production ou qu'un fichier doit être appliqué. Ils peuvent provenir de migrations créées depuis d'autres branches, d'anciens dépôts, de fichiers renommés, de migrations historiques conservées en base, de scripts non appliqués ou de versions remplacées. Les doublons de préfixes rendent également certains ordres d'application ambigus.

**Interdiction opérationnelle :** ne pas lancer `supabase db push`, ne pas rejouer les 630/77 fichiers en bloc et ne pas modifier manuellement la table d'historique pour faire correspondre les nombres.

## 5. Procédure de réconciliation à exécuter

1. Exporter, pour chaque projet, l'historique complet avec `version`, `name`, date d'application et éventuelles métadonnées disponibles.
2. Extraire le manifeste Git complet : chemin, préfixe, nom, empreinte SHA-256 et éventuels doublons.
3. Identifier l'origine des 939/24 entrées historiques sans fichier correspondant : ancien dépôt, historique supprimé, migration générée par Dashboard, ou autre source de déploiement.
4. Identifier les 392/53 versions présentes dans Git mais absentes de l'historique ; lire chaque SQL pour déterminer s'il est déjà reflété dans le schéma, s'il est obsolète, ou s'il représente un changement réellement non appliqué.
5. Pour chaque version dupliquée, comparer le contenu SQL, les commits Git, les dates et l'état réel du schéma ; ne pas choisir arbitrairement un fichier.
6. Construire un état de référence du schéma réel : tables, colonnes, contraintes, index, vues, routines, triggers, extensions, politiques RLS, grants, rôles, séquences et dépendances.
7. Comparer les effets attendus de chaque migration candidate à cet état de référence, puis classer : déjà appliquée, encore nécessaire, remplacée, obsolète, conflictuelle ou origine inconnue.
8. Produire un baseline reproductible pour une base PostgreSQL vierge et un journal d'écarts séparé ; valider la restauration sur une base de test avant toute migration de données.
9. Ne créer de nouvelles migrations correctives qu'après cette analyse, avec tests et contrôle de non-régression.

## 6. Livrable attendu

Le résultat final doit être un manifeste par projet reliant chaque fichier SQL et chaque entrée historique à un objet réel du schéma, avec statut, preuve, dépendances, décision et éventuelle migration corrective. Tant que ce livrable n'est pas validé, la base de production Supabase reste la référence et aucune migration automatique n'est autorisée.


## 7. Fonctions Edge — réconciliation des sources

- CRM : 52 fonctions Edge actives dans Supabase. Les 22 sources absentes du dépôt ont été récupérées et restaurées dans `supabase/functions/<slug>/index.ts`, avec les deux modules partagés dans `supabase/functions/_shared/`. Le dépôt contient ainsi le code des 52 fonctions actives.
- Vitrine : 37 fonctions Edge actives. La source manquante `blog-ai-assistant` a été restaurée dans `AgriCapital-Web/Vitrine/supabase/functions/blog-ai-assistant/index.ts` et fusionnée par la PR #14.
- Les 23 sources ont été récupérées depuis les versions déployées. Les vérifications automatiques de motifs de secrets codés en dur n'ont rien détecté ; cela ne remplace pas une revue de sécurité.
- Aucun déploiement de fonction n'a été effectué. Les fonctions en production n'ont pas été modifiées.
- Les archives de récupération ne conservent que les README de provenance ; les copies de code ont été retirées après restauration dans les chemins canoniques.

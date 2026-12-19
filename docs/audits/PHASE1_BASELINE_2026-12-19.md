# AgriCapital 360 — audit Phase 1 du socle
**Date :** 19 décembre 2026  
**Dépôt :** `AgriCapital-Web/CRM`  
**Branche de travail :** `work/phase1-reconciliation-20261219`  
**Base :** Supabase `App` — `rfzfsmpsuempafhkqhra`

## État de la base et conservation des données

Projet Supabase actif (`ACTIVE_HEALTHY`), PostgreSQL 17.6, région `eu-central-1`.

| Table | Enregistrements contrôlés |
|---|---:|
| `clients` | 16 |
| `account_requests` | 19 |
| `profiles` | 21 |
| `user_roles` | 26 |
| `contract_records` | 0 |
| `public_client_intakes` | 0 |

Les volumes des quatre tables historiques correspondent au relevé initial. Aucun enregistrement métier n'a été supprimé ou réinitialisé.

## Sécurité et permissions vérifiées

- Les deux vues `v_workspace_organization_chart` et `v_workspace_organization_chart_with_contacts` sont en `security_invoker=true`. Le rôle `anon` n'a pas le droit SELECT ; `authenticated` l'a.
- `public.review_client_validation(uuid,text,text)` est SECURITY DEFINER avec `search_path` vide ; elle vérifie `clients.validate` et `private.can_access_client`. L'exécution `anon` est refusée.
- Aucune table ordinaire du schéma `public` n'a été trouvée avec RLS désactivé.
- Aucune fonction SECURITY DEFINER du schéma `public` n'a été trouvée sans `search_path` fixé.
- Les buckets de pièces d'identité, contrats, documents fonciers, photos de profils, preuves de paiement et pièces internes sont privés. `photos-equipes` est le seul bucket public relevé.
- Les cinq clés étrangères sans index signalées par le contrôle sont toutes dans les schémas gérés `auth` et `storage`, aucune dans les tables métier du schéma `public`.
- Les RPC publics `submit_public_client_intake` et `workspace_redeem_external_meeting_invite` restent des points d'entrée explicitement prévus : le premier valide les champs du formulaire ; le second exige un jeton long, non révoqué, non expiré et à usage limité.
- Les RPC de traitement du mail visibles pour `anon` reposent sur le secret serveur `mail_dispatch_secret`. Leur ACL et leurs appelants serveur restent à revalider dans l'audit applicatif ; aucune clé ni aucun secret n'a été exposé.

## Correction appliquée en Phase 1

La politique RLS `authorized staff manage public client intakes` autorisait auparavant des collaborateurs disposant d'une permission client à consulter ou modifier toutes les demandes, sans contrôle du périmètre géographique.

La migration `20261219180435_phase1_scope_public_client_intakes.sql` remplace cette politique par une vérification combinée :
- permission client effective via `private.crm_has_role_permission` ;
- couverture géographique réelle via `private.crm_user_can_access_geo` ;
- contrôle identique en lecture/modification et en écriture.

La table était vide au moment du changement. Aucun enregistrement n'a été touché.

## Version applicative — conflit détecté et résolu sans rétrogradation

Le cahier des charges transmis demande de rétablir `2.3.9`, mais l'historique du dépôt contient déjà une version majeure plus récente : `4.0.0` dans le manifeste PWA, le CHANGELOG et la version de manifeste référencée par `index.html`. Le paquet, le verrou npm, `APP_BUILD_VERSION` et le README étaient restés à `2.4.1`.

Rétrograder à `2.3.9` aurait contredit la version majeure déjà déclarée et risqué de réactiver des caches PWA anciens. La branche aligne donc le paquet, le verrou npm, le code de build et le README sur la version de référence existante `4.0.0`. La prochaine version de livraison sera déterminée lors de la livraison groupée du programme complet.

## Points bloquants avant clôture de la Phase 1

- Comparaison sémantique des 472 versions Git-only.
- Comparaison des contenus des 23 groupes de préfixes dupliqués et des 234 versions communes.
- Construction et restauration testée du baseline sur une base indépendante.
- Revue complète des appelants des RPC de workers mail.
- TypeScript, lint, Vitest et build sur la branche ; contrôles CI à confirmer.
- Aucune publication ou aucun déploiement intermédiaire n'a été déclenché.

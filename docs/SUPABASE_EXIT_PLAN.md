# Plan de sortie complète de Supabase — AgriCapital 360 + Vitrine

**Périmètre validé :** AgriCapital 360 et Vitrine.  
**Hébergement retenu pour étude :** TPEcloud avec cPanel.  
**Statut :** préparation et audit uniquement. Aucune donnée de production n'a été déplacée, aucune base Supabase n'a été modifiée et aucune bascule n'a été exécutée.

## 1. Décision d'architecture et réserve sur cPanel

L'objectif est une architecture indépendante de Supabase : PostgreSQL natif, API applicative, authentification, stockage privé, tâches planifiées, notifications et mécanisme temps réel gérés par AgriCapital.

Le choix cPanel reste **conditionnel**. La documentation publique TPEcloud consultée présente cPanel et des bases MySQL, mais ne confirme pas explicitement la disponibilité de PostgreSQL, sa version, l'accès réseau distant, TLS, les quotas, les sauvegardes ou les extensions. La documentation officielle cPanel précise que les interfaces PostgreSQL n'apparaissent que si l'hébergeur installe et configure PostgreSQL dans WHM. L'installation et la configuration côté serveur nécessitent des privilèges administrateur/root.

En conséquence, ne pas acheter, migrer ni modifier le DNS sur la seule base de la mention « cPanel ». Avant de valider cette formule, TPEcloud doit confirmer par écrit :
- PostgreSQL disponible sur le compte et version exacte ; cible souhaitée : PostgreSQL 17 compatible avec les bases actuelles, ou plan de compatibilité validé.
- Nombre de bases, limites de stockage, RAM/CPU, connexions simultanées et limites de requêtes.
- Connexion depuis une application Node.js hébergée ailleurs, ou depuis une application Node.js exécutée sur le même compte ; adresse/port, TLS, IP autorisées et règles réseau.
- Possibilité d'héberger une API Node.js persistante, de gérer des tâches de fond, cron, files de travaux et WebSocket/SSE.
- Accès SSH, version Node.js, variables d'environnement et processus persistants autorisés.
- Sauvegardes automatiques, rétention, restauration, sauvegardes hors site et restauration à un instant donné (PITR/WAL).
- Extensions PostgreSQL autorisées, limites de taille et modalités de restauration/import de dumps.
- SLA, disponibilité, support, supervision et procédure d'incident.

**Condition de passage :** si TPEcloud ne confirme pas PostgreSQL, l'accès sécurisé, les sauvegardes et l'exécution de l'API/worker, l'hébergement cPanel classique ne répond pas au besoin d'une sortie complète. Il faudra demander une offre cPanel sur VPS avec accès root/WHM ou retenir un VPS administrable chez TPEcloud. Ne jamais exposer PostgreSQL sur Internet à toutes les adresses ; privilégier réseau privé ou liste blanche IP et TLS.

## 2. Périmètre technique constaté

### AgriCapital 360 — projet Supabase principal
- PostgreSQL 17.6.1.063 ; taille observée d'environ 116 MB.
- 173 tables dans public et 3 dans private.
- Environ 400 routines SQL, 535 triggers et 599 politiques RLS publiques.
- 21 utilisateurs Auth.
- 14 buckets Storage et 72 objets.
- 6 tâches cron.
- 52 fonctions Edge actives.
- Le dépôt CRM contient 30 dossiers de fonctions Edge ; 22 fonctions actives étaient absentes du dépôt. Leurs sources déployées ont été récupérées et archivées dans `migration/recovered-edge-functions/app/` sur cette branche. Cette archive est une sauvegarde de sources déployées, pas encore une conversion vers la future API.

### Vitrine — projet Supabase distinct
- PostgreSQL 17.6.1.063 ; taille observée d'environ 23 MB.
- 49 tables publiques, 24 routines SQL et 81 politiques RLS publiques.
- 1 utilisateur Auth.
- 4 buckets Storage et 17 objets.
- 37 fonctions Edge actives.
- Le dépôt GitHub `AgriCapital-Web/Vitrine` contient 36 dossiers de fonctions (plus `_shared`) pour 37 fonctions actives. `blog-ai-assistant` était absente du dépôt ; sa source déployée version 3 a été récupérée dans `migration/recovered-edge-functions/vitrine/`. Les comparaisons de versions et empreintes restent à faire pour les 89 fonctions.

Les deux applications doivent rester isolées : deux bases PostgreSQL distinctes ou deux périmètres strictement séparés, utilisateurs SQL distincts, secrets distincts et stockage séparé. Ne pas fusionner les données CRM et Vitrine.

## 3. Architecture cible proposée

- **Frontend :** conserver provisoirement les applications web et leurs domaines actuels ; elles consommeront une API HTTPS.
- **API :** backend Node.js/TypeScript centralisant les accès métier, l'authentification, les contrôles RBAC et les transactions.
- **Données :** PostgreSQL natif ; deux bases distinctes, une pour AgriCapital 360 et une pour Vitrine.
- **Authentification :** remplacer Supabase Auth par un service de sessions sécurisé, récupération de mot de passe, expiration/révocation, MFA si nécessaire et contrôle serveur des rôles. Les sessions/JWT existants ne seront pas réutilisables tels quels.
- **Autorisations :** reprendre les règles métier et RLS, mais remplacer les dépendances à `auth.uid()`, `auth.jwt()` et aux rôles Supabase par un contexte utilisateur fiable établi côté serveur. Ne jamais faire confiance à un rôle envoyé par le navigateur.
- **Fichiers :** stockage privé compatible S3 ou volume privé avec API de téléchargement signée. Copier les octets des fichiers, pas seulement les métadonnées.
- **Temps réel :** SSE/WebSocket ou notifications PostgreSQL contrôlées par l'API.
- **Tâches automatiques :** workers et ordonnanceur dédiés ; reprendre cron et notifications, avec journalisation, reprises et idempotence.
- **Secrets :** variables d'environnement protégées ; aucun secret dans le frontend ou le dépôt.
- **Exploitation :** logs centralisés, alertes, sauvegardes chiffrées hors site, tests de restauration et procédure de reprise.

## 4. Travaux préparatoires obligatoires

1. Obtenir les réponses écrites de TPEcloud et valider le plan cPanel ou l'alternative VPS.
2. Geler les changements structurels pendant l'inventaire ; maintenir Supabase en production.
3. Sauvegarder et inventorier schémas, tables, vues, routines, triggers, extensions, RLS, rôles, Auth, Storage, cron, Edge Functions, webhooks et intégrations externes.
4. Reconstituer les sources manquantes et comparer les sources déployées aux versions GitHub.
5. Réconcilier les historiques de migrations avec les objets réellement présents en base. Ne jamais rejouer les migrations historiques en bloc.
6. Concevoir l'API et les contrats d'authentification avant de modifier le frontend.
7. Préparer une base cible de test, restaurer un dump contrôlé et comparer les comptes de lignes, contraintes, fonctions, triggers, politiques et résultats métier.
8. Migrer les fichiers et vérifier les nombres, tailles et empreintes.
9. Tester chaque rôle et chaque parcours sensible : acquisition, paiements, remboursements, commissions, portefeuille, foncier, documents clients, notifications, emails/SMS, webhooks et portails.
10. Réaliser une répétition complète de migration, puis une bascule planifiée avec sauvegarde finale, période de retour arrière et Supabase conservé en lecture seule pendant 30 à 60 jours.

## 5. Critères de bascule

Aucune bascule tant que les critères suivants ne sont pas tous satisfaits :
- TPEcloud a confirmé les capacités techniques et les limites du plan.
- Les 89 fonctions Edge (52 + 37) ont une source identifiée, une fonction cible et des tests.
- Les historiques SQL ont été réconciliés et un schéma cible reproductible est validé.
- Les comptes, permissions, fichiers et tâches automatiques ont été repris et testés.
- Les contrôles financiers et les webhooks sont idempotents et réconciliés.
- Les sauvegardes et restaurations ont été testées.
- Les applications ont passé les tests fonctionnels, sécurité, charge et reprise.
- Un plan de retour arrière daté et documenté est prêt.

## 6. État de cette préparation

- [x] Périmètre confirmé : AgriCapital 360 + Vitrine.
- [x] Hébergement d'étude : TPEcloud cPanel.
- [x] Inventaire initial des deux projets Supabase.
- [x] Liste des 22 fonctions Edge manquantes du dépôt CRM et récupération de leurs sources.
- [x] Vérification du dépôt Vitrine : 36 dossiers de fonctions, avec `blog-ai-assistant` absente.
- [x] Récupération de `blog-ai-assistant` (Vitrine) ; 23 fonctions manquantes au total ont maintenant un instantané source archivé.
- [x] Comparaison des versions Git et de l'historique Supabase ; récupération des 939 sources SQL historiques CRM et 24 sources historiques Vitrine absentes des dépôts dans une archive séparée, non exécutable.
- [ ] Confirmation écrite des capacités PostgreSQL/Node.js/sauvegardes par TPEcloud.
- [ ] Audit complet des sources et dépendances des 89 fonctions.
- [ ] Réconciliation sémantique des migrations et du schéma réel.
- [ ] Développement API, Auth, Storage, workers et temps réel.
- [ ] Migration de test, répétition, validation métier et bascule.

**Règle de sécurité :** aucune base Supabase ne doit être supprimée, mise en pause ou modifiée pour cette migration tant que la bascule n'a pas été validée et que la période de retour arrière n'est pas terminée.

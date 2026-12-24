- RLS policies, storage policies and SECURITY INVOKER functions must call role helpers from the `private` schema (private.is_staff, private.has_role, …); public.* role helpers are not executable by signed-in users, and one failing permissive policy blocks the whole query.
- SELECT policies must also match the row's own `created_by`/owner columns directly, because scope helpers that re-read the table cannot see a row being inserted (INSERT … RETURNING would fail).
- Login failures are returned as form results; distinguish credential refusals from service failures and always release submission locks so a rejected login cannot strand the user.


# Règles UI obligatoires — AgriCapital CRM

Ces règles s'appliquent à toutes les pages existantes, aux refontes et à toute nouvelle page.

## Saisie et formulaires
- Ne jamais intégrer un formulaire de création ou de modification directement dans le flux d'une page métier.
- Ouvrir la saisie dans une fenêtre modale ou un panneau latéral dédié, avec un titre court, les champs, les actions Enregistrer/Annuler et les validations nécessaires.
- Les pages d'authentification, les parcours métier explicitement conçus comme assistants multi-étapes et les pages publiques dédiées constituent les seules exceptions justifiées.
- Ne pas ajouter de texte d'aide, de paragraphe explicatif ou de note technique dans l'interface. Garder uniquement les titres, libellés, valeurs, statuts, erreurs utiles et confirmations d'action.
- Ne jamais afficher de secrets, clés privées, jetons, détails de webhook ou instructions techniques internes dans l'interface.

## Tableaux de données
- Utiliser exclusivement le composant partagé `@/components/ui/table` pour les tableaux métier.
- Le composant partagé fournit par défaut la recherche insensible aux accents, l'export CSV et la pagination responsive. Ne désactiver ces fonctions que pour un tableau qui n'est pas une liste de données.
- Ajouter des filtres métier et un tri lorsque les colonnes et les volumes de données le justifient. Les filtres doivent agir sur les données, pas seulement sur l'affichage.
- Conserver des en-têtes clairs, des colonnes lisibles, des statuts sous forme de badges et des actions de ligne cohérentes.
- Prévoir les états chargement, vide, erreur et aucun résultat de recherche sans paragraphes explicatifs.
- Sur mobile, conserver l'accès aux colonnes et actions sans déformer le tableau.

## Cohérence des pages
- Réutiliser les composants communs, les tokens, les modales, les badges et les contrôles existants.
- Une action métier doit être visible et accessible selon les permissions ; ne jamais simuler une opération réussie.
- Les notifications et modèles de messages se configurent dans Paramètres → Notifications, pas dans les modules opérationnels.
- Avant de livrer une nouvelle page, vérifier son rendu mobile, ses permissions, ses états de chargement/erreur/vide, la recherche et l'export des tableaux.
- Parcelles et plantations sont alimentées par les workflows automatiques : le PDG peut les consulter, mais aucune action manuelle de création, modification, suppression, changement de statut ou transfert ne doit lui être proposée. Les automatisations et RPC métier autorisés restent responsables de leur évolution.


# Mémoire persistante AgriCapital CRM — obligatoire

Avant toute nouvelle tâche, lire intégralement `docs/CRM_OPERATING_ROADMAP.md`. Ce document est la mémoire durable des décisions métier, des dossiers, des migrations, des vérifications et des éléments en attente. Ne pas demander à l'utilisateur de répéter les informations qui y figurent.

- Vérifier les données réelles et l'état de production avant chaque intervention ; la feuille de route ne remplace pas les contrôles live.
- Exécuter les tâches de bout en bout : migration Supabase, code si nécessaire, commit GitHub, déploiement Vercel production et vérification.
- Après chaque tâche terminée, mettre à jour `docs/CRM_OPERATING_ROADMAP.md` dans le même commit. Noter la migration, le SHA, les contrôles DB, le déploiement et les points restant à faire.
- Ne jamais déclarer un travail terminé tant que les données ne sont pas vérifiées et que le déploiement requis n'est pas `READY`.
- Conserver les consignes antérieures encore valides. Une consigne récente ne remplace que le point auquel elle s'oppose.
- Ne jamais inventer de convention foncière, date de signature, référence, paiement, mode de paiement ou document juridique. Les champs inconnus restent nuls.
- Distinguer le propriétaire foncier, son profil `beneficiaire_particulier` et les clients commerciaux PalmInvest associés à ses parcelles.
- Pour les parcelles partagées PalmInvest, respecter la séparation 1 ha client + 1 ha propriétaire bénéficiaire, sans offre ni dette pour le propriétaire bénéficiaire.
- Ne jamais contourner RLS, les autorisations ou les triggers par falsification de session.
- L'utilisateur attend l'exécution, pas des comptes rendus répétitifs. Répondre brièvement et ne signaler que les éléments réellement encore en attente.

# Règle obligatoire — livraison groupée et déploiement unique

Cette règle s'applique à chaque intervention demandée par la direction, quelle que soit son ampleur. Une intervention peut regrouper un grand nombre de tâches, pages, champs, composants, API, migrations ou automatisations.

1. Traiter toutes les tâches liées à une même intervention dans une seule branche de travail par dépôt concerné.
2. Ne déclencher aucun déploiement intermédiaire pendant l'analyse, l'implémentation, les corrections ou les tests. Utiliser les branches, les tests locaux et la CI.
3. Terminer l'ensemble des tâches de l'intervention avant la livraison. Exécuter les vérifications adaptées au périmètre : tests, lint, TypeScript, build, migrations et contrôles de données.
4. Corriger les échecs avant la livraison. Regrouper les changements dans un seul commit final par dépôt et une seule fusion vers sa branche de production.
5. Après la fusion finale, déclencher exactement un déploiement de production par application concernée pour cette intervention. Si plusieurs dépôts alimentent la même application, coordonner leur livraison pour éviter les déploiements multiples de cette application.
6. La règle porte sur une intervention complète, pas sur chaque tâche élémentaire : une intervention de 100 tâches doit aboutir à une livraison groupée et un déploiement par application ; 100 interventions distinctes peuvent donc produire 100 déploiements.
7. Ne pas ajouter le marqueur [skip vercel] au commit final. Ne pas conserver de commande Vercel d'ignorance qui bloque les commits finaux ou désactive durablement les déploiements. Le comportement normal de déploiement doit rester actif après la fusion finale.
8. Les commits page par page, champ par champ, les déploiements déclenchés par chaque section et les déploiements de preview non nécessaires sont interdits pendant une même intervention.
9. En cas de quota ou de blocage de plateforme, arrêter les tentatives répétées, conserver le lot prêt à livrer et reprendre après résolution du blocage, sans contourner les contrôles.
10. Ne déclarer l'intervention terminée qu'après vérification du statut READY du déploiement final et des contrôles de production.

La direction attend une exécution complète : ne pas s'arrêter après une partie des tâches et ne pas multiplier les demandes de validation lorsqu'aucune décision supplémentaire n'est nécessaire.

## AgriCapital 360
- The collaboration hub is named AgriCapital 360 and served at direct paths (/agenda, /messages, /organisation, /rh, /mail, /drive, /budgets, /intelligence) via `AgriCapitalConnect standaloneModule`; tab changes navigate to those paths. Why: users bookmark module URLs; /connect stays only for existing call/notification links.
- No KPI cards/charts inside 360 modules (TabInsights removed). Why: direction judged them noise.

# Règle obligatoire — versionnement AgriCapital 360

- La version de l’application suit une progression décimale à trois segments : MAJEUR.MINEUR.CORRECTIF. Chaque segment est un chiffre de 0 à 9 dans la convention AgriCapital.
- À chaque livraison, augmenter le segment correspondant au niveau du changement. Si le segment à augmenter vaut 9, le remettre à 0 et reporter l’incrément au segment immédiatement à gauche. Exemples : 2.3.8 → 2.3.9 ; 2.3.9 → 2.4.0 ; 2.4.9 → 2.5.0 ; 2.9.9 → 3.0.0.
- Ne jamais produire de segment à deux chiffres : dans cette convention, 2.3.10 est interdit. Ce n’est pas un blocage sur 2.3.9 : toute version suivante conforme à la progression doit être utilisée selon la nature de la livraison.
- La version affichée dans le dépôt (package.json, package-lock.json, manifeste PWA, service worker, notes de version et autres références actives) doit être cohérente. Mettre à jour ensemble les références concernées lors d’une livraison versionnée.
- Avant chaque commit de livraison, rechercher les références de version dans tout le dépôt et synchroniser toutes les références actives applicables : package/lockfiles, constante applicative, manifestes et URL, Service Worker et cache, tests, README, CHANGELOG, feuille de route principale et toute feuille de route secondaire. Les entrées historiques restent inchangées.
- Les tests de cohérence doivent comparer les références actives entre elles sans figer une valeur de version courante. Aucun déploiement ne doit être lancé avant la réussite des contrôles de cohérence, typecheck, lint, tests et build ; aucune publication ne doit être annoncée avant Vercel READY et vérification de la version servie sur le domaine de production.
- Les tests ne doivent jamais figer la version courante à une valeur précise. Ils doivent vérifier le format et les règles de progression, afin de permettre les versions futures.
- Ne pas réécrire l’historique des anciennes versions ou des anciennes décisions ; corriger uniquement les règles actives et les références courantes qui doivent changer.


# Règle complémentaire — comprendre l'existant avant de modifier (24 décembre 2026)

1. Avant de toucher un module, lire son code, ses tables, ses fonctions SQL et ses entrées de `docs/CRM_OPERATING_ROADMAP.md`. Ne rien réécrire sans avoir compris pourquoi l'existant est fait ainsi.
2. Travailler sur une branche de livraison (`release/AAAA-MM-JJ`). Aucun envoi sur `main` pendant l'intervention ; les commits intermédiaires de la branche portent `[vercel skip]` afin de ne déclencher aucun build.
3. Un seul envoi final sur `main`, sans `[vercel skip]`, déclenche l'unique déploiement de l'intervention. Vercel limite le nombre de builds par jour : chaque envoi sur `main` en consomme un.

- RLS policies, storage policies and SECURITY INVOKER functions must call role helpers from the `private` schema (private.is_staff, private.has_role, …); public.* role helpers are not executable by signed-in users, and one failing permissive policy blocks the whole query.
- SELECT policies must also match the row's own `created_by`/owner columns directly, because scope helpers that re-read the table cannot see a row being inserted (INSERT … RETURNING would fail).


# Règle obligatoire — livraison groupée et déploiement unique

Pour chaque demande de travail, quelle que soit sa taille (une page, plusieurs pages, champs, composants, API, base de données ou automatisations) :

1. Regrouper toutes les modifications liées à la demande dans une seule branche de travail.
2. Ne jamais déclencher de déploiement intermédiaire pendant l'implémentation, les corrections ou les tests.
3. Exécuter les vérifications nécessaires sur l'ensemble du lot (tests, lint, TypeScript, build, migrations et contrôles de données selon le périmètre).
4. Corriger les échecs avant livraison ; ne pas multiplier les commits de livraison pour une même demande.
5. Créer un seul commit de livraison groupé, une seule fusion vers la branche principale et un seul déploiement final par application concernée.
6. Les déploiements de preview, les commits page par page, les commits champ par champ et les déploiements déclenchés par chaque section sont interdits pour une même demande.
7. Si une tâche implique plusieurs dépôts, préparer et valider les lots dans chaque dépôt, puis coordonner une seule livraison par application. Ne pas déclencher plusieurs déploiements du même projet.
8. Utiliser les tests locaux/CI et les branches de travail pour vérifier les modifications. Le déploiement de production ne se lance qu'après validation globale et fusion finale.
9. En cas de quota ou de blocage de plateforme, arrêter les tentatives répétées, conserver le lot prêt à livrer et demander uniquement l'action nécessaire pour débloquer le déploiement.
10. Ne jamais déclarer la tâche terminée avant d'avoir vérifié le statut READY du déploiement final et les contrôles de production.

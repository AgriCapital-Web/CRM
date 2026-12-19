# AgriCapital 360 — audit de reprise et état d'exécution
**Date :** 19 décembre 2026  
**Dépôt :** AgriCapital-Web/CRM  
**Branche :** feat/agricapital-360-finalisation  
**Supabase :** App / rfzfsmpsuempafhkqhra  
**Version constatée :** 2.4.1

## Corrections engagées
- Correction du motif regex du numéro de commercial dans `src/pages/PublicClient.tsx`.
- Les données du client référent sont désormais hydratées dans `ClientForm`, incluses dans la whitelist des colonnes et sauvegardées dans le payload interne.
- Le bouton « Nouveau client » est raccordé au formulaire commun ; la création insère le dossier avec `created_by`, le périmètre géographique, le statut `a_valider` et rattache ensuite les médias.

## Risques et limites à ne pas masquer
- La création interne doit encore être validée par tests avec un compte réel disposant de `clients.create`, y compris les restrictions RLS et géographiques.
- Le rapprochement du référent dans le RPC public utilise actuellement une sélection limitée à un résultat : une correspondance multiple peut donc être arbitraire. Corriger ce point dans une migration additive après validation sur une base de développement.
- Le formulaire public de demande de compte n'implémente pas encore le parcours identité recto/verso + OCR complet + recruteur + contrat signé demandé.
- Les tables du moteur contractuel existent mais leur intégration applicative complète et les deux parcours (en ligne / scan papier) restent à réaliser.
- Le Drive doit être étendu sans prétendre empêcher techniquement les captures d'écran au niveau du système d'exploitation.

## Migration
- 736 fichiers SQL Git ; 706 préfixes uniques ; 30 groupes de préfixes dupliqués.
- 1 264 entrées dans l'historique Supabase.
- Les horodatages Git et Supabase ne sont pas directement comparables. Certaines entrées Supabase ont des versions différentes, des noms UUID ou vides.
- Ne pas rejouer en bloc, renommer ou supprimer les migrations historiques. Produire une réconciliation par contenu, nom, version et état réel du schéma.

## Version
Le package indique 2.4.1. Le document de référence opérationnel indique 3.1.9. Ne pas appliquer la demande isolée de version 2.3.9 sans résoudre cette contradiction avec l'historique et la version réellement déployée.

## Livraison
Aucun changement n'a été fusionné sur main. Aucun changement de schéma n'a été appliqué à Supabase de production. Aucun déploiement de production n'a été effectué. Les corrections ci-dessus sont sur la branche de travail et nécessitent encore tests et revue.

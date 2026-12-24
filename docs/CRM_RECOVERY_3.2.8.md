## État de récupération vérifié — 24 décembre 2026

- [x] Migrations contractuelles enregistrées dans Supabase jusqu'à `20261224101719`.
- [x] Huit PDF officiels v3 dans `contract-templates/official-kit/v3/`, police Kalam présente et copies de compatibilité dans `contracts`.
- [x] Huit clés contractuelles v3 actives dans `contract_templates`.
- [x] Edge Functions `contract-template-seed`, `generate-contract` et `submit-account-request` actives.
- [x] Pages Contrats, Portail client et Profil complètes conservées sur `main` avec le pop-up des fêtes.
- [ ] Recette manuelle : rendu page par page, noms longs, isolation, multi-signataires, signature tactile, scan papier, circuit hiérarchique et PDF final dans le portail client/Mon espace.
- [ ] Vérifier les six postes prestataires, le recruteur et les périmètres en conditions réelles.
- [ ] Tester le cache hors ligne et sa révocation à la reconnexion. Les protections contre les captures système restent dissuasives, pas absolues.

---

# Récupération CRM AgriCapital — 3.2.8

Le commit sain `bfe2cc7` conserve les fonctionnalités contractuelles complètes introduites dans `3002432`, puis les corrections du pop-up des fêtes. Le commit isolé `db6e71f` n'est pas repris car plusieurs fichiers y sont réellement corrompus ou tronqués.

## Contrôles Supabase

- Projet CRM : `rfzfsmpsuempafhkqhra`.
- Migrations contractuelles appliquées jusqu'à `20261224101719`.
- Huit PDF v3 et police Kalam dans `contract-templates` ; huit copies PDF de compatibilité dans `contracts`.
- Huit modèles v3 actifs ; versions antérieures inactives. Aucun contrat client ni approbation n'était encore enregistré lors du contrôle.
- Edge Functions de seed, génération PDF et demande de compte actives.

## Contrôles à terminer

La recette interactive des parcours contractuels reste à faire. Les alertes Supabase SECURITY DEFINER doivent être auditées fonction par fonction ; aucune révocation globale n'est appliquée sans analyse des usages métier.

## Réconciliation de l'historique des migrations

- 414 fichiers de migration dont le nom correspond de façon unique à une entrée Supabase ont été renommés avec leur version réellement enregistrée dans la base.
- 10 migrations aux noms ambigus (plusieurs versions DB possibles) restent inchangées pour revue manuelle.
- 101 fichiers présents dans Git sans correspondance unique dans l'historique courant restent conservés et ne sont pas appliqués automatiquement.
- Les archives `migration/recovered-sql-history/` restent des pièces de traçabilité uniquement ; elles ne sont jamais exécutées en bloc.

## Courriel et audit des dépendances

Les trois appels à `simpleParser` utilisent `skipHtmlToText: true` et une limite de 8 Ko. Le HTML conservé est filtré par `sanitizeMailHtml`, puis converti en texte par `mailHtmlToText`, sans passer par le convertisseur HTML-to-text dépendant de domutils. Le contrôle CI autorise uniquement les six avis GHSA connus de cette chaîne, à condition que les trois appels restent protégés ; tout nouvel avis high/critical non listé fait échouer le contrôle.

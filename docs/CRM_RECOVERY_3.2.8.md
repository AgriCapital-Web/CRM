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

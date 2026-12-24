# Mission : génération et signature électronique des contrats AgriCapital (CRM + portail client)

Le moteur PDF est **écrit et testé** (8 modèles). Ne le réécris pas, ne redessine aucun contrat en HTML.
Ton travail : le **brancher** sur le CRM. Lis d’abord `AGENTS.md` et `docs/CRM_OPERATING_ROADMAP.md` (un seul lot, un seul déploiement).

## Fichiers
- `supabase/functions/_shared/contractEngine.ts` + `fields.json` : moteur et positions des champs. **Ne pas modifier à la main.**
- `supabase/functions/generate-contract/` : fonction Edge. **Seule partie à écrire : `loadContract`.**
- `templates/pdf/` : PDF vierges (à téléverser dans le bucket `contract-templates` avec `assets/Kalam-Regular.ttf`). `templates/docx/` : sources.
- `setup.sql` : buckets et journal. `frontend/SignaturePad.tsx`. `exemples/` : rendu attendu. `tools/` : recalibrage.

## Étapes
1. Analyser le schéma réel, en particulier `20261219090000_unified_contract_document_engine.sql`. **Réutiliser** ses tables (contrats, versions, approbations, partage) ; adapter `setup.sql` sans doublon, puis migrer.
2. Copier les fichiers, téléverser modèles et police, déployer `generate-contract`.
3. Écrire `loadContract` : lire avec `asUser` (RLS), renvoyer `{ template, data, photoPath, signaturePaths, annexPaths, procuration?, ownerId }`. Les chemins doivent venir de la base, après vérification qu’ils appartiennent au dossier. Copier au besoin les photos/pièces existantes dans `contract-inputs`. Montants déjà formatés (`2 467 900`), **repris du dossier contractuel**, jamais recalculés depuis le catalogue.
4. Vérifier aussi que l’appelant a le droit de **générer** (pas seulement de lire), et refuser d’écraser un contrat déjà signé.

## Parcours (le choix « papier / électronique » existe : garder le papier intact)
En mode électronique :
- masquer le téléversement du contrat et ne plus l’exiger ;
- ajouter les champs manquants (liste ci-dessous) aux formulaires concernés, avec migration ;
- au récapitulatif : **Aperçu** (`{contractId, preview:true}`), case « J’ai lu et j’accepte », `SignaturePad`, puis **Signer** ;
- le PNG va dans `contract-inputs/<auth.uid()>/…` ;
- **c’est le signataire qui signe**, jamais le commercial à sa place. Sur place : sur l’écran remis au client. À distance : depuis son portail / Mon espace (statut « en attente de signature »). Ne rien envoyer (SMS, e-mail) sans autorisation de la direction.
- Après signature : rattacher le PDF au dossier par le **même mécanisme que le contrat téléversé** (le portail client le voit sans changement), et au bouton de téléchargement de « Mon espace » pour les prestataires.
- Si mandataire désigné : passer `procuration` ; la fiche est générée en même temps. Le mandataire et le cotitulaire signent avec `signaturePaths.mandataire` / `.cotitulaire` (noms : `data['mandataire.nom']`, `data.cotitulaireNom`). Tant qu’une signature requise manque, le dossier reste « en attente ».

## Modèles
| Cas | `template` |
|---|---|
| Client personne physique (PalmInvest, TerraPalm) | `Acquisition_Personne_Physique` |
| Personne morale / groupement | `Acquisition_Personne_Morale` |
| PalmTerroir | `Accompagnement_PalmTerroir` |
| Propriétaire foncier | `Convention_Mise_en_Valeur_Agricole` |
| Commercial / Technicien / Mobilisateur | `Prestation_Commerciale` / `Prestation_Technique` / `Prestation_Mobilisation_Fonciere` |
| Mandataire | `Fiche_Procuration` (en plus) |

PalmTerroir pour une personne morale n’a pas de modèle : le signaler, ne pas improviser.

## Champs
Les clés exactes de chaque modèle sont dans `fields.json` (`key`). Conventions :
- dates : envoyer **AAAA-MM-JJ** (`date`, `naissance`, `faitLe`…) ; le suffixe `.d .m .y` est géré par le moteur ;
- cases `matrimonial=Marié(e)` : envoyer `data.matrimonial = 'Marié(e)'` (valeur identique) ; plusieurs choix (`pouvoirs`) : un tableau ;
- cases `c:promotion` : booléen ou texte non vide ;
- convention : `numero1`, `numero2`, `numero3` (les trois segments du N°).

## Recette
- [ ] Les 8 modèles générés avec des données réelles de test, contrôlés page par page.
- [ ] Noms et adresses très longs : texte réduit, ou erreur claire, jamais de débordement silencieux.
- [ ] Un client ne peut ni générer ni lire le contrat d’un autre.
- [ ] Parcours papier inchangé ; PDF visible dans le portail client / Mon espace.
- [ ] TypeScript, tests, build, déploiement READY, feuille de route à jour.

Si un modèle Word change : le réexporter en PDF puis lancer `python tools/build_fields.py` (nécessite `pdfplumber`). Le script s’arrête si le nombre de blancs ne correspond plus.

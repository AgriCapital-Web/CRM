# Politique de routage contractuel AgriCapital

Le CRM utilise un moteur contractuel unifié (`contract_records`, `contract_approvals`, `contract_templates`). Le choix du modèle dépend du type d'opération et de la qualité juridique du cocontractant.

## Prestataires internes

Un contrat de prestation est créé uniquement pour les codes de poste exacts suivants :

| Poste | Type de dossier | Modèle provisoire |
|---|---|---|
| `commercial` | `prestataire_commercial` | `prestation_commerciale` |
| `technicien` | `prestataire_technicien` | `prestation_commerciale` |
| `mobilisateur_foncier` | `prestataire_mobilisation_fonciere` | `prestation_commerciale` |

Les fonctions d'encadrement, de management ou de direction ne déclenchent pas automatiquement un contrat de prestation sur la seule base d'un intitulé contenant « commercial ».

Le modèle `prestation_commerciale` est provisoire et partagé pour les trois postes jusqu'à réception des modèles spécifiques. Le dossier contractuel est initialisé en brouillon et reste explicitement non signé tant que la signature du prestataire n'a pas été recueillie.

## Clients

- PalmTerroir : `palmterroir` (contrat d'accompagnement).
- PalmInvest et TerraPalm : contrat d'acquisition, avec sélection selon la qualité juridique :
  - personne physique : `acquisition_personne_physique` ;
  - personne morale : `acquisition_personne_morale`.

## Propriétaires fonciers

Convention de mise en valeur agricole : `convention_mise_en_valeur`.

## Garanties

- Aucun contrat de prestation pour les autres postes.
- Aucun contrat signé ou validé n'est fabriqué automatiquement.
- Les documents sources et versions des modèles restent archivés.
- Les modèles spécifiques ultérieurs remplaceront le modèle provisoire par versionnement, sans changer le moteur commun.

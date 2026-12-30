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

Le modèle `prestation_commerciale` est provisoire et partagé pour les trois postes jusqu'à réception des modèles spécifiques. Le dossier contractuel est initialisé en brouillon. La signature électronique ou le PDF signé physiquement est recueilli lors de la demande. Après approbation du compte par une personne autorisée, le serveur génère ou archive le contrat, conserve la signature du prestataire et ajoute le visa officiel de Direction, le cachet AgriCapital et le certificat de vérification.

## Clients

- PalmTerroir : `palmterroir` (contrat d'accompagnement).
- PalmInvest et TerraPalm : contrat d'acquisition, avec sélection selon la qualité juridique :
  - personne physique : `acquisition_personne_physique` ;
  - personne morale : `acquisition_personne_morale`.

## Propriétaires fonciers

Convention de mise en valeur agricole : `convention_mise_en_valeur`.

## Garanties

- Aucun contrat n'est réputé signé sans signature réelle du cocontractant : signature électronique enregistrée ou PDF signé téléversé.
- Pour les demandes de compte prestataire, l'approbation administrative déclenche la génération/finalisation et l'apposition du visa de Direction ; les autres contrats conservent leur circuit de validation dédié.
- Les documents sources et versions des modèles restent archivés.
- Les modèles spécifiques ultérieurs remplaceront le modèle provisoire par versionnement, sans changer le moteur commun.

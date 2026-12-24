# Instructions GPT — 24 décembre 2026

À exécuter dans cet ordre, sans modifier les entrées précédentes de la feuille de route.

1. Appliquer la migration `20261224180000_rename_chef_equipe_mobilisation_fonciere.sql`.
2. Déployer les Edge Functions `contract-template-seed`, `generate-contract` (imports `../_shared/...`) et `submit-account-request`.
3. Ouvrir /contrats en administrateur : l'import v3 des huit modèles se lance seul. Vérifier dans Storage `contract-templates/official-kit/v3/` (8 PDF + police Kalam) et `contract_templates` (clés actives en version 3, dont prestation_technique et prestation_mobilisation_fonciere).
4. Recette : chaque modèle page par page ; noms longs ; isolation entre clients ; circuit papier intact ; PDF visible dans le portail client et Mon espace ; demande de compte pour les six postes prestataires (contrat correct selon le poste).
5. Promotions : une réduction de prix appliquée à une offre réduit le pourcentage des commissions pendant la période (10 000 F/ha fixes inchangés). Le comptant reste à 3 %, le recouvrement s'arrête au dernier mois (42 ou 36). Tout doit être lu depuis `offres` / `grille_remuneration` (aucune valeur dupliquée).
6. UI à analyser et migrer ensuite : tableau de bord par permissions (compact, mobile), Messagerie type WhatsApp (boutons icônes seules sur une ligne sur mobile), Paramètres → Offres (sans textes explicatifs), liste « Envoyés » (objet réel, tous les envois).
7. PalmTerroir personne morale : aucun modèle n'existe, à signaler à la direction.

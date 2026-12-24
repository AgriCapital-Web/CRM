# Instructions GPT — CRM AgriCapital — 24 décembre 2026

## État vérifié

- La branche `main` conserve le code complet des pages Contrats, Portail client et Profil ainsi que les corrections du pop-up des fêtes. Ne pas reprendre les fichiers tronqués/corrompus du commit isolé `db6e71f`.
- Les migrations contractuelles sont déjà appliquées dans Supabase jusqu'à `20261224101719_contract_staff_access_and_e_signature_integrity.sql`. Les fichiers du dépôt doivent garder les mêmes préfixes ; ne pas réexécuter ces migrations.
- Les Edge Functions `contract-template-seed`, `generate-contract` et `submit-account-request` sont actives. Huit PDF v3, la police Kalam et les copies de compatibilité sont présents dans Storage ; huit clés v3 sont actives dans `contract_templates`.

## Recette restante

1. Tester chaque modèle page par page, champs longs, accents, montants, cases, photos et zones de signature.
2. Vérifier l'isolation des dossiers, signataire/cotitulaire/mandataire, empreintes, horodatages et invalidation du PDF après modification.
3. Tester le mode papier : import multi-pages, scan, OCR assisté, original et circuit d'approbation.
4. Vérifier les validations par rôle, permission, département et périmètre ; les six postes prestataires et le recruteur.
5. Vérifier le PDF final dans le Portail client et Mon espace, le partage OTP, la révocation et les journaux.
6. Vérifier les promotions et commissions : réduction sur la période, 10 000 F/ha fixes inchangés, comptant à 3 %, échéancier limité à 42 ou 36 mois, valeurs lues depuis `offres` et `grille_remuneration`.
7. Poursuivre les ajustements UI : tableau de bord par permissions, messagerie mobile, Paramètres → Offres et liste Envoyés.
8. PalmTerroir personne morale : aucun modèle juridique dédié n'est enregistré ; ne pas substituer un autre modèle sans validation de la direction.

Les protections contre les captures d'écran sont dissuasives, pas absolues. La révocation du cache hors ligne ne peut être reçue par un appareil resté durablement hors ligne avant sa reconnexion.

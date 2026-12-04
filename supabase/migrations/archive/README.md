# Archive des migrations redondantes

Ces scripts sont conservés pour audit, mais ne doivent plus être exécutés depuis le répertoire actif.

- `20261014200000_scope_payment_finalization_to_subscription.sql` est identique à la migration canonique `20261014170452_scope_payment_finalization_to_subscription.sql`.
- `20261026154502_secure_paiement_acquisition_allocations_rls.sql` répète les politiques déjà présentes dans `20261026154502_secure_paiement_acquisition_allocations_policies.sql`.
- `20261030230000_standardize_crm_identity_and_remove_associate_movement_ui.sql` est une variante obsolète de la migration canonique `20261030215916_standardize_crm_identity_and_remove_associate_movement_ui.sql`; elle dépend de colonnes `nom_famille` qui ont déjà été supprimées.

Les migrations canoniques restent dans le répertoire parent. Avant toute réactivation d'un script archivé, vérifier la migration history et le schéma réel du projet CRM.

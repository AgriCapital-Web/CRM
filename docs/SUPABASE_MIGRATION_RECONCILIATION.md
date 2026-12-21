# Réconciliation des migrations Supabase — état au 19 décembre 2026

**Dépôt :** `AgriCapital-Web/CRM`  
**Branche de travail :** `work/phase1-reconciliation-20261219`  
**Projet Supabase :** `App` — `rfzfsmpsuempafhkqhra`  
**État du projet :** `ACTIVE_HEALTHY` — PostgreSQL 17.6, région `eu-central-1`

## 1. Méthode et limites

Le présent relevé compare les préfixes de version des fichiers présents dans `supabase/migrations/` avec la colonne `version` de `supabase_migrations.schema_migrations`.

Cette comparaison identifie les correspondances d'identifiants, mais **ne prouve pas l'équivalence du contenu SQL ni l'effet réel d'une migration**. Aucun fichier Git-only n'est déclaré manquant en production sans comparaison sémantique. Aucune migration n'est rejouée pour faire correspondre les inventaires.

## 2. Inventaire CRM au 19 décembre 2026

| Indicateur | Valeur |
|---|---:|
| Fichiers SQL dans Git sur `main` avant le lot Phase 1 | 733 |
| Préfixes Git uniques avant le lot | 705 |
| Préfixes dupliqués | 23 |
| Occurrences supplémentaires dues aux doublons | 28 |
| Versions distinctes dans l'historique Supabase après migration Phase 1 | 1 275 |
| Versions présentes des deux côtés après ajout de la migration Phase 1 | 234 |
| Versions présentes uniquement dans Git | 472 |
| Versions présentes uniquement dans Supabase | 1 041 |
| Entrées Supabase sans contenu SQL | 2 |

Le lot Phase 1 ajoute une migration suivie dans Git (`20261219180435_phase1_scope_public_client_intakes.sql`). L'inventaire Git attendu sur la branche de travail est donc de **734 fichiers et 706 préfixes uniques**. L'historique Supabase contient 1 275 versions distinctes, sans doublon de version.

### Préfixes dupliqués dans Git

`20261014130000`, `20261014170000`, `20261014210000`, `20261014220000`, `20261014223000`, `20261014230000` (4 fichiers), `20261020221000`, `20261021210000`, `20261022123000`, `20261022190000`, `20261022203000`, `20261022233000`, `20261022275000`, `20261022280000` (3 fichiers), `20261022281000`, `20261022290000`, `20261025120000` (4 fichiers), `20261025133000`, `20261025170000`, `20261025190000`, `20261025193000`, `20261029120000`, `20261206180000`.

Les contenus de ces fichiers doivent être comparés avant toute décision de conservation, renommage ou retrait.

### Deux entrées historiques sans SQL

- `20261130230000_agricapital_360_professional_modules`
- `20261130230500_agricapital_mail_dispatch_cron`

Ces deux versions ont été enregistrées avec `created_by = manual_sql_application`. Leurs fichiers SQL correspondants sont présents dans Git. L'absence de `statements` en base ne doit pas être compensée par une exécution automatique.

## 3. Archives DB-only

Les 939 migrations DB-only déjà récupérées sont conservées dans `migration/recovered-sql-history/app/part-001.sql` à `part-010.sql`.

Les 102 migrations DB-only supplémentaires ont été exportées depuis `schema_migrations.statements` et ajoutées à `migration/recovered-sql-history/app/part-011.sql`. Cette archive est une preuve de traçabilité, pas un répertoire de migrations actives.

**Total archivé : 1 041 migrations DB-only.** Aucun de ces fichiers ne doit être rejoué.

## 4. Éléments restant à réconcilier sémantiquement

1. Les 472 versions Git-only doivent être lues et comparées à l'état réel du schéma, des fonctions, vues, triggers, contraintes, index, privilèges, RLS et Storage.
2. Les 23 groupes de préfixes dupliqués doivent être comparés fichier par fichier, contenu et historique Git à l'appui.
3. Les 234 versions communes doivent faire l'objet d'une comparaison de contenu, pas seulement de préfixe.
4. Le baseline reproductible doit être construit puis restauré sur une base de test indépendante avant d'être déclaré valide.
5. Les 1 041 archives DB-only sont récupérées, mais leur effet doit être rattaché à l'état réel des objets pour une classification sémantique complète.

Tant que ces vérifications ne sont pas terminées, les 472 versions Git-only restent **à analyser** et non « en attente d'application ». Ne pas lancer `supabase db push`, ne pas rejouer les archives et ne pas modifier manuellement `schema_migrations`.

## 5. Vitrine

Les chiffres Vitrine ci-dessous sont le relevé historique du 2 décembre 2026 et n'ont pas été réaudités dans cette intervention : 77 fichiers SQL, 76 préfixes uniques, 47 entrées d'historique, 24 versions DB-only, 53 versions Git-only et 1 doublon de préfixe. Ils ne doivent pas être présentés comme un inventaire actualisé au 19 décembre.


## Mises à jour de production — 19 décembre 2026

Les trois migrations suivantes ont été appliquées via le mécanisme de migration Supabase ; leurs préfixes Git ont été alignés sur les versions réellement enregistrées en base :

| Version Supabase | Fichier Git | Objet |
|---|---|---|
| `20261219230400` | `20261219230400_phase2_account_request_identity_recruiter.sql` | Champs d'identité et recruteur sur `account_requests`/`profiles`, fonction publique de sélection des recruteurs. |
| `20261219230501` | `20261219230501_contract_workflow_service_access.sql` | Wrapper serveur vers `private.can_access_client`, exécutable par `service_role` uniquement. |
| `20261219230720` | `20261219230720_sort_public_recruiters_hierarchy.sql` | Tri des recruteurs selon `app_roles.niveau`, permissions actives et périmètre géographique. |

L'historique Supabase contient désormais **1 278 versions**. Les versions Phase 1 `20261219180435` et Phase 2 ci-dessus sont vérifiées présentes. Les 472 versions Git-only, les 23 groupes de doublons et les 234 correspondances historiques restent à comparer sémantiquement ; ce relevé ne les déclare pas résolues.


## Relevé actualisé après les migrations du 20 décembre 2026

Inventaire recalculé sur main et sur le projet Supabase de production :

| Indicateur | Valeur |
|---|---:|
| Fichiers SQL actifs dans Git | 743 |
| Préfixes Git uniques | 713 |
| Groupes de préfixes dupliqués | 25 |
| Versions communes Git / Supabase | 240 |
| Versions présentes uniquement dans Git | 473 |
| Versions présentes uniquement dans l'historique Supabase | 1 043 |
| Historique Supabase total | 1 283 |

Les 1 043 versions Supabase-only comprennent 1 041 scripts récupérés dans les archives migration/recovered-sql-history/app/part-001.sql à part-011.sql et deux entrées historiques sans SQL. Les 473 versions Git-only restent à analyser sémantiquement ; elles ne sont pas déclarées manquantes en production et ne doivent pas être rejouées en bloc.

### Migrations supplémentaires appliquées et versionnées
- 20261220081536_finalize_contract_approval_atomically
- 20261220084011_restrict_mail_dispatch_rpcs_to_service_role
- 20261220085203_complete_crm_phases_drive_folders_and_contract_submission
- 20261220085605_contract_template_catalogue_private_storage
- 20261220085842_document_share_otp_and_access_limits

Aucune entrée de schema_migrations n'a été modifiée manuellement. Aucun supabase db push ni rejeu des archives DB-only n'a été effectué. La comparaison de contenu des 473 migrations Git-only, des doublons et la restauration complète sur une base de test indépendante restent nécessaires avant de déclarer l'historique entièrement réconcilié.


## Relevé après import des modèles et wrappers RPC — 20 décembre 2026

| Indicateur | Valeur |
|---|---:|
| Fichiers SQL actifs dans Git | 745 |
| Préfixes Git uniques | 715 |
| Groupes de préfixes dupliqués | 25 |
| Versions communes Git / Supabase | 242 |
| Versions présentes uniquement dans Git | 473 |
| Versions présentes uniquement dans l'historique Supabase | 1 043 |
| Historique Supabase total | 1 285 |

Migrations ajoutées et appliquées :
- 20261220091039_secure_internal_contract_template_seed
- 20261220091303_expose_service_only_contract_rpc_wrappers

Les 473 versions Git-only et 1 043 versions Supabase-only restent un écart historique à classifier ; elles n'ont pas été rejouées en bloc. Les migrations nouvelles sont synchronisées entre Git et Supabase. La restauration complète sur une base de test indépendante reste nécessaire pour déclarer l'historique entier réconcilié.


## Correction du relevé de migration — instantané final du 20 décembre 2026

Le comptage recalculé après intégration des migrations de seed et des wrappers RPC donne :

| Indicateur | Valeur |
|---|---:|
| Fichiers SQL actifs dans Git | 748 |
| Préfixes Git uniques | 718 |
| Groupes de préfixes dupliqués | 25 |
| Occurrences SQL en doublon | 30 |
| Versions communes Git / Supabase | 245 |
| Versions Git-only | 473 |
| Versions Supabase-only | 1 040 |
| Historique Supabase total | 1 285 |

Ce tableau remplace les instantanés de comptage antérieurs de ce document. La ventilation exacte des 1 040 versions Supabase-only entre archives SQL récupérées et entrées sans script doit être recalculée ; l'ancien sous-total de 1 041 scripts récupérés n'est donc pas repris comme valeur actuelle. Aucune de ces versions n'a été rejouée automatiquement.

 
## Relevé synchronisé avec la production — 21 décembre 2026

Après récupération des deux migrations exécutées directement par l'administration et ajout de la migration de finalisation avec empreinte SHA-256 :

| Indicateur | Valeur |
|---|---:|
| Fichiers SQL actifs sur `main` | 751 |
| Préfixes Git uniques | 721 |
| Occurrences supplémentaires dues aux doublons | 30 |
| Versions communes Git / Supabase | 248 |
| Versions présentes uniquement dans Git | 473 |
| Versions présentes uniquement dans Supabase | 1 040 |
| Historique Supabase total | 1 288 |

Fichiers récupérés depuis l'historique de production :
- `20261221103254_complete_contract_pdf_artifacts_and_atomic_share_otp.sql`
- `20261221103729_index_contract_document_finalization_and_verification_codes.sql`

Nouvelle migration appliquée et versionnée :
- `20261221124219_finalize_contract_approval_with_document_hash.sql`

Ces chiffres sont une comparaison d'identifiants, pas une preuve d'équivalence SQL. Les 473 migrations Git-only restent à classifier par objet et par effet ; les 1 040 versions DB-only restent des archives/historiques à rapprocher du schéma actuel. Aucun rejeu massif ni modification manuelle de `schema_migrations` n'a été effectué.

 
## Relevé après certificat de validation PDF — 21 décembre 2026

| Indicateur | Valeur |
|---|---:|
| Fichiers SQL actifs sur `main` | 753 |
| Préfixes Git uniques | 723 |
| Groupes de préfixes dupliqués | 25 |
| Occurrences supplémentaires dues aux doublons | 30 |
| Versions communes Git / Supabase | 250 |
| Versions présentes uniquement dans Git | 473 |
| Versions présentes uniquement dans Supabase | 1 040 |
| Historique Supabase total | 1 290 |

Migrations appliquées et récupérées dans Git :
- `20261221124615_finalize_contract_approval_with_certificate_artifact.sql`
- `20261221124731_harden_contract_artifact_metadata_validation.sql`

La migration de certificat est appliquée sur le projet de production ; les fonctions SQL privées et wrappers publics de finalisation restent exécutables par `service_role` uniquement. Les écarts historiques Git-only/DB-only restent à classifier sémantiquement ; ils ne sont pas un motif de rejeu en bloc.


## Réconciliation ciblée des identifiants — 21 décembre 2026

Les deux migrations de demandes de compte dont le SQL avait déjà été appliqué en production portaient des préfixes Git différents de ceux inscrits dans l'historique Supabase. Après vérification du contenu des scripts et des versions présentes dans l'historique, les fichiers ont été renommés dans `main` sans exécuter à nouveau leur SQL :

- `20261221161329_account_request_conditional_contract_routing.sql`
- `20261221161650_sync_account_request_contract_workflow_status.sql`

Les anciens fichiers `20261221150000_...` et `20261221170000_...` ont été retirés afin d'éviter deux entrées Git pour les mêmes migrations déjà appliquées.

### Instantané après correction des deux identifiants

| Indicateur | Valeur |
|---|---:|
| Fichiers SQL actifs dans Git | 752 |
| Préfixes Git uniques | 724 |
| Groupes de préfixes dupliqués | 23 |
| Occurrences SQL supplémentaires dues aux doublons | 28 |
| Versions communes Git / Supabase | 252 |
| Versions présentes uniquement dans Git | 472 |
| Versions présentes uniquement dans Supabase | 1 040 |
| Historique Supabase total | 1 292 |

Ce rapprochement corrige deux écarts d'identifiants ; il ne constitue pas une réconciliation sémantique complète des 472 versions Git-only et des 1 040 versions Supabase-only. Les doublons SQL doivent également être examinés avant toute opération de nettoyage. Aucune migration historique n'a été rejouée et aucune ligne de l'historique Supabase n'a été modifiée manuellement.


### Vérification sémantique ciblée de quatre migrations Git-only — 21 décembre 2026

Les identifiants `20261209000200` à `20261209000500` ne figurent pas dans `schema_migrations`. Leur effet a toutefois été comparé aux objets PostgreSQL actuels, sans exécuter les scripts :

- `20261209000200_finance_atomic_deletes.sql` : les corps des quatre fonctions `finance_delete_associate_movement`, `finance_delete_expense`, `finance_delete_planned_expense` et `finance_delete_manual_transaction` correspondent exactement à `pg_proc.prosrc` en production.
- `20261209000300_client_refund_atomic.sql` : le corps de `create_client_refund_request` correspond exactement à `pg_proc.prosrc` en production.
- `20261209000400_foreign_key_indexes.sql` : les 21 index de clés étrangères déclarés dans ce script sont présents en production avec les colonnes attendues.
- `20261209000500_restore_audit_dedup.sql` : les définitions de `audit_row_change()` et `activity_journal_restore(uuid)` contiennent toutes deux le contrôle `app.audit_suppress` attendu.

Ces quatre scripts sont donc classés « effets vérifiés présents, identifiant historique non rapproché », et non « SQL à rejouer ». Les identifiants n'ont pas été ajoutés artificiellement à `schema_migrations`. La recherche de la migration historique exacte qui a introduit ces objets reste ouverte.


## Réconciliation sémantique ciblée supplémentaire — 21 décembre 2026

Les contrôles suivants ont été réalisés sur les objets PostgreSQL de production, sans rejouer les scripts ni modifier `schema_migrations` :

| Migration Git-only | Contrôle en production | Classification |
|---|---|---|
| `20261218153000_department_aware_expense_approval_workflow.sql` | Tables `finance_expense_requests` et `finance_expense_request_approvals`, colonnes, index, politiques ; helper `private.finance_user_can_read_expense_request(uuid,uuid)` exact. Les autres fonctions ont été remplacées par les migrations Finance suivantes. | Effets présents ; fonctions intermédiaires supersédées. |
| `20261218160000_harden_expense_approval_scope_and_executive_fallback.sql` | `private.finance_user_can_read_expense_request(uuid)` exact ; la route d'approbation actuelle est la version plus récente du 18 décembre à 17:00. | Effet partiel présent ; fonction de routage supersédée. |
| `20261218163000_track_unreached_expense_steps_after_rejection.sql` | Corps de `public.finance_review_expense_request(uuid,text,text)` identique à la fonction en production (SHA-256 vérifié). | Effet vérifié présent. |
| `20261218170000_use_effective_team_and_geographic_scopes_for_expenses.sql` | Corps de `private.finance_expense_approval_route(uuid)` et `public.finance_submit_expense_request(...)` identiques à la production (SHA-256 vérifié). | Effets vérifiés présents. |
| `20261218180000_limit_accounting_permission_to_expense_processing.sql` | Corps de `public.finance_can_manage()` et `public.finance_save_paid_expense(...)` identiques à la production (SHA-256 vérifié). | Effets vérifiés présents. |
| `20261219090000_unified_contract_document_engine.sql` | Cinq tables contractuelles/partage, colonnes, RLS et index principaux présents. | Effets de schéma vérifiés présents. |
| `20261219120000_public_client_intake_and_referrals.sql` | Table `public_client_intakes`, colonnes, index et politique RLS de gestion autorisée présents. | Effets de schéma vérifiés présents. |
| `20261219133000_public_client_same_validation_pipeline.sql` | La fonction active utilise la résolution de référent sans ambiguïté introduite dans la migration DB-only `20261219125823`, puis le `search_path` a été durci par `20261219165202`. Le corps Git ancien n'est pas la version finale. | Remplacée par des versions de production plus récentes ; ne pas rejouer. |

Les fonctions Finance intermédiaires des migrations du 18 décembre sont remplacées par les définitions les plus récentes : le rapprochement se fait sur le corps final et non sur une ancienne définition temporaire. Aucune migration historique n'a été ajoutée artificiellement à `schema_migrations`.

### Portée de cette revue
Ces huit fichiers s'ajoutent aux quatre migrations Finance/retour/remboursement déjà classées dans la section précédente. La réconciliation des 472 versions Git-only restantes, des 1 040 versions DB-only et des 23 groupes de doublons n'est pas achevée. Les archives DB-only et les migrations supersédées ne doivent pas être rejouées en bloc.


## Migrations RH appliquées — 21 décembre 2026

Trois migrations appliquées dans Supabase et conservées dans Git avec leurs identifiants réels :

| Version | Migration | État final |
|---|---|---|
| 20261221172854 | align_workspace_hr_rls_with_role_permissions | Première adaptation des règles RH à la matrice de permissions ; ensuite remplacée car le helper à deux paramètres n'est pas exécutable par authenticated. |
| 20261221172932 | align_workspace_hr_profile_and_reporting_line_access | Extension de la visibilité des profils et lignes hiérarchiques ; ensuite remplacée pour la même raison d'exécution. |
| 20261221173045 | use_current_user_hr_permission_wrapper_in_rls | Version définitive : utilise private.crm_has_role_permission(text), qui contrôle l'utilisateur courant et est exécutable par authenticated. |

Les politiques finales alignent les droits RH sur hr.manage_staff_records et hr.manage_absences, au lieu d'une liste de rôles en dur. Elles couvrent les tables workspace_decision_audit, workspace_leave_requests, workspace_objectives, workspace_performance_reviews, profiles et workspace_reporting_lines.

Le test transactionnel a confirmé qu'un compte doté temporairement du rôle assistant_rh pouvait consulter les 21 profils et gérer les lignes RH autorisées. Un compte technicien ne pouvait pas lire les lignes appartenant au PDG. Tous les rôles et enregistrements temporaires ont été annulés ; aucune donnée de test ne subsiste.

La première et la deuxième migration sont des étapes historiques appliquées puis corrigées par la troisième. La troisième est la politique active à retenir pour l'état final. Ne pas rejouer isolément les deux premières sans appliquer ensuite la troisième.


## Instantané après intégration des trois migrations RH — 21 décembre 2026

- Fichiers SQL actifs dans Git (hors archive) : 755.
- Préfixes de migration Git uniques : 727.
- Groupes de doublons : 23, avec 28 occurrences supplémentaires.
- Migrations enregistrées dans Supabase : 1 295.
- Versions communes Git/Supabase : 255.
- Versions Git-only restantes : 472.
- Versions DB-only restantes : 1 040.

Les trois versions RH 20261221172854, 20261221172932 et 20261221173045 sont maintenant communes aux deux historiques. La réconciliation des 472 versions Git-only et des 1 040 versions DB-only reste à poursuivre sans rejouer les scripts ni fabriquer d'entrées d'historique.

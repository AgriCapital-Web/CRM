# Archives SQL historiques récupérées

Ces archives conservent les instructions SQL historiques présentes dans `supabase_migrations.schema_migrations.statements` mais absentes des répertoires `supabase/migrations` des dépôts actuels.

## AgriCapital 360 — projet principal
- 1 275 entrées distinctes dans l'historique Supabase au 19 décembre 2026.
- 1 041 versions sans fichier correspondant dans le dépôt CRM (après prise en compte du lot de correctifs de phase 1).
- 939 instructions SQL ont été récupérées antérieurement dans `app/part-001.sql` à `app/part-010.sql`.
- 102 instructions SQL supplémentaires ont été récupérées en lecture seule dans `app/part-011.sql` (versions 20261204030359 à 20261219172855).
- Les archives CRM couvrent désormais les 1 041 versions DB-only, soit environ 4,2 MB.

## Vitrine
- 47 entrées dans l'historique Supabase.
- 24 versions sans fichier correspondant dans le dépôt Vitrine.
- Les 24 instructions SQL ont été récupérées et exportées dans `vitrine/part-001.sql`.

## Règles impératives
- Ces fichiers sont des archives de preuve et de traçabilité, **pas des migrations actives**.
- Ils ne sont pas placés dans `supabase/migrations/` et ne doivent jamais être exécutés en bloc.
- Pour préparer une base indépendante, il faudra construire un baseline propre depuis l'état réel des schémas, puis ajouter uniquement les migrations correctives validées.
- Les migrations présentes dans Git mais absentes de l'historique Supabase (472 CRM et 53 Vitrine, versions uniques) restent à classer. Elles ne sont ni supprimées ni rejouées tant que leur effet n'a pas été comparé aux objets réels.

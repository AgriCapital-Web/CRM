# Archives SQL historiques récupérées

Ces archives conservent les instructions SQL historiques présentes dans `supabase_migrations.schema_migrations.statements` mais absentes des répertoires `supabase/migrations` des dépôts actuels.

## AgriCapital 360 — projet principal
- 1 148 entrées dans l'historique Supabase.
- 939 versions sans fichier correspondant dans le dépôt CRM.
- Les 939 instructions SQL ont été récupérées en lecture seule et exportées dans `app/part-001.sql` à `app/part-010.sql`.
- Taille cumulée des 10 fragments : environ 3,7 MB.

## Vitrine
- 47 entrées dans l'historique Supabase.
- 24 versions sans fichier correspondant dans le dépôt Vitrine.
- Les 24 instructions SQL ont été récupérées et exportées dans `vitrine/part-001.sql`.

## Règles impératives
- Ces fichiers sont des archives de preuve et de traçabilité, **pas des migrations actives**.
- Ils ne sont pas placés dans `supabase/migrations/` et ne doivent jamais être exécutés en bloc.
- Pour préparer une base indépendante, il faudra construire un baseline propre depuis l'état réel des schémas, puis ajouter uniquement les migrations correctives validées.
- Les migrations présentes dans Git mais absentes de l'historique Supabase (392 CRM et 53 Vitrine, versions uniques) restent à classer. Elles ne sont ni supprimées ni rejouées tant que leur effet n'a pas été comparé aux objets réels.

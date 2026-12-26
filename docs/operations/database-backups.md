# Sauvegarde AgriCapital CRM

Le workflow `.github/workflows/database-backup.yml` s’exécute chaque dimanche à **06 h 00 UTC**, soit 06 h 00 en Côte d’Ivoire. Il peut aussi être lancé manuellement depuis GitHub Actions.

## Secrets GitHub requis

Dans **Settings → Secrets and variables → Actions → New repository secret**, créer :

- `SUPABASE_DB_URL` : URI PostgreSQL du projet Supabase CRM `rfzfsmpsuempafhkqhra`, avec le mot de passe DB et `sslmode=require`. Utiliser une connexion directe PostgreSQL ou un pooler en mode session, pas le pooler transactionnel.
- `BACKUP_SMTP_PASSWORD` : mot de passe SMTP de la boîte `inocent.koffi@agricapital.ci`.

Le serveur SMTP et le port sont définis à `mail.agricapital.ci:465`. Le destinataire est `naankoffprod@gmail.com`.

## Contenu de l’archive

Le ZIP contient :
- `database.dump` : archive PostgreSQL native, restaurable avec `pg_restore`.
- `database-full.sql.gz` : export SQL complet compressé.
- `schema.sql.gz` et `data.sql.gz` : schéma et données de l’ensemble de la base séparés.
- `public-schema.sql.gz` et `public-data.sql.gz` : export séparé du schéma public pour faciliter une reprise PostgreSQL hors Supabase.
- `public-csv/` et `public-json/` : exports génériques table par table du schéma public.
- `metadata/` : liste des tables, version de pg_dump et instructions.

L’archive est conservée comme artefact GitHub Actions pendant 90 jours et envoyée par e-mail. Si elle dépasse la limite d’une pièce jointe, elle est découpée en parties de 18 Mio ; réunir les pièces dans l’ordre avant décompression.

## Restauration PostgreSQL

Pour une restauration dans une base PostgreSQL/Supabase cible, utiliser une base vide et les outils PostgreSQL de version 17 ou supérieure :

```bash
gunzip -c database-full.sql.gz | psql "$TARGET_DATABASE_URL"
```

Ou utiliser l’archive native :

```bash
pg_restore --no-owner --no-acl --clean --if-exists --dbname="$TARGET_DATABASE_URL" database.dump
```

Les fichiers CSV/JSON sont prévus pour une reprise sélective ou une migration vers d’autres moteurs. Les objets gérés par Supabase (authentification, stockage, extensions et rôles) peuvent nécessiter une procédure d’adaptation sur une autre plateforme ; un dump PostgreSQL n’effectue pas automatiquement cette conversion.

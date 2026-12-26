#!/usr/bin/env bash
set -euo pipefail

: "${SUPABASE_DB_URL:?SUPABASE_DB_URL is required}"

mkdir -p /backup/postgres /backup/public-csv /backup/public-json /backup/metadata

pg_dump "$SUPABASE_DB_URL" --no-owner --no-acl --format=custom --file=/backup/postgres/database.dump
pg_dump "$SUPABASE_DB_URL" --no-owner --no-acl --format=plain | gzip -9 > /backup/postgres/database-full.sql.gz
pg_dump "$SUPABASE_DB_URL" --no-owner --no-acl --schema-only | gzip -9 > /backup/postgres/schema.sql.gz
pg_dump "$SUPABASE_DB_URL" --no-owner --no-acl --data-only | gzip -9 > /backup/postgres/data.sql.gz
pg_dump "$SUPABASE_DB_URL" --no-owner --no-acl --schema=public --schema-only | gzip -9 > /backup/postgres/public-schema.sql.gz
pg_dump "$SUPABASE_DB_URL" --no-owner --no-acl --schema=public --data-only | gzip -9 > /backup/postgres/public-data.sql.gz

psql "$SUPABASE_DB_URL" -X -v ON_ERROR_STOP=1 -Atc "SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY tablename" > /backup/metadata/public_tables.txt

while IFS= read -r table; do
  [ -n "$table" ] || continue
  psql "$SUPABASE_DB_URL" -X -v ON_ERROR_STOP=1 -c "\\copy (SELECT * FROM public.\"$table\") TO STDOUT WITH (FORMAT csv, HEADER true)" > "/backup/public-csv/$table.csv"
  psql "$SUPABASE_DB_URL" -X -v ON_ERROR_STOP=1 -c "\\copy (SELECT COALESCE(json_agg(to_jsonb(t)), '[]'::json) FROM public.\"$table\" AS t) TO STDOUT" > "/backup/public-json/$table.json"
done < /backup/metadata/public_tables.txt

pg_dump --version > /backup/metadata/pg_dump_version.txt

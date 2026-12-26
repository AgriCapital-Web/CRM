-- Expose uniquement les métadonnées relationnelles du schéma public aux utilisateurs authentifiés.
-- Aucune ligne métier, valeur, secret ou donnée de stockage n'est retournée.
CREATE OR REPLACE FUNCTION public.get_database_schema()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  result jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentification requise' USING ERRCODE = '42501';
  END IF;

  WITH public_relations AS (
    SELECT c.oid, n.nspname, c.relname, c.relkind
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public'
      AND c.relkind IN ('r', 'p', 'v', 'm')
      AND NOT c.relispartition
  ),
  table_data AS (
    SELECT
      t.oid, t.nspname, t.relname, t.relkind,
      COALESCE((
        SELECT jsonb_agg(jsonb_build_object(
          'name', a.attname,
          'type', format_type(a.atttypid, a.atttypmod),
          'nullable', NOT a.attnotnull,
          'default_value', pg_get_expr(d.adbin, d.adrelid),
          'primary_key', EXISTS (
            SELECT 1 FROM pg_constraint p
            WHERE p.conrelid = t.oid AND p.contype = 'p' AND a.attnum = ANY(p.conkey)
          ),
          'foreign_key', EXISTS (
            SELECT 1 FROM pg_constraint f
            WHERE f.conrelid = t.oid AND f.contype = 'f' AND a.attnum = ANY(f.conkey)
          )
        ) ORDER BY a.attnum)
        FROM pg_attribute a
        LEFT JOIN pg_attrdef d ON d.adrelid = t.oid AND d.adnum = a.attnum
        WHERE a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped
      ), '[]'::jsonb) AS columns
    FROM public_relations t
  ),
  foreign_keys AS (
    SELECT jsonb_agg(jsonb_build_object(
      'name', con.conname,
      'source_table', src.relname,
      'source_column', sa.attname,
      'target_table', dst.relname,
      'target_column', da.attname,
      'on_update', CASE con.confupdtype WHEN 'c' THEN 'CASCADE' WHEN 'n' THEN 'SET NULL' WHEN 'd' THEN 'SET DEFAULT' WHEN 'r' THEN 'RESTRICT' ELSE 'NO ACTION' END,
      'on_delete', CASE con.confdeltype WHEN 'c' THEN 'CASCADE' WHEN 'n' THEN 'SET NULL' WHEN 'd' THEN 'SET DEFAULT' WHEN 'r' THEN 'RESTRICT' ELSE 'NO ACTION' END
    ) ORDER BY src.relname, con.conname, ord.n) AS items
    FROM pg_constraint con
    JOIN public_relations src ON src.oid = con.conrelid
    JOIN public_relations dst ON dst.oid = con.confrelid
    CROSS JOIN LATERAL unnest(con.conkey) WITH ORDINALITY AS ord(attnum, n)
    JOIN pg_attribute sa ON sa.attrelid = src.oid AND sa.attnum = ord.attnum
    JOIN pg_attribute da ON da.attrelid = dst.oid AND da.attnum = con.confkey[ord.n]
    WHERE con.contype = 'f'
  )
  SELECT jsonb_build_object(
    'tables', COALESCE((SELECT jsonb_agg(jsonb_build_object(
      'schema', nspname,
      'name', relname,
      'kind', relkind,
      'columns', columns
    ) ORDER BY relname) FROM table_data), '[]'::jsonb),
    'relations', COALESCE((SELECT items FROM foreign_keys), '[]'::jsonb),
    'generated_at', now()
  ) INTO result;

  RETURN result;
END;
$$;

REVOKE ALL ON FUNCTION public.get_database_schema() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_database_schema() TO authenticated;

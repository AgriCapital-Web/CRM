-- Standardise les noms affichés dans les conversations client.
-- Le nom d’expéditeur est calculé à partir du profil qui a réellement envoyé chaque message.
WITH resolved_senders AS (
  SELECT
    m.id,
    initcap((string_to_array(trim(p.prenoms), ' '))[array_length(string_to_array(trim(p.prenoms), ' '), 1)])
      || ' ' ||
    upper(left((string_to_array(trim(p.nom), ' '))[array_length(string_to_array(trim(p.nom), ' '), 1)], 1))
      || '.' AS short_name
  FROM public.portail_messages AS m
  JOIN public.profiles AS p ON p.user_id = m.auteur_user_id
  WHERE m.auteur_type = 'staff'
    AND nullif(trim(p.nom), '') IS NOT NULL
    AND nullif(trim(p.prenoms), '') IS NOT NULL
)
UPDATE public.portail_messages AS m
SET auteur_nom = r.short_name
FROM resolved_senders AS r
WHERE m.id = r.id
  AND m.auteur_nom IS DISTINCT FROM r.short_name;

-- Repli pour les anciens messages dont le compte d’expéditeur n’existe plus dans profiles.
WITH unmatched_senders AS (
  SELECT
    m.id,
    regexp_split_to_array(regexp_replace(trim(m.auteur_nom), '\s+', ' ', 'g'), ' ') AS parts
  FROM public.portail_messages AS m
  WHERE m.auteur_type = 'staff'
    AND NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.user_id = m.auteur_user_id)
    AND nullif(trim(m.auteur_nom), '') IS NOT NULL
)
UPDATE public.portail_messages AS m
SET auteur_nom =
  initcap((u.parts)[array_length(u.parts, 1) - 1])
  || ' ' || upper(left((u.parts)[array_length(u.parts, 1)], 1)) || '.'
FROM unmatched_senders AS u
WHERE m.id = u.id
  AND array_length(u.parts, 1) >= 2;

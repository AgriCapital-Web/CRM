-- Permit each authenticated user to resolve only the temporary profile photo linked to their own profile.
-- The object remains private; staff access continues to use the existing staff policy.
DROP POLICY IF EXISTS "Users read own pending profile photo" ON storage.objects;
CREATE POLICY "Users read own pending profile photo"
ON storage.objects
FOR SELECT
TO authenticated
USING (
  bucket_id = 'account-request-photos'
  AND name LIKE 'pending/%'
  AND EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.user_id = (SELECT auth.uid())
      AND p.photo_url = storage.objects.name
  )
);

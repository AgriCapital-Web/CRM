-- Align Storage with the upload-account-request-photo Edge Function's 10 MiB limit.
-- This bucket contains profile/identity images and physical signed-contract scans.
update storage.buckets
set file_size_limit = 10485760
where id = 'account-request-photos';

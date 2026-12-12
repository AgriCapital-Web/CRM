-- Mail Professionnel : 100 Mo par fichier, le cumul de 500 Mo étant contrôlé par l'API.
-- Les fichiers volumineux sont transmis par lien sécurisé afin de ne pas gonfler les messages SMTP.
UPDATE storage.buckets
SET file_size_limit = 104857600
WHERE id = 'mail-attachments';
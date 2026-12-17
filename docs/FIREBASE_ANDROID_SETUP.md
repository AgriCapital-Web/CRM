# Configuration Firebase Android — AgriCapital 360

## Identité de l'application

- Nom de l'application : AgriCapital 360
- Identifiant Android définitif : `ci.agricapital.agricapital360`
- Projet Firebase : `agricapital360`
- Numéro du projet Firebase : `680484153372`
- Environnement Firebase : Production
- Configuration Capacitor : `capacitor.config.ts`

L'identifiant Android est sensible à la casse. Il doit être saisi exactement comme ci-dessus lors de l'enregistrement de l'application Android dans Firebase. Ne pas enregistrer une application Firebase avec un autre identifiant.

## Étape obligatoire dans Firebase Console

Le dépôt ne peut pas télécharger lui-même un fichier depuis une session Firebase Console privée. Depuis les paramètres du projet `AgriCapital360` :

1. Ajouter une application Android.
2. Saisir le nom de package exact : `ci.agricapital.agricapital360`.
3. Laisser le surnom facultatif.
4. Enregistrer l'application et télécharger `google-services.json`.
5. Transmettre ce fichier dans la conversation pour que son intégration au module Android et les contrôles de cohérence soient réalisés.

Ne jamais remplacer ce fichier par un fichier d'un autre projet Firebase ou d'une autre application Android.

## Sécurité et livraison

- Ne pas déposer de clé de compte de service Firebase dans Git.
- Les identifiants serveur FCM devront être configurés comme secrets Supabase, jamais dans le code client.
- La configuration native, la génération APK et les tests de réception doivent être validés avant de déclarer les notifications Android opérationnelles.
- Aucun merge ni déploiement de production n'est autorisé pendant cette préparation.

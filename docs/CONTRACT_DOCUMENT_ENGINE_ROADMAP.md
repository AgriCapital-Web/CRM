# Extension du moteur contractuel et documentaire — 19 décembre 2026

## Socle de données préparé
- [x] Table unifiée `contract_records` pour conventions foncières, acquisitions, accompagnement et contrats de prestataires.
- [x] Séparation des modes de collecte en ligne et scan papier.
- [x] Conservation des métadonnées d’identité, pièces recto/verso, portrait, signature, OCR et fichiers générés.
- [x] File d’approbation séquentielle `contract_approvals`, avec permission requise, département et profil affecté.
- [x] Partage documentaire nominatif, destinataires e-mail, révocation et journal d’accès.
- [x] RLS restrictive : le demandeur ne lit que son propre dossier ; les tables d’approbation et de partage ne sont pas exposées aux rôles clients.

## Parcours à finaliser dans l’application
- [ ] Étendre l’OCR pour extraire nom, prénoms, date/lieu de naissance et numéro de pièce, avec confirmation humaine des champs incertains.
- [ ] Compléter le formulaire public d’identité obligatoire et l’association des justificatifs au profil.
- [ ] Construire le moteur de rendu PDF et les prévisualisations fidèles à chaque modèle officiel fourni par AgriCapital.
- [ ] Brancher les signatures tactiles, horodatages et empreintes des fichiers.
- [ ] Implémenter les circuits de validation réels à partir des permissions, rôles, départements et périmètres géographiques déjà en vigueur.
- [ ] Ajouter l’approbation finale, sceau, signature officielle et QR de vérification via une fonction serveur autorisée.
- [ ] Ajouter le parcours papier multi-pages avec OCR assisté et archivage.
- [ ] Ajouter le partage OTP e-mail, filigrane dynamique, révocation, journalisation et accès hors ligne chiffré.
- [ ] Ajouter le rapprochement des parrains clients avec contrôle des règles d’éligibilité.
- [ ] Ajouter le recruteur autorisé, filtré selon les périmètres et la hiérarchie existants.
- [ ] Tests de sécurité RLS, tests fonctionnels, tests appareils et contrôle de build avant publication.

## Limites de sécurité à respecter
- Les signatures officielles et sceaux ne sont jamais fournis par le navigateur : ils sont apposés côté serveur après validation autorisée.
- Le stockage privé et les URLs signées à durée courte restent la source d’accès aux fichiers.
- Le filigrane et le floutage au changement de visibilité/focus sont des protections dissuasives. Un navigateur ne peut garantir l’interdiction des captures système.
- La révocation d’un accès hors ligne est effective dès la prochaine synchronisation ; un appareil durablement hors ligne ne peut recevoir une révocation instantanément.

## Modèles officiels
Les modèles contractuels définitifs seront intégrés après réception et validation par AgriCapital. Aucun contenu juridique n’est inventé dans cette étape.


## Extension client public et référent — 19 décembre 2026

**Version de référence : 2.3.9**

### Socle de données appliqué
- [x] Fonction serveur publique à droits limités : insertion directe dans `clients` pour recevoir les demandes du formulaire public sans exposer directement la table métier `clients` à `anon`.
- [x] Champs de rapprochement du commercial par téléphone et statut de résolution (correspondance, absence ou ambiguïté).
- [x] Champs de référent client dans `clients`, avec identifiant relationnel et instantanés du nom, téléphone et identifiant.
- [x] RLS sur les demandes reçues : lecture et traitement réservés aux comptes disposant d'une permission client appropriée ; aucune permission d'écriture publique directe.
- [x] Migration appliquée et vérifiée sur le projet Supabase de production ; fichier de migration ajouté au dépôt.

### Intégration applicative encore requise
- [x] Ajouter la routes `/client` et `/client/:numéro-commercial`, en réutilisant le composant `ClientForm` en mode public.
- [ ] Conserver les trois modes internes existants du même composant : création vierge, consultation en lecture seule et modification selon permissions.
- [x] Ajouter au mode public le champ téléphone du commercial ; résolution serveur et stockage de l’UUID lorsqu’une correspondance unique est trouvée. Les numéros absents ou ambigus restent signalés pour contrôle.
- [ ] Les dossiers publics apparaissent directement dans la file clients de `ValidationDossiers`, comme les fiches créées en interne.
- [ ] Ajouter dans le formulaire client le contrôle référent, la recherche assistée du client existant et le contrôle d'éligibilité avant attribution d'un avantage.
- [ ] Ajouter les tests de parcours, de permissions, de rapprochement téléphonique, de doublons et de compatibilité avec les fiches existantes.

**État de livraison :** le schéma de données est appliqué et vérifié. Les parcours React, la fonction serveur de réception, l'intégration de la file dans le CRM et les tests ne sont pas encore livrés. Ne pas publier cette évolution comme terminée avant leur intégration.

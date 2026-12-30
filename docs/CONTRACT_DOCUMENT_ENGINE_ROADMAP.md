## Parcours des contrats liés aux demandes de compte — 30 décembre 2026

- [x] La demande électronique conserve la signature du demandeur et le dossier contractuel correspondant.
- [x] À l'approbation administrative du compte, le serveur génère le PDF depuis le modèle officiel et les informations enregistrées.
- [x] Le visa de Direction ajoute le visuel de signature officiel, le cachet AgriCapital, le certificat et le QR de vérification.
- [x] Le mode papier conserve le PDF signé téléversé et lui ajoute le même certificat de validation, sans le remplacer.
- [x] Le dossier final est lié à l'identifiant Auth du demandeur et accessible depuis Profil.
- [ ] Recette terrain à confirmer sur plusieurs nouveaux comptes, en signature électronique et en téléversement papier, y compris téléchargement mobile et ordinateur.

## État de récupération vérifié — 24 décembre 2026

- [x] Migrations contractuelles enregistrées dans Supabase jusqu'à `20261224101719`.
- [x] Huit PDF officiels v3 dans `contract-templates/official-kit/v3/`, police Kalam présente et copies de compatibilité dans `contracts`.
- [x] Huit clés contractuelles v3 actives dans `contract_templates`.
- [x] Edge Functions `contract-template-seed`, `generate-contract` et `submit-account-request` actives.
- [x] Pages Contrats, Portail client et Profil complètes conservées sur `main` avec le pop-up des fêtes.
- [ ] Recette manuelle : rendu page par page, noms longs, isolation, multi-signataires, signature tactile, scan papier, circuit hiérarchique et PDF final dans le portail client/Mon espace.
- [ ] Vérifier les six postes prestataires, le recruteur et les périmètres en conditions réelles.
- [ ] Tester le cache hors ligne et sa révocation à la reconnexion. Les protections contre les captures système restent dissuasives, pas absolues.

---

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


## État d'exécution actualisé — 19 décembre 2026

### Base de production
- `contract_records`, `contract_approvals`, `document_share_links`, `document_share_recipients` et `document_share_access_events` sont présentes ; nombre de dossiers contractuels : 0 au contrôle.
- Migration `20261219230501_contract_workflow_service_access` appliquée. La fonction `public.contract_workflow_can_access_client` délègue à `private.can_access_client` et son exécution est réservée à `service_role`.
- Le RLS observé n'expose pas les tables d'approbation et de partage aux rôles `anon`/`authenticated`. `contract_records` n'autorise en direct que la lecture et l'insertion de brouillons par leur propriétaire ; les changements de statut doivent passer par le service serveur.

### Code ajouté, non encore livré en production
- `supabase/functions/contract-workflow/index.ts` : service serveur authentifié pour lister les dossiers avec contrôle de permission et de périmètre, créer/modifier un brouillon, soumettre, traiter les validations séquentielles, refuser et révoquer un lien existant.
- Cette fonction est uniquement dans Git à ce stade : elle n'est pas déployée, et aucune interface ne l'appelle encore.
- Les fonctions de partage OTP, création de lien, génération PDF, cachet/signature direction, QR de vérification, visionneuse sécurisée et accès hors ligne chiffré ne sont pas encore implémentés.
- Les ressources officielles présentes couvrent PalmTerroir, acquisitions personnes physiques/morales, convention de mise en valeur et prestation commerciale. Aucun modèle officiel Technicien ou Mobilisateur foncier n'a été trouvé ; ne pas générer ces contrats à partir de clauses inventées.

**Conclusion :** le schéma et une première couche de service sont préparés, mais la phase 3 n'est pas fonctionnelle ni livrée. Ne pas cocher les critères de phase 3 avant l'intégration de l'interface, des modèles, de la génération documentaire, des circuits et des tests réels.


## Vérification et correction du circuit d'approbation — 20 décembre 2026

- La migration `20261220081536_finalize_contract_approval_atomically` est appliquée et versionnée dans Supabase.
- L'Edge Function `contract-workflow` est déployée ; son action de décision utilise la RPC privée atomique, après contrôle serveur de la permission de l'étape et du périmètre.
- Le dernier visa valide maintenant le dossier en `approved` et renseigne `approved_at` / `approved_by`. Les étapes intermédiaires restent `in_review` ; le refus exige un motif.
- Le scénario à deux étapes a été testé dans une transaction annulée : étape 1 `in_review`, étape finale `approved`, métadonnées de validation renseignées. Aucun dossier de test n'a été conservé.
- Les modèles officiels présents dans `docs/` sont recensés : acquisition personne physique, acquisition personne morale, convention de mise en valeur, accompagnement PalmTerroir, prestation commerciale, attestation foncière et procuration.
- Ces fichiers doivent encore être extraits et comparés aux versions juridiques de référence avant de créer les gabarits de rendu. Aucun modèle Technicien ou Mobilisateur foncier n'a été trouvé.
- Restent à livrer : interface de gestion, catalogue et versionnement des modèles, rendu PDF fidèle, signature client, circuit direction/cachet/QR, partage OTP/filigrane/visionneuse et intégration au portail/Drive.
- Aucun dossier contractuel client n'était présent lors du dernier contrôle ; les tests E2E sur dossier réel restent donc ouverts.


## Livraison fonctionnelle partielle — 20 décembre 2026

### Appliqué en production
- contract-workflow gère les brouillons, la soumission atomique et les validations séquentielles ; le dernier visa renseigne le statut approuvé, le document validé et le code de vérification.
- La route /contrats présente les dossiers, les modèles versionnés, le PDF final à joindre, les pièces de signature et les actions de validation.
- Les sept modèles PDF officiels déjà présents dans le dépôt sont importés dans le stockage privé contracts et référencés dans contract_templates (version 1). Le seed idempotent est déployé et peut rétablir le catalogue si nécessaire.
- Les modèles sont stockés dans contract_templates et dans le bucket privé contracts.
- La route /verification-contrat permet de vérifier publiquement un code associé à un document approuvé.
- Les liens de partage nominatif utilisent un jeton non réversible, un OTP à 6 chiffres, une durée d'expiration, une limite de cinq tentatives, une journalisation et la révocation.
- Le code OTP est affiché au créateur pour transmission séparée ; aucune intégration d'envoi e-mail/SMS n'est déclarée.
- Le lecteur de partage applique un filigrane visuel de présentation, pas un filigrane permanent intégré au PDF.

### Limites explicites
- Le rendu PDF automatique et le remplissage des champs des modèles ne sont pas livrés. Le PDF officiel final doit être préparé puis téléversé.
- L'image de signature est conservée comme pièce séparée ; elle n'est pas automatiquement apposée dans le PDF et aucune signature électronique qualifiée n'est revendiquée.
- Le sceau officiel de direction n'est pas apposé automatiquement.
- Les modèles Technicien et Mobilisateur foncier ne sont pas présents dans les sources ; aucun contenu juridique n'a été inventé pour ces catégories.
- Aucun dossier contractuel réel n'était disponible pour un test E2E complet. Le scénario SQL à deux visas a été validé dans une transaction annulée.


## Import des modèles et accès RPC — 20 décembre 2026
- Les sept PDF officiels sont effectivement présents dans le bucket privé contracts et leurs métadonnées sont actives dans contract_templates.
- Le seed utilise un secret aléatoire stocké dans Supabase Vault ; l'appel serveur n'expose pas ce secret au navigateur.
- Les RPC de soumission, de validation finale et de vérification du secret sont exposées dans public uniquement pour service_role ; les rôles anon et authenticated n'ont pas EXECUTE.
- Le scénario deux visas a été rejoué via les wrappers utilisés par Edge Functions et a été annulé après contrôle ; aucun dossier test n'est conservé.


## Inspection technique des sept modèles PDF — 20 décembre 2026
Les sept PDF importés dans le stockage privé ont été inspectés avec PDF-Lib :
- Acquisition personne physique : 3 pages, 0 champ AcroForm.
- Acquisition personne morale : 3 pages, 0 champ AcroForm.
- Convention de mise en valeur : 3 pages, 0 champ AcroForm.
- PalmTerroir : 3 pages, 0 champ AcroForm.
- Prestation commerciale : 2 pages, 0 champ AcroForm.
- Attestation foncière : 1 page, 0 champ AcroForm.
- Procuration : 1 page, 0 champ AcroForm.

Ces documents sont des PDF plats. Un remplissage automatique de champs n'est donc pas possible sans une cartographie de coordonnées et une validation visuelle/juridique de chaque modèle. Le parcours actuel conserve les modèles originaux et exige le téléversement du PDF final rempli/signé ; aucun texte juridique ni placement de champs n'a été inventé.

 
## Sécurisation finale — 21 décembre 2026

- Les migrations `20261221103254` et `20261221103729`, déjà appliquées en production par l'administration, ont été récupérées depuis `supabase_migrations.schema_migrations` et ajoutées au dépôt afin de restaurer leur traçabilité Git.
- La migration `20261221124219_finalize_contract_approval_with_document_hash` ajoute une validation atomique avec empreinte SHA-256 : la dernière approbation et l'enregistrement de l'empreinte, de l'horodatage et de l'approbateur sont effectués dans la même transaction.
- La fonction `contract-workflow` calcule l'empreinte du PDF privé avant la décision d'approbation finale. La page de vérification publique restitue cette empreinte et l'horodatage de finalisation.
- La vérification OTP appelle désormais `consume_contract_share_otp`, qui valide le destinataire, l'expiration, la révocation et la limite de tentatives dans une opération SQL atomique. Le lien signé n'est émis qu'après cette consommation.
- **Toujours non livré :** rendu/remplissage automatique des PDF plats, apposition d'une signature manuscrite et du cachet sur le PDF, envoi automatique de l'OTP par e-mail/SMS et filigrane permanent. Les PDF officiels n'ont pas de champs AcroForm ; les coordonnées de signature/cachet doivent être cartographiées et validées visuellement par modèle avant tout placement. Le hash SHA-256 prouve l'intégrité du fichier, mais ne constitue pas une signature électronique qualifiée.

 
## Certificat de validation PDF — 21 décembre 2026

- À la dernière étape d'approbation, le serveur conserve les pages originales du PDF contractuel et ajoute une annexe de validation interne.
- Cette annexe comprend la référence du contrat, la nature du document, la date du visa final, le code de vérification, un QR code, l'empreinte SHA-256 du PDF source, la signature image de la Direction et le cachet AgriCapital.
- Les images de signature et de cachet sont conservées dans le bucket privé `contracts/system/approval/` et chargées par le seed interne autorisé.
- Le PDF final est enregistré séparément ; son empreinte SHA-256, son chemin, le code de vérification, l'horodatage et l'identité du valideur sont enregistrés dans la même transaction que l'approbation finale.
- Le QR renvoie vers `/verification-contrat`, qui expose le statut, la référence et l'empreinte du fichier publié.
- Cette annexe matérialise un visa interne et une preuve d'intégrité. Elle ne remplace pas les signatures des parties sur le contrat original et ne constitue pas une signature électronique qualifiée.
- **Toujours à faire :** saisie structurée des champs juridiques et rendu automatique des modèles. Les sept PDF officiels sont des PDF plats sans champs AcroForm ; le PDF rempli et signé par les parties reste joint manuellement avant soumission. L'OTP est protégé et journalisé, mais son envoi automatique par e-mail/SMS n'est pas encore configuré.


## Correctif du partage OTP et règle de version — lot 2.4.0, 21 décembre 2026

La mention historique « Version de référence : 2.3.9 » plus haut décrit l'état initial de l'extension et ne constitue pas un verrou permanent. La règle de version active reste celle d'`AGENTS.md`. Le lot fonctionnel 2.4.0 applique le report correct 2.3.9 → 2.4.0.

Le parcours de partage a été modifié dans le lot 2.4.0 :
- le code OTP est envoyé à l'adresse e-mail du destinataire autorisé par Senndo, avec repli Resend si Senndo n'est pas configuré ;
- le lien privé reste affiché au créateur dans le CRM, tandis que le code n'est plus renvoyé par l'API ni exposé dans l'interface ;
- l'échec du fournisseur entraîne la suppression du partage et du destinataire afin de ne pas conserver un accès impossible à ouvrir ;
- le contrôle OTP SQL atomique, l'expiration, la révocation, la limite de tentatives et la journalisation existants sont conservés.

**Validation encore requise :** CI, déploiement de l'Edge Function `contract-workflow`, confirmation réelle de réception e-mail via Senndo/Resend et test d'ouverture avec un destinataire autorisé. Aucun envoi réel n'a été effectué pendant la préparation.

**Limite PDF inchangée :** les sept modèles officiels sont des PDF plats. L'annexe de renseignements et la signature-image enregistrées ne remplacent pas le remplissage du corps de chaque modèle. Aucun placement de champs, signature de partie ou sceau dans le corps du contrat ne sera déclaré terminé sans cartographie de coordonnées, contrôle visuel page par page et validation juridique du modèle.


## Validation CI du moteur contractuel — 21 décembre 2026

Le code applicatif 2.4.0 a passé TypeScript, build et lint ; 55 tests répartis sur 14 fichiers sont verts et npm audit compte zéro vulnérabilité. Le code d'envoi OTP est donc intégré au dépôt, mais l'Edge Function contract-workflow doit encore être publiée pour activer le nouveau comportement en production.

La réception e-mail réelle reste à vérifier avec un destinataire autorisé. Le remplissage positionnel des PDF plats reste non réalisé : les sept modèles doivent encore être cartographiés et validés visuellement et juridiquement. La version 2.4.0 ne transforme pas l'image de signature en signature électronique qualifiée.


## État de publication OTP après CI — 21 décembre 2026

Le code OTP e-mail de la version 2.4.0 est intégré et la CI est verte (55 tests, build, TypeScript, lint ; npm audit zéro vulnérabilité). Les migrations RH sont appliquées et les contrôles RLS transactionnels sont passés.

La fonction contract-workflow actuellement publiée reste la version 28. Le nouveau code de la version 2.4.0 n'a pas été déployé séparément, car l'ancienne interface Vercel attend encore l'ancien format de réponse OTP. Il faut publier ensemble le frontend et la nouvelle Edge Function lorsque le quota Vercel est rétabli. Aucun déploiement backend isolé n'a été effectué.

Le remplissage positionnel des PDF plats et la validation réelle de la réception e-mail restent ouverts.

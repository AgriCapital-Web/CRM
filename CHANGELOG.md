## 4.1.2 — 1er janvier 2027

- Retour aux tableaux classiques du CRM sur mobile : en-têtes et colonnes conservés, suppression des cartes avec libellés répétés verticalement.
- Conservation de la pagination responsive sans transformation du tableau.
- Correction des actions du bloc Cycles de paie : « Paramétrer un salaire » et « Préparer une paie » restent côte à côte, y compris sur mobile.
- Synchronisation de la version applicative, du paquet npm, du manifeste et du cache PWA.
- Aucune migration Supabase nécessaire.

## 4.1.1 — 1er janvier 2027

- Harmonisation de l’affichage des tableaux sur mobile en cartes compactes, avec pagination responsive.
- Répartition adaptative des cartes et groupes de boutons selon la largeur disponible.
- Ajustements des actions et des indicateurs de Finance et Comptabilité, avec montants compacts et suppression des doublons.
- Navigation Mail simplifiée sur mobile avec affichage des icônes.
- Synchronisation de la version applicative, du paquet npm, du manifeste et du cache PWA.

## 4.1.0 — 31 décembre 2026

- Extension des commandes du PDG dans Finance et Comptabilité : annulation contrôlée des demandes de dépenses et des mouvements budgétaires en attente.
- Gestion des budgets stratégiques : modification et suppression des actions, suppression des lignes budgétaires uniquement lorsqu'elles ne sont pas liées à des écritures.
- Annulation des commissions non payées sans effacer leur trace ; les commissions réglées ou partiellement réglées restent protégées.
- Annulation des décaissements et des lots non exécutés avec journal d'audit ; les paiements en cours ou déjà exécutés ne peuvent pas être effacés.
- Synchronisation de la version applicative, du paquet, du manifeste et du cache PWA.

## 4.0.5 — 31 décembre 2026

- Correction de la course entre la connexion Supabase et la redirection : l'utilisateur, le profil actif et les rôles validés sont publiés dans l'état global avant de quitter l'écran de connexion.
- Synchronisation de l'identifiant de session hydraté entre le listener Supabase et la fonction de connexion afin d'éviter une redirection prématurée vers /login.
- Délais de sécurité sur les vérifications serveur d'approbation et de type de compte ; aucun accès accordé sans validation serveur.

## 4.0.4 — 30 décembre 2026

- Correction des champs téléphoniques : l'indicatif pays et le drapeau restent sur une seule ligne, sans coupure des chiffres.
- Largeur du sélecteur d'indicatif adaptée pour afficher correctement le code international sur mobile et ordinateur.
- Les boutons de sélection de pays ne subissent plus la transformation des libellés mobiles des boutons d'action.

## 4.0.3 — 30 décembre 2026

- Règle commune sur mobile pour tous les boutons CRM : une action seule occupe la ligne, plusieurs actions se partagent la largeur et passent à la ligne uniquement si nécessaire.
- Libellés mobiles raccourcis automatiquement, tout en conservant les libellés complets sur ordinateur et les libellés accessibles.
- Conservation des icônes explicites et génération cohérente des icônes d'action.

## 4.0.3 — 30 décembre 2026

- Uniformisation globale des boutons sur mobile : chaque bouton utilise un libellé court dédié, sans changer son libellé complet sur ordinateur.
- Les groupes d'un, deux ou trois boutons partagent automatiquement toute la largeur disponible ; les boutons passent à la ligne uniquement lorsque la largeur minimale ou les libellés l'exigent.
- Application commune aux formulaires, fenêtres et rangées d'actions du CRM.

## 4.0.2 — 30 décembre 2026

- Harmonisation des boutons d'action sur mobile : les groupes se répartissent automatiquement sur toute la largeur, avec retour à la ligne lorsque les libellés l'exigent.
- Le bouton « Modifier le mot de passe » occupe toute la largeur disponible sur mobile.
- Accès rapide « Mon contrat » placé à côté de la photo de profil ; consultation et téléchargement conservés dans l'espace personnel.
- Version applicative, paquet, manifeste et cache PWA alignés sur 4.0.2 / v402 / agricapital-crm-v164.

## 4.0.1 — 30 décembre 2026

- À l'approbation d'une demande de compte, le contrat électronique est généré depuis le modèle officiel avec les données d'identité, les coordonnées, le poste et la signature du demandeur.
- Le visa final de la Direction ajoute la signature officielle et le cachet AgriCapital, un certificat d'approbation et un code QR de vérification.
- Le parcours papier conserve le PDF signé téléversé et lui associe le même visa final, sans le remplacer par un document vierge.
- Le contrat final est relié au compte Auth approuvé et accessible dans Profil via « Mon contrat », avec consultation et téléchargement.
- Les demandes déjà approuvées peuvent reprendre la finalisation contractuelle sans réapprouver ni recréer le compte.
- Les modèles prestataires affichent aussi le poste, le rôle et la zone d'intervention dans l'annexe structurée.
- Version applicative, paquet, manifeste et cache PWA alignés sur 4.0.1 / v401 / agricapital-crm-v163.

## 3.9.9 — Paiements, contrats et attribution foncière différée

## 4.0.0 — 30 décembre 2026

- Détection des nouveaux e-mails par le serveur en arrière-plan, même lorsque les utilisateurs ne sont pas connectés au CRM.
- Notifications push distribuées chaque minute ; lecture synchronisée lors de la consultation directe du message ou de sa cible.
- Repères colorés recentrés dans les cases de la vue mensuelle sans augmentation artificielle de la hauteur des semaines.
- Nouveau parcours d'encaissement CRM FeexPay, avec vérification serveur, webhook sécurisé et activation par secrets Supabase.
- Kkiapay désactivé pour les nouveaux encaissements, tout en conservant ses données et fonctions historiques.


- Les mensualités PalmInvest sont calculées sur les hectares dont le paiement initial est effectivement réglé, sans dépendre de l'activation d'une plantation ou de l'attribution d'une parcelle.
- Une souscription et ses paiements peuvent être enregistrés avant l'affectation technique du foncier ; plusieurs lots de parcelles et propriétaires peuvent être rattachés ensuite.
- Les modifications de superficie synchronisent la fiche client, l'acquisition, les tarifs unitaires et l'instantané contractuel sans exiger que tout le foncier soit déjà affecté.
- Le formulaire client recalcule les prix à partir des tarifs historiques par hectare ; les actions sont plus courtes et restent alignées horizontalement sur mobile.
- La génération du contrat officiel fonctionne avec la signature physique et ne bloque plus PalmTerroir personne morale lorsque le modèle officiel est disponible.
- Version, manifeste et cache PWA alignés sur 3.9.9.

## 3.9.8 — Verrouillage des comptes en attente d’approbation

- Les comptes Auth issus d’une demande restent bannis pendant toute la phase d’approbation, même si leur e-mail est confirmé.
- La connexion Auth n’est rétablie qu’après approbation explicite, activation du profil et vérification de l’état final.
- Les demandes en attente déjà liées à une identité Auth sont verrouillées par migration.
- La connexion et la restauration de session vérifient côté serveur que la demande liée est approuvée ; en cas d’erreur de vérification, l’accès est refusé.

## 3.9.7 — Rattachement des comptes issus de la signature électronique

- Corrige l'approbation des demandes dont le compte Auth a été créé avant la validation administrative.
- Le compte Auth vérifié est rattaché à la demande encore en attente avant la synchronisation du profil.
- Le rattachement ne vaut pas approbation : rôle, zone et activation restent soumis à l'action explicite de l'administrateur.
- Refuse le rattachement si la demande n'est plus en attente ou si le compte lui est déjà associé différemment.
- Version, manifeste et cache PWA alignés sur 3.9.7.

## 3.9.6 — Confirmation d'identité et approbation des comptes

- La confirmation d'identité est placée après les champs nom et prénom ; elle reste cochée pendant la saisie des coordonnées et des informations non liées à l'identité.
- Le provisionnement Auth lié à une demande en attente fonctionne avec un marqueur vérifié en base, sans désactiver la protection des créations de comptes.
- Les profils issus d'une demande restent inactifs jusqu'à la fin de l'approbation.
- Les erreurs d'approbation affichent le motif serveur et l'étape exacte au lieu d'un message générique.
- Les groupes d'actions personnalisés et les pieds de dialogue partagent toute la largeur disponible.
- Version, manifeste, cache PWA et fichiers de paquet alignés sur 3.9.6.

## 3.9.5 — Actions pleine largeur et mise à jour silencieuse

- Les boutons des formulaires et fenêtres de dialogue se partagent équitablement la largeur disponible.
- Les groupes d'actions ne laissent plus d'espaces latéraux inutiles.
- Recherche automatique des mises à jour à l'ouverture et au retour au premier plan.
- Téléchargement silencieux, activation automatique après installation complète et rechargement unique.
- Suppression de la fenêtre de mise à jour manuelle.
- Préchargement des variantes locales du moteur OCR pour une meilleure disponibilité hors ligne.

## 3.9.4 — Demande de compte, OCR et contrats hors ligne

- Géographie affichée dès l'ouverture du formulaire, indépendamment du poste sélectionné.
- Liste publique limitée aux trois rôles prestataires : commercial, technicien et mobilisateur foncier.
- Suppression des notifications de réussite techniques après sélection de la photo et des faces de pièce.
- Lecture OCR locale stabilisée avec le chemin explicite du moteur Tesseract.
- Préchargement des trois modèles de contrat et des ressources OCR dans le cache PWA pour consultation et lecture hors ligne.

## 3.9.3 — Correction des actions de formulaires sur mobile

- Correction de la règle CSS mobile qui forçait tous les grilles de formulaires sur une seule colonne, y compris les groupes de boutons Annuler / Envoyer.
- Ajout d'un groupe d'actions partagé : boutons sur une même ligne lorsqu'ils tiennent, retour à la ligne uniquement si nécessaire.
- Formulaire de demande de compte corrigé explicitement ; les boutons ne sont plus étirés sur toute la largeur.
- Version applicative, manifeste, cache PWA et fichiers de paquet alignés sur 3.9.3.

## 3.9.2 — Harmonisation responsive des boutons et formulaires

- Les pieds de fenêtres de dialogue et de confirmation présentent désormais les actions sur une même ligne lorsque la largeur disponible le permet ; elles passent à la ligne uniquement si nécessaire.
- Les boutons d’action des dialogues gardent une largeur adaptée à leur libellé et ne sont plus forcés en pleine largeur sur mobile.
- Les boutons financiers « Décaissement », « Mouvement » et « Dépense à payer » utilisent des libellés plus courts, tout en conservant leur sens dans leur contexte.
- Les boutons de mouvement et de décaissement reçoivent une icône cohérente lorsqu'aucune icône n'est fournie.
- Version applicative et manifeste alignés sur 3.9.2 ; cache PWA renouvelé en v152.

## 3.9.1 — Section du classement dimensionnée selon son contenu

- La section « Classement du mois » occupe désormais toute la largeur disponible de la grille Opérations, au lieu de rester enfermée dans une seule colonne.
- Les cartes des distinctions et des zones conservent leur largeur de contenu ; elles se répartissent sur plusieurs rangées sans couper les intitulés ni les indicateurs.
- La zone « Zones en tête » dispose d'un espace dédié plus large sur écran XL et passe sous les distinctions sur les écrans plus étroits.
- Version applicative et manifeste alignés sur 3.9.1 ; cache PWA renouvelé en v151.

## 3.9.0 — Demande de compte en fenêtre superposée

- « Demander un compte » ouvre désormais le formulaire dans une fenêtre modale au-dessus de la page de connexion existante, sans remplacer l'écran ni créer une page pleine largeur.
- Fenêtre compacte, largeur plafonnée, hauteur limitée avec défilement interne ; formulaire conservé et adapté aux écrans mobiles.
- L'URL /account-request ouvre également la connexion avec le formulaire superposé. Annulation et confirmation ramènent à l'écran de connexion.
- Version applicative, manifeste et cache PWA alignés sur 3.9.0 / v150.

## 3.8.9 — Cartes du classement sans texte tronqué

- Les cartes des distinctions et des zones calculent désormais leur largeur à partir du contenu disponible, au lieu d'imposer des colonnes trop étroites.
- Suppression des troncatures de noms et maintien sur une seule ligne des intitulés et indicateurs ; la grille s'adapte automatiquement à l'espace réellement disponible.
- Version applicative, manifeste et cache PWA alignés sur 3.8.9 / v149.

## 3.8.8 — Restauration de la disposition Opérations / Classement

- Retour à la grille responsive précédente : « Opérations & suivi technique » et « Classement du mois » se partagent la largeur disponible sur ordinateur, sans colonne vide ni bloc forcé en pleine ligne.
- Restauration de la disposition intérieure précédente du classement (distinctions et zones en deux colonnes adaptées à la largeur du bloc).
- Sur mobile, les deux sections restent empilées. Version applicative, manifeste et cache PWA alignés sur 3.8.8 / v148.

## 3.8.7 — Répartition correcte de l’espace Opérations

- La zone « Opérations » utilise désormais deux colonnes sur ordinateur lorsque le parcours de plantation est affiché : le suivi technique conserve sa largeur à gauche et le « Classement du mois » occupe toute la surface restante à droite, comme sur la zone indiquée dans la capture.
- Suppression de la troisième colonne vide créée par la grille automatique. Le classement n’est plus forcé à passer sur une ligne séparée ; sur mobile et tablette, les blocs restent empilés.
- Version applicative et cache PWA renouvelés : 3.8.7 / Service Worker v147.

## 3.8.6 — Classement mensuel en pleine largeur

- Le bloc « Classement du mois » s'étend désormais sur toute la largeur disponible du tableau de bord sur ordinateur, au lieu de rester coincé dans une colonne de la grille Opérations.
- Les quatre distinctions (commercial, technicien, équipe commerciale et équipe technique) sont alignées sur une même rangée sur grand écran ; les zones en tête occupent une colonne dédiée. Sur mobile et tablette, la disposition reste responsive.
- Version applicative et cache PWA renouvelés : 3.8.6 / Service Worker v146.

## 3.8.5 — Correction de l’en-tête Finance & Comptabilité

- Suppression du positionnement sticky du bloc titre et synthèse de Finance : le titre reste dans le flux normal sous l’en-tête global et ne recouvre plus le contenu.
- Conservation de la barre des onglets sticky, alignée sous l’en-tête global sur mobile et ordinateur.
- Version applicative et cache PWA renouvelés : 3.8.5 / Service Worker v145.

## 3.8.4 — Tarification 2027 programmée et historique immuable

- Préparation des tarifs PalmInvest, TerraPalm et PalmTerroir pour activation automatique au 1er janvier 2027 à 00 h 00 UTC.
- Conservation des versions tarifaires et des promotions, y compris après modification ou suppression.
- Liaison de chaque nouveau dossier client à la version tarifaire valable à sa date de création ; les contrats existants conservent leurs instantanés.
- Aucun changement des règles de rémunération ; PalmTerroir Essentielle reste sans commission de recouvrement.
- Version applicative et cache PWA renouvelés : 3.8.4 / Service Worker v144.

## 3.8.3 — Lanceur festif compact sur mobile

- Sur mobile, le lanceur flottant de célébration affiche uniquement l’icône cadeau déjà présente ; le texte et les icônes secondaires sont masqués.
- Bouton circulaire compact de 44 px ; déplacement tactile et ouverture conservés.
- Affichage desktop inchangé.
- Version applicative et cache PWA renouvelés : 3.8.3 / Service Worker v143.

## 3.8.2 — Messages Mail indépendants et citations nettoyées

- Chaque réponse reste un bloc autonome, même lorsque le même expéditeur intervient plusieurs fois dans le fil (A, B, A, C, A).
- Le dernier message du fil reste sans fond coloré, quel que soit son expéditeur ; les messages précédents reprennent leur couleur stable, y compris les messages AgriCapital.
- Les préfixes de citation répétés (`>`, `>>`, `>>>>>`) sont retirés du contenu affiché sans supprimer le texte cité.
- Les lignes d’attribution séparent les messages cités afin d’éviter toute fusion de réponses successives.
- Version applicative et cache PWA renouvelés : 3.8.2 / Service Worker v142.

## 3.8.1 — Fiabilisation des conversations Mail

- Correction des erreurs TypeScript qui bloquaient la compilation et empêchaient la mise en production de la refonte Mail.
- Chaque message cité conserve ses informations d’expéditeur et sa date ; le rendu reste en blocs séparés, sans chevauchement.
- Couleurs des expéditeurs calculées de façon déterministe depuis leur adresse e-mail : même couleur sur tous les appareils et navigateurs, sans dépendance au stockage local.
- La boîte AgriCapital conserve son fond vert, y compris dans les messages historiques identifiés par son adresse.
- Actualisation de la date d’affichage lorsque le message change.
- Version du paquet, manifeste, Service Worker, cache PWA et documentation alignés sur 3.8.1.

## 3.8.0 — Conversations Mail autonomes et versionnement PWA

- Chaque message d’un fil Mail est présenté dans un bloc indépendant, sans chevauchement, avec son expéditeur et sa date.
- Les messages cités sont séparés et réordonnés pour restituer la conversation de la plus ancienne à la plus récente.
- Une couleur stable est associée à chaque adresse expéditrice ; les réponses d’une même personne conservent leur couleur.
- Les messages de la boîte connectée, y compris les anciens messages cités, utilisent toujours le fond vert AgriCapital.
- Mise en page des conversations adaptée aux écrans mobiles et ordinateurs.
- Version du paquet, manifeste PWA, cache Service Worker et ressources versionnées alignés sur 3.8.0.

## 3.7.0 — Demande de compte fiable et maintenance générale

- Le formulaire de demande affiche désormais le motif réel de refus de validation au lieu d’un message générique.
- Contrôle préalable du périmètre géographique et du collaborateur recruteur avant tout téléversement ; indication précise des champs manquants.
- Suppression des téléversements temporaires si une étape préalable à l’enregistrement échoue.
- Le serveur renvoie des erreurs structurées et un message explicite en cas de doublon ou de rejet des données.
- Harmonisation des actions de messagerie (dossier Envoyés) et du téléchargement des contrats validés.
- Catalogue des postes indépendants piloté par le référentiel des rôles.
- Nettoyage quotidien des anciens fichiers temporaires orphelins et des limites de débit expirées, sans supprimer les pièces jointes rattachées aux dossiers.
- Harmonisation des en-têtes de page : titres à gauche, actions à droite, bandeaux sticky sous l’en-tête global et grilles responsives adaptatives.
- Cache PWA renouvelé ; version applicative alignée sur 3.7.0.

## 3.6.3 — Demande de compte et composants responsive

- Suppression des textes techniques inutiles sur le formulaire public.
- Confirmation de dépôt dans une fenêtre compacte, sans redirection immédiate.
- Analyse des deux faces de la pièce d’identité ; recto et verso alignés sur une seule rangée.
- Photo de profil présentée dans une zone cliquable à silhouette ; choix caméra ou galerie via le sélecteur natif.
- Choix entre signature électronique et dépôt du contrat signé physiquement (PDF ou image).
- Couverture géographique masquée tant que le poste n’est pas sélectionné ou si aucune zone n’est requise.
- Libellés de boutons restaurés par défaut sur mobile ; icônes seules uniquement lorsque le bouton est explicitement icon-only.
- Champs d’upload harmonisés, indicatif téléphonique élargi, boutons de formulaire alignés.
- Barre des indicateurs du tableau de bord calée sous l’en-tête fixe.
- Version 3.6.3 et cache PWA renouvelé.

## 3.6.2 — Mot de passe choisi à la demande de compte

- Ajout des champs mot de passe et confirmation dans le formulaire public de demande.
- Chiffrement AES-GCM du mot de passe en attente, séparé du dossier de demande et accessible uniquement au service role.
- Création du compte Supabase Auth uniquement après approbation autorisée, avec le mot de passe choisi par le demandeur.
- Suppression du secret chiffré après activation ou rejet ; aucun mot de passe en clair n'est stocké.
- Cache PWA renouvelé ; version applicative alignée sur 3.6.2.

## 3.6.2 — Mot de passe choisi à la demande de compte

- Ajout des champs mot de passe et confirmation dans le formulaire public de demande.
- Chiffrement AES-GCM du mot de passe en attente, séparé du dossier de demande et accessible uniquement au service role.
- Création du compte Supabase Auth uniquement après approbation autorisée, avec le mot de passe choisi par le demandeur.
- Suppression du secret chiffré après activation ou rejet ; aucun mot de passe en clair n'est stocké.
- Cache PWA renouvelé ; version applicative alignée sur 3.6.2.

## 3.6.1 — Formulaires clients, contacts et ergonomie mobile

- Formulaire Nouveau Client : en-tête et étapes regroupés dans un bandeau sticky unique ; disparition du chevauchement avec les champs.
- Barre d’actions du formulaire accessible en bas, sans sortir du formulaire.
- Coordonnées normalisées en deux champs explicites : téléphone principal et WhatsApp.
- Suppression des cases à cocher WhatsApp dans les formulaires client, lead, prospect, propriétaire foncier et profil utilisateur.
- Champs d’ajout de photo/document compacts et uniformes ; ouverture du sélecteur natif compatible caméra et galerie ; aperçu arrondi sans texte ni commandes dans le champ.
- Migration de conservation des numéros WhatsApp existants et ajout des champs de normalisation pays/numéro sur leads et prospects.
- Correction du format du changelog pour le test de synchronisation des versions.
- Version applicative, manifeste et cache PWA alignés sur 3.6.1.

# 3.6.0 — Harmonisation globale de l’interface

- Boutons CRM : icônes contextuelles sur mobile ; icônes et libellés concis sur ordinateur, avec libellés accessibles.
- Titres CRM sur une seule ligne avec troncature propre ; libellé « Demandes de compte ».
- Référentiel géographique : titre et action Actualiser alignés sur une seule ligne ; commande compacte.
- Tarifs PalmInvest, TerraPalm et PalmTerroir : affichage cohérent du prix de référence barré uniquement lorsqu’une réduction réelle est appliquée.
- Version applicative, paquet, manifeste et cache PWA alignés sur 3.6.0.

# 3.5.9 — Notifications push compactes et formulaire client mobile

- Notifications natives courtes : « Nouveau mail », « Nouveau message client » ou « Nouveau message interne », puis compteur et expéditeur lorsque disponibles. Suppression des préfixes et détails techniques.
- Formulaire client : étapes en icônes uniquement sur mobile, titres conservés sur ordinateur.
- Désactivation du sticky générique sur l’en-tête du formulaire client pour éviter qu’il recouvre les étapes et les champs.
- Cache PWA renouvelé ; version 3.5.9.

# 3.5.7 — Parcours client et choix des photos

- Étapes du formulaire reconstruites en navigation responsive indépendante : titres et icônes ne se chevauchent plus avec le formulaire.
- Formulaire public et interne resserrés en hauteur ; en-tête moins haut et espace avant les champs réduit.
- Champs photo : choix explicite entre caméra arrière et galerie/fichiers ; aperçu conservé et aucune consigne visible dans le champ.
- Signatures manuscrites conservées en bleu dans le composant commun ; messages du bandeau et format des références bibliques préservés.
- Version 3.5.7 ; manifeste 20261227-v357 ; cache Service Worker agricapital-crm-v131.

# 3.5.6 — Références bibliques, bandeau doré et finitions du formulaire client

- Les versets bibliques se terminent par une référence au format « • Matthieu 18 : 2 » ou « • Matthieu 18 : 2 - 6 ».
- Le bandeau conserve les messages originaux attribués à AgriCapital ou à Inocent KOFFI, sans afficher de catégorie ou de type ; fond orange doré subtil.
- Les champs photo restent sans libellé visible, avec aperçu et commandes iconographiques ; caméra et galerie/fichiers restent proposés par le sélecteur natif.
- Formulaire client : hiérarchie et espacements verticaux resserrés ; étapes visibles et séparées du contenu.
- Version 3.5.6 ; manifeste 20261227-v356 ; cache Service Worker agricapital-crm-v130.
- Migration idempotente ajoutant une série de messages originaux de motivation, vision et responsabilité agricole.

# 3.5.5 — Signatures bleues, bandeau éditorial et formulaire client responsive

- Signatures manuscrites uniformisées en bleu, y compris les signatures déjà enregistrées.
- Bandeau éditorial doré sans étiquette de catégorie, avec références bibliques en fin de texte et messages originaux AgriCapital.
- Étapes du formulaire client visibles sur mobile et ordinateur ; espaces verticaux réduits.
- Champs photo : choix natif entre caméra et galerie, avec aperçu.

## 3.5.5 — 27 décembre 2026 · Refonte compacte et inspiration visible

- Cartes : densité, espacements, titres et contenus harmonisés dans toutes les pages du CRM et les sous-pages Paramètres ; adaptation mobile et ordinateur sans modifier les données ni les actions.
- En-tête : intégration effective de L’Instant Inspiration sur mobile et ordinateur ; zone d’en-tête agrandie et décalage du contenu ajusté pour rendre le ticker visible sur téléphone.
- Version 3.5.5, manifeste 20261227-v354 et cache Service Worker agricapital-crm-v128.

## 3.5.3 — 27 décembre 2026 · Réconciliation Mail, citations et logo

- Mail : recherche étendue aux destinataires ; catégorie « Tous » sélectionnée par défaut afin de ne plus masquer les messages classés.
- Dossiers : inventaire IMAP par UID, lecture par lots et action de réconciliation qui restaure par copie les messages identifiés dans Archives/Tous les messages vers Boîte ou Envoyés, sans supprimer les originaux.
- Historique : récupération des envois CRM conservés en base mais absents du dossier IMAP Envoyés.
- Citations : conservation sécurisée des marqueurs Gmail/Outlook et rendu des anciens messages en blocs séparés, sans exception DOM.
- Signature : logo officiel `logo-agricapital.png` ; normalisation de l’ancien chemin pour les messages antérieurs.
- Version 3.5.3, manifeste 20261227-v353 et cache Service Worker agricapital-crm-v127. Aucune migration Supabase. Aucun déploiement.

## 3.5.2 — 27 décembre 2026 · Historique Mail et signatures sans doublon

- Mail : citations et anciens échanges présentés dans des blocs distincts, avec attribution et séparateurs visuels ; les marqueurs `>` sont nettoyés uniquement à l’affichage.
- Rendu adaptatif des e-mails HTML et texte, sans débordement horizontal sur mobile ; les contenus originaux restent inchangés.
- Réponses : signature automatique au premier envoi du fil identifié, puis omission des signatures répétées lorsque l’historique Envoyés confirme un message antérieur au même correspondant et au même objet.
- Nouveaux messages indépendants et transferts : signature conservée.
- Version 3.5.2 synchronisée ; cache PWA `agricapital-crm-v126`. Aucune migration Supabase ni déploiement de production.

# Changelog

## 3.5.1 — 2026-12-26
- Réunions : lien public unique et court `/r/{identifiant}` partagé par tous les participants, visible dans le formulaire, l’agenda et la salle ; copie et partage depuis les écrans concernés.
- Les adresses e-mail multiples servent à identifier les contacts auxquels transmettre le même lien ; suppression des nouveaux liens individuels. Les anciennes invitations individuelles sont révoquées lors de la mise à jour d’une réunion.
- Accès invité sécurisé par identifiant de salle aléatoire et fonction Supabase publique limitée aux réunions non terminées/annulées.

## 3.5.0 — 2026-12-26
- Performance par zone : restauration du défilement horizontal indépendant pour chaque graphique ; code de chaque région affiché sous sa barre ; suppression de la légende régionale séparée.
- Classement du mois : sur ordinateur, quatre classements empilés à gauche et quatre zones en tête empilées à droite ; disposition mobile conservée.
- Aucun changement des calculs, des données métier ou du schéma Supabase.

## 3.4.9 — 2026-12-26
- Retard d’acquisition plus visible ; les clients suspendus sont exclus du calcul automatique du retard.
- En-têtes et premières actions des pages maintenus visibles au défilement ; indicateurs compacts et alignés.
- Salle de réunion avec aperçu intégré des documents partagés, confirmation centrée et retour corrigé après fermeture.
- Refonte compacte des synthèses financières, des équipes, des plantations, des leads/prospects et du catalogue des offres.


## 3.4.8 — 2026-12-26
- Rééquilibrage de L’Instant Inspiration : 50 % de messages originaux AgriCapital et 50 % de références documentées.
- Ajout du type « Repère de lecture » pour distinguer les synthèses sourcées des citations littérales.
- Déclaration directe de `canvg` pour garantir la résolution du moteur SVG de jsPDF même lorsque les dépendances optionnelles sont omises ; correction des entrées npm invalides `raf@3.4.4` et `@types/raf@3.4.4` vers leurs versions publiées 3.4.1 et 3.4.3.
- Correction du verrou npm : `@eslint-community/eslint-utils` 4.9.1 avec `eslint-visitor-keys` 3.4.3, et Tailwind imbriqué corrigé de la fausse version 3.4.49 vers la version publiée 3.4.19. Ajout d'un override ciblé pour `lovable-tagger` afin d'utiliser Tailwind 3.4.19, seule version publiée compatible avec sa branche 3.x ; Tailwind 4 du CRM et ESLint visitor-keys 4/5 restent inchangés.

## 3.4.7 — 2026-12-26
- Réparation du verrouillage npm : correction des métadonnées et intégrités des paquets `consola` et `@csstools/css-calc` qui empêchaient l’installation CI.

## 3.4.6 — 2026-12-26
- Administration complète de L’Instant Inspiration dans Paramètres : recherche, filtres, ajout, modification, vérification, activation, désactivation, suppression et programmation.
- Bibliothèque Supabase enrichie de 200 contenus répartis sur huit catégories ; journal des affichages et sélection équilibrée par catégorie.
- Sécurisation des écritures par la permission `parametres.manage_system` et mise à jour des caches PWA.

## 3.4.5 — 2026-12-26
- Ajout de « L’Instant Inspiration » dans l’en-tête, avec défilement continu, rotation toutes les cinq minutes et bibliothèque Supabase.
- Mise à jour des caches PWA et de la version applicative.

## 3.4.4
- Barre d’actions et indicateurs clés du tableau de bord maintenus visibles pendant le défilement.
- Titre « Performance par zone » renforcé visuellement.

## 3.4.4
- Réorganisation responsive du classement mensuel : quatre indicateurs répartis sur la largeur disponible et zones en tête en grille adaptative.

## 3.4.4
- Codes courts pour les régions et districts et distinction explicite des niveaux administratifs.
- Info-bulles au survol avec chiffres mensuels et cumuls commercial, technique et foncier.

## 3.4.4 — 2026-12-26
- Classement mensuel : retour à une disposition horizontale normale ; les cartes occupent toute la largeur disponible et les libellés restent horizontaux jusqu’aux écrans intermédiaires.
- Graphiques « Performance par zone » réduits à 96 px de hauteur, avec barres proportionnellement raccourcies.
- Signature de la barre latérale réduite d’un niveau sur ordinateur.

## 3.4.0 — 2026-12-26
- Performance par zone : affichage de toutes les régions du référentiel, y compris celles non activées, signalées par un cadenas.
- Graphiques de performance régionale moins hauts pour libérer de l'espace.

# Changelog

## 3.3.9 — 26 décembre 2026 · Corrections clients, finances et expérience Nouvel An

- Compte à rebours du Nouvel An : chiffres des années antérieures en blanc ; seul le dernier chiffre de l’année célébrée en or. Logo abaissé et textes des vœux aérés.
- Leads et prospects : recherche replacée sous le titre sur ordinateur, champ compact et export CSV aligné à droite.
- Finances : indicateurs alignés sur une seule rangée desktop ; classement mensuel organisé avec les classements à gauche et les zones en tête à droite.
- Clients : calcul réel des retards à partir des échéances et soldes, coloration progressive des lignes et recalcul quotidien en base.
- Paiements : clients validés visibles même sans compte portail actif ; paiements non rattachés signalés explicitement et actualisation temps réel.
- Messagerie client : en-tête vert et libellé blanc. Mail : un refus d’accès du service Mail ne force plus le renouvellement global de la session CRM.
- PalmTerroir : aucun prix comptant ; prix à crédit calculé par paiement initial + mensualité × durée. Les colonnes tarifaires génériques partagées restent conservées pour les autres offres.
- Rémunération : commission de signature PalmInvest/TerraPalm unifiée ; textes explicatifs redondants supprimés des rubriques Commercial, Technique et Foncier ; tarifs, mensualités et durées restent gérés dans Paramètres → Offres.
- Interface Rémunération resserrée et adaptée aux écrans mobiles et desktop.
- Schéma Supabase présenté par domaines métier avec relations et clés étrangères vérifiées.

## 3.3.8 — 26 décembre 2026 · Validation des ventes et affichage

- Validation automatique du paiement initial lorsqu’une vente est validée, y compris pour les dossiers déjà validés ; commission d’acquisition calculée et portefeuille recalculé par les déclencheurs existants.
- Dossier AC_C000013 : paiement initial de 90 700 FCFA validé ; commission PalmInvest de 10 000 FCFA attribuée à Éric Dido.
- Cartes « Ventes à valider » et « Conventions à valider » compactes, côte à côte et avec libellés sur une seule ligne sur mobile.
- Popup officiel du Nouvel An versionné v9 pour tous les utilisateurs ; aperçu unique PDG v10. Année affichée en or AgriCapital et textes des vœux abaissés sous le logo, espaces resserrés sans défilement.
- Migration SQL 20261226115211 enregistrée dans le dépôt ; version 3.3.8 synchronisée dans les métadonnées, le manifeste PWA et le Service Worker v111.

## 3.3.7 — 26 décembre 2026 · Ergonomie, messagerie et sauvegarde portable

- Refonte compacte des indicateurs Finance, Paiements, Rémunération, Portefeuilles, Parcelles et Plantations ; navigation Rémunération sur une seule ligne.
- Messagerie client et interne : noms courts des expéditeurs, aperçu plein écran et téléchargement des pièces jointes, composition compacte et aperçu des liens enrichi par les métadonnées Open Graph/Twitter.
- Paramètres de l’expéditeur central déplacés dans Notifications → Paramètres ; aperçu des vœux du Nouvel An PDG renouvelé en v9 et logo dégagé pour tous les utilisateurs.
- Workflow de sauvegarde PostgreSQL hebdomadaire ajouté (schéma, données, dump natif, SQL, CSV et JSON). Activation après configuration des secrets GitHub Actions.
- Version 3.3.7 synchronisée dans package.json, package-lock.json, appVersion, README, manifeste PWA et Service Worker v110. Manifeste : 20261226-v337.

## 3.3.6 — 26 décembre 2026 · Résilience PWA et célébration du Nouvel An

- Chargement des pages différées : récupération automatique et unique après un échec de module dynamique, avec mise à jour contrôlée du service worker et rechargement du shell courant ; les données métier et IndexedDB ne sont pas effacées.
- Service Worker : conservation des deux générations précédentes de caches en plus de la version courante, afin que les onglets ouverts avant un déploiement puissent encore charger leurs anciens chunks ; recherche dans les caches précédents en cas d’indisponibilité réseau ou de chunk historique retiré du CDN.
- Nouvel An : expérience immersive 2027 avec décompte animé 2021 → 2027, arrivée du chiffre central, feux d’artifice pendant cinq secondes, puis vœux AgriCapital animés et responsive.
- Avant le 1er janvier : aperçu automatique unique réservé au rôle exact « pdg », mémorisé localement et séparé de l’affichage public ; du 1er au 10 janvier inclus, célébration programmée pour les utilisateurs authentifiés.
- Version 3.3.6 synchronisée dans package.json, package-lock.json, appVersion, README, manifeste PWA, URL du manifeste, Service Worker v109, changelog et feuilles de route. Manifeste : 20261226-v336.
- Aucun changement de schéma, aucune migration Supabase et aucune suppression de données locales ou métier.

## 3.3.5 — 26 décembre 2026 · Hyperliens enrichis et fiabilisation du tableau de bord

- E-mails : insertion de liens hypertextes sur une sélection précise (mot, numéro, caractère ou groupe de caractères), avec conservation du texte visible et ouverture de la destination au clic.
- Messagerie client et échanges internes de l’espace de travail : éditeur enrichi pour composer et modifier les messages ; rendu HTML assaini pour préserver les liens cliquables sans exposer l’URL brute.
- Éditeur e-mail : conservation de la sélection lors de l’insertion d’un lien, y compris sur les interactions tactiles.
- Tableau de bord : correction du typage des superficies de plantation utilisées dans les classements mensuels des techniciens et des zones.
- Version 3.3.5 synchronisée dans package.json, package-lock.json, appVersion, README, manifeste PWA, URL du manifeste, Service Worker et feuille de route. Cache PWA renouvelé à agricapital-crm-v108 ; URL manifeste : 20261226-v335.
- Validation : TypeScript, ESLint (0 erreur), tests automatisés et build Vite réussis ; déploiement Vercel READY sur app.agricapital.ci (commit c3729f07e8debe617f4a9da114a3be5600328bf4). Le contrôle Supabase Preview reste en échec indépendant car des versions de migrations distantes ne sont pas présentes localement ; aucun rejeu de migrations ni changement de données métier n’a été effectué.

## 3.3.4 — 26 décembre 2026 · Performance régionale et gouvernance foncière

- Acquisition : ajout du compteur « En retard » ; Clients et Superficie restent présentés en ligne, avec les valeurs immédiatement en face des libellés.
- Leads et prospects : libellés de catégorie renforcés, séparateur vertical coloré, Total/Convertis/Taux sur une ligne ; actions Lead, L public et Prospect restent alignées sur mobile et ordinateur.
- Tableau de bord : libellé « Prévisionnel » ; nouvelle section « Performance par zone » avec classements commerciaux, techniques et de mobilisation foncière, chaque ligne ayant son propre défilement horizontal et une fiche de détails.
- Offres : classement des offres officielles actives par ventes ; les acquisitions personnalisées sont rattachées à la catégorie commerciale selon leur nature foncière, sans compter les bénéficiaires particuliers ni les portions propriétaires.
- Conventions foncières : six indicateurs essentiels ; tableau des parcelles avec actions d’archivage/restauration et déclaration de litige avec motif, description et pièces justificatives.
- Supabase : migration réversible d’archivage des parcelles et table de suivi des litiges, protégées par RLS et contrôle du périmètre foncier.
- Version 3.3.4 synchronisée dans package.json, package-lock.json, appVersion, manifeste PWA, URL du manifeste, Service Worker v106 et documentation de livraison.

## 3.3.3 — 25 décembre 2026 · Messagerie et ergonomie CRM

- Leads et prospects : Total, Convertis et Taux affichés sur une ligne avec anneau de conversion.
- Actions Nouveau lead, Lien public et Nouveau prospect alignées ; icônes distinctes seules sur mobile, icône et libellé sur ordinateur.
- Export CSV regroupé avec les filtres Lead/Prospect, sans nouvelle section.
- Acquisition : valeurs Clients et Superficie placées en face de leurs libellés, calculs inchangés.
- Messageries client et interne : actions au maintien prolongé, copie, transfert multi-destinataires, modification pendant 10 minutes et suppression logique.
- Sécurité : RPC dédiées vérifiant l’auteur, le périmètre client/conversation et le délai d’édition ; les droits UPDATE globaux de portail_messages restent limités aux accusés de lecture.
- Version 3.3.3 synchronisée dans npm, verrou, code applicatif, manifeste PWA, URL du manifeste et cache Service Worker v105.

## 3.3.2 — 25 décembre 2026 · Tableau de bord financier et agricole

- Les indicateurs « Encaissé » et « À encaisser » sont regroupés dans le bloc Finances ; six cartes métier restent en tête et s’adaptent à l’écran.
- Finances : CA prévisionnel, encaissé, reste à encaisser et taux de recouvrement présenté dans un anneau coloré selon le niveau atteint.
- Les trois mois du trimestre retrouvent leurs barres de progression : encaissé en couleur de performance, solde restant en ambre.
- Foncier & plantations : ajout de la superficie réellement plantée, calculée depuis les surfaces de plantation et plafonnée par la superficie physique de chaque parcelle pour éviter les doubles comptes.
- Classement mensuel rétabli : meilleure équipe, meilleure zone, meilleur commercial et meilleur technicien ; le dernier mois actif est utilisé lorsque le mois courant est sans activité.
- Aucun changement de schéma ni écriture de données Supabase requis ; les colonnes et relations nécessaires existent déjà. Cache PWA renouvelé à agricapital-crm-v104.

## 3.3.1 — 25 décembre 2026 · E-mail centralisé et consentement client

- Expéditeur technique indépendant infos@agricapital.ci, identifiants SMTP chiffrés côté serveur et configuration réservée aux administrateurs.
- Réinitialisation des mots de passe des équipes routée par l’expéditeur central ; notifications clients e-mail conditionnées à un consentement explicite enregistré.
- SMS, WhatsApp et notifications dans l’application restent indépendants. Préférences SMS/WhatsApp existantes conservées.
- Consentement e-mail horodaté et journalisé dans la traçabilité client ; le build de livraison inclut la correction du journal d’audit.
- Cache PWA renouvelé à agricapital-crm-v103.

## 3.3.0 — 25 décembre 2026 · Tableau de bord et versionnement

- Actions rapides avant les indicateurs, six accès directs avec icônes distinctes et libellés masqués sur mobile.
- Huit indicateurs au maximum, quatre colonnes par rangée sur écran large ; libellés raccourcis et montants élevés condensés en millions avec deux décimales.
- Version synchronisée dans paquet, verrou npm, code applicatif, manifeste PWA, HTML et Service Worker ; cache porté à v102.

## 3.2.9 — 24 décembre 2026 · Cohérence foncière et notifications

- La liste Clients calcule les hectares affectés depuis les affectations d'acquisition réelles, avec repli sur les attributions bénéficiaires puis les lots historiques. Le restant est recalculé depuis la superficie contractuelle active ; les anciennes métadonnées ne sont plus une source numérique.
- La superficie contractuelle affichée privilégie les acquisitions actives. Une modification de superficie propagée à l'acquisition met automatiquement à jour le calcul de l'affectation et du restant pour tous les dossiers.
- Le cycle Push ne crée plus automatiquement un abonnement au démarrage. Les abonnements déjà présents sont resynchronisés ; une indisponibilité du service Push navigateur reste silencieuse et ne bloque pas les notifications intégrées.
- Retrait des références de marque obsolètes « AC_Teams » dans le parcours Push et identité PWA canonique AgriCapital 360 (id: /).
- Version 3.2.9 synchronisée dans npm, verrou, code applicatif, README, manifeste, URL de manifeste et cache Service Worker v101.
- Tests de calcul des superficies affectées/restantes et de non-régression du cycle Push ajoutés. Aucune migration de schéma ni suppression de données n'est nécessaire.

## 3.2.8 — 24 décembre 2026 · Récupération et synchronisation contractuelle

- Parsing des e-mails entrants durci : conversion HTML-to-text désactivée pour les messages non fiables ; texte de secours généré par le sanitiseur local. Les avis amont domutils sont suivis par un contrôle CI avec garde obligatoire.

- Reprise sur la base saine de `main`, qui conserve les pages complètes Contrats, Portail client et Profil ainsi que les corrections du calendrier des fêtes ; les fichiers tronqués/corrompus du commit isolé de tentative 3.2.8 ne sont pas repris.
- Références de version alignées sur 3.2.8 dans le paquet, le verrou npm, le code applicatif et le manifeste PWA ; URL de manifeste renouvelée et cache Service Worker porté à v100.
- Les huit modèles PDF officiels v3 et la police Kalam sont vérifiés dans le Storage privé ; les huit modèles v3 sont actifs dans `contract_templates`.
- Les fonctions Edge `contract-template-seed`, `generate-contract` et `submit-account-request` sont actives. La source du seed est synchronisée sur l'implémentation légère déjà déployée.
- Dépendances Deno du moteur PDF épinglées sur `npm:pdf-lib@1.17.1` et `npm:@pdf-lib/fontkit@1.1.1` ; catalogue de champs intégré de façon reproductible depuis `fields.json`.
- Noms de fichiers de migrations réalignés sur les versions réellement enregistrées dans Supabase, y compris `20261224101719`. Les migrations sont déjà appliquées en base : aucune réexécution ni suppression de données n'est requise.
- La validation manuelle modèle par modèle, les scénarios multi-signataires, le parcours papier et l'accès client restent des contrôles de recette à effectuer.

# Correctif Mail approfondi — Envoyés et synchronisation stable — 23 décembre 2026

- Cause de l'objet absent : l'interface « Envoyés » affichait encore la liste IMAP seule et ignorait l'historique SMTP déjà récupéré depuis `mail_scheduled_messages`. Elle utilise désormais la fusion `visibleSentHistory` et ouvre le détail adapté à la source (historique SMTP ou message IMAP).
- Les messages CRM affichent l'objet, les destinataires, l'aperçu du corps, la date et l'état de distribution ; les messages envoyés hors CRM restent chargés depuis le dossier IMAP réel du serveur.
- Détection du dossier Envoyés renforcée par l'attribut IMAP standard `\\Sent`, en complément des noms usuels/localisés. La source MIME est analysée pour récupérer l'objet et l'aperçu même si l'enveloppe IMAP est incomplète.
- Cause du rechargement répétitif : `loadFolders` dépendait de `localDraftId`, bien que cette valeur ne soit pas utilisée par la fonction. La synchronisation d'un brouillon local changeait donc l'identité de `loadFolders`, relançait l'effet de chargement général et répétait dossiers/messages/files. Cette dépendance inutile est supprimée ; les chargements automatiques ne se relancent plus à chaque mise à jour de brouillon.
- Version conservée strictement à **3.2.7** ; aucun nouveau numéro de version créé. Cache PWA renouvelé à `agricapital-crm-v96`.
- Aucun changement de schéma Supabase ni suppression de données. Le contenu historique IMAP/SMTP est lu, pas effacé.

# Livraison 3.2.7 — Connexion par e-mail et répondeur maîtrisé — 23 décembre 2026
- Historique « Envoyés » : fusion de l’historique SMTP conservé en base avec les messages IMAP historiques, filtré par boîte ; l’objet est relu depuis l’en-tête MIME quand l’enveloppe IMAP est incomplète.

- Version de référence corrigée et synchronisée : \`package.json\`, les deux entrées racine de \`package-lock.json\`, \`src/lib/appVersion.ts\`, le manifeste PWA, l'URL de manifeste dans \`index.html\` et le Service Worker.
- Cache PWA renouvelé de \`agricapital-crm-v94\` à \`agricapital-crm-v95\` ; URL de manifeste alignée sur \`20261223-v327\`.
- Tests de version renforcés : ils vérifient la cohérence entre paquet, verrou, code applicatif, manifeste, URL de manifeste et Service Worker sans figer la version courante. L'ancien test de routage contractuel qui imposait encore 3.2.3 est lui aussi corrigé ; la progression 3.2.6 → 3.2.7 est couverte.
- Correction du littéral IMAP \`\\Seen\` dans les trois opérations de lecture/marquage afin de supprimer les erreurs ESLint \`no-useless-escape\` qui bloquaient le build Vercel.
- La résolution de connexion déduplique les lignes de profil par compte utilisateur ; les e-mails principal et secondaire pointent vers l’adresse canonique Auth, sans relâcher le contrôle du mot de passe, du statut actif ni des rôles.
- Migration Supabase versionnée : \`20261223190000_resolve_login_email_profile_aliases.sql\`.
- Le répondeur automatique classe les messages avant réponse et ignore les notifications, promotions, listes, messages automatisés, adresses internes et expéditeurs de type no-reply / bounce / postmaster.
- Vérification DNS du domaine expéditeur (MX ou A/AAAA) avant tout envoi automatique ; les domaines sans service de messagerie valide sont ignorés.
- Feuille de route, README et journal des versions alignés sur la livraison 3.2.7. Publication à confirmer après build Vercel READY et contrôle du domaine de production.

## 3.2.6 — 23 décembre 2026 · Navigation CRM et célébrations
- Suppression du déclenchement de synchronisation visible au retour d'une autre application, du sélecteur de fichiers ou à la reprise de focus, dans le gestionnaire HTTP global.
- Préchargement en arrière-plan des modules de pages après connexion ; React Router utilise une transition qui conserve l'écran courant pendant le chargement d'un module. Les données restent gérées silencieusement et les actualisations manuelles restent explicites.
- Les célébrations programmées sont désormais déclenchées pour tout utilisateur connecté, sans dépendre du champ de profil actif ; apparition après 1,5 seconde, sans fermeture automatique, avec une clé d'affichage renouvelée.
- Version npm, verrou, version applicative, manifeste et cache PWA v92 alignés sur 3.2.6.
- Aucun changement de schéma Supabase requis.

## 3.2.5 — 23 décembre 2026 · Mail et actualisation maîtrisée
- Les aperçus du dossier Envoyés sont désormais extraits du corps réel des messages IMAP, et non de leur objet.
- L’actualisation de la liste Mail conserve le message ouvert et la sélection.
- Suppression des rechargements automatiques de Mail au retour d’une autre application, après sélection d’un fichier et lors de la reconnexion ; suppression du polling automatique de la boîte.
- Les mises à jour PWA ne sont plus recherchées périodiquement ni au retour au premier plan ; l’action explicite de mise à jour reste disponible.
- Version npm, verrou, manifeste, code applicatif et cache PWA alignés sur 3.2.5.
- Aucun changement de schéma Supabase requis : correctifs applicatifs uniquement.

## 3.2.3 — 23 décembre 2026 · Messagerie serveur et cohérence de version

- Alignement des références actives sur 3.2.3.
- Envoyés chargé depuis le dossier IMAP du serveur, sans filtre lié aux journaux CRM.
- Lecture de l'intégralité des messages de chaque dossier IMAP, au lieu des seuls 200 derniers.
- Détection des rapports de non-distribution et de retard directement dans la boîte serveur, quel que soit le client d'envoi.
- Les dossiers IMAP Brouillons et En attente sont utilisés lorsqu'ils existent ; les files CRM restent distinctes et ne sont pas confondues avec le contenu du serveur.
- Conservation de la configuration Mail unifiée, du répondeur par boîte et de la photo indépendante de chaque boîte.
- Cache PWA renouvelé ; mise à jour affichant la version 3.2.3.

## 2.5.0 — 21 décembre 2026 · Génération contractuelle dynamique

- Le moteur documentaire conserve intégralement les pages et clauses du modèle juridique officiel sélectionné, puis génère dans le même PDF une annexe contractuelle structurée à partir des informations réellement enregistrées dans la fiche client et l'acquisition.
- L'annexe regroupe l'identité du contractant et du représentant, l'offre et la formule, la gestion, les informations foncières, les montants par hectare et totaux, le paiement initial, les mensualités et l'échéancier sous forme de tableaux.
- La création depuis une fiche client charge les données enregistrées et sélectionne automatiquement le modèle officiel PalmInvest, TerraPalm ou PalmTerroir selon l'offre et la qualité juridique.
- La génération du brouillon ne dépend plus de la signature. L'enregistrement d'une signature invalide le PDF précédent ; le document doit être régénéré pour intégrer la signature avant soumission.
- Dans le formulaire de nouvelle acquisition, le contrat officiel est généré avant la signature à partir d'un instantané des données saisies et des montants calculés ; une empreinte empêche de soumettre un PDF signé sur des données devenues obsolètes.
- Après enregistrement du client et téléversement du PDF signé, le document est automatiquement relié au dossier client, basculé en parcours de signature papier et transmis au circuit d'approbation.
- Le contrôle CI exécute désormais une vérification Deno du moteur Edge et un test réel de génération PDF sur un modèle synthétique.
- Aucun modèle commercial n'est substitué aux contrats de technicien ou de mobilisateur foncier : ces deux parcours restent bloqués tant que leurs modèles juridiques officiels ne sont pas fournis.
- Version applicative alignée sur 2.5.0 dans npm, le verrou, le manifeste PWA, le service worker et le code d'actualisation.

## 2.4.0 — 21 décembre 2026 · Partage documentaire sécurisé

- Le partage contractuel envoie désormais le code OTP à usage unique par e-mail au destinataire autorisé ; le lien reste remis au créateur dans le CRM.
- Le code OTP n'est plus renvoyé ni affiché dans l'interface d'administration. En cas d'échec du fournisseur e-mail, le lien et son destinataire sont supprimés pour éviter un partage inutilisable.
- Les tableaux RH et la bibliothèque Drive disposent d'une pagination interactive ; les appels audio/vidéo partagent une configuration ICE STUN cohérente sur les deux parcours.
- Les règles RLS RH suivent désormais les permissions effectives pour les congés, objectifs, évaluations, profils et lignes hiérarchiques.
- Les tableaux RH et la bibliothèque Drive disposent d'une pagination interactive ; les appels audio/vidéo partagent une configuration ICE STUN cohérente sur les deux parcours.
- La version PWA, le manifeste et le cache du service worker sont alignés sur 2.4.0.

## 2.3.9 — 19 décembre 2026 · Référence applicative restaurée

- Référence applicative alignée sur le cahier des charges : `2.3.9` dans le paquet npm, le verrou, le code de build et le manifeste PWA.
- Cache du Service Worker renouvelé (`agricapital-crm-v78`) pour forcer la prise en compte du nouveau build sans supprimer les données locales.
- Phase 2 : migration d'identité/recruteur appliquée en production ; classement des recruteurs par hiérarchie et périmètre effectif ; formulaire de demande réordonné avec l'identité en premier.
- Le moteur contractuel unifié reste en cours d'intégration ; les fonctionnalités non livrées ne sont pas déclarées terminées.

## 4.0.0 — 18 décembre 2026 · Version majeure et identité PWA

- Version de référence portée à 4.0.0 dans le paquet, le verrou npm, le code de build et le manifeste PWA.
- Version du manifeste publiée explicitement pour les navigateurs et gestionnaires d’applications compatibles.
- Cache du Service Worker renouvelé (agricapital-crm-v73) afin d’écarter les anciens bundles lors de la mise à jour.
- URL du manifeste versionnée dans le document HTML pour déclencher son actualisation côté navigateur.
- Les données locales et les données métier ne sont pas supprimées par ce changement de version.

## 3.1.9 — 17 décembre 2026 · Identité et ergonomie des appels

- Les notifications d'appel transportent désormais le nom réel, l'identifiant du profil et le chemin de la photo de l'appelant ; l'interface résout la photo depuis le stockage privé des profils.
- Les tuiles des réunions résolvent les photos des participants au lieu d'afficher un chemin de stockage brut.
- Les appels audio sont centrés dans une interface plein écran ; les appels vidéo et les réunions occupent tout l'écran disponible.
- Le refus d'un appel par le destinataire est signalé immédiatement à l'appelant, suivi d'une tonalité occupé avant fermeture.
- La salle de réunion conserve les fonctions existantes de partage d'écran, réactions emoji, main levée, gestion du micro/caméra des participants et départ individuel ; l'organisateur conserve l'action de fin de réunion pour tous.
- Migrations versionnées : `20261217103000_internal_call_caller_identity.sql` et `20261217110000_internal_meeting_file_sharing.sql` (table privée, bucket privé et droits limités aux membres autorisés).
- Version package, verrou npm, manifeste PWA et Service Worker alignés sur `3.1.9`.

### Corrections complémentaires — formulaires et contrats clients
- Le formulaire de modification des collaborateurs conserve maintenant l'état des sélecteurs Relation RH, Département et Équipe et enregistre aussi les identifiants de couverture géographique département/sous-préfecture.
- Le contrôle d'un éventuel trop-perçu lors d'une réduction de superficie utilise le montant effectivement encaissé (montant_paye) lorsqu'il est renseigné, avec repli sur montant.
- Migration 20261217140000_client_contract_credit_use_actual_paid_amount appliquée : le calcul du crédit de monnaie client s'appuie désormais sur les encaissements réels, sans assimiler systématiquement le montant théorique à un montant reçu.

### Livraison et contrôles
- Les migrations d'identité des appels, de partage de fichiers et d'invitations de réunion sont présentes dans l'historique Supabase.
- Les contrôles GitHub du commit de publication 3.1.9 ont réussi ; le déploiement de production du commit de publication a été déclaré READY.
- Les tests réels sur deux appareils et la vérification interactive des parcours authentifiés restent à effectuer avant de déclarer ces scénarios validés de bout en bout.

# Journal des versions AgriCapital 360

## 3.1.7 — 16 décembre 2026 · Sécurisation de la création des comptes

### Authentification et contrôle des accès
- Blocage, au niveau de la base Auth, des créations directes de comptes non autorisées.
- Maintien du provisionnement des comptes internes par les fonctions serveur habilitées, après contrôle des droits de l'administrateur.
- Maintien des demandes publiques de création de compte : elles restent en attente jusqu'à leur approbation par un administrateur.
- Les rôles applicatifs restent exclusivement déterminés par `public.user_roles`, jamais par les métadonnées modifiables du profil Auth.
- Une demande publique ne crée plus de compte Auth, de profil, de rôle ou de mot de passe ; le provisionnement intervient uniquement après approbation.
- Les connexions exigent un profil actif et au moins un rôle attribué ; les comptes incomplets sont refusés en ligne comme hors ligne.
- Les liens de confirmation d’adresse e-mail et les changements d’adresse e-mail par Auth sont bloqués au niveau de la base.
- L’organigramme ne présente que les profils actifs disposant d’un rôle principal CRM.
- L’espace AgriCapital 360 présente désormais Agenda, Mail, Drive, Messages puis Organisation.
- Réorganisation de l’organigramme en pôles et niveaux lisibles, avec les collaborateurs et les postes publiés à pourvoir.

---

## 2.1.9 — 8 décembre 2026 · Refonte responsive des formulaires

### Interface et formulaires
- Harmonisation des libellés, tailles de texte, champs de saisie, sélecteurs et zones de texte.
- Ajustement des dispositions du parcours client et des étapes d'acquisition sur les écrans étroits.
- Amélioration des formulaires fonciers, agricoles, financiers, techniques et de prestations.
- Harmonisation des fenêtres de création et de modification pour les utilisateurs, équipes, rôles, permissions et paramètres.
- Correction d'une règle CSS globale qui pouvait imposer une grille automatique et déformer la disposition spécifique de certains formulaires.
- Préservation des grilles métier existantes et de la navigation principale sur mobile.

### Version et contrôles
- Version applicative portée à 2.1.9 ; verrouillage npm synchronisé.
- Contrôles TypeScript, lint, tests automatisés et compilation de production exécutés via GitHub Actions.
- Contrôle responsive visuel à effectuer sur appareils réels pour les parcours nécessitant une authentification et des données métier.

---

## 2.1.5 — 7 décembre 2026 · Livrée en production

### Corrections et évolutions intégrées
- Unification du canal WebRTC entre les réunions internes et les invités externes, avec affichage de l'invité dans la grille vidéo et la liste des participants.
- Ajout de la sonnerie d'appel entrant, de l'acceptation et du refus côté collaborateur.
- Synchronisation des états micro/caméra entre l'invité et l'équipe interne.
- Alerte navigateur à la réception d'un appel, lorsque les notifications sont autorisées.
- Restauration automatique des abonnements Web Push après activation du service worker.
- Intégration du traitement des notifications collaboratives dans le cron central exécuté chaque minute.
- Correction du retour à la ligne des libellés de formulaires sur les petits écrans.
- Actualisation du journal d'activité par RPC autorisé, sans lecture directe de la table protégée.
- Résumé global limité à l'action et au module ; les libellés sensibles sont réservés à l'historique détaillé autorisé.

### Base de données et services
- Extension des déclencheurs de traçabilité aux opérations foncières, financières, décisionnelles et collaboratives : 76 tables disposent désormais d'un déclencheur d'audit.
- Restriction de l'exécution RPC de `activity_journal_capture_audit` aux rôles serveur.
- Déploiement de `notification-cron` version 87 ; le cron `agricapital-notification-automation` reste actif chaque minute.
- Test direct du répartiteur Web Push collaboratif : HTTP 200, aucune notification en attente au moment du test.
- Le journal contenait 933 entrées lors du dernier contrôle.

### Qualité et limites de validation
- TypeScript validé sur la préversion contrôlée.
- Tests automatisés : 22 réussis sur 22, répartis sur 6 fichiers.
- ESLint : 0 erreur et 3 013 avertissements dans le dépôt.
- Déploiement Vercel de production confirmé à l'état READY sur `app.agricapital.ci` et `verify.agricapital.ci` (commit `e5b4773`, version `2.1.5`).
- Build Vite : 3 989 modules transformés ; TypeScript validé ; 22 tests sur 6 fichiers réussis ; ESLint : 0 erreur et 3 011 avertissements.
- Les appels entre deux appareils réels et les notifications sur application complètement fermée restent à tester sur des appareils autorisés.
- 8 abonnements push actifs sur 21 enregistrés : chaque appareil doit autoriser les notifications pour recevoir les alertes hors application.
- Le correctif responsive est intégré, mais un contrôle visuel individuel de chaque formulaire reste nécessaire.

---

# Journal des versions AgriCapital 360

## 2.1.4 — 7 décembre 2026

### Corrections livrées
- Restauration de la route `/messagerie` vers la messagerie client dédiée.
- Ajout de catégories de dépenses pour l'achat et le renouvellement des noms de domaine, le loyer/bail et la mécanique/réparation des engins.
- Simplification de l'en-tête du tableau de bord.
- Affichage de l'état du micro et de la caméra du correspondant dans les appels internes.
- Ajout d'un journal d'activité récent dans l'interface CRM et d'un historique détaillé protégé par les permissions.
- Ajout des fonctions SQL de consultation du journal et d'une journalisation à partir des événements déjà inscrits dans `admin_audit_logs`.
- Fréquence du traitement automatique des notifications réglée à une minute.
- Version PWA, ressources et cache du service worker renouvelés.

### Base de données
- Migration `20261207100000_crm_activity_journal_readable_traceability.sql` : création du journal lisible, de ses fonctions de consultation et du déclencheur de reprise des événements d'audit.
- Migration `20261207090000_notification_dispatch_every_minute.sql` : fréquence du traitement des notifications.
- Vérification de production : ordonnanceur `agricapital-notification-automation` exécuté chaque minute.
- Les abonnements push actifs restent dépendants de l'activation des notifications sur chaque appareil.

### Contrôles
- Contrôles GitHub Actions du commit de correction : qualité CRM, synchronisation et vérification des droits Data API validées avant le changement de version.
- Les contrôles de la révision 2.1.4 doivent être validés avant fusion et publication.

### Points encore à finaliser
- Appels entrants avec sonnerie, acceptation et refus sur les espaces internes et clients.
- État du micro et de la caméra dans les appels côté client.
- Couverture exhaustive des événements métier par le journal et les notifications push.
- Activation et vérification des abonnements push sur les appareils concernés.
- Connexion par identifiant, adresse professionnelle principale ou adresse secondaire.
- Audit responsive complet de tous les formulaires.
- Configuration externe du transfert de `direction@agricapital.ci`, qui dépend de l'hébergeur de messagerie.

---

# Journal des versions AgriCapital 360

## 2.1.0 — 7 décembre 2026

### Espaces de travail et organisation
- Calendrier unifié pour les événements, tâches, réunions et disponibilités, avec actions conditionnées par les droits de l’utilisateur.
- Organisation structurée autour des fiches de poste et de l’organigramme, avec rattachements hiérarchiques.
- Accès aux postes publics limité aux fonctions explicitement autorisées.

### Mail professionnel
- Stockage séparé des pièces jointes, consultation des dossiers Envoyés et Échecs et relance contrôlée des messages.
- Recherche de destinataires dans les contacts CRM et gestion des sessions lors des réponses d’authentification expirées.

### Finance et suivi des opérations
- Circuit hiérarchique de validation des demandes de dépenses, avec rejet motivé, correction et validation groupée.
- Affectation automatique des paiements lorsqu’une seule acquisition active est éligible.
- Suivi des indicateurs commerciaux, techniques et des rémunérations à partir des données CRM.

### Sécurité et base de données
- Migrations de rôles, permissions, calendrier, messagerie et workflow financier appliquées sur Supabase CRM.
- Les écritures financières existantes et les historiques métier sont conservés.

### Publication
- Version applicative et manifeste PWA alignés sur 2.1.0.
- Cache du service worker renouvelé pour forcer le chargement des ressources de cette version.
- Validation TypeScript, lint, tests et build à effectuer avant fusion et déploiement.

---

## 2.0.4 — 4 décembre 2026

### Paiements et acquisitions
- Affectation automatique des paiements PI et mensualités validés lorsqu’un client possède une seule acquisition active.
- Aucune affectation automatique lorsqu’il existe plusieurs acquisitions actives.
- Rattachement rétroactif limité aux paiements éligibles sans allocation existante.
- Migration CRM appliquée et vérifiée : déclencheur actif, aucune affectation éligible restante en attente.

### Accès et foncier
- Visibilité des espaces fonciers harmonisée pour les rôles mobilisateur, superviseur et responsable foncier, sans élargir les accès des comptes multi-rôles.
- Inscription publique contrôlée selon le niveau de couverture du poste, y compris les rôles globaux sans rattachement géographique.
- Droits manquants de mise à jour des propriétaires et de gestion des parcelles accordés au responsable foncier.

### Fonctions Supabase
- Sources de 22 fonctions Edge actives et de leurs deux modules partagés réintégrées au dépôt.
- Sources vérifiées contre les versions actuellement déployées ; aucune fonction n’a été remplacée par une version plus ancienne.

### Version et qualité
- Trois scripts de migration redondants ou obsolètes déplacés vers l’archive ; les migrations canoniques sont conservées.
- Version applicative et manifeste PWA alignés sur 2.0.4.
- Cache du service worker renouvelé pour éviter de conserver les anciens fichiers.
- Audit npm à zéro vulnérabilité après mise à niveau des dépendances et suppression des paquets obsolètes.
- TypeScript, tests, lint et compilation de production validés.


Ce journal est maintenu à chaque livraison. Chaque entrée précise les changements fonctionnels, les éventuelles migrations, les vérifications et le statut de production.


## Correctifs de prépublication 2.0.3 — 3 décembre 2026

### Espaces de travail et agenda
- Restauration de l’organisation du 30 novembre : l’espace de travail reste accessible dans l’onglet « Organisation » et l’agenda central reste un module distinct « Agenda & pilotage ».
- Suppression de l’affichage en double du calendrier dans l’espace de travail ; les listes métier de tâches, événements et réunions restent dans leurs espaces de gestion respectifs.
- Depuis le calendrier central, un utilisateur autorisé peut modifier les événements, les tâches qui lui sont attribuées ou qu’il a créées, les réunions dont il est l’organisateur et ses disponibilités.
- La modification d’une réunion conserve les participants et les documents existants.
- Déploiement de production 2.0.3 : READY le 4 décembre 2026 ; commit `6522811` ; Vercel `dpl_EsX9XWyKKQSPFLsDTvcQaWRZrkuE` ; alias `app.agricapital.ci` et `verify.agricapital.ci`.
- Les anciens liens `/espace-travail-360` et `?module=workspace` renvoient vers l’onglet « Organisation ».
- Aucun changement de schéma Supabase ni migration de données métier n’est requis.


## 2.0.3 — 2 décembre 2026

### Vérification des cartes professionnelles
- Les anciennes URL `app.agricapital.ci/verify` et `/verify/{code}` redirigent vers `verify.agricapital.ci`.
- Le sous-domaine public conserve la page de vérification à sa racine et les QR codes utilisent déjà `https://verify.agricapital.ci/verify/{code}`.
- Le service worker, l'invite d'installation et le contrôle de mise à jour PWA sont désactivés sur le sous-domaine public de vérification.

### Tableau de bord
- Classement des zones calculé à partir des acquisitions et interventions réellement enregistrées, avec rapprochement des clients, plantations, parcelles, sous-préfectures, départements, régions, districts et affectations `zone_assignments` en repli.
- Classement des équipes calculé à partir des acquisitions attribuées aux commerciaux et des interventions attribuées aux techniciens, avec rattachement par `profiles.equipe_id` et `equipe_membres`.
- Affichage limité aux deux premiers résultats par catégorie. Les catégories sans activité ne sont pas rendues.
- Si le mois en cours ne comporte pas encore d'opération datée, le dernier mois actif est utilisé et son libellé est affiché.

### Indicateurs
- Les barres et anneaux conservent une trace visible pour toute progression positive, y compris les valeurs inférieures à 2,5 %. Une valeur réellement nulle reste vide.
- Correction appliquée aux composants partagés `Progress` et `MetricProgressList` ; les segments affichent au moins une unité visuelle dès qu’une valeur est positive.

### Rémunération
- Accueil avec trois cartes d’accès : Commercial, Technique et Mobilisation foncière ; chaque carte ouvre son espace dédié.
- Routes dédiées : `/remuneration/commercial`, `/remuneration/technique` et `/remuneration/foncier`.
- Barèmes dynamiques lus depuis `v_public_remuneration`, sans tarif sur la page d’accueil.
- Commissions de commercialisation par hectare : PalmInvest 10 000 FCFA/ha, TerraPalm 10 000 FCFA/ha, Essentielle 15 000 FCFA/ha et Flexible 5 000 FCFA/ha. Les deux taux de recouvrement restent lus depuis la base.
- Descriptions des quatre règles d’acquisition commerciales et de la règle active de recouvrement Flexible corrigées dans `grille_remuneration`, sans modification des montants ni des taux.

### Migration et validation
- Aucun changement de schéma Supabase requis ; seule la description de quatre règles commerciales a été corrigée dans la base.
- Audit SQL : 939 versions historiques CRM et 24 Vitrine archivées ; 392 versions Git-only CRM et 53 Vitrine restent à comparer au schéma réel avant suppression ; 29 doublons de préfixe CRM et 1 Vitrine restent à rapprocher.
- Deux entrées CRM d’historique sans `statements` (`20261130230000` et `20261130230500`) ont chacune leur fichier SQL correspondant dans Git. Vitrine ne comporte aucune entrée d’historique sans SQL.
- GitHub Actions : TypeScript, tests, compilation et lint passés (0 erreur, 2 902 avertissements). Déploiement Vercel de production : READY le 4 décembre 2026 sur le commit `6522811` (déploiement `dpl_EsX9XWyKKQSPFLsDTvcQaWRZrkuE`). Les alias `app.agricapital.ci` et `verify.agricapital.ci` sont associés au déploiement.
- Le domaine `verify.agricapital.ci` est rattaché et vérifié dans Vercel ; son alias est associé au déploiement de production READY.
- Les 939 entrées SQL historiques CRM et 24 Vitrine absentes de Git ont été récupérées depuis `supabase_migrations.schema_migrations.statements`, puis archivées hors du dossier de migrations actives.

## 2.0.2 — 2 décembre 2026

### Vérification des cartes professionnelles
- Sur l'hôte `verify.agricapital.ci`, la racine `/` affiche directement la page publique de vérification au lieu de la connexion CRM.
- Les QR codes conservent leur URL `/verify/{code}`. La page reste également accessible depuis l'application et la PWA sur `app.agricapital.ci`.
- Le sous-domaine de vérification ne propose pas l'installation PWA et ne reçoit pas le service worker CRM.

### Contrôles
- Fonction Supabase `verifier-carte` active, version 69, appelée côté serveur avec la clé de service.
- Fonction SQL `verifier_carte(text)` exécutable par `service_role`, non exécutable directement par `anon`.
- Registre contrôlé : 21 cartes, toutes actives et dotées d'un code de vérification.
- Aucune migration Supabase requise.
- DNS externe à publier chez TPECloud : CNAME `verify` vers `b62bfa6aecce97b5.vercel-dns-017.com.`. La configuration DNS Vercel indique que le domaine est vérifié mais que la zone reste hébergée chez TPECloud ; la publication du CNAME reste nécessaire avant validation publique du sous-domaine.

### Version et PWA
- Version applicative et manifeste : 2.0.2.
- Cache du service worker : `agricapital-crm-v51`.
- Déploiement et contrôle de production : en attente.

## 2.0.1 — 2 décembre 2026

### Formulaire client
- Regroupement des uploads recto, verso, photo de profil et contrat dans « Identité, photo et contrat du client ».
- Présentation compacte : deux colonnes sur petit écran, quatre champs alignés sur une ligne sur ordinateur.

### Tableau de bord
- Fusion des opérations, du suivi technique, des performances et de la répartition dans « Pilotage opérationnel & performance ».
- Mise en page à trois blocs sur ordinateur : opérations, répartition/équipes, classement mensuel.
- Ajout d’un classement mensuel avec un premier résultat par catégorie : zone, équipe, RD, RCZ, RTZ, CET, CEC, commercial, technicien, mobilisateur foncier et relation client/support. Les scores reposent sur les affectations et activités datées du mois courant ; une catégorie sans activité vérifiable est explicitement indiquée comme telle.
- Correction du calcul de repli des indicateurs graphiques lorsque la valeur existe mais que la progression n’est pas calculable.

### Rémunération
- Refonte de la page publique en tableau de bord responsive.
- Barèmes structurés par catégorie et simulateur instantané avec détail des composantes et total estimé.

### Migration et validation
- Migration de schéma Supabase : aucune requise pour cette version.
- Version applicative, manifeste, lockfile et cache PWA alignés sur 2.0.1.
- CI, tests complets et déploiement production : en attente de validation.

## Politique de versionnement
- Toute livraison doit mettre à jour simultanément `package.json`, `package-lock.json`, le manifeste PWA, le libellé visible, le cache du service worker, ce journal et `docs/CRM_OPERATING_ROADMAP.md`.
- Les migrations Supabase sont ajoutées uniquement lorsqu’un changement de schéma ou de données métier le nécessite. Elles sont documentées avec leur nom et leur résultat de vérification.
- Une version n’est déclarée en production qu’après un déploiement Vercel `READY` et le contrôle de la version servie par le domaine de production.

## Correctifs complémentaires — 16 décembre 2026
- Réactivation d’une action directe « Modifier » sur chaque ligne utilisateur, avec prise en compte explicite des droits d’administration globale.
- Correction de la validation des champs du formulaire utilisateur et actualisation du cache de schéma PostgREST.
- Autorisation des utilisateurs internes actifs à accéder à l’agenda, créer leurs réunions et gérer leurs propres réunions ; les conversations restent soumises à leurs permissions dédiées.
- Réponse à un e-mail sans insertion automatique du message reçu ; l’éditeur conserve le curseur pendant la saisie et reste orienté de gauche à droite.
- Pièces jointes entièrement cliquables et logo de signature intégré aux e-mails envoyés.
- Correction des libellés des actions d’acquisition, des raccourcis mobiles et du sous-titre du menu latéral.
- Harmonisation du département « Relation Client et Support » et des droits de gestion des rôles.


## 3.1.8 — 17 décembre 2026

- Utilisation du MP3 AgriCapital comme sonnerie commune des appels audio, vidéo et des appels entrants en visioconférence.
- Lecture en boucle avec arrêt automatique à la prise d'appel, au refus, à l'annulation ou à la fin de l'appel.
- Transmission des événements Push aux fenêtres CRM ouvertes en arrière-plan pour déclencher la sonnerie MP3.
- Préchargement du MP3 dans le cache PWA et déverrouillage audio lors du clic de mise à jour.
- Mise à jour PWA simplifiée à une seule action, sans texte explicatif ni action secondaire.
- Version applicative, manifeste et cache Service Worker alignés sur 3.1.8.


## Correctifs contrats clients et gestion des membres — 17 décembre 2026

- Formulaire client : chargement du catalogue complet de formules de l’offre rattachée, même lorsque l’instantané historique ne contient que la formule initialement choisie. La formule d’origine conserve ses tarifs historiques ; une nouvelle formule est calculée à partir de sa configuration active.
- Base Supabase : validation de la formule alignée sur le catalogue de la même offre lorsque la formule demandée n’est pas présente dans l’instantané initial. L’offre d’origine reste verrouillée ; aucun changement d’offre n’est autorisé par cette opération.
- Base Supabase : l’instantané contractuel est complété avec le catalogue des formules au moment du changement, puis la configuration de la formule sélectionnée est enregistrée.
- Synchronisation des prix unitaires, de la durée et du tarif journalier lors du changement de formule.
- Formulaire utilisateur : un utilisateur disposant de `utilisateurs.update` peut modifier les données du profil sans être bloqué par le contrôle de couverture géographique réservé à la gestion des rôles.
- Monnaie client : contrôle live confirmé — le déclencheur de réduction de contrat crée une écriture `credit` dans `client_monnaie_mouvements`; la vue `v_monnaie_clients` calcule le solde à partir des mouvements. La fonction privilégie `montant_paye` et utilise `montant` en repli.
- Migration appliquée : `allow_client_formula_change_from_offer_catalog`.
- Limites de validation : aucun test de modification avec un compte utilisateur autorisé ni parcours UI réel connecté n’a été exécuté dans cette intervention. La compilation et le déploiement de production doivent être confirmés avant de déclarer la livraison terminée.

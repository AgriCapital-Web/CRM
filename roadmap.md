# Livraison 4.1.1 — Harmonisation responsive globale

- [x] Afficher les tableaux en cartes compactes sur mobile, sans défilement horizontal.
- [x] Conserver les tableaux classiques sur tablette et ordinateur.
- [x] Appliquer la pagination responsive : 5 lignes mobile, 8 tablette et 10 ordinateur.
- [x] Répartir automatiquement les cartes et groupes de boutons selon la largeur disponible.
- [x] Harmoniser les sous-pages Finance : résumés contextualisés, montants compacts et actions sans doublons.
- [x] Simplifier la navigation des dossiers Mail sur mobile.
- [x] Version 4.1.1 ; manifeste 20270101-v411 ; cache PWA agricapital-crm-v169.
- [x] Aucune migration Supabase requise pour cette livraison.

# Livraison 4.1.0 — Contrôle global du PDG en Finance et Comptabilité

- [x] Accès PDG complet côté base sur les sous-ensembles financiers protégés par RLS.
- [x] Actions de modification et suppression des actions de planification budgétaire.
- [x] Suppression contrôlée des lignes budgétaires non affectées à des écritures.
- [x] Annulation traçable des commissions non payées.
- [x] Annulation des demandes de dépenses sans écriture comptable liée, en conservant les étapes de validation.
- [x] Annulation des allocations et transferts budgétaires en attente, en conservant leur historique.
- [x] Annulation sécurisée des décaissements et lots non exécutés avec événement d'audit.
- [x] Version 4.1.0 ; manifeste 20261231-v410 ; cache PWA agricapital-crm-v168.

# Livraison 4.0.5 — Fiabilisation de la connexion

- [x] Publier l'état de session, le profil actif et les rôles après validation serveur, avant la navigation.
- [x] Partager l'identifiant hydraté entre signIn et le listener Supabase.
- [x] Éviter la redirection vers /login pendant l'initialisation du contexte.
- [x] Conserver les vérifications serveur d'approbation de compte et d'activation.
- [x] Ajouter un délai maximal aux vérifications RPC post-authentification.

# Livraison 4.0.4 — Affichage des indicatifs téléphoniques

- [x] Drapeau et indicatif sur une seule ligne.
- [x] Largeur fixe adaptée au code international.
- [x] Le sélecteur de pays est exclu de la transformation des libellés des boutons d'action.
- [x] Affichage contrôlé sur les champs téléphone et WhatsApp réutilisant CountryPhoneInput.

# Livraison 4.0.3 — Boutons mobiles unifiés

- [x] Tous les boutons CRM utilisent une présentation mobile commune.
- [x] Une action seule occupe toute la largeur de sa rangée.
- [x] Deux ou trois actions se répartissent automatiquement l'espace disponible.
- [x] Retour automatique à la ligne lorsque la largeur minimale des boutons ne tient plus.
- [x] Libellés concis sur mobile, libellés complets conservés sur ordinateur.
- [x] Icônes explicites conservées avec les libellés mobiles.

# Livraison 4.0.3 — Boutons mobiles concis et fluides

- [x] Libellé mobile concis pour les boutons du composant commun.
- [x] Répartition automatique de la largeur pour une, deux ou trois actions.
- [x] Retour à la ligne uniquement lorsque la largeur minimale ou les libellés le nécessitent.
- [x] Application commune aux formulaires, dialogues et pages.

# Livraison 4.0.2 — Ergonomie mobile globale

- [x] Boutons d'action mobiles répartis sur toute la largeur disponible.
- [x] Groupes de deux ou trois boutons alignés sur une même ligne lorsque leurs libellés le permettent, avec retour automatique à la ligne si nécessaire.
- [x] Bouton « Modifier le mot de passe » pleine largeur sur mobile.
- [x] Accès rapide « Mon contrat » à côté de la photo de profil.

# Livraison 4.0.1 — Contrats personnels et validation de Direction

- [x] Calculer les mensualités PalmInvest selon les hectares dont le PI est payé, indépendamment de l'affectation technique et de la mise en terre.
- [x] Autoriser la souscription, la modification de superficie et les paiements avant attribution foncière.
- [x] Accepter les affectations techniques multi-parcelles et multi-propriétaires sans exiger une convention unique ou une série contiguë.
- [x] Synchroniser les montants client/acquisition et préserver les tarifs historiques par hectare.
- [x] Corriger la résolution des modèles officiels en signature physique et pour PalmTerroir personne morale.
- [x] Raccourcir les libellés et aligner les actions des formulaires client sur mobile.
- [x] Génération du contrat prestataire électronique à partir des données de la demande et de la signature enregistrée.
- [x] Finalisation à l'approbation du compte : signature officielle de Direction, cachet, certificat et code QR.
- [x] Conservation et visa des contrats signés physiquement téléversés.
- [x] Liaison du PDF final au compte Auth et accès personnel « Mon contrat » dans Profil, avec consultation et téléchargement.
- [x] Reprise idempotente des contrats d'une demande déjà approuvée mais non finalisée.
- [x] Version 4.0.1 ; manifeste 20261230-v401 ; cache PWA agricapital-crm-v163.

# Livraison 3.9.7

- [x] Identifier dans les traces la cause réelle : demande sans auth_user_id malgré un compte Auth déjà créé et vérifié.
- [x] Rattacher le compte Auth vérifié à la demande encore en attente avant la synchronisation du profil.
- [x] Maintenir l'approbation, l'attribution du rôle et l'activation sous validation explicite de l'administrateur.
- [x] Refuser un rattachement si la demande n'est plus en attente ou si un autre compte est déjà lié.
- [x] Version 3.9.7 ; manifeste 20261230-v397 ; cache PWA agricapital-crm-v158.

# Livraison 3.9.6 — Confirmation et approbation des comptes

- [x] Déplacer la confirmation d'identité après les champs nom et prénom.
- [x] Préserver la case cochée pendant la saisie des coordonnées et des informations non liées à l'identité.
- [x] Corriger le provisionnement Auth lors de l'approbation sans désactiver le garde-fou de sécurité.
- [x] Maintenir les profils inactifs jusqu'à l'achèvement du circuit d'approbation.
- [x] Afficher le détail serveur et l'étape de l'échec d'approbation.
- [x] Uniformiser les boutons des groupes d'actions personnalisés et des pieds de dialogue.
- [x] Version 3.9.6 ; manifeste 20261230-v396 ; cache PWA agricapital-crm-v157.

# Livraison 3.9.5

- [x] Répartir équitablement les boutons d'action sur toute la largeur.
- [x] Rechercher et installer les mises à jour automatiquement, sans action de l'utilisateur.
- [x] Recharger une seule fois après activation de la nouvelle version.
- [x] Retirer la fenêtre de mise à jour manuelle.
- [x] Précharger les ressources OCR locales hors ligne.

# Livraison 3.9.4

- [x] Afficher la couverture géographique sans attendre le choix du poste.
- [x] Restreindre le catalogue public aux rôles commercial, technicien et mobilisateur foncier.
- [x] Supprimer les toasts de réussite internes lors du choix des images.
- [x] Corriger le chemin du moteur OCR local.
- [x] Précharger contrats et ressources OCR dans le cache hors ligne.
- [x] Afficher le contrat dans une fenêtre intégrée au formulaire.

# Livraison 3.9.3 — actions de formulaires réellement responsives

- [x] Corriger la règle mobile globale qui écrasait les grilles d'actions des formulaires en une seule colonne.
- [x] Introduire une classe commune `form-actions` : ligne flexible, largeur naturelle des boutons et retour automatique uniquement si nécessaire.
- [x] Appliquer le groupe commun au formulaire de demande de compte.
- [x] Aligner les versions applicative, npm, manifeste et cache PWA sur 3.9.3.

# Livraison 3.9.2 — Harmonisation responsive des boutons et formulaires

- [x] Remplacer l'empilement vertical systématique des actions de dialogue par une ligne flexible avec retour à la ligne uniquement si nécessaire.
- [x] Uniformiser le dimensionnement des boutons dans les pieds de dialogues et de confirmations, y compris les boutons auparavant forcés en pleine largeur.
- [x] Raccourcir les libellés des actions financières les plus encombrants sans perdre leur sens.
- [x] Harmoniser les icônes automatiques des actions de mouvement et de décaissement.
- [x] Version 3.9.2 ; manifeste 20261229-v392 ; cache PWA agricapital-crm-v152.

# Livraison 3.9.1 — Largeur de la section Classement du mois

- [x] Faire occuper à la section entière toute la largeur disponible de la grille Opérations.
- [x] Dimensionner les cartes sur leur contenu et les laisser passer à la rangée suivante sans tronquer les textes.
- [x] Donner à « Zones en tête » une largeur dédiée et responsive.
- [x] Version 3.9.1 ; manifeste 20261229-v391 ; cache PWA agricapital-crm-v151.

# Livraison 3.9.0 — Formulaire de demande de compte en modal

- [x] Conserver la page de connexion comme arrière-plan.
- [x] Ouvrir le formulaire au-dessus de la connexion dans une fenêtre modale responsive.
- [x] Limiter largeur et hauteur ; défilement interne du formulaire sans débordement horizontal.
- [x] Conserver les champs et le traitement de demande existants.
- [x] Version 3.9.0 ; manifeste 20261229-v390 ; cache PWA agricapital-crm-v150.

# Livraison 3.8.9 — Ajustement automatique des cartes du classement

- [x] Adapter automatiquement la largeur des cartes aux textes et à l'espace disponible.
- [x] Supprimer les textes tronqués dans les distinctions et les zones en tête.
- [x] Garder les intitulés et indicateurs sur une seule ligne.
- [x] Version 3.8.9 ; manifeste 20261229-v389 ; cache PWA agricapital-crm-v149.

# Livraison 3.8.8 — Disposition équilibrée des sections Opérations

- [x] Restaurer la grille précédente et partager toute la largeur disponible entre les deux sections sur ordinateur.
- [x] Restaurer la disposition intérieure du classement mensuel.
- [x] Conserver l’empilement responsive sur mobile et tablette.
- [x] Version 3.8.8 ; manifeste 20261229-v388 ; cache PWA agricapital-crm-v148.

# Livraison 3.8.7 — Utilisation complète de la zone Opérations

- [x] Grille desktop limitée à deux colonnes lorsque le suivi technique est présent.
- [x] Bloc « Classement du mois » étendu sur toute la colonne droite disponible.
- [x] Suppression de la colonne vide ; disposition mobile et tablette conservée.
- [x] Version 3.8.7 ; manifeste 20261229-v387 ; cache PWA agricapital-crm-v147.

# Livraison 3.8.6 — Classement mensuel pleine largeur

- [x] Le bloc « Classement du mois » occupe toute la largeur disponible sur ordinateur.
- [x] Les quatre distinctions sont réparties sur une ligne à grand écran ; le panneau des zones conserve une colonne dédiée.
- [x] La disposition mobile et tablette reste responsive.
- [x] Version 3.8.6 ; manifeste 20261229-v386 ; cache PWA agricapital-crm-v146.

# Livraison 3.8.5 — Alignement de l’en-tête Finance

- [x] Le titre Finance & Comptabilité reste dans le flux normal, immédiatement sous l’en-tête global.
- [x] Suppression du chevauchement du bloc titre/synthèse avec le contenu en arrière-plan.
- [x] Conservation de la barre des onglets épinglée sous l’en-tête, sur mobile et ordinateur.
- [x] Version 3.8.5 ; manifeste 20261229-v385 ; cache PWA agricapital-crm-v145.

# Livraison 3.8.4 — Tarification 2027 programmée

- [x] Grille 2027 préparée pour activation automatique au 01/01/2027 à 00:00 UTC.
- [x] Versions tarifaires 2026/2027 conservées dans l’historique interne.
- [x] Historique des promotions protégé contre les modifications et suppressions.
- [x] Chaque dossier client est lié à sa version tarifaire de souscription.
- [x] Aucun changement des commissions ; Essentielle reste sans commission de recouvrement.
- [x] Version 3.8.4 ; manifeste 20261228-v384 ; cache PWA agricapital-crm-v144.

# Livraison 3.8.3 — Lanceur festif mobile compact

- [x] Sur mobile, conserver uniquement l’icône cadeau existante du lanceur flottant.
- [x] Masquer le libellé et les icônes secondaires sur mobile.
- [x] Bouton circulaire compact de 44 px ; déplacement et ouverture conservés.
- [x] Affichage desktop inchangé.
- [x] Version 3.8.3 ; manifeste 20261228-v383 ; cache PWA agricapital-crm-v143.

# Livraison 3.8.2 — Messages Mail autonomes et citations nettoyées

- [x] Un bloc distinct pour chaque message, même si un expéditeur intervient plusieurs fois (A, B, A, C, A).
- [x] Dernier message du fil sans fond coloré, quel que soit son expéditeur.
- [x] Couleurs stables appliquées aux messages précédents, y compris ceux de la boîte AgriCapital.
- [x] Suppression des préfixes de citation répétés sans supprimer le contenu cité.
- [x] Version 3.8.2 ; manifeste 20261228-v382 ; cache PWA agricapital-crm-v142.

# Livraison 3.8.1 — Conversations Mail fiabilisées

- [x] Correction des erreurs de compilation TypeScript du composant de conversation.
- [x] Messages cités présentés en blocs autonomes et ordre chronologique conservé.
- [x] Couleurs déterministes par adresse e-mail, identiques entre appareils et navigateurs.
- [x] Fond vert réservé aux messages de la boîte AgriCapital.
- [x] Date du message correctement prise en compte dans le rendu.
- [x] Version 3.8.1 ; manifeste 20261228-v381 ; cache PWA agricapital-crm-v141.

# Livraison 3.7.0 — Fiabilité des demandes de compte et maintenance

- [x] Affichage du motif exact de rejet au lieu d’un message générique.
- [x] Contrôle du périmètre géographique et du recruteur avant les dépôts de fichiers.
- [x] Nettoyage des fichiers temporaires lorsque l’envoi échoue avant enregistrement.
- [x] Erreurs structurées pour les doublons et les contraintes de données.
- [x] Catalogue public des postes indépendants lié au référentiel des rôles.
- [x] Nettoyage quotidien des fichiers temporaires orphelins de plus de 7 jours et des limites de débit expirées.
- [x] En-têtes de page et grilles adaptatives harmonisés sur les écrans mobile et desktop.
- [x] Correctifs messagerie et téléchargement des contrats validés.
- [x] Version 3.7.0 ; manifeste 20261227-v370 ; cache PWA agricapital-crm-v139.

# Livraison 3.6.3 — Formulaire de compte et harmonisation responsive

- [x] Formulaire public de demande de compte simplifié et confirmation en fenêtre dédiée.
- [x] OCR déclenché sur recto et verso.
- [x] Modes de signature électronique ou physique et dépôt du contrat signé.
- [x] Composants d’upload, sélecteurs téléphoniques et boutons responsive harmonisés.
- [x] Couverture géographique conditionnelle et bandeau KPI sticky recalé.
- [x] Version 3.6.3 ; manifeste 20261227-v363 ; cache PWA agricapital-crm-v138.

# Livraison 3.6.2 — Mot de passe de demande et activation contrôlée

- [x] Champ mot de passe + confirmation sur la demande publique.
- [x] Secret AES-GCM conservé hors du dossier de demande.
- [x] Création Auth et profil uniquement après approbation habilitée.
- [x] Mot de passe choisi réutilisé lors de l'activation.
- [x] Nettoyage du secret à l'activation ou au rejet.
- [x] Version 3.6.2 ; manifeste 20261227-v362 ; cache PWA agricapital-crm-v137.

# Livraison 3.6.2 — Mot de passe de demande et activation contrôlée

- [x] Champ mot de passe + confirmation sur la demande publique.
- [x] Secret AES-GCM conservé hors du dossier de demande.
- [x] Création Auth et profil uniquement après approbation habilitée.
- [x] Mot de passe choisi réutilisé lors de l'activation.
- [x] Nettoyage du secret à l'activation ou au rejet.
- [x] Version 3.6.2 ; manifeste 20261227-v362 ; cache PWA agricapital-crm-v137.

# Livraison 3.6.1 — Formulaires et coordonnées harmonisés

- [x] Nouveau Client : bandeau sticky unique titre + étapes, sans chevauchement.
- [x] Actions du formulaire maintenues dans le formulaire, accessibles en bas.
- [x] Téléphone principal + WhatsApp comme deux champs distincts dans les principaux formulaires.
- [x] Suppression des cases à cocher WhatsApp dans les formulaires modifiés.
- [x] Upload compact : choix natif caméra/galerie/fichiers, aperçu arrondi et sans texte.
- [x] Migration de conservation des WhatsApp existants ; champs pays/numéro ajoutés aux leads et prospects.
- [x] Version 3.6.1 ; manifeste 20261227-v361 ; cache PWA agricapital-crm-v135.

# Livraison 3.6.0 — Harmonisation globale de l’interface

- [x] Boutons partagés : icônes contextuelles seules sur mobile, icône et libellé concis sur ordinateur.
- [x] Titres CRM sur une ligne avec troncature propre ; « Demandes de compte ».
- [x] Référentiel géographique : titre et actualisation sur la même ligne.
- [x] Prix de référence barrés de manière cohérente sur PalmInvest, TerraPalm et PalmTerroir uniquement si remise réelle.
- [x] Version 3.6.0 ; manifeste 20261227-v360 ; cache PWA agricapital-crm-v134.

# Livraison 3.5.9 — Notifications et formulaire client mobile

- [x] Notifications push courtes et contextualisées : mail, message client, message interne et autres événements métier.
- [x] Compteur et expéditeur affichés sans détails techniques inutiles.
- [x] Navigation du formulaire client en icônes seules sur mobile, libellés conservés sur ordinateur.
- [x] En-tête du formulaire non sticky pour empêcher tout chevauchement avec les étapes et les champs.
- [x] Version 3.5.9 ; manifeste 20261227-v359 ; cache PWA agricapital-crm-v133.

# Livraison 3.5.7 — Finition du formulaire client

- [x] Navigation des étapes repensée pour mobile et ordinateur, sans chevauchement.
- [x] Espacements verticaux réduits dans le formulaire public et interne.
- [x] Sélection photo avec choix explicite caméra ou galerie/fichiers et prévisualisation.
- [x] Version 3.5.7 ; manifeste 20261227-v357 ; cache PWA agricapital-crm-v131.

# Livraison 3.5.6 — Bandeau, formulaire client et bibliothèque éditoriale

- [x] Références bibliques formatées en fin de message avec une puce et les espaces demandés.
- [x] Bandeau orange doré subtil, sans libellés de catégorie/type ; attribution conservée pour les pensées originales.
- [x] Photos : sélection caméra ou galerie/fichiers, aperçu et commandes sans texte visible.
- [x] Formulaire client : étapes lisibles et espaces verticaux réduits.
- [x] Bibliothèque : messages originaux AgriCapital et Inocent KOFFI, sans fausses citations de personnalités externes.
- [x] Version 3.5.6 ; manifeste 20261227-v356 ; cache PWA agricapital-crm-v130.

# Livraison 3.5.4 — 27 décembre 2026 · Refonte des cartes et en-tête

- Harmonisation compacte des cartes de toutes les pages CRM et de Paramètres, responsive.
- Intégration de L’Instant Inspiration dans l’en-tête mobile et ordinateur ; hauteurs et positions sticky adaptées.

# Livraison 3.5.3 — 27 décembre 2026 · Réconciliation Mail et rendu des citations

- Liste IMAP par UID, recherche par destinataire et affichage par défaut de tous les messages reçus.
- Action de réconciliation : copie non destructive des messages retrouvés dans les dossiers d’archives vers INBOX/Envoyés et restauration des envois CRM stockés en base.
- Citations Gmail/Outlook préservées par le filtre HTML et affichées dans des blocs séparés.
- Logo de signature corrigé pour les nouveaux et anciens messages.
- Version 3.5.3.

# Livraison 3.5.2 — 27 décembre 2026 · Historique Mail et signature unique par conversation

- Historique des échanges : messages cités séparés visuellement, attribution conservée et marqueurs `>` retirés uniquement du rendu ; contenu source préservé.
- Rendu HTML et texte responsive, adapté aux écrans mobiles et sans défilement horizontal.
- Signature automatique : conservée sur le premier envoi du fil ; supprimée des réponses suivantes si un envoi antérieur au même correspondant et au même objet est retrouvé dans Envoyés. Les nouveaux échanges indépendants et transferts gardent leur signature.
- Version 3.5.2, manifeste 20261227-v352 et cache Service Worker agricapital-crm-v126. Aucune migration Supabase ; aucun déploiement de production.

# Livraison 3.5.1 — 26 décembre 2026 · Lien commun de réunion

- Un seul lien court par réunion, visible et copiable dans le formulaire, l’agenda et la salle de réunion ; partage possible par tous les participants.
- Route publique `/r/:roomId` et fonction Supabase dédiée ; les liens invités historiques restent compatibles.
- Version synchronisée : 3.5.1 ; manifeste 20261226-v351 ; cache Service Worker agricapital-crm-v125.

# Livraison 3.5.0 — 26 décembre 2026 · Ajustements ciblés du tableau de bord

- Performance par zone : retour aux graphiques horizontaux indépendants, chacun défilant de gauche à droite ; le code régional reste directement sous sa barre. Suppression de la liste récapitulative des codes et noms.
- Classement du mois : deux colonnes sur ordinateur, avec les quatre classements en pile à gauche et les quatre zones en tête en pile à droite. Présentation mobile inchangée.
- Données, calculs, classements, permissions et schéma Supabase inchangés ; aucune migration requise.
- Version synchronisée : 3.5.0 ; manifeste 20261226-v350 ; cache Service Worker agricapital-crm-v124.

# Livraison 3.4.9 — 26 décembre 2026 · Ergonomie CRM, acquisitions, finances et réunions

- Lignes clients en retard renforcées visuellement ; clients suspendus exclus du calcul des retards.
- Barres d’actions des pages épinglées sous l’en-tête CRM.
- Indicateurs clients, leads, plantations, équipes et finances compactés et mieux répartis.
- Documents partagés consultables dans la salle de réunion ; fermeture et navigation corrigées.
- Catalogue des offres réorganisé pour éviter les chevauchements.

# Livraison 3.4.8 — 26 décembre 2026 · Bibliothèque Inspiration 50/50 et fiabilisation des dépendances

- Bibliothèque active équilibrée : 300 messages originaux AgriCapital et 300 contenus de référence documentés.
- 262 repères de lecture non verbatim ajoutés autour de 22 personnalités et traditions documentées ; 10 citations et 28 passages bibliques référencés.
- Administration de « L’Instant Inspiration » étendue au type « Repère de lecture ».
- Verrou npm corrigé : versions publiées et overrides ciblés pour les dépendances tierces.

# Livraison 3.4.1 — 26 décembre 2026 · Ajustements de l’interface du tableau de bord

- [x] Classement du mois : cartes pleine largeur, libellés horizontaux, colonnes côte à côte uniquement sur les grands écrans.
- [x] Graphiques de performance par zone raccourcis à 96 px.
- [x] Signature de la barre latérale réduite d’un niveau sur ordinateur.
- [x] Version 3.4.1 synchronisée ; manifeste 20261226-v341 ; Service Worker v116.

# Livraison 3.4.0 — 26 décembre 2026 · Performance par zone, client référent et bonus de référencement

- Performance par zone : toutes les régions du référentiel.
- Client référent à l'étape 1 et bonus de référencement paramétrable (Offres > Bonus référencement).

# Livraison 3.3.9 — 26 décembre 2026 · Corrections clients, finances et expérience Nouvel An

- [x] Compte à rebours : années précédentes en blanc, seul le dernier chiffre de l’année célébrée en or ; logos abaissés et textes aérés.
- [x] Leads et Prospects : recherche sous le titre sur ordinateur, champ compact et export CSV à droite.
- [x] Finances : cartes indicateurs sur une seule rangée desktop ; classement mensuel à gauche et zones en tête à droite.
- [x] Retards : calcul depuis les échéances et soldes, coloration progressive sur 30 jours et recalcul quotidien par pg_cron.
- [x] Paiements : Djaha KOUAME et Gnaore réintégrés selon leurs données financières ; paiements sans acquisition signalés « Paiement à rattacher ».
- [x] Messagerie client en blanc sur en-tête vert ; session CRM préservée lors d’un refus du service Mail.
- [x] PalmTerroir : prix comptant supprimé ; total à crédit calculé automatiquement ; données de prix comptant supprimées des formules PalmTerroir.
- [x] Version 3.3.9 synchronisée ; manifeste 20261226-v339 ; Service Worker v113.

# Livraison 3.3.8 — 26 décembre 2026 · Validation et affichage

- [x] Paiement initial automatiquement validé avec la vente ; commission d’acquisition générée et recalcul du portefeuille.
- [x] AC_C000013 : 90 700 FCFA validés ; commission de 10 000 FCFA attribuée à Éric Dido.
- [x] Cartes de validation compactes sur deux colonnes, libellés sur une ligne y compris sur mobile.
- [x] Popup du Nouvel An pour tous ; aperçu PDG unique v10 ; année en or et contenu des vœux dégagé du logo sans scroll.
- [x] Version 3.3.8 synchronisée ; manifeste 20261226-v338 ; Service Worker v111.

# Livraison 3.3.7 — 26 décembre 2026 · Ergonomie, messagerie et sauvegarde portable

- [x] Cartes KPI compactes et responsives dans Finance, Paiements, Rémunération, Portefeuilles, Parcelles et Plantations.
- [x] Messagerie client/interne : expéditeur nominatif, prévisualisation des médias, téléchargement, éditeur pleine largeur et aperçus de liens.
- [x] Expéditeur central intégré à Notifications → Paramètres ; aperçu PDG du Nouvel An v9 et espacement du logo corrigé pour tous.
- [x] Sauvegarde PostgreSQL complète hebdomadaire et formats de reprise SQL, dump natif, CSV et JSON ; secrets SMTP/DB à configurer une fois.
- [x] Version 3.3.7 synchronisée ; Service Worker v110 ; manifeste 20261226-v337.

# Livraison 3.3.6 — 26 décembre 2026 · Résilience PWA et Nouvel An

- [x] Récupération contrôlée après échec d’un import dynamique, sans effacement des données.
- [x] Conservation des caches des deux versions précédentes et repli sur les anciens chunks si nécessaire.
- [x] Expérience Nouvel An 2027 : décompte 2021 à 2027 (3 secondes), feux d’artifice (5 secondes), vœux animés.
- [x] Aperçu unique réservé au rôle PDG avant le 1er janvier ; affichage général du 1er au 10 janvier.
- [x] Version 3.3.6 synchronisée ; Service Worker v109 ; manifeste 20261226-v336.
- [ ] Contrôle Supabase Preview : réconcilier l’historique des migrations avant toute opération, sans rejeu massif ni db push global.

# Livraison 3.3.5 — 26 décembre 2026 · Hyperliens enrichis et fiabilisation

- [x] E-mails : lier une sélection précise sans remplacer le texte affiché par l’adresse cible.
- [x] Messagerie client et échanges internes de l’espace de travail : composition et modification en texte enrichi, avec rendu HTML assaini.
- [x] Éditeur e-mail : préserver la sélection lors de l’insertion d’un lien sur ordinateur et sur mobile.
- [x] Tableau de bord : corriger le type des superficies de plantation exploitées dans les classements mensuels.
- [x] Version 3.3.5 : paquet npm, verrou npm, code applicatif, README, manifeste PWA, URL de manifeste, Service Worker v108, changelog et feuille de route synchronisés.
- [x] TypeScript, ESLint, tests automatisés, build Vite et déploiement Vercel READY sur https://app.agricapital.ci.
- [ ] Contrôle Supabase Preview : réconcilier séparément l’historique des migrations distantes et locales avant toute opération de migration ; aucun `db push` global ni rejeu en bloc.

# Livraison 3.3.4 — 26 décembre 2026 · Performance régionale et gouvernance foncière

- [x] Acquisition : indicateur En retard et statistiques Clients/Superficie alignées sur une ligne.
- [x] Leads et Prospects : cartes compactes en ligne, séparateur de catégorie, actions courtes et export horizontal.
- [x] Tableau de bord : Prévisionnel, trois classements régionaux autonomes, Diaspora pilotée par l’activation du district dans Paramètres et section Offres officielles.
- [x] Conventions foncières : six cartes, tableau des parcelles, archivage réversible et déclaration documentée de litige.
- [x] Migration Supabase : colonnes d’archivage, table de litiges, index et politiques RLS limitées au périmètre autorisé.
- [ ] Validation finale CI, tests fonctionnels des actions foncières et déploiement de production.

# Livraison 3.3.3 — 25 décembre 2026 · Ergonomie et messagerie

- [x] Leads et Prospects : valeurs en ligne avec les libellés et anneau de conversion.
- [x] Actions alignées : icônes distinctes sur mobile, icône + libellé sur ordinateur.
- [x] Export CSV dans le groupe des cases Lead/Prospect, sans section supplémentaire.
- [x] Acquisition : Clients et Superficie présentés en libellés/valeurs sur une même ligne.
- [x] Messagerie client et interne : appui prolongé, copier, modifier, supprimer, transférer vers plusieurs destinataires.
- [x] Modification limitée à 10 minutes et vérifiée côté base ; suppression logique, politiques de lecture/écriture préservées.
- [ ] Build CI et déploiement de production à confirmer après commit final.

## Livraison 3.3.2 — 25 décembre 2026 · Tableau de bord financier et agricole

- Les six cartes métier restent en haut ; les montants encaissés et à encaisser sont retirés de ces cartes et intégrés au bloc Finances.
- Le bloc Finances rassemble le CA prévisionnel, les encaissements validés, le solde restant à encaisser et un anneau de recouvrement coloré selon le pourcentage. Les trois mois du trimestre affichent des barres de progression encaissé / écart.
- Foncier & plantations affiche désormais la superficie réellement plantée. Calcul anti-chevauchement : somme des surfaces plantées par parcelle, plafonnée à la surface physique de la parcelle.
- Vérification Supabase : 14 plantations ; surface brute déclarée 14,5 ha ; une parcelle portait 5 ha cumulés pour 4 ha physiques. Surface plantée nette après plafonnement : 13,5 ha.
- Classements mensuels rétablis : meilleure équipe, meilleure zone, meilleur commercial et meilleur technicien. Les équipes commerciales ne reçoivent que les ventes et les équipes techniques que les interventions ; repli sur le dernier mois actif si le mois courant est vide.
- Aucun changement de schéma Supabase requis : surface_reellement_plantee et parcelles.surface_totale_ha sont déjà présents. Aucune donnée métier n’a été modifiée.
- Version synchronisée : 3.3.2 dans le paquet, verrou npm, code applicatif, manifeste, URL du manifeste, Service Worker, README, changelog et feuille de route. Cache PWA : agricapital-crm-v104 ; URL manifeste : 20261225-v332.

## Livraison 3.3.1 — E-mail centralisé et consentement client — 25 décembre 2026

- Boîte centrale infos@agricapital.ci indépendante des connexions de messagerie des équipes, avec secret SMTP chiffré.
- Réinitialisation des mots de passe internes par SMTP central.
- Notifications e-mail clients refusées par défaut et autorisées uniquement après accord explicite consigné dans le dossier client.
- SMS, WhatsApp et notifications in-app inchangés.

# Livraison 3.3.0 — Tableau de bord et versionnement — 25 décembre 2026

- Les six actions rapides précèdent les indicateurs ; sur mobile, icônes visibles sur une rangée et libellés masqués.
- Huit cartes KPI au maximum, quatre colonnes par rangée sur écran large. Libellés raccourcis et montants importants condensés en millions avec deux décimales.
- Version 3.3.0 synchronisée dans package.json, package-lock.json, appVersion, manifeste PWA, index.html, Service Worker, changelog et documentation.
- Cache PWA renouvelé à agricapital-crm-v102 ; URL du manifeste : 20261225-v330.

# Livraison 3.2.9 — Superficies foncières réelles et notifications Push — 24 décembre 2026

- Source de vérité des hectares affectés : affectations acquisition_lots, attributions bénéficiaires et lots historiques, dans cet ordre. Le restant est max(0, superficie contractuelle active - superficie affectée) ; les valeurs historiques de métadonnées ne pilotent plus l'affichage.
- Pour AC_C000008, la fiche, l'acquisition et le contrat portent 1 ha ; le lot affecté porte 1 ha et le restant affiché doit être 0 ha.
- Le Push n'est plus créé automatiquement au chargement ; les abonnements existants sont resynchronisés. Une indisponibilité du service navigateur ne produit plus de toast d'échec répétitif.
- Identité PWA alignée sur AgriCapital 360 (id: /), version 3.2.9 et cache agricapital-crm-v101.

# Correctif Mail approfondi — Envoyés et synchronisation stable — 23 décembre 2026

- Cause de l'objet absent : l'interface « Envoyés » affichait encore la liste IMAP seule et ignorait l'historique SMTP déjà récupéré depuis `mail_scheduled_messages`. Elle utilise désormais la fusion `visibleSentHistory` et ouvre le détail adapté à la source (historique SMTP ou message IMAP).
- Les messages CRM affichent l'objet, les destinataires, l'aperçu du corps, la date et l'état de distribution ; les messages envoyés hors CRM restent chargés depuis le dossier IMAP réel du serveur.
- Détection du dossier Envoyés renforcée par l'attribut IMAP standard `\\Sent`, en complément des noms usuels/localisés. La source MIME est analysée pour récupérer l'objet et l'aperçu même si l'enveloppe IMAP est incomplète.
- Cause du rechargement répétitif : `loadFolders` dépendait de `localDraftId`, bien que cette valeur ne soit pas utilisée par la fonction. La synchronisation d'un brouillon local changeait donc l'identité de `loadFolders`, relançait l'effet de chargement général et répétait dossiers/messages/files. Cette dépendance inutile est supprimée ; les chargements automatiques ne se relancent plus à chaque mise à jour de brouillon.
- Version conservée strictement à **3.2.7** ; aucun nouveau numéro de version créé. Cache PWA renouvelé à `agricapital-crm-v96`.
- Aucun changement de schéma Supabase ni suppression de données. Le contenu historique IMAP/SMTP est lu, pas effacé.

# AgriCapital CRM — feuille de route opérationnelle et mémoire durable
- Historique « Envoyés » : fusion de l’historique SMTP conservé en base avec les messages IMAP historiques, filtré par boîte ; l’objet est relu depuis l’en-tête MIME quand l’enveloppe IMAP est incomplète.

**Dernière mise à jour : 24 décembre 2026 — version 3.2.9**  
**Référence à lire avant tout nouveau travail : ce document et le fichier `AGENTS.md`.**

# Livraison 3.2.7 — Connexion par e-mail et répondeur maîtrisé — 23 décembre 2026

- Version de référence corrigée et synchronisée : \`package.json\`, les deux entrées racine de \`package-lock.json\`, \`src/lib/appVersion.ts\`, le manifeste PWA, l'URL de manifeste dans \`index.html\` et le Service Worker.
- Cache PWA renouvelé de \`agricapital-crm-v94\` à \`agricapital-crm-v95\` ; URL de manifeste alignée sur \`20261223-v327\`.
- Tests de version renforcés : ils vérifient la cohérence entre paquet, verrou, code applicatif, manifeste, URL de manifeste et Service Worker sans figer la version courante. L'ancien test de routage contractuel qui imposait encore 3.2.3 est lui aussi corrigé ; la progression 3.2.6 → 3.2.7 est couverte.
- Correction du littéral IMAP \`\\Seen\` dans les trois opérations de lecture/marquage afin de supprimer les erreurs ESLint \`no-useless-escape\` qui bloquaient le build Vercel.
- La résolution de connexion déduplique les lignes de profil par compte utilisateur ; les e-mails principal et secondaire pointent vers l’adresse canonique Auth, sans relâcher le contrôle du mot de passe, du statut actif ni des rôles.
- Migration Supabase versionnée : \`20261223190000_resolve_login_email_profile_aliases.sql\`.
- Le répondeur automatique classe les messages avant réponse et ignore les notifications, promotions, listes, messages automatisés, adresses internes et expéditeurs de type no-reply / bounce / postmaster.
- Vérification DNS du domaine expéditeur (MX ou A/AAAA) avant tout envoi automatique ; les domaines sans service de messagerie valide sont ignorés.
- Feuille de route, README et journal des versions alignés sur la livraison 3.2.7. Publication à confirmer après build Vercel READY et contrôle du domaine de production.


Ce document consolide les décisions et règles AgriCapital présentes dans le contexte projet accessible, les changements déjà appliqués et les dossiers en attente. Il sert de mémoire durable entre conversations et entre assistants. Il ne prétend pas reconstituer des conversations historiques qui ne seraient pas accessibles dans le contexte courant. Toute nouvelle décision confirmée doit être ajoutée ici, sans effacer les décisions antérieures encore valides.

## Préparation 3.1.9 — amélioration des appels audio/vidéo — 17 décembre 2026

La version 3.1.9 est intégrée sur `main`. Les migrations d'appels, de partage de fichiers et d'invitations de réunion sont appliquées sur Supabase ; le déploiement de publication 3.1.9 a été vérifié READY sur Vercel.

### Changements préparés
- `IncomingCallOverlay.tsx` reçoit le nom et le chemin de photo de l'appelant depuis les notifications Realtime et Web Push ; la photo est résolue via le bucket privé `photos-profils`.
- `internal-call-push` ajoute le nom, l'identifiant du profil et la photo de l'appelant dans le payload Push.
- Migration `20261217103000_internal_call_caller_identity.sql` : le trigger de notification interne enregistre l'identité du profil appelant dans `notifications.data`.
- `InternalMeetingRoom.tsx` résout les photos des participants avec les URL signées et passe la salle en plein écran.
- `InternalMeetingRoom.tsx` permet aussi le partage de documents via un bucket privé (25 Mo maximum par fichier), avec accès réservé aux membres acceptés de la réunion ; les annotations collaboratives sont diffusées aux autres participants. Les réactions, la main levée, le partage d'écran et les commandes de modération déjà présentes sont conservés.
- `InternalCallRoom.tsx` centre l'appel audio, affiche l'appel vidéo en plein écran, ajoute le contrôle haut-parleur et informe l'appelant d'un refus avec une tonalité occupé courte.
- Les fonctions déjà présentes dans la salle de réunion restent disponibles : partage d'écran, réactions emoji, main levée, contrôle micro/caméra par l'organisateur, liste des participants et sortie individuelle. La fin pour tous reste réservée à l'organisateur.
- `package.json`, `package-lock.json`, `public/manifest-crm.json`, `src/lib/registerAppServiceWorker.ts` et `public/sw.js` sont alignés sur 3.1.9.

### Éléments encore non réalisés / à valider
- Invitations de nouveaux participants pendant un appel avec notification/sonnerie individuelle et acceptation pour rejoindre la salle.
- Invitations de nouveaux participants pendant l'appel avec notification/sonnerie individuelle et acceptation pour rejoindre la salle.
- Vérifier la logique d'appel à deux : refus et raccrochage propagés immédiatement dans les deux sens ; tonalité et fermeture après refus.
- Tests sur deux comptes et appareils réels, TypeScript, lint, Vitest et build complet.
- Les tests interactifs sur deux appareils réels restent à réaliser ; ne pas déclarer les appels et invitations validés sur appareils tant que ces essais ne sont pas effectués.



## Correctifs complémentaires 3.1.9 — formulaires collaborateurs et contrats clients — 17 décembre 2026

- Le formulaire collaborateur synchronise désormais les sélecteurs Relation RH, Département et Équipe et persiste les champs departement_geo_id et sous_prefecture_id lors de la modification.
- Le contrôle du trop-perçu client lit montant_paye avant de se rabattre sur montant.
- La fonction private.record_client_contract_surface_credit() a été corrigée dans la migration 20261217140000_client_contract_credit_use_actual_paid_amount pour calculer la monnaie sur les encaissements effectifs.
- La fiche client conserve l'offre d'origine ; la formule et la superficie restent modifiables selon les tarifs figés dans l'instantané contractuel. Les déclencheurs existants assurent la propagation vers l'acquisition et l'enregistrement du crédit de monnaie.
- La validation interactive des parcours de modification avec des comptes autorisés et des appareils réels reste requise ; les contrôles CI de la publication précédente ne remplacent pas ces essais.

## 0.00. Refonte AgriCapital 360 — plan en 3 phases (décidé le 10 décembre 2026)

**Nom officiel du module : AgriCapital 360** (le nom « Connect » est abandonné). Référence visuelle : module LT GROUP Communication (ltgroup-ci.com/mail, /agenda, /reunion, /workspace, /drive), à égaler et dépasser en clarté, modernité et responsive.

**Adresses directes conservées** (chaque adresse ouvre AgriCapital 360 sur le bon module, barre des 8 modules toujours visible) :
`/agenda` Agenda & pilotage · `/messages` Messages internes · `/organisation` Organisation · `/rh` Suivi RH · `/mail` Mail professionnel · `/drive` (et `/workspace`) Documents & édition · `/budgets` Planification & budgets · `/intelligence` Centre de décision. `/visio` et `/reunions` ouvrent l'agenda. `/connect` reste un point d'entrée technique (liens d'appel et notifications existants), à ne plus afficher.


### Point de contrôle après livraison du 10 décembre 2026 — reprise des trois phases
- La livraison précédente (commit c26cdbc3, production READY) n'achève pas les trois phases. Ce contrôle distingue les éléments présents dans le code des validations réellement faites.
- Phase 1 : l'en-tête AgriCapital 360 possède déjà huit onglets courts avec icônes, libellés et défilement horizontal tactile. Le contrôle visuel réel sur téléphone et ordinateur reste ouvert ; ne pas déclarer la phase close avant ce contrôle.
- Phase 2 : Mail présente une disposition trois volets sur grand écran et accepte le dépôt de pièces jointes ; l'Agenda contient les vues Jour, Semaine, Mois et Liste (ainsi que Trimestre, Semestre et Année) ; la salle d'appel contient une sonnerie Web Audio. Le Drive possède un import et un téléchargement de fichiers stockés, mais la revue du classement en dossiers et de l'aperçu natif PDF/images reste à faire. Le parcours mobile de lecture Mail, les rappels Agenda et les appels entre deux comptes/appareils doivent être testés réellement.
- Phase 3 : les tableaux RH et Budgets utilisent le composant partagé ; les listes Fiches de poste et Activités de l'espace Organisation sont maintenant présentées avec le tableau partagé (recherche, export CSV, pagination). L'organigramme reste une représentation hiérarchique. Le Centre de décision et les permissions doivent encore être vérifiés sur les profils concernés.
- État : phases 1, 2 et 3 toujours ouvertes. Les cases ne sont à cocher qu'après vérification du code et du parcours ; un build réussi seul ne valide pas l'expérience.

### Phase 1 — Socle et épuration (en cours)
- [x] Adresses directes servies par AgriCapital 360 au lieu de redirections vers `/connect`.
- [x] Barre des 8 modules visible sur chaque adresse ; changer de module change l'adresse.
- [x] Suppression des cartes d'indicateurs et graphiques des onglets (composant `TabInsights` supprimé).
- [x] Suppression des textes d'aide dans les fenêtres Nouvelle réunion / Nouvelle conversation et la messagerie.
- [x] En-tête AgriCapital 360 unifié (icônes + libellés courts, ruban tactile mobile) façon LT GROUP.
- [ ] Validation visuelle réelle de cet en-tête et des huit modules sur ordinateur et téléphone.
- [ ] Contrôle visuel mobile et ordinateur de chaque module.

### Audit correctif approfondi — 10 décembre 2026
- Écarts confirmés dans le code : onglet Visioconférence ajouté à tort comme neuvième module ; alias `/workspace` relié à Organisation au lieu de Documents & édition (Drive) ; anciens chemins `/espace-travail`, `/espace-travail-360`, `/espace-rh-360` et `/planification-budgetaire` qui repassaient par `/connect` ; libellés de la barre masqués sur les écrans inférieurs à XL ; le module RH dépendait uniquement de la permission Messagerie alors que le catalogue prévoit des permissions RH dédiées.
- Correctifs préparés dans la branche `fix/agricapital360-deep-cleanup-phase1` : retour à huit modules ; visioconférence intégrée au parcours Agenda ; normalisation des alias ; sélection du premier module réellement autorisé ; ruban tactile avec libellés visibles sur mobile ; accès RH aligné sur les droits RH existants (`hr.view`, `hr.manage_staff_records`, `hr.manage_absences`, `system.manage_hr`) ; droits RH de gestion pris en compte dans les deux espaces RH/Organisation ; suppression du double espacement supérieur en mode intégré pour Budgets ; conteneurs RH et Centre de décision sécurisés contre les débordements horizontaux.
- Les contrôles de rendu réel sur appareils ne sont pas encore validés. Ne pas cocher la phase 1 avant TypeScript, tests, build, revue des huit routes et contrôle mobile/ordinateur.


### Reprise corrective des phases 1 à 3 — 10 décembre 2026
- Confirmation : le plan comporte bien trois phases. La phase 1 n'est pas déclarée terminée tant que le contrôle visuel réel sur ordinateur et téléphone n'est pas effectué. Les phases 2 et 3 restent ouvertes jusqu'à validation fonctionnelle complète.
- Correction de séparation des espaces : le module Organisation ne présente plus les onglets Agenda et Tâches ; ces fonctions relèvent de l'Agenda central AgriCapital 360, qui conserve son calendrier et ses vues Jour, Semaine et Mois. Ajout de la vue Liste.
- Navigation AgriCapital 360 : libellés raccourcis et homogènes (Agenda, Messages, Organisation, Suivi RH, Mail, Drive, Budgets, Décision), avec libellés accessibles complets conservés dans les attributs d'accessibilité.
- Menu latéral principal : les libellés Mon Espace, Paramètres et Déconnexion restent visibles sur mobile.
- Drive : libellé de l'espace clarifié et import de fichiers par glisser-déposer ajouté à l'outil bureautique, en complément du bouton d'import.
- Mail : la mise en page trois volets est conservée ; le dépôt direct de pièces jointes dans la zone de rédaction est ajouté.
- Budgets et RH : les tableaux concernés utilisent le composant partagé avec recherche, export CSV et pagination.
- À poursuivre impérativement : revue fonctionnelle des trois volets Mail, sonnerie et salle d'appel, calendrier et rappels, aperçu et stockage Drive ; migration des listes métier Organisation/RH vers le tableau partagé selon les cas d'usage ; contrôle des permissions et états vides/erreurs ; tests TypeScript/lint/tests/build ; contrôle visuel réel mobile/ordinateur ; déploiement et vérification de app.agricapital.ci.

### Phase 2 — Communication et collaboration
- Mail : 3 volets (dossiers / liste / lecture), lecture séquentielle sur mobile, rédaction en fenêtre, pièces jointes par glisser-déposer, sans iframe à double défilement, session persistante.
- Messages et appels : style WhatsApp Web, nom « Prénom NOM », vraie sonnerie, salle d'appel plein écran.
- Agenda : vues Mois/Semaine/Jour/Liste, création en fenêtre, lien visio et invité externe, alertes sonores.
- Documents/Drive : dossiers clairs, aperçu PDF/images, dépôt par glisser-déposer, recherche.

### Phase 3 — Organisation, RH, budgets, décision
- Organisation et RH : tableaux `@/components/ui/table` (recherche, export, pagination), saisies en fenêtre ou panneau.
- Budgets : montants sans retour à la ligne, saisie en fenêtre, aucun graphique superflu.
- Centre de décision : synthèse essentielle et alertes, sans texte explicatif.
- Fin : TypeScript, build, un seul commit de livraison, un seul déploiement, mise à jour de ce document.

## 0.0. Livraison 2.1.8 — travaux complémentaires appliqués, publication non confirmée

**État au 8 décembre 2026 — branche `feat/calls-mobile-data-integrity`.**

### Appels audio/vidéo et notifications Push
- Deux actions distinctes sont disponibles dans l'en-tête d'une conversation : appel audio et appel vidéo.
- Le type d'appel est inscrit dans le message d'invitation, transmis à l'écran d'appel et conservé dans le lien d'ouverture depuis une notification.
- Le signalement WebRTC entre collaborateurs s'appuie sur le canal Realtime de la salle ; l'appel audio ne demande que le microphone, l'appel vidéo demande microphone et caméra.
- Le bouton d'activation Push crée l'abonnement navigateur à partir de la clé VAPID publique et l'enregistre via la fonction Edge `push-subscriptions`, après authentification de l'utilisateur.
- Le déclencheur `notify_internal_message` émet une notification pour chaque autre participant actif et ajoute l'événement à la file de diffusion. Le lien d'appel comprend maintenant `call_room_id` et `call_type`.
- Le Service Worker affiche les appels entrants avec notification persistante et vibration lorsque le navigateur le permet.
- Contrôles de production : clés VAPID publique et privée configurées ; fonctions Edge `push-subscriptions`, `notification-dispatch` et `notification-cron` actives ; ordonnanceur de notifications actif chaque minute. 8 abonnements Push actifs sur 21 enregistrements au dernier contrôle. Le répartiteur Web Push de l'espace de travail est également actif avec un cron toutes les cinq minutes.

### Dashboard et pagination
- Création de `public.crm_dashboard_kpis()`, fonction SQL agrégée en `SECURITY INVOKER`, exécutable uniquement par `authenticated`. Les indicateurs principaux (clients, prospects, encaissements, retards, hectares, plantations, propriétaires, parcelles et services indépendants) sont calculés côté PostgreSQL.
- Le Dashboard appelle ce RPC et utilise ses indicateurs agrégés, tout en conservant les jeux de données nécessaires aux graphiques et classements.
- Les requêtes de données du Dashboard sont maintenant parcourues par lots de 1 000 lignes avec `range` côté serveur, au lieu de dépendre d'une réponse PostgREST non paginée.
- Le RPC a été exécuté avec un contexte utilisateur de test ; il a renvoyé les agrégats attendus sans erreur SQL.

### Migrations associées
- `20261208130000_internal_call_push_type_and_delivery.sql`
- `20261208130100_create_crm_dashboard_kpis_rpc.sql`

### Vérifications encore requises avant publication
- [ ] CI sur le dernier commit de cette série : TypeScript, tests et build de production.
- [ ] Test réel entre deux comptes collaborateurs : appel audio, appel vidéo, acceptation, refus, micro/caméra et fermeture.
- [ ] Test réel de réception Push sur un appareil nouvellement abonné, puis navigateur/PWA en arrière-plan et fermé. Les abonnements déjà actifs restent limités à 8/21.
- [ ] Vérifier les chiffres du RPC avec un compte de chaque profil de permissions et comparer les KPI à la page actuelle.
- [ ] La pagination par lots protège les lectures PostgREST contre les limites de page ; elle ne remplace pas encore une pagination interactive par pages sur chaque tableau métier.
- [ ] Fusionner en un seul commit de livraison, déployer Vercel et contrôler la version réellement servie sur `app.agricapital.ci`.

## 0. Livraison 2.1.5 — déployée en production

### Modifications intégrées dans la branche de livraison
- Réunification du canal WebRTC : les invités externes rejoignent désormais le même canal que les collaborateurs de la réunion et apparaissent dans la grille vidéo et la liste des participants.
- Mise en place du signal d'appel entrant, de la sonnerie, de l'acceptation et du refus dans l'espace interne.
- Synchronisation des états micro/caméra entre l'invité et les participants internes.
- Alerte navigateur lors d'un appel entrant lorsque l'autorisation de notification est déjà accordée.
- Restauration automatique des abonnements push existants après disponibilité du service worker.
- Intégration du répartiteur `workspace-push-dispatch` dans le cron de notification central.
- Correction CSS des libellés de formulaires : les mots doivent revenir à la ligne sans se casser caractère par caractère.
- Le journal récent est actualisé via le RPC sécurisé plutôt que par un abonnement direct à la table inaccessible.
- Le résumé global est limité à l'action et au module ; les libellés sensibles ne sont visibles que dans l'historique détaillé autorisé.
- Version applicative préparée en 2.1.5 et cache PWA renouvelé.

### Modifications appliquées sur Supabase production
- Extension des déclencheurs d'audit : 76 tables publiques disposent d'un déclencheur de traçabilité.
- Les détails bruts restent dans `admin_audit_logs`, tandis que le journal visible expose des libellés métier et des informations limitées.
- L'exécution RPC de `activity_journal_capture_audit` est retirée aux rôles `anon` et `authenticated`.
- La fonction Edge `notification-cron` est active en version 87.
- Le cron `agricapital-notification-automation` est actif chaque minute.
- Test du répartiteur collaboratif : réponse HTTP 200, file d'attente vide au moment du contrôle.
- 837 entrées étaient présentes dans `activity_journal` au dernier contrôle.

### Résultats de validation et livraison
- TypeScript : validé.
- Tests : 22 réussis sur 22, sur 6 fichiers.
- ESLint : 0 erreur et 3 011 avertissements dans le dépôt.
- Vite : 3 989 modules transformés, build terminé.
- Déploiement Vercel : READY, version 2.1.5, commit `e5b4773`.
- Domaines associés : `app.agricapital.ci` et `verify.agricapital.ci`.

### Tests réels restant nécessaires
- [ ] Tester un appel invité vers collaborateur avec deux appareils et vérifier sonnerie, accepter, refuser, audio et vidéo.
- [ ] Tester l'état micro/caméra dans les deux sens pendant un appel client.
- [ ] Tester les notifications push sur un appareil abonné, puis navigateur fermé et PWA fermée.
- [ ] Réactiver les abonnements push sur les appareils qui ne sont pas encore actifs : 8 abonnements actifs sur 21 enregistrés au dernier contrôle.
- [ ] Parcourir visuellement chaque formulaire sur mobile, tablette et ordinateur ; la correction CSS générale ne remplace pas cet audit visuel.
- [ ] Confirmer l'historique paginé avec un compte autorisé et vérifier les restrictions avec un compte non autorisé.

## 0. Livraison 2.1.4 — état au 7 décembre 2026

### Modifications intégrées dans la branche de livraison
- La route `/messagerie` est restaurée vers la messagerie client dédiée ; elle ne redirige plus vers la messagerie interne.
- Les catégories de dépenses couvrent notamment l'achat/renouvellement de noms de domaine, le loyer/bail et la mécanique/réparation des engins.
- Le bandeau du tableau de bord a été simplifié.
- Les appels internes diffusent l'état du micro et de la caméra ; l'interface peut afficher l'état distant.
- Un composant d'activité récente présente les cinq dernières actions dans l'espace CRM.
- La page de traçabilité utilise des libellés métier et un accès aux détails soumis à la permission `parametres.view_audit`.
- La table `activity_journal`, ses fonctions de consultation et son déclencheur depuis `admin_audit_logs` sont ajoutés par la migration `20261207100000_crm_activity_journal_readable_traceability.sql`.
- L'ordonnanceur `agricapital-notification-automation` est vérifié en production avec la fréquence `* * * * *`.
- La version applicative, le manifeste PWA, les références d'assets et le cache du service worker sont préparés pour 2.1.4 (`agricapital-crm-v59`).

### Vérifications et limites connues
- Les workflows GitHub Actions de qualité CRM, synchronisation et contrôle des droits Data API ont réussi sur la révision `38615dbaadae33fc830a1ba8640e6df15e098c03`, avant les commits de version 2.1.4. Une nouvelle exécution est requise sur le commit final 2.1.4.
- Le dernier déploiement de production confirmé avant cette livraison était 2.1.2. La version 2.1.4 ne doit être annoncée en production qu'après fusion, déploiement Vercel READY et contrôle du domaine `app.agricapital.ci`.
- Les abonnements push constatés en base ne sont pas tous actifs. Les notifications hors application dépendent d'un abonnement actif par navigateur/appareil.
- Le journal reprend les événements déjà enregistrés dans `admin_audit_logs`. Il ne couvre pas automatiquement chaque action de chaque module tant que les événements métier concernés ne sont pas raccordés à la journalisation centrale.
- L'historique présenté par la page de traçabilité est limité à 200 entrées dans l'interface actuelle ; la pagination et les filtres avancés restent à terminer.

### Travaux obligatoires encore ouverts
- [ ] Appels entrants avec sonnerie, acceptation et refus pour les appels internes et les appels clients.
- [ ] Synchronisation et affichage de l'état micro/caméra dans les appels côté client.
- [ ] Couverture exhaustive des événements métier par les notifications internes et les notifications push, avec ciblage respectant les permissions.
- [ ] Vérification de bout en bout des notifications lorsque le navigateur/PWA est fermé, sur les appareils réellement abonnés.
- [ ] Connexion avec identifiant, adresse professionnelle principale et adresse secondaire, sans exposition des adresses privées ni énumération des comptes.
- [ ] Audit responsive de tous les formulaires, notamment les libellés qui se cassent caractère par caractère et les champs sur petits écrans.
- [ ] Extension du journal à tous les modules/actions, pagination de l'historique et détail métier lisible.
- [ ] Configuration du transfert de `direction@agricapital.ci` vers les collaborateurs autorisés chez le fournisseur de messagerie.
- [ ] Confirmer la présence des boîtes professionnelles individuelles et leur association aux profils concernés.
- [ ] Relancer CI sur le commit final 2.1.4, fusionner les changements validés, déployer Vercel et vérifier la version réellement servie.

## 0.1. Historique consolidé AgriCapital — jalons disponibles

### Structuration de l'entreprise et offre agricole
- Structuration d'AgriCapital SARL autour de la promotion agricole et des services intégrés.
- Formalisation juridique et administrative de la société, des statuts, du RCCM et des documents de présentation.
- Construction du positionnement de promotion agricole, avec une entrée prioritaire par la filière palmier à huile et une ambition de portefeuille d'actifs agricoles diversifiés.
- Modèle foncier de type planter-partager : convention longue durée, propriétaire conservant son foncier, travaux portés par AgriCapital et partage de la production selon les conventions conclues.
- Développement des offres TerraPalm, TerraPalm+ et des parcours PalmInvest, avec documentation des engagements, des étapes de mise en place et des droits de jouissance.
- Structuration des supports de présentation institutionnelle, dossier stratégique, mémorandum d'information et communication multicanale.
- Développement du réseau de partenaires juridiques, comptables, agronomiques, stratégiques et commerciaux.
- Préparation de la mobilisation des partenaires financiers et des circuits de paiement, sans présenter les échanges bancaires exploratoires comme des financements obtenus.

### Foncier, pépinières et déploiement
- Identification de terres et structuration des conventions avec les propriétaires.
- Développement de la pépinière de palmiers sélectionnés et planification du déploiement des plantations.
- Organisation du suivi des superficies, parcelles, propriétaires, lots, plantations, interventions et bénéficiaires.
- Définition d'un système de codification des sites, parcelles, hectares et souscriptions.
- Travaux de cartographie, levés, morcellement et structuration des dossiers par sous-préfecture à poursuivre selon les accords et données terrain réels.

### CRM et environnement numérique
- Développement du CRM AgriCapital avec gestion des collaborateurs, rôles, permissions, équipes, géographie, clients, prospects, acquisitions, propriétaires fonciers, parcelles, plantations, interventions, finances, rémunérations, documents, support, messagerie, réunions, agenda et travail hors ligne.
- Mise en place de Supabase pour la base de données, l'authentification, les fonctions Edge, le stockage et les politiques d'accès.
- Mise en place de Vercel pour les déploiements de production et les domaines applicatifs.
- Développement de la PWA, du service worker, de la synchronisation hors ligne et de la gestion des mises à jour de cache.
- Mise en place du domaine public de vérification des cartes professionnelles et des parcours de QR codes.
- Réintégration et vérification de fonctions Edge actives et de modules partagés dans le dépôt, avec historique de migrations et archivage des migrations historiques.
- Mise en place des workflows de validation financière, d'affectation des paiements, de calcul des commissions et de suivi des opérations.
- Structuration de la documentation opérationnelle dans Notion : tableau de bord de direction, administration, ressources humaines, accès et responsabilités, documents et procédures, clients, finances, tâches et suivi terrain.

### Autres produits numériques et outils
- Travaux sur MiProjet et son environnement de gestion, avec séparation des espaces et des droits.
- Travaux sur Legal Form et ses parcours de services juridiques.
- Travaux sur Scoly, plateforme de vente d'articles scolaires et de bureautique.
- Travaux sur MaestraBook, application web progressive.
- Travaux sur les intégrations no-code/low-code, les outils de gestion et les flux d'automatisation.

### Communication et marque
- Définition de l'identité AgriCapital, du logo, de la signature et des supports de présentation.
- Développement des contenus institutionnels et commerciaux pour le site web et les réseaux sociaux.
- Travail sur les messages autour de l'accès à une plantation, de la constitution d'un patrimoine agricole et de la préparation de la retraite.
- Respecter la ligne de communication validée : présenter une offre agricole concrète et accessible, sans surpromesse ni confusion entre propriété foncière et droits contractuels.

### Règle de consolidation
- Les jalons ci-dessus sont une synthèse des éléments retrouvés dans le contexte projet et les documents accessibles ; ils ne constituent pas un registre exhaustif de tous les commits, conversations ou déploiements passés.
- Pour chaque nouveau jalon technique, préciser le dépôt, le commit, la migration, les tests, le déploiement et la preuve de production.
- Pour chaque jalon métier, distinguer clairement : idée, décision validée, préparation, exécution, preuve documentaire et mise en service.

## 1. Règles de travail et de décision

- L'utilisateur attend l'exécution réelle des tâches, pas des propositions, maquettes ou comptes rendus répétitifs.
- Ne pas demander à nouveau une information déjà présente dans ce document ou dans la base.
- Avant chaque intervention, vérifier le dépôt, le schéma et les données réelles, l'historique des migrations et l'état du déploiement.
- Une tâche n'est terminée qu'après application de la migration, vérification des données, commit GitHub et déploiement de production lorsque le travail touche le CRM.
- Après chaque tâche terminée, mettre à jour cette feuille de route dans le même commit que le travail. Y inscrire la migration, le commit, les vérifications et les dépendances restantes.
- En cas de conflit entre deux demandes, la consigne explicite la plus récente ne remplace que le point contradictoire. Toutes les autres décisions confirmées restent valables.
- Ne jamais inventer de date, mode de paiement, référence, justificatif, convention foncière, date de signature, document juridique ou donnée client.
- Ne jamais déclarer un paiement réel annulé lorsqu'il s'agit seulement d'un brouillon administratif.
- Ne pas envoyer de message, e-mail, SMS ou WhatsApp aux clients sans autorisation explicite.
- Ne pas contourner RLS, les contrôles de rôle ou les triggers par falsification de JWT, désactivation de triggers ou changement de rôle de session.
- Les plantations et parcelles sont alimentées par les workflows et fonctions métier. Pas d'action manuelle de création/modification/suppression dans l'interface ; les migrations contrôlées et RPC autorisées restent des opérations techniques.
- Pour un tarif personnalisé, modifier le dossier client, jamais le catalogue partagé.
- Pour un dossier non facturable, ne créer ni facture, ni échéancier, ni dette.

## 2. Cibles techniques

| Élément | Valeur |
|---|---|
| Dépôt GitHub | `AgriCapital-Web/CRM` |
| Branche de production | `main` |
| Projet Supabase CRM | `rfzfsmpsuempafhkqhra` |
| Projet Vercel | `prj_WH9tAjEHUBgD4fltzFNCquoOBvWC` |
| Équipe Vercel | `team_hyengWkA9yBTWFZjc8GllDSF` |

Ne pas confondre le projet Supabase CRM avec le projet distinct `sxsolthkxfavimitoowy`.

## 3. Règles métier CRM à préserver

### 3.1 Propriétaire foncier et client

- Le propriétaire foncier juridique est enregistré dans `proprietaires_terres`.
- Un propriétaire peut aussi avoir un profil CRM `beneficiaire_particulier`, mais ce profil n'est pas une souscription commerciale.
- Un profil propriétaire bénéficiaire particulier ne doit porter aucune offre, acquisition, facture, paiement, mensualité, échéancier financier ou dette.
- Le champ `mode_paiement='echeancier'` peut être imposé par le schéma sur certains profils bénéficiaires. Dans ce cas, il s'agit d'une valeur technique obligatoire : les montants doivent rester à zéro, la durée vide et aucun paiement/échéancier ne doit être créé.
- Un même propriétaire peut être associé à plusieurs clients commerciaux PalmInvest. L'index unique `uq_clients_proprietaire_portal` doit garantir l'unicité du profil portail propriétaire/bénéficiaire, pas empêcher plusieurs clients commerciaux d'être rattachés au même propriétaire.

### 3.2 Parcelle partagée PalmInvest

- La plantation du client et celle du propriétaire sont deux enregistrements distincts.
- Pour un lot AgriCapital de 1 ha sur une parcelle partagée : 1 ha pour le client PalmInvest et 1 ha pour le propriétaire en bénéficiaire particulier.
- La quote-part propriétaire n'est jamais un lot AgriCapital et ne doit pas être ajoutée à la superficie commerciale du client.
- L'activation partagée est représentée par `plantation_activations`, avec `surface_client_ha=1` et `surface_proprietaire_ha=1`.
- La plantation propriétaire porte `role_attribution='beneficiaire_particulier'` et le `client_id` du profil bénéficiaire du propriétaire.
- Les deux plantations peuvent générer chacune une commission technique de 5 000 FCFA lorsque la grille active le prévoit.
- Les fonctions de synchronisation doivent reconnaître le profil propriétaire bénéficiaire et éviter les doublons.

### 3.3 Convention foncière et validation métier

- Consigne explicite du PDG du 19/11/2026 : l'absence de convention active ne doit plus bloquer la validation métier d'une acquisition lorsque le lot, la parcelle, le propriétaire et la quote-part sont correctement identifiés.
- Le trigger `validate_client_acquisition_foncier` continue de contrôler le lot cible, son rattachement à la parcelle, la quote-part AgriCapital, le propriétaire partenaire et la superficie PalmInvest. Lorsque `validation_statut='valide'`, il autorise l'acquisition à passer à `statut='active'`, même si `metadata.foncier_convention_en_attente=true`.
- La validation de l'acquisition ne vaut pas création ni validation juridique de la convention. Le drapeau `foncier_convention_en_attente` reste conservé pour la traçabilité jusqu'au rattachement réel de la convention par la direction.
- Ne jamais créer une convention fictive, réutiliser celle d'une autre parcelle ou inventer une référence/date de signature.
- La convention peut être ajoutée ultérieurement sur la bonne parcelle et les bons lots, sans revenir sur la validation métier déjà effectuée.
- La fonction `sync_palminvest_lot_activation` doit accepter une plantation client de 1 ha et créer/synchroniser séparément la quote-part propriétaire de 1 ha. Elle ne doit pas exiger que la ligne de plantation du client fasse 2 ha.
- Ne pas inférer que les étapes antérieures (validation parcelle, défrichage, piquetage, trouaison) ont été réalisées à la date de mise en terre. N'enregistrer que les dates réellement connues.

### 3.4 Paiements et commissions

- Les champs mode de paiement et référence restent nuls s'ils ne sont pas fournis.
- Les commissions techniques sont distinctes par plantation, même si elles proviennent de la même intervention.
- Le générateur doit reconnaître les plantations de rôle `beneficiaire_particulier` liées au propriétaire de la parcelle.
- Ne pas créer de seconde écriture financière pour un paiement déjà synchronisé.
- Les brouillons de versement administratifs ne sont pas des paiements réels annulés.
- Les lignes de commissions dupliquées/bruit administratif marquées annulées ne doivent pas être décrites comme des règlements réels annulés.
- Le champ `agent_technique_id` d'une intervention ne doit pas être renseigné en contournant le contrôle d'affectation. Les commissions peuvent être reliées au profil rémunéré lorsque le règlement est confirmé ; ne pas falsifier l'identité de l'agent d'intervention.

## 4. Dossier LOUKOU Paulin — état appliqué

### 4.1 Données commerciales et opérationnelles

- Client : **LOUKOU Paulin**.
- Profil client : `bd329d85-a259-477b-a98e-7058cd982d7f`.
- Prospect source : `13464613-ff8d-414a-977e-cb5382d8930e`.
- Lead source : `0611d168-9e66-46ce-b32e-04ace55de263`.
- Prospect et lead reliés au même client, identité corrigée et statuts convertis.
- Offre : PalmInvest, formule `PALMINVEST_AUTONOME` / Autonome.
- Superficie : 1 ha.
- Paiement initial : 90 700 FCFA, reçu le 1er novembre 2026.
- Mensualité : 56 600 FCFA pendant 42 mois.
- Total contractuel : 2 467 900 FCFA.
- Mise en terre : 3 novembre 2026.
- Le mode de paiement et la référence du paiement initial ne sont pas renseignés, faute d'information.
- Le snapshot de l'offre client est synchronisé sur celui de l'acquisition et les champs offre/formule sont remplis.

### 4.2 Parcelle et lots

- Propriétaire juridique : Zongo Boukary, propriétaire enregistré dans `proprietaires_terres` sous l'identifiant `42a884da-f5b8-43d3-954c-95ff09b7d3a9`.
- Parcelle : `ac75c9cd-5d8c-437b-b8b6-664d4299a40e`, référence `PAR-000008`, code parcelle `PARC013`, village GONATÉ.
- Surface totale : 6 ha ; part AgriCapital : 3 ha ; part propriétaire : 3 ha.
- Lot AgriCapital L01 : `deabcd85-9010-4523-9090-14ed0c2381e4`, 1 ha, attribué à Paulin.
- Lots L02 et L03 : restent disponibles, 1 ha chacun.
- Surface AgriCapital attribuée : 1 ha ; surface disponible AgriCapital : 2 ha.
- La convention foncière de cette parcelle n'a pas été créée ni falsifiée. La direction a indiqué qu'elle la mettra à jour elle-même.

### 4.3 Profil bénéficiaire particulier de Zongo Boukary

- Le profil CRM existant de Zongo a été requalifié en `beneficiaire_particulier` : `ebb85e04-a6dc-49af-94cc-ae6ab1132c1d`.
- L'identité juridique de propriétaire reste dans `proprietaires_terres`.
- Ce profil bénéficiaire représente 1 ha sur cette parcelle ; la surface foncière totale de 6 ha reste conservée dans la parcelle et les métadonnées.
- Aucune offre, acquisition, mensualité, facture, paiement ou dette n'est créée pour Zongo.
- Les montants commerciaux de son profil restent à zéro. Aucun échéancier financier n'est créé.

### 4.4 Plantations, activation et intervention

- Acquisition Paulin : `39be445f-e724-45fa-9770-d779c5dda280`.
- L'acquisition a été validée par le PDG le 19/11/2026 : `statut='active'`, `validation_statut='valide'`. Le drapeau `metadata.foncier_convention_en_attente=true` reste conservé ; la convention sera rattachée par la direction ultérieurement. L'étape technique reste `mise_en_terre_realisee`.
- Activation partagée : `81f51e7b-f823-445d-b6e2-268d1ae87d8d`, 1 ha client + 1 ha propriétaire.
- Plantation Paulin : `e41f2484-dcca-4fce-9ea9-27fb33a7d109`, 1 ha, statut base `actif`, mise en terre le 03/11/2026.
- Plantation bénéficiaire particulier Zongo : `26c684b3-178a-40d5-9c2b-4eedd9de3b45`, 1 ha, statut base `active`, mise en terre le 03/11/2026.
- Intervention de mise en terre : `f7c7326b-383b-4fbc-8ac4-0ffc7612da66`, 143 plants prévus et 143 réalisés.
- `agent_technique_id` reste nul car le contrôle d'affectation exige une session autorisée ; ne pas contourner ce contrôle. Les deux commissions confirmées sont bien reliées au profil rémunéré Jean-Marie.

### 4.5 Paiement et commissions

- Paiement initial : `ff00a0e2-9ae4-4893-83b3-b8186da81253`, 90 700 FCFA, valide, daté du 01/11/2026.
- Deux commissions techniques de 5 000 FCFA ont été enregistrées payées le 14/11/2026 au profil Jean-Marie :
  - `75b9225b-a056-431f-a85d-63ff042da3b1` — plantation Paulin.
  - `9f6fbaf9-6a6d-4114-a060-d27fb16e5e18` — plantation bénéficiaire particulier Zongo.
- Deux écritures financières de commission de 5 000 FCFA sont présentes et valides.
- Portefeuille de commissions Jean-Marie : brut 45 000 FCFA ; réglé 36 000 FCFA ; solde 9 000 FCFA. Le détail distingue les 26 000 FCFA antérieurs et les 10 000 FCFA réglés le 14/11/2026.

### 4.6 Migrations et corrections associées

- `20261119153000_reconcile_shared_parcel_beneficiary_and_register_loukou_paulin` : appliquée sur Supabase. Corrige la logique d'acquisition foncière en attente, l'activation PalmInvest 1 ha + 1 ha, le profil bénéficiaire particulier, les plantations, l'intervention, le paiement, les commissions et l'index unique propriétaire.
- `20261119163000_finalize_loukou_client_offer_snapshot_and_harden_owner_sync` : appliquée sur Supabase. Corrige les champs offre/formule du client, le snapshot, le récapitulatif des commissions et le bug PL/pgSQL où `PERFORM set_config` écrasait la variable `FOUND` avant le choix INSERT/UPDATE dans la synchronisation propriétaire.
- La synchronisation des étapes techniques antérieures ne doit plus inventer des réalisations à la date de mise en terre.
- Vérifications effectuées : client et prospect/lead reliés ; lot L01 attribué ; L02/L03 disponibles ; activation 1+1 ; deux plantations actives ; paiement initial valide ; deux commissions payées et deux écritures financières ; profil Zongo sans offre ni flux financier ; acquisition toujours en attente de convention.

## 5. Réconciliation historique des commissions Jean-Marie

- Trois lignes de `portefeuille_versements` qui étaient des brouillons administratifs incohérents/redondants ont été clôturées comme annulées avec montant payé nul. Cela ne correspond pas à des paiements réels annulés.
- Les quatre commissions techniques payées de 5 000 FCFA chacune et l'acompte de 6 000 FCFA du 19/10/2026 sont conservés.
- Les lignes de commission annulées/dupliquées étaient des enregistrements de bruit administratif, pas des paiements réels annulés.
- Avant Paulin/Zongo : brut 35 000 FCFA, réglé 26 000 FCFA, solde 9 000 FCFA.
- Après les deux nouvelles commissions réglées le 14/11 : brut 45 000 FCFA, réglé 36 000 FCFA, solde 9 000 FCFA.

## 6. Autres dossiers clients à traiter — ne pas inventer les données manquantes

### DJAHA KOUAME

- Prospect existant : `27ca3b84-d3d3-4e7c-9bc0-a75b51f1c25a`.
- 2 ha PalmInvest Autonome ; paiement initial 181 400 FCFA ; mensualité 113 200 FCFA ; 42 mois ; total 4 935 800 FCFA.
- Localité de résidence : GOGOGUHÉ, quartier Extension.
- Pas de plantation, pas de parcelle réservée, pas de date de mise en terre. Ne pas inventer de parcelle ni d'intervention.

### KONAN Yao Lambert

- Client créé et validé : `ecbe72e6-171e-4b78-923a-31b34e6f53bc`. Acquisition : `ee3c5707-77dc-43c9-81ef-83ba52e90d61`, active et validée. Lead source `51f06de0-1d5b-4195-9bc6-48f17859b377` converti et relié au client.
- 0,5 ha PalmTerroir Flexible (+) ; inscription 27/09/2026 ; paiement 34 000 FCFA le 28/09/2026 ; mise en terre déclarée le 30/09/2026.
- Tarif initial contractuel : 65 000 FCFA/ha, soit 32 500 FCFA pour 0,5 ha ; mensualité 6 300 FCFA pendant 36 mois ; total 259 300 FCFA.
- Paiement initial validé : `10573e6b-bab9-42ed-9165-22214eb52e7d`, 34 000 FCFA ; mode et référence laissés nuls car non communiqués.
- Trop-perçu de 1 500 FCFA conservé dans un mouvement de crédit unique : 7 jours (1 470 FCFA) et reliquat de 30 FCFA. Aucun second encaissement créé.
- Aucune parcelle n'a été précréée ; la localisation foncière reste à renseigner par le workflow technique. Le champ `compte_actif` reste faux car aucun compte portail Auth n'est rattaché ; la fiche client et l'acquisition sont validées.

### KOUASSI KOUADIO Patrice

- Client créé et validé : `31748f03-e2a2-4e17-8609-87b51a9d4b02`. Acquisition : `081648b8-1d31-488c-9317-5b018f4d8efb`, active et validée.
- 1,5 ha PalmTerroir personnalisé ; inscription 06/11/2026 ; mise en terre déclarée le 09/11/2026.
- Initial attendu : 52 500 FCFA ; paiement partiel validé : `9b7ee7df-6efd-4236-96b9-8feac55aed12`, 30 000 FCFA le 07/11/2026 ; solde initial : 22 500 FCFA. Mode et référence laissés nuls.
- Mensualité 10 000 FCFA pendant 36 mois ; total 412 500 FCFA. Le tarif personnalisé est enregistré au niveau du client et de son acquisition uniquement ; le catalogue commun n'a pas été modifié.
- Aucune parcelle n'a été précréée ; aucune localité foncière n'est inventée. Le champ `compte_actif` reste faux car aucun compte portail Auth n'est rattaché ; la fiche client et l'acquisition sont validées.

### Jacques KOUAKOU KOUAME

- Associé bénéficiaire de 6,5 ha, explicitement non facturable.
- Aucun client/propriétaire correspondant confirmé ; téléphone inconnu et `clients.telephone` est obligatoire.
- Ne créer ni client, ni facture, ni échéancier, ni dette tant que les informations nécessaires ne sont pas fournies.

## 7. Autres travaux techniques déjà connus

- `src/lib/finance-categories.ts` : catégorie `SERVICES` ajoutée ; commit `e49cece117842c8e4d4486b210aa5cd1c0a29a9d` ; déploiement de production antérieur `dpl_iDzb7vucrpMjRxeRyNDZxPVNV1xb`.
- `supabase/migrations/20261114150000_technical_commissions_include_owner_plantations.sql` : ajout du lien `commissions.intervention_id`, index anti-doublon et générateurs de commissions pour les plantations propriétaire ; commit `28f1ef9ccceecbd96f256d67e742889db2571a87`.
- Le cache hors ligne actuel concerne l'application et ses ressources statiques ; le cache hors ligne des données métier CRM n'a pas été implémenté.
- Ne pas présenter ce travail hors ligne comme terminé.

## 8. Déploiement et journal des tâches

### État au 19/11/2026

- Les deux migrations Paulin/shared parcel sont appliquées et les données ont été vérifiées dans Supabase.
- Commits des migrations : `8b88a541154c53336587f184ca73d315286c3814` et `0a78e918e0406a4ee2ef81643b58aca9f0c9abe8`.
- Le commit de documentation et l'état du déploiement Vercel doivent être ajoutés ici après création de la présente feuille de route et du commit correspondant.
- L'acquisition Paulin a été validée et passée active par le PDG le 19/11/2026, malgré la convention active encore à rattacher. Le drapeau `foncier_convention_en_attente=true` reste conservé pour la traçabilité juridique ; ce point ne bloque plus la validation métier. La direction doit toujours rattacher la convention réelle lorsqu'elle sera disponible.

### Réconciliation clients et acquisitions — 19/11/2026

- Les 11 fiches clients déjà présentes ont été contrôlées : elles portent `validation_statut='valide'`.
- KONAN Yao Lambert et KOUASSI KOUADIO Patrice ont été enregistrés comme clients, chacun avec son acquisition PalmTerroir active et validée ; le lead de Yao Lambert est converti et relié au client.
- Les paiements initiaux confirmés ont été inscrits dans `paiements` et synchronisés au registre financier. Le crédit de trop-perçu de Yao Lambert est auditable. Les modes de paiement et références non communiqués restent nuls.
- L'acquisition Paulin est désormais active et validée par le PDG sans convention active, conformément à la nouvelle consigne. Le drapeau d'attente foncière reste présent pour la traçabilité.
- DJAHA KOUAME reste un prospect PalmInvest de 2 ha : aucune parcelle/lot ne lui a été affecté et aucun paiement n'est enregistré faute de date de réception. Ne pas le convertir en acquisition sans allocation foncière confirmée.
- Migrations Supabase appliquées : `20261119191000_allow_authorized_acquisition_validation_without_active_convention`, `20261119192000_validate_paulin_acquisition_without_active_convention`, `20261119193000_register_and_validate_yao_lambert_and_patrice`, `20261119194000_add_authorized_account_request_profile_sync`, `20261119195000_align_boty_account_request_role_and_phone`.

### Comptes utilisateurs et bienvenue automatique — 19/11/2026

- BOTI BI TRA JULES : profil `bc0da3ca-97c4-49c5-886d-4312590c4615`, demande `ba094701-7134-4c8f-b6fb-56e0b4c659d3`, rôle attribué `chef_equipe_commercial`, poste harmonisé « Chef d’équipe commerciale », téléphone synchronisé `+2250703537932`.
- Le profil est marqué actif, mais la demande reste `en_attente` et `auth.users.email_confirmed_at` est nul. Le compte n'est donc pas encore prêt à se connecter. L'approbation doit passer par la fonction Auth sécurisée `approve-account-request`, qui confirme l'e-mail, active le profil, persiste le rôle et clôture la demande. Ne pas modifier directement `auth.users` par SQL.
- La RPC sécurisée `admin_sync_account_request_profile` permet à la fonction d'approbation de synchroniser le téléphone et le poste malgré le trigger de protection du profil ; elle vérifie la permission `parametres.manage_users` et est réservée au service role.
- Après approbation, la fonction crée une notification interne `account_welcome` dédupliquée et la fonction `send-account-approved-notification` envoie le SMS de bienvenue via Senndo. Le SMS contient le nom complet et reste limité à 150 caractères.
- SMS BOTI BI TRA JULES : « BOTI BI TRA JULES, bienvenue chez AgriCapital ! Votre accès est activé. Connectez-vous : app.agricapital.ci/login » (113 caractères).
- Le bouton d'approbation de `AccountRequests.tsx` affiche maintenant le résultat réel de l'envoi SMS/e-mail. Après le déploiement, le PDG devra relancer l'action « Approuver » sur la demande encore en attente ; cette action finalisera la confirmation Auth et déclenchera le SMS. Aucun SMS n'est prétendu envoyé avant cette approbation.


### Déploiement et contrôles de la tâche — 19/11/2026, 16:22 UTC

- Commit GitHub final : `2f3213d9386d5900d13c6fd73edfe78d142810a1` — le commit `4f87799d4c12ad70cc40d79c30f59151436fdb62` contient les migrations métier ; les commits `216fbce5344e36564c881d95c90070d5ca2e4234`, `52a541e764c083f3ab9e6a8d275b919d8a592f0f` et `2f3213d9386d5900d13c6fd73edfe78d142810a1` ajoutent respectivement l'approbation sécurisée, le SMS/e-mail et le retour d'état dans l'interface.
- Déploiement Vercel production final : `dpl_GQ3RhoqMr5Ux7QXEVP23oYBt9hEi`, état **READY**, commit exact `2f3213d9386d5900d13c6fd73edfe78d142810a1`, alias `https://app.agricapital.ci`.
- Contrôle HTTP de `https://app.agricapital.ci` : **200 OK**.
- Edge Function `approve-account-request` déployée active, version 126. Edge Function `send-account-approved-notification` déployée active, version 43.
- Le bouton d'approbation utilise maintenant la RPC `admin_sync_account_request_profile` pour synchroniser le téléphone et le poste sans contourner le trigger de protection ; l'approbation confirme l'adresse Auth, active le profil, attribue le rôle, crée une notification interne dédupliquée et appelle le service de bienvenue.
- Le SMS de bienvenue est construit avec le nom complet, contrôlé à 150 caractères maximum et envoyé avec une clé d'idempotence. L'interface affiche le résultat réel de l'envoi SMS et e-mail.
- BOTI BI TRA JULES : rôle `chef_equipe_commercial`, poste « Chef d’équipe commerciale », téléphone `+2250703537932`, profil actif. La demande reste toutefois `en_attente` et `email_confirmed_at` est nul ; le clic d'approbation antérieur n'a donc pas terminé le workflow Auth. Après déploiement, le PDG doit relancer une seule fois « Approuver » sur cette demande pour finaliser la confirmation Auth et déclencher le SMS. Aucun SMS n'a été envoyé ni déclaré envoyé avant cette étape.

### Modèle obligatoire pour chaque nouvelle tâche terminée

Ajouter une entrée datée avec :
- demande et décision métier conservée ;
- fichiers/migrations modifiés ;
- commit GitHub ;
- migration Supabase appliquée ;
- vérifications de données et de non-duplication ;
- déploiement Vercel (ID, environnement, statut READY) ;
- éléments restant à faire et responsable de la prochaine action.

**Règle permanente : après chaque tâche achevée, mettre à jour cette feuille de route automatiquement. Lorsqu'un nouvel assistant arrive, il doit lire `AGENTS.md` puis ce document et reprendre à partir de l'état vérifié, sans demander à l'utilisateur de reprendre toute l'histoire.**


### Vérification finale du déploiement — 19/11/2026, 15:06 UTC

- Déploiement Vercel de production contrôlé : `dpl_D71kz7YzTFM7HuYsMKpvjoWJe7qR`, commit `753b83c39ad6b69581a751e135b33e35c956a428`, état **READY**.
- Alias de production associé : `https://app.agricapital.ci`.
- Vérification HTTP de l'alias : réponse **200 OK**, HTML de l'application AgriCapital 360 servi par Vercel.
- Vérification Supabase finale : 13 fiches clients non internes, toutes `validation_statut='valide'` ; 8 acquisitions, toutes `validation_statut='valide'` (4 `active`, 4 `souscrite`) ; acquisition Paulin active et validée malgré le drapeau de convention en attente ; Yao Lambert et Patrice enregistrés, acquisitions validées, paiements initiaux valides et synchronisés au grand livre ; lot L01 attribué ; L02/L03 disponibles ; plantations Paulin/Zongo 1 ha chacune ; deux commissions de 5 000 FCFA payées ; portefeuille Jean-Marie brut 45 000 FCFA, payé 36 000 FCFA.
- La migration Supabase est déjà appliquée : aucune réexécution nécessaire. Les deux plantations sont bien présentes ; le contrôle final confirme les deux statuts réels distincts (`actif` pour Paulin, `active` pour Zongo).
- Aucune autre modification applicative n'était nécessaire pour ce contrôle. La convention foncière de Zongo reste à renseigner par la direction ; jusqu'à cette mise à jour, l'acquisition reste à valider et ne doit pas être présentée comme juridiquement finalisée.


## Reprise et finalisation du 19 novembre 2026

### Données commerciales, acquisitions et technique
- Les 8 acquisitions commerciales existantes sont maintenant toutes au statut `active`, avec `validation_statut='valide'`. Aucune acquisition validée ne reste au statut `souscrite`.
- La validation de Paulin LOUKOU reste active sans convention foncière active, conformément à la décision explicite de la direction. Le suivi juridique de la convention reste une information séparée et ne bloque plus la validation opérationnelle.
- Les quatre dossiers historiquement plantés dont l'acquisition était restée `souscrite` ont été remis en cohérence avec leur plantation et leur parcelle : YAO KOUAKOU GUY LAURENT, TIONON MADOU, KOUAKOU KONAN DONALD et KOUAME FERDINAND KOUAKOU.
- YAO Lambert KONAN : acquisition 0,5 ha active et validée, mise en terre au 30/09/2026, parcelle client saturée, plantation active. Intervention technique réalisée et liée à la plantation. Compte portail actif et provisionné.
- KOUASSI KOUADIO Patrice : acquisition 1,5 ha active et validée, mise en terre au 09/11/2026, parcelle client saturée, plantation active. Intervention technique réalisée et liée à la plantation. Compte portail actif et provisionné.
- Pour ces deux plantations, 72 et 215 plants sont des quantités **prévues** calculées sur la densité de référence de 143 plants/ha. Les quantités réellement mises en terre et le taux de réussite restent volontairement non renseignés, faute de relevé confirmé.
- Les comptes portail de YAO Lambert KONAN et KOUASSI KOUADIO Patrice ont été créés via `refresh_client_account_activation` puis `provision-client-account`. Les profils sont classés `type_compte='client'`, `relation_rh='Client'`, `poste='client'`; les téléphones sont confirmés. Les clients pourront initialiser leur code portail par OTP.
- Vérification globale après migration : 13 fiches clients présentes, 13 validées et 13 comptes actifs ; 8 acquisitions, 8 validées et 8 actives ; 13 plantations sans statut d'attente de paiement.

### Compte BOTI BI TRA JULES et notifications de bienvenue
- Demande `ba094701-7134-4c8f-b6fb-56e0b4c659d3` approuvée avec le rôle `chef_equipe_commercial`, par l'acteur PDG autorisé `bd9579fd-1d07-4431-9cc4-b57dfeeab593`.
- Profil actif, rôle principal attribué, adresse `botibitrajules@gmail.com` confirmée dans Auth. Téléphone enregistré : `+2250703537932`.
- SMS de bienvenue envoyé avec succès : 113 caractères, nom complet compris. La création de la notification interne est également confirmée. L'envoi e-mail n'a pas été confirmé par le fournisseur ; le SMS, demandé par la direction, a bien été envoyé.
- `approve-account-request` version 128 déclenche maintenant côté serveur la notification de bienvenue après chaque approbation, avec contrôle du secret interne et vérification des permissions de l'acteur. `AccountRequests.tsx` ne lance plus un second envoi, ce qui évite les doublons.
- `provision-client-account` version 47 classe les profils provisionnés comme comptes clients, y compris lors d'un appel idempotent sur un compte déjà lié.

### Finance & Comptabilité et affichage des clients
- `Clients.tsx` trie désormais les identifiants clients par ordre décroissant : les fiches les plus récentes apparaissent en premier.
- `Finance.tsx` propose une recherche dans les catégories des sorties et des dépenses à payer.
- Les options de frais restent cohérentes : « Sans frais » pour les entrées et apports concernés ; « Avec les frais » pour les sorties et paiements concernés.
- Les formulaires de mouvement associé et de paiement de paie disposent désormais, eux aussi, d'un choix exclusif entre référence et téléversement du justificatif. Le paiement de paie prend également en charge l'option « Avec les frais ».
- Les formulaires d'entrée, de sortie, de dépense à payer et de paiement client conservent leur case de bascule : un seul champ est affiché à la fois, référence ou fichier.
- Migration `20261119199000_add_payroll_payment_fees_and_file_proof` : la fonction de paiement de paie enregistre séparément le montant de base, les frais éventuels et le justificatif, sans perdre le contrôle d'autorisation.

### Migrations de cette reprise
- `20261119196000_backfill_yao_lambert_and_patrice_planting_workflows`
- `20261119197000_finalize_client_portal_profiles_and_planting_links`
- `20261119198000_activate_all_validated_planting_acquisitions`
- `20261119199000_add_payroll_payment_fees_and_file_proof`
- Les quatre migrations ont été appliquées avec succès sur le projet Supabase CRM `rfzfsmpsuempafhkqhra`.

### Points nécessitant une confirmation de la direction
- Aucun client, lead ou prospect nommé « Diop » n'a été retrouvé dans les tables CRM vérifiées. Ne pas créer de fiche incomplète : demander le nom complet et le téléphone.
- Le prospect `KOMENAN OSIMEON KOUAME` (`+17203854284`) est actuellement enregistré à 2 ha, formule `PALMINVEST_AUTONOME`, résidence USA, sans paiement ni lead lié. Un lead distinct `Beau Siméon ZOUKPANGBEU` (`+2250506526722`) existe également, sans superficie ni formule. Aucun des deux dossiers ne correspond sans ambiguïté à la demande « Kwame Siméon, 10 ha, formule suggestion, 303 000 FCFA déjà payés ». Ne pas convertir, fusionner ni enregistrer le paiement avant confirmation de l'identité et de la formule.
- La parcelle client de BI BERTIN BI à Gonaté (1 ha) reste `a_valider` : elle n'a ni acquisition, ni intervention, ni plantation reliée. Aucune date de mise en terre n'est disponible ; ne pas la déclarer saturée ou plantée sans confirmation technique.
- DJAHA KOUAME reste un prospect chaud de 2 ha : `dispose_terrain=false`, aucun paiement enregistré et aucun client lié. Ne pas le convertir automatiquement sans confirmation de souscription/paiement.


## Ajustement d’interface — 19 novembre 2026
- Page **Acquisitions** : suppression du paragraphe explicatif sur les préfixes AC_C et AC_B. Les identifiants et leur logique de génération ne sont pas modifiés par cet ajustement.
- Fichier : `src/pages/Clients.tsx`. Commit applicatif : `77400294ea861871c695b7e52ad41a046203b167`.
- Contrôle de production à effectuer après le déploiement automatique Vercel.


## Reprise des acquisitions, des superficies et des accès — 19 novembre 2026

### Acquisitions et suivi financier
- `AC_C000008` — **PAULIN LOUKOU** : superficie contractuelle fixée à **10 ha**. Le dossier conserve **1 ha attribué/planté** et **9 ha restant à affecter**. Le PI contractuel est de **907 000 FCFA** : **90 700 FCFA encaissés**, **816 300 FCFA restant dus**. Mensualité contractuelle : **566 000 FCFA**.
- `AC_C000012` — **KOMENAN SIMEON KOUAME** : acquisition validée et activée pour **10 ha**. PI contractuel : **907 000 FCFA** ; paiement enregistré : **303 000 FCFA** ; solde PI : **604 000 FCFA**. Aucun hectare n'est encore affecté ; les **10 ha** restent à attribuer et l'intervention technique reste à planifier.
- Contrôle après reprise : **10 acquisitions sur 10** sont au statut `valide` et `active`.
- Le prospect distinct `KOMENAN OSIMEON KOUAME` (2 ha, résidence USA) et le lead `Beau Siméon ZOUKPANGBEU` restent séparés et inchangés : ils ne sont pas fusionnés avec le dossier AC_C000012.

### Superficies et foncier
- La base distingue désormais `total_hectares` (surface contractuelle) et `surface_plantee_ha` (surface effectivement plantée).
- La fonction `update_client_stats()` met à jour les plantations et `surface_plantee_ha` sans écraser la superficie contractuelle lors d'une mise à jour GPS.
- La synchronisation client/acquisition conserve la surface du lot réellement attribué et enregistre séparément la surface contractuelle, la surface foncière attribuée et le reliquat à affecter.
- `finance_associates` : ajout des champs de surface bénéficiaire et GPS. **Jacques Kouakou KOUAME** reste un associé bénéficiaire de **6,5 ha**, non facturable, sans création de client, d'acquisition ou d'échéancier.

### Coordonnées GPS enregistrées
- Paulin LOUKOU : `6.997856, -6.214123`.
- Boukary ZONGO : `6.997856, -6.214114`.
- Lambert : `6.942856, -6.236825`.
- Emmanuel (2 ha) : `6.993066, -6.437648`.
- ZAGBLE BOLOU JEAN-JACQUES : `6.994030, -6.440636`.
- Ferdinand : `6.966816, -6.216460`.
- Jacques KOUAME, associé bénéficiaire : `6.966916, -6.216489`.
- Patrice : aucune coordonnée n'ayant été fournie, sa localisation n'a pas été modifiée.
- Pour les parcelles partagées, les coordonnées du bénéficiaire et le point de référence de la parcelle restent enregistrés séparément.

### Interface et accès
- `src/pages/Clients.tsx` : déplacement de `clientSurface` au niveau du module pour corriger l'erreur `Cannot access 'W' before initialization`.
- La vue Acquisitions affiche le détail « hectares contractuels / hectares attribués / hectares restant à attribuer ».
- La vue Acquisitions inclut les associés bénéficiaires disposant d'une superficie non facturable, avec un accès vers Finance.
- Le compte de **BOTI BI TRA JULES** est actif, son adresse e-mail est confirmée et son rôle principal `chef_equipe_commercial` est attribué. Aucun historique de connexion réussie n'est encore enregistré ; un test de connexion réel reste à effectuer.

### Migrations appliquées sur Supabase CRM
- `20261119234333_reconcile_acquisition_contract_sync_20261119`
- `20261119234349_update_paulin_contract_to_10ha_20261119`
- `20261119234359_validate_simeon_deferred_land_acquisition_20261119`
- `20261119234436_update_land_gps_and_associate_beneficiary_area_20261119_v2`
- `20261119235120_separate_contract_and_planted_surfaces_20261119`

### Points antérieurs restant à confirmer
- Aucun client, lead ou prospect nommé « Diop » n'a été retrouvé dans les tables CRM vérifiées. Demander le nom complet et le téléphone avant création.
- La parcelle de BI BERTIN BI à Gonaté (1 ha) reste à valider techniquement ; aucune plantation ne doit être déclarée sans constat.
- DJAHA KOUAME reste un prospect chaud de 2 ha, sans paiement ni client lié ; ne pas le convertir sans confirmation.


## Finalisation du 20 novembre 2026 — suivi progressif et étapes techniques

### Corrections applicatives préparées sur `feat/progressive-planting-multi-parcel-20261120`
- Tableau de bord : suppression du champ de recherche en double dans « Clients récents » et « Paiements récents » ; un seul filtre reste affiché par tableau.
- Tri des associés bénéficiaires dans Acquisition : ordre chronologique de création, avec les propriétaires affichés à côté du dossier client correspondant.
- Interventions techniques : les étapes de préparation foncière « Défrichage » et « Nettoyage » ne sont proposées que pour PalmInvest et TerraPalm ; elles sont masquées pour PalmTerroir. L'édition d'une intervention existante est ramenée vers une étape autorisée pour la formule du client.
- Les interventions antérieures à la mise en terre sont matérialisées sans prétendre connaître leur date exacte : la note d'audit indique explicitement que la date affichée est la date de mise en terre connue, et non une date historique vérifiée.
- Commit de branche : `cf041b7b1054e6a8c54a65bbf802a670a2255b3d`. À fusionner et déployer après contrôle du build et de l'aperçu Vercel.

### Contrôle des commissions Jean-Marie — 20/11/2026
- Les commissions de Paulin et de Boukary Zongo sont enregistrées payées : 5 000 FCFA chacune, soit 10 000 FCFA réglés.
- Les commissions de Yao Lambert et de Patrice sont validées à 5 000 FCFA chacune, soit 10 000 FCFA à régler.
- Pour ces quatre dossiers : 20 000 FCFA de commissions générées, dont 10 000 FCFA payées et 10 000 FCFA validées non encore payées. Les deux lignes Paulin/Zongo sont distinctes et correspondent aux deux plantations de la parcelle partagée.
- Le registre global de Jean-Marie contient 30 000 FCFA payés, 25 000 FCFA validés non payés et 25 000 FCFA annulés. Les lignes annulées sont exclues du montant dû/payé.
- Les commissions sont reliées au profil de Jean-Marie. L'affectation de l'agent dans la fiche intervention doit rester soumise à la fonction sécurisée `reassign_intervention`, qui exige une session d'un rôle autorisé ; ne pas la contourner via SQL.

### Tarification 10 ha
- Vérification en base : Paulin et Siméon ont chacun un PI contractuel de 907 000 FCFA, une mensualité unitaire de 50 900 FCFA/ha (réduction d'environ 10,07 % par rapport à 56 600 FCFA), une mensualité totale de 509 000 FCFA et un total contractuel de 22 285 000 FCFA.
- Paulin : 10 ha contractuels, 1 ha planté, 9 ha à attribuer/planter progressivement.
- Siméon : 10 ha contractuels, 0 ha planté, 10 ha à attribuer/planter progressivement.
- Les données client/acquisition sont cohérentes sur ces valeurs ; aucun nouveau recalcul n'est nécessaire.

### État de production au contrôle du 20/11/2026
- Dernier déploiement CRM de production contrôlé : commit `9bfb691e16c33fd407a0041103ea20e6d65faa96`, état `READY`.
- Aucun groupe d'erreurs runtime remonté sur les dernières 24 h. La lecture des logs détaillés sur une heure n'est pas disponible sur le plan Vercel courant ; une lecture sur 30 minutes n'a retourné aucun log d'erreur.
- Les modifications de la branche ci-dessus ne sont pas encore en production à cette date.

## État vérifié et reprise — 20 novembre 2026

Cette section prévaut sur les anciennes notes de reprise lorsque les données ont évolué depuis leur rédaction.

### Travaux appliqués et vérifiés en base
- Paulin LOUKOU (AC_C000008) : contrat 10 ha ; 1 ha effectivement planté sur la parcelle de Boukary Zongo ; 9 ha restent à affecter puis à planter. La parcelle de Boukary reste à 6 ha. Le parcours progressif multi-parcelles est porté par les migrations 20261120030324 à 20261120031939, déjà appliquées.
- Paulin et Siméon (AC_C000012) : contrats 10 ha, PI contractuel 907 000 FCFA chacun. Paiements PI confirmés : Paulin 90 700 FCFA ; Siméon 303 000 FCFA. Pour 10 ha, mensualité unitaire 50 900 FCFA/ha, soit 509 000 FCFA par mois pour 10 ha ; total contractuel recalculé 22 285 000 FCFA. La remise correspond à 10,07 % sur la mensualité de référence de 56 600 FCFA/ha ; le PI reste inchangé. Migration 20261120041814_add_surface_based_monthly_discount_10ha appliquée.
- Géographie des plantations : 13/13 plantations sont rattachées à la région Haut-Sassandra ; aucune région absente.
- Identité client : AC_C000001 est correctement enregistrée comme nom VANIE, prénoms BI BERTIN, nom complet VANIE BI BERTIN.
- Étapes techniques antérieures : les étapes préalables à la mise en terre ont été inscrites comme réalisées pour les plantations déjà mises en terre. Le défrichage et le nettoyage restent limités aux familles PalmInvest et TerraPalm ; PalmTerroir conserve validation parcelle, piquetage et trouaison sans ces deux étapes.
- Jean-Marie : les interventions de mise en terre de Paulin, Lambert et Patrice sont attribuées à YAO KONAN JEAN-MARIE. Les commissions Paulin et Boukary sont reliées à son profil et payées ; celles de Lambert et Patrice sont enregistrées et validées, en attente de règlement.
- Commissions Jean-Marie : portefeuille réconcilié à 55 000 FCFA brut, 36 000 FCFA réglés (dont l'acompte antérieur de 6 000 FCFA) et 19 000 FCFA restant dus. Les 5 lignes annulées, 25 000 FCFA, sont des doublons/bruits administratifs et non des paiements réels annulés.
- Portail : le parcours de progression masque défrichage/nettoyage pour PalmTerroir ; PalmInvest et TerraPalm les conservent.

### Éléments vérifiés mais non supprimés
- Aucun dossier Diop ni KOMENAN OSIMEON KOUAME n'a été retrouvé parmi les leads/prospects/clients vérifiés.
- VANIE BI BERTIN est un client existant correctement nommé ; il ne doit pas être supprimé.
- DJAHA KOUAME n'est pas un brouillon : la base contient un client actif, une acquisition PalmInvest active et validée de 2 ha et un paiement PI validé de 181 400 FCFA. Aucune suppression destructive n'a été faite sur ce dossier.

### Déploiement et dépendances
- Les migrations métier de cette reprise sont appliquées sur Supabase CRM.
- PR #58 contient les ajustements d'interface pour les plantations progressives, les recherches redondantes, la géographie client, l'ordre des dossiers, les formulaires contractuels et les étapes techniques.
- PR #58 reste ouverte. Le dernier commit cf041b7b1054e6a8c54a65bbf802a670a2255b3d n'a pas obtenu de build Vercel : le service a renvoyé une limitation de déploiement pendant 24 h. Les previews antérieures 76c5df9 et e221942 étaient READY, mais ne correspondent pas au dernier commit.
- Ne pas fusionner/déployer PR #58 avant un build réussi du dernier commit. Reprendre le contrôle dès la levée de la limitation.
- Point contractuel toujours ouvert : le modèle d'acquisition et son avenant affichent respectivement 42 et 40 mois. Ne pas changer la durée ou le tarif sans décision formelle.


## Contrôle final après fusion et déploiement — 20 novembre 2026, 07:32 UTC

Cette entrée remplace les anciens statuts de PR et de déploiement qui précèdent.

### Livraison CRM
- PR #58 fusionnée dans `main` ; commit de fusion : `854337f5cb067c70e38996d6f96122ad3273b42d`.
- Déploiement Vercel production : `dpl_9ZAzm2dJ69Q3Eqj3itDcwjHGYnrU`, **READY**, alias `https://app.agricapital.ci`.
- Contrôle HTTP de `/clients` : **200 OK**. Aucun runtime error sur les dernières 24 h ; aucun log error/fatal sur les 30 dernières minutes.
- Aperçu correspondant au dernier commit avant fusion : **READY**, build Vercel réussi.
- Les migrations 20261120030324 à 20261120042606 sont enregistrées dans le registre Supabase ; les règles de plantation progressive, formulaires, offres, convention, remise 10 ha et étapes techniques sont appliquées.

### Données et commissions — corrections de référence
- Les 13 plantations sur 13 ont bien `region_id = Haut-Sassandra`. La répartition géographique du tableau de bord reste calculée à partir des plantations. Aucun « Non renseignée » n'est justifié par les données actuelles des plantations.
- Paulin : 10 ha contractuels, 1 ha planté, 9 ha restant à attribuer/planter ; parcelle Boukary Zongo conservée à 6 ha.
- Siméon : 10 ha contractuels, 0 ha planté, 10 ha restant à attribuer/planter.
- Pour chacun : PI contractuel 907 000 FCFA ; mensualité 50 900 FCFA/ha, soit 509 000 FCFA pour 10 ha ; total contrat 22 285 000 FCFA.
- Commissions des quatre dossiers demandés (Paulin, Boukary Zongo, Lambert, Patrice) : 20 000 FCFA au total, dont 10 000 FCFA payés (Paulin et Boukary, 5 000 FCFA chacun) et 10 000 FCFA validés en attente de paiement (Lambert et Patrice, 5 000 FCFA chacun). Boukary est le bénéficiaire propriétaire de la parcelle partagée ; sa ligne de commission est distincte, mais elle se rattache à la même opération de plantation que Paulin.
- État des lignes de commission du profil Jean-Marie dans `commissions` au contrôle : 30 000 FCFA `payee`, 25 000 FCFA `validee`, 25 000 FCFA `annule`. Les lignes annulées ne sont ni des paiements effectués ni un solde à payer. Cette extraction ne doit pas être confondue avec les anciens totaux de portefeuille figurant plus haut dans l'historique de cette feuille.

### Dossiers mentionnés comme inexistants ou brouillons
- Aucun dossier Diop ni KOMENAN OSIMEON KOUAME n'a été retrouvé dans les tables prospects/leads interrogées.
- VANIE BI BERTIN (`AC_C000001`) est une fiche client réelle, validée et active, correctement nommée ; ce n'est pas un brouillon et elle n'a pas été supprimée.
- DJAHA KOUAME (`AC_C000011`) n'est pas un brouillon : prospect `P000014` converti, client actif et validé, acquisition PalmInvest active/validée de 2 ha et paiement PI de 181 400 FCFA validé. Aucune suppression n'a été faite sur cette fiche financière existante.
- Aucun brouillon correspondant à ces noms n'a été identifié dans les résultats vérifiés. Ne pas supprimer les fiches actives ni les écritures financières sans instruction explicite de suppression de ces dossiers actifs.

### Portail client
- Déploiement de production : `dpl_2uJA9MnV5kUo5kNxZZ3ES1vyPNas`, **READY**, commit `9b20288a239d08d05cd7063ae3e2fc3e1a73ff53`, alias `https://client.agricapital.ci`.
- La démo `/demo` charge un compte local PalmInvest ; le paiement est simulé localement sans débit réel. Paramètres actuels : PI 90 700 FCFA, mensualité 56 600 FCFA/ha, total cohérent 2 467 900 FCFA pour 1 ha, aucun arriéré et prochaine échéance à J+10.
- Favicon, icône PWA, Open Graph et Twitter utilisent le fichier de logo officiel `/logo-agricapital.png` via les références du portail.
- Défrichage et Nettoyage sont masqués dans la progression PalmTerroir ; ils restent disponibles pour PalmInvest et TerraPalm.
- Restent à traiter dans la feuille de route portail : intégrer les sept photos démo fournies (six fichiers actuellement présents), finaliser le contrôle visuel de l'accueil/historique/conseiller, et vérifier l'exhaustivité du référentiel pays.

### Point contractuel encore ouvert
- Les documents d'acquisition consultés affichent deux durées différentes : 42 mois dans le contrat et 40 mois dans l'avenant. Aucune durée n'a été changée sans arbitrage écrit de la direction.


## Reprise demandée par la direction — 20 novembre 2026

### Tarification et dossier Paulin
- Consigne actualisée du PDG : aucune remise automatique « 10 ha et plus » ne doit être activée ni affichée comme une promotion permanente. La mensualité de base issue de la formule PalmInvest reste 56 600 FCFA par hectare et par mois ; le total mensuel du dossier est calculé sur la superficie contractuelle (566 000 FCFA/mois pour 10 ha). Le prix global suit également la superficie.
- La remise test « Remise volume — 10 ha et plus » a été désactivée. Les contrats concernés ont été restaurés depuis leur configuration de formule enregistrée : Paulin LOUKOU (AC_C000008) et KOUAME KOMENAN SIMEON (AC_C000012) sont chacun à 10 ha, 24 679 000 FCFA de total contractuel et 566 000 FCFA par mois. Le PI contractuel de 907 000 FCFA et les paiements réellement encaissés restent inchangés.
- Migration appliquée sur Supabase CRM : `20261120050000_remove_test_volume_discount_and_restore_base_contracts`.
- Vérification SQL après migration : la promotion est inactive ; aucun client ni acquisition ne conserve son `promotion_id` ; les deux clients et leurs acquisitions affichent 24 679 000 FCFA et 566 000 FCFA/mois.
- La superficie contractuelle de Paulin reste 10 ha. Le 1 ha planté/attribué et les 9 ha restant à affecter demeurent des données foncières distinctes ; aucune donnée de parcelle n'a été modifiée.

### Cohérence mobile / ordinateur
- Une branche de correction est ouverte : `fix/crm-coherence-paul-inventaire-finance-20261120`.
- Le cache du service worker est incrémenté de v33 à v34 afin de forcer le renouvellement du bundle PWA potentiellement conservé par les navigateurs de bureau. Le contrôle du déploiement et le test de cohérence multi-appareils restent à effectuer.
- La source actuelle `Clients.tsx` lit la superficie contractuelle depuis `metadata.surface_contractuelle_ha`, puis `total_hectares`, et trie les clients du plus récent au plus ancien. Le contrôle de la session/du périmètre RLS sur le poste où l'écart est constaté reste à effectuer si l'écart persiste après actualisation du PWA.

### Corrections appliquées sur la branche
- **Paulin** : la base confirme 10 ha contractuels et 1 ha planté. La surface contractuelle reste 10 ha ; les données de plantation restent distinctes. La valeur affichée par le CRM doit se baser sur la superficie contractuelle.
- **Tarifs** : les deux dossiers restaurés utilisent 24 679 000 FCFA au total et 566 000 FCFA/mois pour 10 ha. La remise test est inactive et aucun libellé de promotion n'est affiché dans le parcours.
- **Parcours client** : migration appliquée pour désactiver l'étape Documents, rendre le contrat signé obligatoire à l'étape Client et ramener les offres actives à 4 étapes. Le parcours conditionnel à 5 étapes est prévu uniquement si une offre Palme du Roi existe ; aucune offre Palme du Roi n'est actuellement configurée dans les offres actives.
- **Représentant** : le dépôt de procuration est proposé et contrôlé uniquement lorsque la qualité choisie est « Mandataire ».
- **Documents de référence** : les liens vers les modèles déposés dans le CRM ont été retirés du formulaire client. Les champs fonciers détaillés ne sont plus présentés pour les offres ordinaires ; le parcours Palme du Roi conserve uniquement la localisation, le lieu-dit, la référence et les coordonnées GPS.
- **Finance** : catégories réorganisées par familles agricoles, recherche et défilement mobile/ordinateur renforcés ; choix « Avec frais / Sans frais » harmonisé dans les formulaires de mouvements ; référence par défaut et bascule exclusive vers le fichier justificatif dans le formulaire de paiement client.
- **Géographie** : les formulaires de compte et les cascades partagées filtrent les régions, districts, départements, sous-préfectures et villages actifs. Les entrées anciennes du cache qui ne portent pas un statut actif explicite sont ignorées. Le composant de prestation indépendante reste séparé et conserve sa géographie directe.
- **Téléphones et profils** : les indicatifs internationaux sont réinterprétés depuis les numéros E.164 lors de la conversion prospect/client ; le sélecteur de pays se resynchronise après chargement asynchrone. Les deux indicateurs WhatsApp sont indépendants dans les formulaires client, prospect, profil et acquisition. Les vues profil et administration utilisent le bon espace de stockage pour les photos issues des demandes de compte.
- **Tableaux et PWA** : tri des identifiants CRM inversé pour afficher le plus récent en haut ; listes d'attributions et de parcelles harmonisées. Cache du service worker passé en v34 pour forcer le renouvellement des versions de bureau.
- **Mensualités** : les formulaires d'acquisition et d'édition affichent le montant mensuel total calculé sur la superficie, sans libellé « par hectare ».

### Validation et points restant à terminer
- Migration SQL appliquée et contrôlée sur Supabase : `remove_test_volume_discount_and_restore_base_contracts` et `align_acquisition_steps_and_contract_upload`.
- Déploiement Vercel Preview de la branche : état READY. La validation TypeScript, les tests et le lint via le workflow GitHub restent à confirmer.
- Le contrôle de toutes les pages de tableaux et l'audit champ par champ de l'ensemble des formulaires restent à finaliser avant la mise en production.
- Aucun champ métier ni aucune colonne de base n'est supprimé sans audit de dépendances et de données.


## Revue complémentaire des formulaires — 21 novembre 2026

- Formulaire d'acquisition / étape Client : correction de l'actualisation des pièces et contrats conditionnels. Le filtrage des documents dépend désormais aussi du type de représentant, de la présence du représentant et des exigences foncières/contractuelles de l'offre. Un changement de ces champs met immédiatement à jour les pièces affichées.
- Formulaire d'acquisition / étape Client : lorsque l'offre n'est pas encore sélectionnée, la liste des pièces et contrats est réinitialisée et l'état de chargement se termine ; le formulaire ne reste plus bloqué sur « Chargement des pièces requises… ».
- Formulaire de modification de fiche client : le contrat déjà rattaché reste consultable/remplaçable ; les montants contractuels, paiement initial et mensualité totale sont recalculés à partir de la surface et du snapshot du contrat. Le contrat signé obligatoire reste contrôlé dans le parcours de création d'acquisition, conformément à la dernière consigne conservée.
- Formulaire de convention foncière : les champs et annexes conditionnelles sont présents. Les annexes « à fournir » restent traçables dans le dossier soumis à validation ; ne pas bloquer l'enregistrement initial ni transformer leur absence en pièce jointe fictive. La date de signature reste facultative tant qu'elle n'est pas confirmée.
- Historique des conversations antérieures : la recherche des sessions Notion n'est pas autorisée par le niveau d'accès actuel. Cette revue s'appuie sur les décisions conservées dans le dépôt et sur le code de la branche ; les demandes non conservées ne sont pas reconstituées par supposition.


## Correction des numéros de téléphone — 21 novembre 2026

- Cause identifiée dans le composant partagé `src/components/common/CountryPhoneInput.tsx` : à chaque frappe, le numéro local était reparsé puis remplacé par `nationalNumber`. Le parseur pouvait interpréter le zéro initial comme un préfixe national et le supprimer du champ contrôlé.
- Correction : conserver les chiffres locaux exactement comme saisis, y compris le zéro initial. Le préfixe pays n'est retiré que lorsqu'un numéro international complet est explicitement collé.
- Le composant partagé alimente les formulaires client, propriétaire foncier, utilisateur, profil, leads et la fiche financière de paiement. La correction s'applique donc à ces écrans sans duplication de patch.
- Dans le portail client, le composant `src/components/common/CountryPhoneInput.tsx` conservait déjà les chiffres saisis sans reparsage ; cette règle est explicitement documentée pour éviter une régression. Les champs d'identifiants et de pièces sont des champs texte, et les champs de montants/surfaces restent numériques.


## Localisations GPS individualisées et choix des frais — 23 novembre 2026

- Mise à jour des coordonnées GPS propres aux plantations : ZAGBLE BOLOU (PLT-000002) : 6.994030, -6.440640 ; YAO KONAN EMMANUEL pour sa plantation de 2 ha (PLT-000001) : 6.994392, -6.440456 ; Jacques KOUAKOU KOUAME (PLT-000014, 6,5 ha) : 6.994115, -6.440071.
- Les coordonnées des fiches clients correspondantes ont été alignées pour ZAGBLE BOLOU et Emmanuel. La parcelle propre à Jacques a également été mise à jour. La parcelle commune de ZAGBLE BOLOU et Emmanuel n'a pas été écrasée par une coordonnée individuelle.
- Carte des plantations : suppression du décalage artificiel de 100 m ; chaque repère reprend désormais strictement le GPS enregistré sur sa plantation.
- Finance et Comptabilité : remplacement du sélecteur à boutons « Avec frais / Sans frais » par deux petites cases à cocher mutuellement exclusives. Le composant commun couvre les formulaires de saisie de dépense, paiement d'une dépense, paiement de paie et mouvement d'associé ; les calculs métier restent inchangés.


## Justificatifs multiples en Finance et Comptabilité — 23 novembre 2026

- Les champs de justificatifs des formulaires d'entrées, sorties, dépenses à payer, règlements de dépenses, paiements de paie et mouvements d'associés acceptent désormais la sélection multiple, jusqu'à 25 fichiers par opération.
- Les fichiers sont téléversés individuellement dans le stockage privé et leurs chemins/noms sont conservés ensemble dans les champs justificatifs existants au format JSON, sans migration de schéma ; les anciens justificatifs unitaires restent compatibles.
- La sélection ne rajoute aucun texte d'aide ni compteur explicatif dans les formulaires.
- L'ouverture des justificatifs prend en charge les anciens fichiers unitaires et les nouvelles listes de fichiers.


## Justificatifs multiples — 23 novembre 2026

- Finance et Comptabilité : les champs de justificatifs acceptent une sélection multiple jusqu'à 25 fichiers par opération. Les champs existants de la page Finance couvrent les entrées, sorties, dépenses à payer, règlements, mouvements d'associés et paiements de paie.
- Formulaire de paiement client : remplacement du téléversement mono-fichier par une sélection multiple ; les chemins des reçus sont enregistrés ensemble dans les champs de preuve existants, sans ajouter de texte d'aide ni de message explicatif dans l'interface.
- La limite de 25 est appliquée au nombre total de fichiers associés à l'opération. Les justificatifs sont téléversés dans le stockage privé existant.

## Actions financières dans la fiche client — 23 novembre 2026

- La fiche client et le module Paiements proposent les actions de conversion de monnaie client en jours, en complément de la saisie de paiement, du remboursement et du transfert.
- Les boutons d'action sont réservés au PDG et à la Relation Client (service client et chef d'équipe Relation Client). Les profils disposant uniquement d'un droit de consultation conservent l'accès aux informations sans les commandes d'exécution.
- Les profils autorisés à consulter une fiche client voient également l'historique des paiements et le solde de monnaie en lecture seule, dans le périmètre des clients auxquels ils ont accès. Le module global Paiements conserve son contrôle d'accès dédié.
- Le formulaire de paiement ouvert depuis une fiche client conserve le client pré-sélectionné même lorsque le type de paiement change.
- Le calcul du rachat de monnaie utilise le tarif journalier total du client : tarif journalier par hectare multiplié par la superficie, ou tarif total personnalisé lorsqu'il existe. Le calcul est aligné sur le moteur de tarification journalier.
- Les permissions et politiques RLS de paiements, remboursements et transferts sont alignées avec ces rôles.

## Rapprochement des sorties validées — 23 novembre 2026

- Le KPI « Sorties validées » est calculé à partir des transactions de sortie dont le statut est valide dans le grand livre finance_transactions. Il inclut les frais réellement décaissés, les commissions et les paiements de dépenses ; il ne correspond donc pas uniquement au total des fiches de dépenses.
- Les commissions déjà payées et présentes dans le grand livre sont maintenant également rapprochées des fiches de dépenses associées.
- Une dépense de carburant de 2 000 F CFA demeure à vérifier : sa fiche est marquée payée alors que sa transaction liée est annulée et qu'aucun règlement associé n'existe dans le registre des paiements de dépenses. Elle n'a pas été modifiée automatiquement faute de preuve sur le paiement réel.

## Règle d'affichage des noms — 23 novembre 2026

- Dans les profils, fiches, messages, SMS, WhatsApp, notifications et autres affichages hors tableaux : dernier prénom en casse de titre, suivi du NOM entièrement en majuscules.
- Dans tous les tableaux : tous les prénoms et le nom complet, l'ensemble en majuscules.
- Les champs structurés nom/prénoms sont prioritaires ; les noms complets historiques sont conservés en repli pour ne pas perdre les personnes dont les champs structurés sont incomplets.

## Paiements, formulaires et affichage — 23 novembre 2026

- Dans la fiche financière client, la saisie du numéro Mobile Money conserve le zéro national après l'indicatif ivoirien.
- Avant l'ouverture de KKiaPay, l'adresse email du client est transmise lorsqu'elle existe ; sinon une adresse technique déterministe est fournie au widget, sans demander au client de la saisir.
- Les formulaires de dialogue et de confirmation sont centrés dans la zone de travail située à droite du menu latéral, et non au centre de toute la fenêtre.
- Le formulaire client regroupe le recto et le verso de la pièce, la photo du client et le contrat signé dans une seule section en grille 2 colonnes.
- Jacques KOUAKOU KOUAME (enregistrement fourni) est masqué uniquement dans la liste des conventions foncières ; sa fiche et ses parcelles ne sont pas supprimées ni modifiées.
- Les règlements partiels affichent séparément le montant remis au bénéficiaire et les frais de transaction, tout en conservant le montant total réellement sorti dans le grand livre.

## Rapprochement du paiement partiel de 30 000 F CFA

- Dépense : prime de stage d'octobre de KONAN AMENAN LARISSA.
- Montant de la dépense réglé : 30 000 F CFA.
- Frais de transaction : 300 F CFA.
- Sortie réellement inscrite au grand livre : 30 300 F CFA.
- La dépense reste partielle, sur un total de 50 000 F CFA ; le reliquat est de 20 000 F CFA.
- La transaction et le règlement sont déjà validés en base. L'affichage distingue désormais les 30 000 F CFA versés et les 300 F CFA de frais, sans créer de seconde sortie.

## Affectation des interventions techniques — 23 novembre 2026

- Vérification de l'historique : les 57 interventions techniques et l'unique rapport de visite technique existants sont déjà affectés à YAO KONAN JEAN-MARIE (profil technicien identifié).
- Aucun enregistrement n'a nécessité de modification.

## Mise à jour du rapprochement des sorties — 23 novembre 2026

- Le grand livre compte désormais 92 sorties validées, pour un total de 730 190 F CFA.
- Les frais de transaction inclus dans ces sorties totalisent 330 F CFA.
- L'écart de 3 000 F CFA par rapport au précédent contrôle (727 190 F CFA) correspond à une nouvelle sortie COMMUNICATION de 3 000 F CFA enregistrée et validée le 23 novembre à 13 h 58 UTC.
- Le règlement partiel de 30 000 F CFA et ses 300 F CFA de frais sont compris dans le total de 730 190 F CFA ; ils ne sont pas comptés deux fois.


## Partage foncier GOLY, carte et pilotage financier — 24 novembre 2026

### GOLY KOUADIO BASILE
- Propriétaire : `AC-P000006`, enregistrement `9f72e141-9b61-4b3b-abf5-8f9b1bc84ceb`.
- Superficie déclarée : 5 ha. Répartition vérifiée en base : 50 % AgriCapital (2,5 ha) et 50 % propriétaire (2,5 ha).
- Le dossier reste provisoire et en attente de validation. Aucune parcelle n'est encore créée ; les coordonnées GPS, limites, pièces foncières et nombre de lots restent à confirmer. Ne pas créer de parcelle ni de lots et ne pas inventer de localisation.
- Dans `src/pages/ProprietairesTerres.tsx`, une convention de mise en valeur agricole applique désormais la règle 50/50 sans possibilité de modifier le pourcentage. Le type historique « achat » conserve 100 % AgriCapital. Les contrôles, calculs et récapitulatifs utilisent la même règle.
- La superficie totale accepte les pas de 0,5 ha, conformément à la contrainte Supabase active ; le contrôle de répartition vérifie ensuite que chaque quote-part respecte elle aussi les pas de 0,5 ha.

### Carte interactive
- Les sites distants de 75 m ou moins sont regroupés visuellement pour éviter le chevauchement des icônes. Le détail du repère groupé affiche chaque plantation, sa superficie/localité et ses coordonnées GPS exactes.
- Le repère groupé reste ancré sur un GPS enregistré ; aucun décalage artificiel n'est appliqué.
- La lecture GPS d'une plantation utilise aussi les coordonnées de sa fiche client en repli lorsque les champs GPS de la plantation sont vides.

### Pilotage financier
- Les indicateurs du tableau de bord sont affichés sur trois colonnes sur mobile, quatre sur largeur intermédiaire et sept sur grand écran.

### Contrôles et déploiement
- Aucune migration Supabase n'est requise pour GOLY : les valeurs 5 ha / 50-50 / 2,5 ha + 2,5 ha sont déjà conformes et n'ont pas été modifiées.
- Les coordonnées GPS relues en base sont : Jacques KOUAKOU KOUAME `6.994115, -6.440071` ; YAO KONAN EMMANUEL (2 ha) `6.994392, -6.440456` ; ZAGBLE BOLOU JEAN-JACQUES `6.994030, -6.440640`. Le regroupement cartographique permet de les distinguer dans le détail sans modifier leurs coordonnées.
- Commit applicatif : `3c51d44f513caae874d51ab40223c175fa07df06`.
- Déploiement Vercel de production : `dpl_HLXL4MX4EFwpxKtERy5AZs2i7j13`, état `READY`, alias `https://app.agricapital.ci` ; déploiement rattaché au commit applicatif ci-dessus.
- Build Vite terminé sans erreur (3 975 modules transformés). Les avertissements relevés concernent la taille d'un bundle et 9 vulnérabilités modérées déjà signalées par npm audit ; ils n'ont pas bloqué le déploiement.
- Contrôle des erreurs d'exécution après déploiement : aucune erreur runtime relevée sur la fenêtre contrôlée.


## Harmonisation des recherches et assainissement du build — 24 novembre 2026

- Règle d'interface : un seul champ de recherche multi-critères visible par page, y compris dans les onglets de Paramètres. Lorsque la page possède déjà une recherche métier, la recherche automatique du composant Table est désactivée pour éviter le doublon.
- Portefeuilles : une seule recherche commune couvre les portefeuilles, les versements et les commissions du détail ; les champs répétés dans les cartes et la fenêtre de détail sont supprimés.
- Build : migration de la configuration Vite vers les API ESM, retrait du minifier esbuild déprécié, mise à niveau de `@vitejs/plugin-react-swc` vers 4.3.3, autorisations npm limitées aux scripts nécessaires (`@swc/core`, `esbuild`) et refus explicite du script postinstall informatif de `core-js`.
- Build : chargement différé des pages et des onglets de Paramètres pour réduire le bundle initial ; suppression des imports dynamiques inefficaces identifiés dans les journaux Vercel.
- Installation Vercel : passage à `npm ci` et retrait de la variable obsolète `npm_config_cache_dir` avant l'installation.
- État : corrections en cours sur la branche `fix/unified-search-build-cleanup`. Les contrôles TypeScript, tests, lint, audit npm, build et déploiement de production restent à exécuter avant clôture.


## Audit de sécurité complémentaire et correctifs — 24 novembre 2026

### Correctifs appliqués directement sur Supabase CRM
- Migration appliquée : `20261124071737_restore_internal_user_view_rls_and_scope_finance_helper_exec`.
- Vue `public.v_internal_users` : restauration de `security_invoker = true`. Les politiques RLS de `profiles` s'appliquent de nouveau aux requêtes sur l'annuaire interne ; la lecture reste autorisée aux utilisateurs authentifiés selon les permissions existantes, et refusée à `anon`.
- Fonctions `public.finance_can_manage_payroll()` et `public.finance_can_manage_salary_profiles()` : retrait de l'exécution héritée de `PUBLIC` et de `anon`, maintien de l'exécution pour `authenticated`.
- Vérification SQL après migration : `security_invoker=true` ; `authenticated` peut lire la vue ; `anon` ne peut pas lire la vue ; `anon` ne peut exécuter aucune des deux fonctions ; `authenticated` conserve leur exécution.
- Conseiller Supabase après correction : l'alerte `security_definer_view` a disparu ; les deux fonctions financières ne figurent plus dans les fonctions SECURITY DEFINER accessibles à `anon`. Il reste une fonction anonyme `workspace_redeem_external_meeting_invite(text)`, conservée volontairement pour le parcours d'invitation externe par jeton ; elle doit rester soumise à une revue dédiée du flux d'invitation.

### Alertes restant à auditer — ne pas appliquer de révocation globale
- 121 fonctions SECURITY DEFINER restent exécutables par `authenticated`. Leur accès est nécessaire pour plusieurs RPC métier ; chaque fonction doit être relue individuellement (contrôle d'identité, permissions, périmètre de ligne, validation des paramètres) avant de modifier ses droits.
- Six tables ont RLS activé sans policy : paramètres d'intégration AcreMap, OTP/sessions du portail de prestations et tables internes de notifications. Elles semblent volontairement fermées au rôle client ; vérifier les chemins d'accès service-role/Edge Functions avant toute ouverture.
- La protection des mots de passe compromis Supabase Auth est désactivée ; son activation relève de la configuration Auth du projet, non d'une migration SQL.
- Performance : quatre clés étrangères sans index couvrant ; 283 index signalés comme inutilisés (ne pas les supprimer sur ce seul signal) ; de nombreuses policies permissives multiples, notamment avec la policy globale PDG. Toute consolidation doit préserver les périmètres RBAC et être testée par rôle.
- Aucune donnée métier client n'a été modifiée par cette migration.

### Déploiement et vérifications
- Les contrôles runtime Vercel sur les sept derniers jours n'ont retourné aucune erreur groupée. Les logs détaillés sur 24 h ne sont pas disponibles avec la rétention du plan actuel.
- Le dernier déploiement Vercel de production confirmé est rattaché au commit `fd49f592ebd9b112f1852716e451a6b2cccf75ba`. Les corrections fusionnées ensuite dans `main` (commit `a3f68df8f416e9bb9b0d7e42cb6de4df6b3c4d94`) ne sont pas encore publiées.
- La PR `#70` proposait une publication quotidienne groupée, mais elle a été clôturée sans fusion le 26/11/2026. Son workflow et son exigence de Deploy Hook ne sont pas actifs dans `main` ; le déploiement Git Vercel reste le mécanisme utilisé.
- Aucun workflow de publication groupée ni Deploy Hook associé n'est actif dans le dépôt `main`.


### Optimisation des clés étrangères — 24 novembre 2026
- Migration appliquée : `20261124071950_index_remaining_crm_foreign_keys`.
- Ajout d'index sur `equipes.district_id`, `plantations.localisation_reference_plantation_id`, `user_permission_overrides.granted_by` et `user_permission_overrides.permission_code`.
- Vérification SQL : les quatre index existent sur les colonnes attendues.
- Le conseiller Performance ne signale plus de clé étrangère sans index couvrant.
- Les avertissements restants portent sur 287 index signalés comme inutilisés et 430 cas de policies permissives multiples. Aucun index n'a été supprimé : les statistiques d'utilisation seules ne justifient pas une suppression sans analyse des requêtes, contraintes, périodes d'activité et plans d'exécution.


## Pilotage technique — indicateurs opérationnels — 27 novembre 2026

- Le bloc « Pilotage technique » du tableau de bord est enrichi avec des indicateurs calculés depuis les tables métier, dans le périmètre autorisé : surfaces réellement plantées / surfaces enregistrées, plants mis en terre / plants prévus, taux de réussite renseigné et couverture de sa saisie, interventions réalisées et en retard, rapports de visite et suivis dépassés, visites à effectuer, couverture GPS, tickets ouverts et prioritaires, et interventions de préparation à vérifier par rapport à la famille d’offre.
- Les interventions, rapports et tickets sont filtrés sur les plantations et clients du périmètre visible ; les abonnements Realtime actualisent le tableau de bord après modification.
- Vérification de la base au 27/11/2026, sur le périmètre externe utilisé par le tableau de bord : 12 plantations ; 13,5 ha de surface de référence et 13,5 ha déclarés plantés ; 1 932 plants prévus ; 1 631 déclarés mis en terre (84 %, soit 301 à planifier ou justifier) ; 57 interventions terminées sur 57 ; 5 plantations sans coordonnées GPS complètes ; 4 taux de réussite renseignés sur 12 (moyenne de 100 % sur les 4 seules fiches renseignées) ; 1 rapport avec prochaine intervention dépassée ; 0 visite échue sur les fiches plantations ; 0 ticket technique ouvert. La table complète contient 14 plantations, mais 12 seulement entrent dans le périmètre externe retenu par le tableau de bord.
- Lecture des indicateurs : la surface déclarée plantée atteint 100 % de la surface de référence, mais le volume de plants mis en terre atteint 84 % du prévisionnel. Ces deux ratios ne mesurent pas la même chose ; les 301 plants d’écart doivent être planifiés ou justifiés. Le taux de réussite moyen de 100 % n’est pas représentatif de tout le parc puisqu’il ne repose que sur 4 fiches sur 12. Les 5 fiches sans GPS, le suivi dépassé, les 8 fiches sans taux de réussite et les 3 interventions de défrichage sur PalmTerroir à vérifier constituent les priorités opérationnelles. Les données historiques ne sont pas supprimées automatiquement.
- Fichier applicatif : `src/pages/Dashboard.tsx`. Aucun changement de données métier ni migration Supabase CRM n'est requis pour cette évolution.
- Livraison vérifiée : commit `de6df70267cbafdbc2917521bee317b69859b3f0` déployé en production sur `https://app.agricapital.ci` le 27/11/2026 ; déploiement Vercel `dpl_5qPBPM1oH5YpJwBHB7nVzngqAVzp` en état READY. Le build s’est terminé sans erreur bloquante ; des avertissements de dépendances dépréciées restent à traiter séparément.


## Version 2.0.1 — expérience client, pilotage et rémunération — 2 décembre 2026

- Version applicative fixée à **2.0.1** dans `package.json`, `package-lock.json`, le manifeste PWA, le libellé de l’application et le service worker. Le cache PWA passe à `agricapital-crm-v50`.
- Formulaire client — étape 2 : les quatre pièces (recto, verso, photo de profil et contrat signé) sont réunies sous le titre « Identité, photo et contrat du client ». Affichage compact en 2 × 2 sur petit écran et sur une seule ligne à partir du format bureau.
- Tableau de bord : regroupement des opérations, du suivi technique, des performances et de la répartition sous « Pilotage opérationnel & performance ». Les blocs activité, équipes/répartition et classement mensuel sont disposés en trois colonnes sur grand écran et s’adaptent à la largeur disponible sur mobile.
- Indicateurs : correction du calcul de repli des barres, anneaux et segments lorsqu’une valeur réelle est présente mais que le taux de progression fourni est nul ou indisponible. Dans ce cas, l’indicateur utilise une comparaison relative au groupe au lieu de rester visuellement vide.
- Classement mensuel : ajout d’un premier résultat par catégorie : zone, équipe, RD, RCZ, RTZ, CET, CEC, commercial, technicien, mobilisateur foncier et relation client/support. Le calcul utilise les activités datées du mois courant et les affectations d’équipe/roles disponibles : leads attribués pour RD, activité des équipes rattachées pour RCZ/RTZ/CET/CEC, nouveaux clients affectés pour les commerciaux, interventions pour les techniciens, leads fonciers affectés pour les mobilisateurs et tickets clôturés affectés pour le support. Les catégories sans activité vérifiable restent explicitement sans classement.
- Page publique `/remuneration` : refonte en tableau de bord responsive avec catégories, barèmes lisibles, simulateur automatique par activité, décomposition du calcul, total estimé animé et réinitialisation.
- Aucun changement de schéma Supabase n’est requis par ces évolutions d’interface ; aucune migration de données métier n’est appliquée dans cette version.
- Contrôles de validation et déploiement : à compléter après CI et vérification de la version en production.
- Règle de livraison : chaque version et chaque évolution fonctionnelle doivent désormais être inscrites dans cette feuille de route et dans le journal de versions, avec fichiers concernés, migration éventuelle, tests, commit et statut du déploiement.


## Vérification publique des cartes — 2 décembre 2026

### Diagnostic confirmé
- Le dépôt `AgriCapital-Web/CRM` contient le module `src/pages/VerificationCarte.tsx`, appelé par les routes `/verify` et `/verify/:code`.
- Les QR codes de `src/components/cartes/CartePersonnel.tsx` pointent vers `https://verify.agricapital.ci/verify/{code}`.
- Avant correction, la route `/` affichait toujours `Index` (connexion CRM), y compris sur le sous-domaine `verify.agricapital.ci`. Le sous-domaine doit afficher directement `VerificationCarte`.
- `src/lib/registerAppServiceWorker.ts` exclut déjà explicitement `verify.agricapital.ci` du service worker. La page `/verify/:code` reste disponible sur l'origine `app.agricapital.ci` dans la PWA CRM.
- La fonction Edge `verifier-carte` est active (version 69, `verify_jwt=false`) et utilise `SUPABASE_SERVICE_ROLE_KEY` pour appeler la RPC. La fonction SQL `public.verifier_carte(text)` est exécutable par `service_role`, non exécutable par `anon`/utilisateurs authentifiés directement.
- Contrôle SQL : 21 cartes au total, 21 actives, 21 avec code de vérification. Aucune migration ni modification de données métier requise.

### DNS et hébergement
- `verify.agricapital.ci` est déjà rattaché au projet Vercel `crm` et marqué `verified=true`.
- La zone `agricapital.ci` utilise cependant les serveurs DNS externes `dns1.tpecloud.top` et `dns2.tpecloud.top`. Les enregistrements consultés dans la zone DNS Vercel ne sont donc pas la preuve de publication chez TPECloud.
- Configuration recommandée par Vercel pour le sous-domaine : CNAME, nom/hôte `verify`, cible `b62bfa6aecce97b5.vercel-dns-017.com.`.
- Le contrôle Vercel signale également un conflit A sur le domaine racine `agricapital.ci` (valeur observée : `91.204.209.51`). Ne pas modifier cet enregistrement racine dans le cadre de cette correction : il peut desservir le site principal. Le CNAME du sous-domaine est l'action ciblée.
- La zone DNS étant gérée par TPECloud, la publication effective du CNAME doit être faite dans leur gestionnaire DNS. Le déploiement applicatif ne peut pas créer cet enregistrement chez le fournisseur externe.

### Correction applicative — version 2.0.2
- `src/App.tsx` : la racine de `verify.agricapital.ci` affiche désormais directement `VerificationCarte`. La racine des autres domaines conserve son comportement existant (connexion CRM).
- L'invite d'installation PWA est masquée sur le sous-domaine de vérification. Le service worker reste désactivé sur cet hôte.
- La route QR `/verify/:code` est conservée, et la route reste accessible dans la PWA CRM via `app.agricapital.ci/verify/:code`.
- Version package/manifeste/affichage : 2.0.2 ; cache PWA : `agricapital-crm-v51`.
- Aucune migration Supabase.
- Build, déploiement Vercel et test final du domaine public : à confirmer après publication DNS.


## Livraison 2.0.3 — vérification publique, pilotage, rémunération et audit — 2 décembre 2026

### Tableau de bord
- Canonicalisation des URL de vérification de cartes vers `https://verify.agricapital.ci` ; redirection des anciennes URL sur `app.agricapital.ci/verify`.
- Le sous-domaine de vérification ne charge plus le service worker ni les composants PWA du CRM.
- « Zones & équipes du mois » utilise les acquisitions datées et les interventions réalisées, avec attribution par `commercial_id`, `created_by`, `agent_technique_id`, `profiles.equipe_id`, `equipe_membres` et `zone_assignments`.
- La géographie est rapprochée à partir des clients, plantations, parcelles, sous-préfectures, départements, régions et districts. Les libellés sont normalisés pour regrouper les variantes comme « Daloa » et « DALOA ».
- Affichage limité aux deux premiers résultats de chaque catégorie. Les catégories sans activité sont masquées sans texte explicatif. Si le mois courant est vide, le dernier mois actif est utilisé.
- Les barres et segments affichent toute valeur positive, même 1 % ; un zéro réel reste vide.

### Rémunération
- Accueil avec trois cartes : Commercial, Technique et Mobilisation foncière ; accès aux routes dédiées `/remuneration/commercial`, `/remuneration/technique` et `/remuneration/foncier`.
- Les barèmes sont lus depuis `v_public_remuneration` et ne sont pas affichés sur l'accueil.
- Commissions de commercialisation par hectare : PalmInvest 10 000 FCFA/ha, TerraPalm 10 000 FCFA/ha, Essentielle 15 000 FCFA/ha, Flexible 5 000 FCFA/ha.
- Les descriptions des quatre règles d’acquisition et de la règle active de recouvrement Flexible ont été corrigées dans `grille_remuneration`, sans changement des montants ni des taux. L’ancienne règle de recouvrement Essentielle reste inactive et conservée comme historique.

### Données réelles et limites
- Décembre 2026 : aucune acquisition ni intervention réalisée datée du mois. Le classement reprend donc novembre 2026 : 5 acquisitions et 15 interventions réalisées.
- Les tables de production contiennent deux équipes : `Daloa_C1` et `Daloa_T1`. Les zones visibles dans les activités de novembre sont Daloa et Haut-Sassandra.
- Aucune équipe, affectation de zone ou acquisition/intervention géolocalisée à Grand-Lahou n'a été retrouvée dans les sources CRM consultées. La fiche de lead contenant « Grand-Lahou » n'a pas de rattachement géographique ni d'activité commerciale/technique associée ; elle n'est donc pas comptée.
- L'audit Supabase confirme 52 fonctions Edge CRM et 37 Vitrine ; 939 entrées SQL historiques CRM et 24 Vitrine ont été archivées. 392 migrations Git-only CRM et 53 Vitrine, ainsi que 29 doublons CRM et 1 Vitrine, restent à comparer sémantiquement avant suppression. Aucun rejeu SQL ni changement de schéma n'a été effectué.
- Les deux entrées CRM sans `statements` en base ont leurs fichiers SQL correspondants dans Git ; les 47 entrées Vitrine ont toutes un contenu SQL.

### Version et publication
- Version 2.0.3 et cache PWA v52.
- La PR `#119` regroupe les corrections du tableau de bord, les espaces de rémunération et l'audit de migration. Les PR `#118` et `#120` ont été clôturées comme doublons de travail.
- Le dernier commit `82599ee` a passé TypeScript, les tests, la compilation de production et le lint : 0 erreur et 2 902 avertissements.
- Vercel avait temporairement bloqué les aperçus et déploiements après dépassement du quota quotidien API du forfait Hobby. Le quota a été renouvelé le 04/12/2026 ; l'aperçu et le déploiement de production 2.0.3 sont maintenant READY.
- PR `#119` fusionnée dans `main` par squash le 2 décembre 2026 (commit `b72765f`) ; la version du dépôt est `2.0.3`. Après renouvellement du quota Vercel, la version 2.0.3 a été publiée en production le 04/12/2026 : déploiement `dpl_EsX9XWyKKQSPFLsDTvcQaWRZrkuE`, commit `6522811`, état READY ; alias `app.agricapital.ci` et `verify.agricapital.ci` associés.

## Correctifs prépublication 2.0.3 — 3 décembre 2026

- Espace de travail : restauration de l’organisation présente le 30/11/2026. Le module reste dans l’onglet « Organisation » d’AgriCapital 360 ; l’onglet « Agenda & pilotage » demeure séparé. L’ancienne route `/espace-travail-360` et le paramètre historique `module=workspace` renvoient vers « Organisation ».
- Calendrier central : maintien d’une vue unifiée des événements, tâches, réunions et disponibilités, sans déplacer les espaces de gestion ni dupliquer l’agenda dans l’espace de travail.
- Actions depuis le calendrier : modification d’un événement par son créateur, d’une tâche par son créateur ou son responsable, d’une réunion par son organisateur et d’une disponibilité par son propriétaire. Les participants et documents d’une réunion sont conservés lors de la modification.
- Fichiers applicatifs : `src/App.tsx`, `src/pages/AgriCapitalConnect.tsx`, `src/pages/Workspace360.tsx`, `src/components/workspace/UnifiedAgenda.tsx`.
- Aucun changement de schéma Supabase ni migration métier.
- Publication 2.0.3 : la PR `#119` est fusionnée dans `main` (commit `b72765f`). Après renouvellement du quota quotidien gratuit `api-deployments-free-per-day` du forfait Hobby, le déploiement de production `dpl_EsX9XWyKKQSPFLsDTvcQaWRZrkuE` a atteint l'état READY le 04/12/2026 sur le commit `6522811`. La version `2.0.3` est servie sur `app.agricapital.ci` ; `verify.agricapital.ci` est également associé au déploiement.
- Publication groupée : la PR `#70` a été clôturée sans fusion le 26/11/2026. Son workflow et sa dépendance à un Deploy Hook ne sont donc pas actifs dans `main` et ne constituent pas le blocage actuel.
- Audit dépendances : le workflow `Security dependency remediation` du commit `629ea12` a exécuté avec succès les tests, le contrôle TypeScript et le build, mais a échoué sur son contrôle final `npm audit` : 11 avis restants (7 high, 4 moderate). Ce point est distinct du build applicatif et du quota Vercel ; il doit faire l’objet d’une remédiation dédiée, sans abaisser le seuil de sécurité.

## Harmonisation du calendrier et des espaces de travail — 4 décembre 2026

- Première sous-page « Agenda & pilotage » : suppression du panneau séparé « Mes réunions » et des indicateurs redondants. Les réunions, tâches, événements et disponibilités restent consultables et gérables depuis le calendrier unifié, avec leurs codes couleur propres.
- Calendrier : un clic sur une cellule de jour ouvre désormais la vue journalière au lieu de lancer directement une création. Un double-clic sur les informations d’une activité dans sa fiche de consultation ouvre le formulaire de modification, sous réserve des droits de l’utilisateur ; l’enregistrement reste explicite.
- Sous-page « Organisation » / espaces de travail : les seuls onglets visibles sont « Fiches de poste » et « Organigramme ». Agenda, tâches, projets et notifications ne sont plus proposés à cet emplacement.
- Nettoyage des libellés : retrait des titres « AgriCapital 360 » et « Espace de travail » des écrans concernés, y compris l’en-tête de la bibliothèque documentaire.
- Formulaire public de demande de compte : la liste reste limitée aux 11 postes déjà autorisés dans la vue publique en production ; le catalogue complet des 41 rôles internes n’est pas exposé. Le libellé « Service client » est harmonisé sur l’intitulé de la fiche de poste.
- Contrôle de la base CRM avant migration : PostgreSQL 17.6 ; 41 rôles actifs, 41 fiches de poste publiées ; la vue publique renvoie actuellement 11 choix et sa définition existante est limitée aux 11 codes autorisés. La migration conserve strictement cette liste.
- Migration appliquée sur Supabase : `20261204005925_public_signup_only_approved_job_positions.sql` (version distante `20261204005925`). La vue `v_public_signup_roles` conserve `security_invoker=true` et les 11 codes autorisés déjà en production ; le libellé `service_client` est harmonisé sur « Chargé Relation Client & Support ». Vérification avec le rôle PostgreSQL `anon` : 11 postes retournés, sans accès direct à `workspace_job_descriptions`. Aucun compte, profil, rôle ou fiche de poste n’est modifié.
- Fichiers applicatifs : `src/pages/AgriCapitalConnect.tsx`, `src/pages/Workspace360.tsx`, `src/pages/WorkspaceOffice.tsx`, `src/components/workspace/UnifiedAgenda.tsx`, `src/pages/AccountRequest.tsx`.
- Branche `fix/unified-calendar-workspace-tabs-20261204`, PR `#123` : fusionnée le 4 décembre 2026 (commit `7c77b21e59f34bffc7e4f190b6ca02df22299d76`). Contrôles TypeScript, tests, lint et build réussis. Déploiement Vercel de production `dpl_HDQQV6aWaf2HXfpAuZxey4sJqzzZ` : `READY`, domaines actifs `app.agricapital.ci` et `verify.agricapital.ci`.


## Session et pièces jointes Mail professionnel — préparation 2.0.9

- L'appel API du Mail professionnel renouvelle maintenant la session Supabase une seule fois lorsqu'une requête retourne HTTP 401, puis rejoue exactement la même opération avec le nouveau jeton. Les erreurs 403 (permissions) ne déclenchent pas de renouvellement ; aucune déconnexion forcée n'est ajoutée.
- La session générale du CRM reste persistée dans `localStorage` avec renouvellement automatique. Une session révoquée ou un jeton de renouvellement invalide nécessite toujours une nouvelle authentification ; aucune session sécurisée ne peut être perpétuelle après révocation serveur.
- Les pièces jointes sont validées avant téléversement : la limite par fichier et la limite cumulée sont distinguées dans le message utilisateur. La limite technique reste 10 Mio par message tant que la capacité maximale réelle du serveur SMTP n'a pas été vérifiée ; aucune augmentation arbitraire n'est appliquée.


## Préparation 2.1.6 — reprise directe sur main — 7 décembre 2026

### Corrections déjà intégrées dans main
- `src/pages/Profil.tsx` : séparation de « Mon profil », « Mon budget » et « Ma carte professionnelle » ; déplacement des réglages de sécurité dans « Mon profil » ; affichage visible du recto et du verso de la carte ; disposition plus compacte des pièces d'identité et des coordonnées d'urgence.
- `src/components/finance/PersonalBudget.tsx` : libellé « Mes dépenses personnelles », deux tableaux paginés par cinq lignes, recherche et filtres partagés, indicateurs de progression, sélection recherchable du bénéficiaire, justificatif et choix du mode de transfert.
- `src/components/finance/ExpenseApprovals.tsx` : libellé de soumission harmonisé et protection des fenêtres de demande/validation contre la fermeture par clic extérieur ou Échap.
- `src/components/layout/MainLayout.tsx` : retrait du widget « Activité récente » de l'ensemble des pages métier ; la consultation détaillée reste dans Paramètres > Traçabilité.
- `src/components/workspace/UnifiedAgenda.tsx` : légende des types d'activités et marqueurs mensuels différenciés, y compris les rendez-vous.
- `src/components/workspace/InternalCallRoom.tsx` : reprise de la sonnerie en premier plan, expiration après 45 secondes et prise en compte d'une annulation de l'appelant.
- `src/App.tsx` : ajout de la frontière d'erreur globale avec possibilité de réessayer l'affichage.
- `supabase/migrations/20261207210000_personal_budget_transfer_payment_details.sql` : ajout du mode de paiement, de la référence de transaction et du chemin du justificatif aux transferts de budget personnel.

### Base de données
- Migration `personal_budget_transfer_payment_details` appliquée avec succès sur le projet Supabase CRM.
- Le projet Supabase est déclaré `ACTIVE_HEALTHY`, mais les appels SQL et la lecture de l'historique des migrations ont ensuite échoué à plusieurs reprises par expiration de connexion. Aucune autre migration n'est déclarée appliquée sur cette base.
- Point métier restant à corriger avant publication : la validation finale d'une demande de dépense par le comptable doit créer, de façon atomique et unique, la sortie dans `finance_expenses` et l'écriture dans `finance_transactions`. La fonction actuelle de validation de demande ne réalise pas encore cette comptabilisation. Ne pas considérer ce circuit comme terminé avant migration et vérification SQL.

### Contrôles et points encore ouverts
- Le workflow historique de qualité a validé 22 tests et le build sur le commit contrôlé, mais ce résultat ne couvre pas les modifications 2.1.6 récentes. Les nouveaux commits réalisés via l'intégration GitHub n'ont pas déclenché de nouveau workflow push au moment de cette mise à jour.
- Le dernier audit npm disponible relevait 4 vulnérabilités modérées liées à la chaîne `archiver` / `readdir-glob` / `minimatch`. Le correctif proposé par npm impliquait un changement majeur de `exceljs-community` ; ne pas l'appliquer sans vérifier la compatibilité et régénérer `package-lock.json`.
- Restent à finaliser : réutilisation intégrale du formulaire de sortie de Finance dans le circuit de demande, comptabilisation après validation finale du comptable, diagnostic du RPC de traçabilité, audit des états de chargement/API/RLS sur tous les modules, vérification des appels sur deux appareils, contrôle AcreMap et des permissions du compte Super Admin, audit dépendances sans avis restant, version 2.1.6 et publication.
- La création d'un sandbox Vercel a été refusée par une limite de quota Snapshot Storage. Cette limite ne bloque pas les commits GitHub ni les migrations Supabase ; elle ne doit pas être utilisée comme justification pour interrompre ces travaux. Le déploiement de production 2.1.6 n'a pas encore été lancé.

### Règles de livraison confirmées
- Travail direct sur `main), sans nouvelle branche et sans pull request.
- Ne pas annoncer la version 2.1.6 comme livrée avant que les corrections, migrations, tests, audit de dépendances et déploiement aient été vérifiés.
- Effectuer une seule publication de production après la finalisation du lot.

## Connexion par identifiant — 8 décembre 2026

### Règle et diagnostic vérifiés
- Un refus de connexion doit laisser le formulaire visible et utilisable ; une indisponibilité du service ne doit pas être présentée comme un mot de passe incorrect.
- Parcours lus : `/` (`Index`), `/login` (`Login`), restauration de session et connexion en ligne/hors ligne (`useAuth`), récupération du mot de passe (`ForgotPassword`), fonction Edge `resolve-username`, définition live de `resolve_login_email` et migration des adresses professionnelles. Aucun autre appel de connexion par mot de passe n'a été trouvé dans le dépôt CRM ; aucun traitement planifié n'est impliqué dans cette connexion.
- Le client ignorait l'erreur de l'appel Edge et assimilait toute absence de réponse à un mauvais mot de passe. La fonction Edge renvoyait aussi 401 sur erreur de lecture du RPC.
- Le RPC live conserve sa recherche d'identifiant/adresses principale et secondaire, son filtre de profil actif et sa limitation des tentatives. Aucune permission, donnée de compte, limite de tentatives ni migration n'a été modifiée.

### Correctifs et contrôles
- `src/lib/resolveLogin.ts` distingue refus 400/401, limite 429 et service indisponible ; arrêt de l'attente après 15 secondes avec annulation de la requête.
- `Login` présente le refus dans le formulaire, efface ce message après correction et libère toujours le bouton. `useAuth` ne lance pas l'authentification suivante si la résolution échoue ; son dernier repli hors ligne conserve le contrôle de l'identifiant saisi.
- `resolve-username` conserve le refus générique sans divulgation d'adresse, renvoie 503 pour les erreurs du RPC/service et limite la lecture RPC à 10 secondes. La récupération du mot de passe conserve sa réponse non énumérante.
- Tests ciblés : 17 réussis sur 3 fichiers (`resolve-login`, `login-server-failure`, `login-form`). Dernier contrôle automatique de compilation : build OK.
- Navigateur réel : HTTP 401 reçu sur un identifiant de test inexistant ; formulaire toujours visible, bouton utilisable, aucune exception de page. Contrôle ultérieur : service sans réponse, attente interrompue, message d'indisponibilité ; 503 simulé également distingué. Aucun débordement horizontal à 390 × 844 et 1280 × 1800 ; captures vérifiées.
- Fonction Edge déployée ; empreinte source finale `6bc241b1df74d1c5c58aa9bd321ef3003454e6c47496262c61be837e8562d584`. Cette empreinte n'est pas une preuve de connexion réussie.
- La lecture initiale de la définition du RPC a réussi ; la lecture suivante des droits et limites actives a échoué car le pool de connexions Supabase était indisponible. Aucun déblocage de compte ni changement de mot de passe n'a été effectué.

### Livraison et limites
- Commit : présent correctif et documentation livrés ensemble, SHA consultable dans l'historique Git (pas de commit supplémentaire pour inscrire son propre SHA).
- Connexion réussie de l'utilisateur non vérifiée : identifiants valides non disponibles pour cette intervention.
- Publication Vercel CRM non effectuée ni confirmée READY : aucun accès de déploiement Vercel disponible dans cet environnement. Ne pas annoncer ce correctif frontal comme déployé sur `app.agricapital.ci`.


## Correctifs messagerie, agenda mobile et performances — 8 décembre 2026
- Analyse des journaux Vercel : erreurs de timeout 60 s sur `/api/mail` et `/api/mail-dispatch`, erreurs PostgREST `PGRST002` et réponses Cloudflare 520/525 émises par l'hôte Supabase. Le projet Supabase est désormais `ACTIVE_HEALTHY` et une requête SQL de contrôle répond.
- `src/pages/EmailProfessional.tsx` : les réponses HTML/non JSON du serveur sont distinguées des erreurs JSON applicatives ; le message utilisateur indique désormais le code amont éventuel et le titre de la page d'erreur au lieu de présenter toute réponse non JSON comme une simple réponse HTTP invalide.
- `src/components/workspace/UnifiedAgenda.tsx` : la vue mensuelle mobile affiche des marqueurs colorés par catégorie sur chaque jour ; les libellés détaillés restent visibles sur écran plus large. La fenêtre de lecture est désormais limitée à la période affichée avec une marge d'un mois, au lieu de charger systématiquement trois années.
- `src/App.tsx` : chargement différé des pages métier par route afin de réduire le JavaScript initial téléchargé et exécuté au premier affichage.
- À vérifier après livraison : tests réels d'envoi/réception e-mail, rendu agenda sur téléphone, mesures de temps de chargement sur plusieurs pages et absence de nouvelles erreurs 520/525 côté Supabase.


## Préparation 2.1.8 — état technique au 8 décembre 2026

### Modifications réalisées sur `feat/calls-mobile-data-integrity`
- Commit applicatif le plus récent avant cette mise à jour documentaire : `370208c377c0747930e4104445535ac6380d7f47`.
- `src/pages/EmailProfessional.tsx` : titre du volet de lecture corrigé conformément au balisage HTML demandé ; aucun composant Radix Dialog n'est utilisé hors de son contexte.
- `src/lib/offlineHttp.ts` : les requêtes Supabase REST passent directement par le réseau lorsque `navigator.onLine === true`. L'interception locale et la file d'attente ne sont actives qu'en mode hors ligne.
- `src/components/workspace/UnifiedAgenda.tsx` : vue Jour par défaut sur smartphone ; le choix manuel d'une vue est conservé ; la vue Semaine dispose d'un défilement horizontal et de colonnes d'au moins 120 px, avec colonne horaire fixe.
- `api/mail.ts` : contrôle d'accès étendu au compte Super Admin `innocentkoffi1@gmail.com` et aux utilisateurs disposant d'une boîte dont ils sont propriétaires. Le chiffrement AES-256-GCM et le renouvellement de session existants sont conservés.
- La messagerie interne disposait déjà d'une disposition desktop/mobile en deux volets et d'une sonnerie au premier plan ; ces éléments ne constituent pas encore la séparation complète des appels audio/vidéo ni les notifications Web Push en arrière-plan.

### Base Supabase — vérifications effectuées
- Migration appliquée : `20261208074956_finalize_finance_expense_request_accounting_2_1_8`.
- Colonnes `accounting_expense_id` et `accounting_transaction_id` ajoutées à `finance_expense_requests`.
- Index d'idempotence `finance_transactions_expense_request_source_uidx` créé.
- `finance_review_expense_request` crée désormais, au palier 5, l'écriture de sortie et la dépense comptable dans la même transaction, puis enregistre leurs identifiants sur la demande.
- Contrôle SQL après migration : les deux colonnes, l'index et la fonction mise à jour sont présents.
- Le déclencheur `trg_record_client_contract_surface_credit` existait déjà et sa fonction crédite le solde client ; aucun doublon n'a été créé.

### Vérifications et publication
- Tests demandés (`bun x vitest run --maxWorkers=2`) : non exécutés dans cet environnement, Bun n'étant pas disponible.
- Build (`bun run build`) : non exécuté.
- Aucun workflow GitHub Actions n'a été déclenché pour le commit contrôlé ; aucun déploiement Preview n'a été trouvé pour la branche au contrôle Vercel.
- Déploiement de production : non effectué. La version 2.1.8 ne doit pas être considérée comme publiée.

### Travaux restant à terminer avant livraison 2.1.8
- Séparation complète des appels audio et vidéo, écran d'appel entrant, sonnerie 440/480 Hz et intégration Web Push avec Service Worker et abonnements push.
- Finitions ergonomiques de la messagerie (présence, aperçus, non-lus, accusés de lecture et actions d'appel séparées).
- Audit complet des trois colonnes et de la rédaction dockée du Mail professionnel, ainsi que validation des permissions sur les comptes réels concernés.
- Création et intégration du RPC `crm_dashboard_kpis()`, cache React Query et pagination des listes détaillées.
- Contrôle de la normalisation des noms/prénoms sur tous les formulaires.
- Exécution des tests, du build et revue des avis Supabase ; puis fusion et déploiement après validation.


## Compléments de réalisation — préparation version 2.1.8

- Version applicative déclarée : `2.1.8` dans `package.json` et `src/lib/registerAppServiceWorker.ts`.
- `src/App.tsx` : durée de fraîcheur par défaut React Query portée à cinq minutes.
- `src/components/workspace/InternalCallRoom.tsx` : ajout de `callType: "audio" | "video"`; capture audio seule en mode audio, capture audio/vidéo en mode vidéo, commandes caméra masquées en audio, présentation audio dédiée et tonalités de sonnerie 440/480 Hz.
- `src/pages/AgriCapitalConnect.tsx` : transmission du type d'appel depuis le paramètre `call_type` ou l'événement `agricapital:incoming-call`.
- `public/sw.js` : réception des événements Push et affichage de notifications d'appel persistantes avec vibration ; le clic ouvre directement `/connect` avec l'identifiant de salle et le type d'appel.
- `src/pages/EmailProfessional.tsx` : la grille 3 colonnes (220px / 340px / flexible), le volet de rédaction minimisable et le renouvellement transparent de session sont déjà présents ; le chiffrement AES-256-GCM est implémenté côté API.
- `src/lib/utils.ts` et `src/main.tsx` : normalisation globale des champs nom/prénom déjà installée à la capture sur les formulaires.
- Workflow `.github/workflows/crm-quality.yml` ajouté pour exécuter Bun, Vitest et le build sur les pushes de la branche de travail et de main.

### Dernier contrôle CI connu
- Run GitHub Actions : `48085184835`.
- Installation Bun et dépendances : réussies.
- `bun x vitest run --maxWorkers=2` : terminé avec succès.
- `bun run build` : en cours lors de la dernière vérification ; résultat final non encore confirmé.

### Points encore bloquants pour une livraison complète
- Le flux Web Push n'a pas encore de mécanisme applicatif d'abonnement/enregistrement des terminaux ni de service serveur configuré avec des clés VAPID pour émettre les push. Le Service Worker sait afficher et ouvrir une notification si un push lui est transmis, mais cela ne réveille pas encore l'appareil à lui seul.
- Les boutons distincts d'appel vocal et d'appel vidéo depuis les conversations et la signalisation interne complète des appels collaborateur-à-collaborateur restent à intégrer. Le composant d'appel accepte maintenant un type audio/vidéo explicite.
- Le RPC `crm_dashboard_kpis()` n'est pas encore créé ni branché au Dashboard. Le chargement massif des tables dans `Dashboard.tsx` reste en place ; le cache React Query global est réglé à cinq minutes mais ne remplace pas ce chargement.
- Les listes détaillées du Dashboard n'ont pas encore été converties en pagination serveur.
- La migration de comptabilisation des notes de frais a été appliquée à la base et est versionnée dans `supabase/migrations/20261208074956_finalize_finance_expense_request_accounting_2_1_8.sql`.

**Publication :** aucune fusion sur `main` et aucun déploiement de production tant que le build et les éléments bloquants ci-dessus ne sont pas validés.


## 0.0.1. AgriCapital 360 — accès pleine page des modules

**Intervention du 10 décembre 2026 — branche `feat/agricapital-360-full-page-workspaces`.**

- Ajout de routes dédiées pleine page pour tous les modules présents dans l'espace AgriCapital 360 : Agenda, Réunions (vue de pilotage), Messages internes, Mail professionnel, Organisation, RH, Documents/Workspace, Budgets et Centre de décision.
- Le mode historique `/connect` conserve son écran multi-modules ; les routes dédiées réutilisent les mêmes composants métier, contrôles de permissions et données, sans dupliquer les règles.
- La barre d'onglets interne est masquée dans les routes dédiées afin que chaque module occupe sa propre page. Les formulaires et dialogues d'action restent des fenêtres secondaires, conformément aux règles UI du dépôt.
- Les ouvertures de documents et créations de documents depuis Workspace pointent désormais vers `/workspace`, et non vers l'onglet intégré de `/connect`.
- Vérifications de transformation source : routes et onglets existants contrôlés statiquement avant commit. Les tests TypeScript, tests unitaires, build, CI, revue de diff, fusion et déploiement restent à exécuter avant toute déclaration de mise en production.


## Livraison 3.1.8 — sonnerie MP3 des appels et visioconférences

**Intervention du 17 décembre 2026 — branche `feat/v3-1-8-mp3-call-ringtone`.**

- Le fichier `src/assets/AgriCapital - Investir la terre..mp3` est utilisé comme sonnerie commune des appels audio, appels vidéo et appels entrants dans les salles de visioconférence.
- Le MP3 est joué en boucle pendant la sonnerie et arrêté dès l'acceptation, le refus, l'annulation, le raccrochage ou la fermeture de l'alerte. La vibration reste active lorsque l'appareil et le navigateur la prennent en charge ; une tonalité de secours reste disponible si la lecture MP3 est refusée par le navigateur.
- L'événement Web Push d'appel est retransmis aux fenêtres CRM encore ouvertes, y compris lorsqu'elles sont en arrière-plan, afin que l'interface déclenche la sonnerie MP3 en plus de la notification système.
- Le MP3 est inclus dans le préchargement des ressources PWA. Le clic sur l'unique action de mise à jour déverrouille également la lecture audio, puis active le nouveau Service Worker.
- Version applicative, verrou npm, manifeste PWA et cache Service Worker alignés sur `3.1.8`.
- Aucun changement de schéma ou de données métier Supabase n'est requis pour cette évolution.
- Limite navigateur/OS : lorsque la PWA et tous ses contextes sont entièrement fermés ou arrêtés par le système, un Service Worker ne peut pas lire un MP3 personnalisé. Dans ce cas, la notification Push native et sa vibration restent le mécanisme d'alerte disponible ; la sonnerie MP3 démarre dès que l'application est ouverte et que le navigateur autorise la lecture.

**Contrôles à effectuer avant déclaration de production :** TypeScript, lint, tests, build, CI sur la branche, fusion unique, déploiement Vercel `READY`, vérification de la version 3.1.8 servie par `app.agricapital.ci`, puis essai réel entre deux appareils pour appels audio, vidéo et invitations de visioconférence.


## Correctifs de modification des membres et contrats clients — 17 décembre 2026

### Membres
- Les contrôles de couverture géographique et d’affectation du rôle ne bloquent plus une modification de profil effectuée par un utilisateur qui dispose de `utilisateurs.update` sans disposer des permissions de gestion des rôles.
- Les validations de formulaire disposent d’un retour toast en cas d’échec Zod ; les champs géographiques optionnels acceptent les valeurs nulles ou vides conformes au schéma.

### Clients, formules et prix
- Le catalogue de formules de l’offre d’origine est chargé même si l’instantané client ne contient que la formule choisie à la souscription.
- La formule initiale continue d’utiliser son instantané historique. Une formule différente est calculée depuis la configuration active de la même offre.
- Le changement d’offre reste refusé pour les dossiers disposant d’un instantané contractuel ; seule la formule de l’offre d’origine peut changer.
- La base valide le code de formule contre l’instantané historique ou, si celui-ci est incomplet, contre le catalogue actif de l’offre d’origine. L’instantané est complété au changement.
- Les champs financiers recalculés par hectare sont synchronisés, ainsi que la durée et le taux journalier.
- Exemple de contrôle arithmétique attendu : 24 000 000 FCFA / 10 ha = 2 400 000 FCFA/ha ; à 1 ha, le total devient 2 400 000 FCFA, avant prise en compte d’éventuels paiements déjà effectués et des règles de monnaie.

### Monnaie client
- Le déclencheur SQL de réduction du contrat inscrit le trop-perçu dans `client_monnaie_mouvements` en crédit.
- `v_monnaie_clients` calcule le solde à partir des mouvements, sans dépendre de la valeur de cache des métadonnées.
- La migration `allow_client_formula_change_from_offer_catalog` a été appliquée et les définitions des fonctions SQL ont été contrôlées après application.

### Contrôles encore nécessaires
- Test connecté avec un utilisateur autorisé : modifier un membre, enregistrer, recharger et confirmer la persistance.
- Test connecté client : modifier la superficie, vérifier les totaux avant enregistrement, enregistrer, recharger et contrôler les acquisitions et le solde de monnaie.
- Test connecté client : changer de formule sur la même offre, vérifier les tarifs, enregistrer et contrôler le contrat, l’acquisition et les prochaines mensualités.
- Vérifier le refus de changement d’offre après paiement.
- Le build Vercel et le déploiement de production restent à confirmer ; aucun parcours connecté ne doit être déclaré testé sans exécution réelle avec un compte autorisé.


## Correction formulaire client — 18 décembre 2026

- Champs d'identité, coordonnées, WhatsApp et documents réorganisés pour une meilleure adaptation aux écrans.
- Sélecteur de pays compact avec drapeau seul.
- Numéro de pièce masqué avant téléversement puis affiché et modifiable ; OCR actif sur recto et verso.
- Suppression du titre redondant du contrat et regroupement des pièces et du contrat.
- Brouillon conservé au changement d'application et lors du masquage de l'onglet ; un paramètre nouveau ne doit plus écraser un brouillon existant.
- Suppression de la relance automatique toutes les 30 secondes ; reprise au retour en ligne.
- Recalcul sur les tarifs historiques uniquement pour une formule inchangée ; aucune substitution par le catalogue actuel.

Contrôles à exécuter avant livraison : TypeScript, lint, tests, build, CI, essais desktop/mobile, OCR, reprise du brouillon, prix historiques et déploiement final READY. Aucun contrôle connecté ni déploiement n'est déclaré effectué à ce stade.


## 19 décembre 2026 — moteur contractuel et documentaire unifié
- [x] Préparer le schéma contractuel, les étapes d’approbation et le partage privé nominatif.
- [ ] Intégrer le parcours utilisateur, l’OCR complet, les signatures et les rendus PDF.
- [ ] Intégrer les modèles officiels validés par AgriCapital.
- [ ] Vérifier les permissions, tests, build et déploiement consolidé.


## Appels sortants et diagnostic Mail TPeCloud — 23 décembre 2026

### Appels audio/vidéo
- L'appelant entend maintenant une tonalité de retour d'appel locale, en double fréquence 440/480 Hz, avec un rythme régulier pendant l'attente.
- Le destinataire actif confirme la réception du signal par `ring-ack`. Cette confirmation maintient la tonalité normale chez l'appelant.
- En l'absence de confirmation après 8 secondes, la tonalité normale s'arrête et un signal distinct indique que le correspondant semble hors ligne ou injoignable. L'appel continue d'attendre jusqu'au délai de non-réponse existant.
- La sonnerie MP3 entrante déjà présente (`src/assets/AgriCapital - Investir la terre..mp3`) reste inchangée.
- Déploiement production du commit `8dd6b0fee33c9574c5ee88fc3aab9ed26fd01eee` : READY, domaine `app.agricapital.ci`. Le test réel entre deux appareils reste à effectuer ; un délai sans accusé peut aussi refléter une absence de signalisation réseau.

### Messagerie TPeCloud
- Paramètres d'hôte retrouvés : `mail.agricapital.ci`, IMAP 993/TLS, SMTP 465/SSL-TLS, IP directe `91.204.209.51`.
- Les serveurs DNS autoritaires du domaine sont TPeCloud (`dns1.tpecloud.top`, `dns2.tpecloud.top`). Le projet Vercel CRM est associé à `app.agricapital.ci` uniquement ; `mail.agricapital.ci` ne doit pas être ajouté à Vercel.
- Si l'A record mail a été supprimé, le restaurer chez TPeCloud : hôte `mail`, type A, valeur `91.204.209.51`. Ne pas modifier le domaine racine ni inventer un MX ; conserver le MX existant s'il pointe déjà vers `mail.agricapital.ci`.
- Trois boîtes restent en base avec leurs mots de passe chiffrés, version 0. La clé interne actuellement configurée dans Vercel ne déchiffre pas ces trois valeurs. Cette clé a été créée par ChatGPT le 21 décembre ; elle n'est pas un paramètre TPeCloud. La variable de compatibilité `MAIL_CREDENTIALS_ENCRYPTION_KEY_LEGACY` est une mécanique interne de code, jamais un paramètre fourni par l'utilisateur.
- Les données chiffrées n'ont pas été supprimées ni remplacées. Récupération requise : retrouver la clé interne utilisée lors de l'enregistrement des boîtes, puis migrer les trois valeurs vers la clé active. À défaut, seule une nouvelle saisie des mots de passe dans le formulaire sécurisé du CRM ou une réinitialisation TPeCloud peut rétablir les boîtes.


## Livraison 3.2.0 — réinitialisation Mail, accès e-mail et prévisionnel mensuel — 23 décembre 2026

### Messagerie
- Réinitialisation demandée par l'administrateur exécutée sur les trois connexions enregistrées dans `mailbox_connections`.
- Les curseurs IMAP, brouillons CRM liés aux boîtes, messages programmés et journaux/états associés ont été supprimés par les dépendances SQL. Les messages hébergés dans les boîtes TPeCloud n'ont pas été supprimés.
- Contrôle SQL après opération : zéro connexion, zéro curseur de synchronisation, zéro brouillon, zéro message programmé, zéro journal de réponse automatique, zéro partage de pièce jointe et zéro journal de transfert.
- Les prochaines connexions seront chiffrées avec la clé serveur principale actuellement configurée. Chaque utilisateur devra reconnecter sa boîte dans le formulaire sécurisé.

### Connexion
- Le parcours de connexion tente maintenant la résolution serveur pour tout identifiant, y compris l'adresse e-mail principale et l'adresse secondaire, avant l'authentification cliente.
- Si la résolution est temporairement indisponible, une adresse e-mail est tout de même essayée directement auprès de Supabase Auth ; les identifiants courts continuent d'exiger la résolution.
- Migration Supabase `resolve_login_by_auth_email` appliquée : le RPC `resolve_login_email` reconnaît désormais également l'adresse canonique de `auth.users.email`, en plus du nom d'utilisateur, de `profiles.email` et de l'adresse secondaire. La limitation de tentatives est conservée.

### Activité financière
- Le prévisionnel est maintenant recalculé par mois à partir des acquisitions individuelles, du tarif mensuel enregistré sur chaque acquisition, de sa date de création (jour 1), de sa première échéance à J+30 et de sa durée.
- Chaque mois du trimestre est calculé séparément ; le montant du mois courant n'est plus recopié sur les autres mois.
- Les acquisitions annulées/refusées/supprimées et les contrats soldés sont exclus.
- Tests unitaires ajoutés pour J+30, l'évolution du portefeuille, les tarifs distincts et les acquisitions annulées/contrats soldés.

### Version applicative
- Version déclarée : `3.2.0` (progression mineure depuis `3.1.9`, avec report du segment de correction arrivé à 9).
- Version centralisée dans `src/lib/appVersion.ts`, utilisée par le service worker, l'écran de connexion et la navigation principale.
- `package.json`, `package-lock.json`, manifeste PWA et cache du Service Worker alignés sur `3.2.0`.
- La page Paramètres affiche désormais « Informations de l’App » et la version intégrée, sur mobile comme sur ordinateur.

### Validation de livraison
- La version 3.2.0 est la prochaine version mineure prévue après 3.1.9. La publication doit être confirmée par le déploiement Vercel READY et le contrôle de la version servie sur `app.agricapital.ci`.

## Livraison 3.2.0 — routage contractuel et réinitialisation Nouveau client — 23 décembre 2026

### Modèles et règles contractuelles
- PalmInvest et TerraPalm : modèle personne physique pour une personne physique ; modèle personne morale / groupement pour une personne morale ou une famille / un groupement informel.
- PalmTerroir : modèle officiel d'accompagnement agricole pour les personnes physiques, personnes morales et groupements ; l'annexe reprend l'identité, la nature de l'organisation, le représentant, la formule choisie, les montants et l'échéancier.
- Pour une famille / un groupement informel, la nature (communauté ou autre organisation) est recueillie. Les justificatifs conditionnels correspondants sont contrôlés à partir des référentiels et règles documentaires déjà présents en base.
- Le serveur vérifie la qualité juridique et le modèle choisi ; un modèle personne physique ne peut pas être utilisé pour une personne morale ou un groupement, et inversement.
- Les PDF d'acquisition remplacent visuellement l'article 8.1 : propriété acquise à l'issue des 42 mois de création, sous réserve du règlement intégral du prix. La disposition est également reprise dans l'annexe personnalisée comme clause de remplacement.
- Pour PalmTerroir, l'annexe précise que seule la formule sélectionnée s'applique, rappelle les 36 mois de mise en place et les 25 ans de phase productive, et confirme la facturation séparée et progressive des intrants.
- Les modèles actifs restent ceux du stockage privé `contracts` ; aucune nouvelle table ni colonne n'est requise pour ce lot.

### Formulaires Nouveau client
- Le bouton Nouveau client du module Acquisition force une nouvelle instance du formulaire et vide aussi les états transitoires (téléphone commercial, trop-perçu, fichiers, aperçus et contrat).
- Le bouton du Tableau de bord ouvre explicitement `/nouvelle-acquisition?nouveau=1`.
- La restauration est limitée aux brouillons de nouvelle inscription appartenant à l'utilisateur courant. Les brouillons d'édition ou mal formés sont écartés ; un brouillon de création interrompue reste récupérable.

### Migration, version et validation
- Aucun changement de schéma SQL n'est nécessaire : les tables de modèles et les conditions documentaires existaient déjà. La fonction Edge `contract-workflow` doit être redéployée avec le nouveau contrôle serveur.
- Version applicative : `3.2.0`, progression mineure depuis `3.1.9`. Cache Service Worker : `agricapital-crm-v85`.
- Tests ajoutés pour le routage des modèles et les règles de restauration des brouillons.
- La publication n'est considérée terminée qu'après le build complet, le déploiement Edge Function et le contrôle HTTP/version sur `app.agricapital.ci`.

## Correctif 3.2.1 — calendrier d'acquisition sans acte de remise — 23 décembre 2026

- Les modèles PalmInvest et TerraPalm, personne physique et personne morale/groupement, sont harmonisés sur le calendrier contractuel validé.
- Toutes les occurrences visibles de « remise » relatives à la plantation sont remplacées dans les PDF générés par des repères explicites de fin de phase de création ou de début de phase productive. La mention de mensualité « remise » à un commercial est clarifiée en « versée ».
- La création dure quarante-deux (42) mois à compter de la signature. Un paiement intégral anticipé ne réduit pas cette durée ; le solde éventuel est exigible à son terme.
- La propriété est acquise à l'issue des 42 mois, sous réserve du règlement intégral du prix. La phase productive de vingt-cinq (25) ans débute à cette échéance sous la même réserve. Aucun acte ni procès-verbal distinct n'est requis.
- La règle est reprise dans l'annexe personnalisée pour prévaloir sur toute rédaction source contraire. Les modèles physiques et personnes morales ont été contrôlés visuellement sur leurs fichiers de référence.
- Version corrective : `3.2.1` (patch depuis `3.2.0`). Cache Service Worker : `agricapital-crm-v86`.

## Correctif 3.2.2 — distinction nouveau dossier / reprise de brouillon — 23 décembre 2026

- Un clic explicite sur « Nouveau client » depuis le Tableau de bord démarre une fiche vierge et écarte le brouillon précédent, puis retire le marqueur `nouveau=1` de l'URL.
- Si l'utilisateur est interrompu après avoir commencé cette nouvelle fiche, le rechargement normal de la page restaure uniquement son brouillon de nouvelle inscription valide.
- Les brouillons d'édition et les brouillons appartenant à un autre utilisateur ne sont jamais restaurés.
- Le bouton « Nouveau client » du module Acquisition continue de forcer une nouvelle instance vierge du formulaire.
- Tests ajoutés sur la distinction entre clic explicite, édition/conversion et reprise après rechargement.
- Version corrective : `3.2.2` (patch depuis `3.2.1`). Cache Service Worker : `agricapital-crm-v87`.

## Livraison corrective 3.2.3 — Mail, session et PWA — 23 décembre 2026

- **Envoyés** : l'onglet lit maintenant le dossier IMAP identifié par `\\Sent` (ou son nom équivalent) dans la boîte sélectionnée. Il affiche ainsi les messages envoyés directement depuis le webmail TPeCloud, même lorsqu'aucune ligne n'existe dans la file d'envoi CRM.
- **Configuration Mail** : un seul formulaire rassemble l'adresse, le mot de passe, le nom affiché, le port SMTP, la signature et le répondeur. Le bouton unique est « Se connecter ». La reconnexion/ajout de boîte passe par cette même fenêtre.
- **Répondeur** : un seul objet et un seul corps, un contrôle Activer/Désactiver et une sauvegarde automatique après saisie. Les mêmes champs alimentent le modèle de réponse manuelle. Les anciens boutons d'enregistrement et les blocs en double sont supprimés.
- **Signature** : les champs de signature sont enregistrés automatiquement sur la boîte active, sans modifier les champs globaux du profil.
- **Photo** : aperçu miniature de la photo du profil par défaut ; le remplacement est stocké dans un bucket privé et dans `mailbox_connections.mailbox_photo_path`, isolé par utilisateur et identifiant de boîte. Aucun changement de photo de profil ni des autres boîtes.
- **Rechargements** : aucun rechargement automatique sur `controllerchange` ni sur erreur de chargement dynamique. Une nouvelle version attend l'action explicite « Mettre à jour – V x.y.z ». Le rechargement n'a lieu qu'après cette action volontaire.
- **Version** : correctif 3.2.2 → 3.2.3 ; manifeste, paquet, verrou, Service Worker et libellé de mise à jour alignés ; cache `agricapital-crm-v89`.
- **Migration Supabase appliquée** : `20261223170000_add_mailbox_specific_profile_photos` ; colonne, bucket privé et politiques de stockage limitées au propriétaire de la boîte.


## Livraison corrective 3.2.3 — messagerie serveur et cohérence de version — 23 décembre 2026

- Version de livraison confirmée : **3.2.3**. Les références actives de l'application, des paquets, du manifeste, des tests et du cache PWA sont alignées sur cette version.
- L'onglet Envoyés lit le dossier Envoyés IMAP de la boîte active. Il inclut tous les messages présents sur le serveur, y compris ceux expédiés depuis le webmail, un téléphone ou une autre application ; il ne dépend pas du journal d'envoi CRM.
- Les dossiers IMAP disponibles sont lus depuis le serveur et restent accessibles individuellement. La liste de chaque dossier récupère tout son contenu, sans fenêtre limitée aux 200 derniers messages.
- L'onglet Échecs repère les rapports de non-distribution et de retard reçus dans la boîte serveur, indépendamment de l'origine de l'envoi.
- Les dossiers IMAP Brouillons et En attente sont utilisés lorsqu'ils existent ; les brouillons locaux et messages programmés CRM restent des solutions distinctes lorsqu'aucun dossier serveur n'est disponible.
- La configuration Mail unifiée, le répondeur automatique par boîte, la photo dédiée à chaque boîte et l'enregistrement automatique sont conservés.
- Le Service Worker ne recharge pas l'application de lui-même lors d'un changement de contrôleur. Le rechargement ne se produit qu'après action explicite sur le bouton de mise à jour, lequel affiche la version réelle.
- Contrôles de base de données : colonne `mailbox_photo_path` et bucket privé `mailbox-photos` présents en production.

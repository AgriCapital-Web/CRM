# Relecture intégrale de la feuille de route et points ouverts consolidés — 27 décembre 2026

## 01/01/2027 (nuit) — Règle : tarifs 2026 figés pour tous les clients enregistrés en 2026
- Règle métier : tout client enregistré avant le 01/01/2027 reste au tarif 2026, même en attente ; seuls les clients enregistrés à partir du 01/01/2027 reçoivent les tarifs 2027.
- `recompute_pending_pi()` est limitée aux clients créés à compter du 01/01/2027 (non validés, sans paiement validé). Les 16 clients 2026 sont tous liés à la version tarifaire 2026 ; DJAHA KOUAME et KOUAME KOMENAN SIMEON, seuls recalculés à tort, ont été rétablis.
- Instantané PalmInvest 2026 corrigé : 56 600 F/ha/mois (total 2 467 900, cash 2 467 900, tranche 2 377 200), et non 56 900.

## 01/01/2027 (soir) — Audit logique métier : re-tarification des contrats validés
- Constat : au passage aux tarifs 2027 (cron du 01/01 00:00), `recompute_pending_pi()` a recalculé tous les clients non activés, y compris DJAHA KOUAME et KOUAME KOMENAN SIMEON dont le contrat 2026 était validé et partiellement payé.
- Correction : la fonction ignore désormais les clients validés ou ayant un paiement validé ; les deux contrats sont rétablis (DJAHA 181 400 / 113 200 / 4 935 800 ; SIMEON 907 000 / 566 000 / 24 679 000), client et acquisition. Aucun paiement modifié. Aucun changement d'interface.
- Reste à décider : arrondi du contrat GNAORE (promotion 90 %), ligne ENCAISSEMENT_CLIENT du 30/09/2026 (net 180 000 / brut 100 000).

## 01/01 (fin) — Harmonisation UI : finalisation lots 1-3 et lot 4
- Lot 1 : alertes (AlertDialog) à 92 % de hauteur max avec défilement et largeur `100vw − 1 rem` ; onglets (`TabsList`) défilables horizontalement sur mobile.
- Lot 2/3 : `*` ajouté aux libellés dont le champ est contrôlé à l'enregistrement (21), « (facultatif) » sur les seuls champs e-mail, notes, observations, commentaires, sigle (22) ; les autres champs ne sont pas étiquetés tant que leur règle n'est pas établie (aucune règle devinée).
- Lot 4 : grilles de formulaires 1 colonne sur mobile dans toutes les pages (9 de plus : Workspace, paramètres, mail, publiques) ; tailles forcées de champs/boutons retirées sur paramètres, pages publiques, 360, foncier, technique, contrats, paiements, parcelles, documents, commissions, portefeuilles (30). Mail, Agenda et salles d'appel/réunion gardent leurs barres compactes.
- Reste : contrôle visuel sur captures (ordinateur et mobile) ; règles d'obligation des champs restants à confirmer formulaire par formulaire.

## 01/01 (suite) — Harmonisation UI lot 3 et fin du lot 2
- Tableaux partagés : sur mobile (< 640 px) chaque ligne devient une carte « libellé / valeur » (libellés pris dans l'en-tête, en-tête masqué) ; désactivable par `mobileCards={false}` ; 32 largeurs minimales fixes `min-w-[NNNpx]` limitées aux écrans ≥ 640 px.
- Titres de page (`h1`) harmonisés : `text-xl` mobile, `text-2xl` à partir de 640 px.
- Libellés : `*` ajouté quand le champ porte l'attribut `required` (9). Les champs obligatoires contrôlés en JavaScript et les « (facultatif) » restent à rendre systématiques formulaire par formulaire.
- Les 80 `<button>` natifs restants sont des lignes de liste cliquables (Mail, Agenda, 360, Espace de travail), conservés.
- Reste : contrôle visuel sur captures, lot 4 (Workspace/360, mail, paramètres, pages publiques).

## 01/01 — Harmonisation UI lots 1 et 2 (échelle compacte)
- Composants communs : champs, listes et boutons à 40 px sur mobile / 36 px sur ordinateur (boutons `sm` 36/32), texte des champs 16 px sur mobile (pas de zoom iOS), padding 12 px ; zone de texte 80 px mini ; boutons-icônes 40/36 px.
- Modales : largeur `100vw − 1 rem` sur mobile, hauteur max 92 % ; en-tête avec marge pour la croix ; pied d'actions collant en bas (aussi en plein écran) ; croix agrandie.
- Texte minimum 12 px : 199 tailles `text-[7..12px]` remplacées par `text-xs` (hors Dashboard, non touché).
- Formulaires : forçages `h-7/8/9`, `w-7/8/9`, `min-h-0`, `py-0` retirés sur 62 champs/listes (hors barres d'outils dense Mail et Agenda) pour que la taille vienne des composants communs ; grilles de champs à 2 ou 3 colonnes passées à 1 colonne sur mobile.
- Reste (lots 3 et 4) : tableaux en cartes sur mobile, libellés `*`/(facultatif) systématiques, boutons HTML natifs (80), pages de liste/détail, Workspace/360, mail, paramètres, pages publiques ; contrôle visuel réel à faire avec captures.

## 31/12 (soir) — Contrat officiel du formulaire d'acquisition : causes de « modèle indisponible »
- Vérifié en base : 9 modèles PDF actifs (physique, morale/groupement, PalmTerroir, convention, prestations, procuration, attestation), fichiers présents dans le stockage `contracts`. Aucun appel à `contract-workflow` / `public-acquisition` sur 24 h : le blocage était côté formulaire (instantané du contrat nul), pas à la génération.
- Simulation de toutes les combinaisons offre × formule × type de client (physique, morale, famille) avec le vrai tarif de la base : un instantané est produit pour chacune dès que le type et le numéro de pièce (personne physique) ou la nature de l'organisation sont renseignés.
- Corrections : le message de blocage donne la cause exacte, y compris type/numéro de pièce manquants (avec les deux champs de saisie directement dans la carte à l'étape de confirmation) ; la carte « Génération du contrat officiel » n'apparaît plus pour une offre sans modèle officiel (offre personnalisée : signature papier hors génération), au lieu d'afficher une erreur rouge.
- Rappel : offre `EMMANUEL_PERSONNALISEE_20261024` (famille PERSONNALISEE) n'a pas de modèle automatique ; à décider si elle doit utiliser le modèle PalmTerroir.

## 31/12 (suite) — Tableaux Finance, code mort Leads, fiche client en parallèle
- Finance : les 8 tableaux bruts utilisent le composant partagé `@/components/ui/table` ; le journal financier garde pagination et export CSV (recherche propre conservée).
- Leads : suppression du code inatteignable (`selected` n'était jamais renseigné) : dialogue fiche, relances, réaffectation, requêtes et mutations associées.
- Fiche client : 11 requêtes indépendantes lancées en parallèle (clients/parcelle/documents/attributions/plantations/acquisitions/lots/paiements/interventions/monnaie/préférences) ; parcelle remise à null quand le client n'en a plus.
- Toujours en attente : contrôle visuel mobile (hôte `app.agricapital.ci` bloqué pour l'agent), serveur TURN interne (VPS), test d'appel sur deux appareils.

## 31/12 — Contrat à l'étape de confirmation, Finance > 1 000 lignes, fiche client
- Étape de confirmation de l'acquisition : la génération du contrat recevait l'offre sans la promotion active (empreinte différente de celle contrôlée à la validation) et pouvait prendre une ligne d'offre sans la formule choisie. Elle reçoit maintenant la promotion et l'offre qui contient réellement la formule (`pickOfferForContract`), et le message de blocage donne la cause exacte (`explainContractSnapshotIssue`).
- Finance : journal, dépenses et mouvements associés sont lus par pages de 1 000 lignes (les totaux ne sont plus tronqués). Recherche du journal insensible aux accents.
- Fiche client : recherche insensible aux accents ; les 8 abonnements temps réel déclenchent un seul rechargement regroupé (800 ms).
- Import D02 corrigé : 100 ha (et non 140), migration `20261230233500`.
- Reste : 8 tableaux bruts de Finance.tsx, code mort de Leads (fiche, relances, réaffectation), requêtes séquentielles de la fiche client, TURN interne (serveur à installer), contrôle mobile, test d'appel sur deux appareils.

## 30/12 (soir) — Import du Journal des opérations (sorties) et harmonisation des écritures passées
- Source : `AgriCapital_Journal_Operations_v3.xlsx` (déc. 2024 – mai 2026). Seules les 64 sorties (D01 à D64) sont importées ; entrées, apports gérant/associés et dons ignorés pour l'instant.
- Chaque sortie suit le formulaire de sortie du CRM : une ligne `finance_expenses` (date de la sortie, catégorie du CRM, description = commentaire du journal, référence `JO-Dxx`, notes = type et catégorie d'origine) liée à une écriture `finance_transactions` (direction sortie, date à 12 h Abidjan). Total payé : 13 582 000 F, égal au total des débits du journal.
- D02 (100 ha de graines germées) : sortie partielle, 14 000 000 F au total, 7 000 000 F réglés le 07/01/2026 (règlement enregistré), 7 000 000 F restant à payer, comme le commentaire du journal.
- Correspondance des catégories : sachets/terre → FOURNITURES AGRICOLES ; semences et graines → SEMENCES ET MATÉRIEL VÉGÉTAL ; irrigation → IRRIGATION ET POMPAGE ; main-d'œuvre → MAIN-D’ŒUVRE ; entretien pépinière → ENTRETIEN ; engrais/phyto → INTRANTS AGRICOLES ; herbicides → PRODUITS PHYTOSANITAIRES ; carburant/déplacements → CARBURANT ; flyers/branding → PUBLICITÉ ET SUPPORTS DE COMMUNICATION ; prospection commerciale → MARKETING ; prospection foncière et missions Vavoua → FRAIS DE MISSION ; bureau → FOURNITURES DE BUREAU ; lancements : location/sono/déco → FRAIS DE REPRÉSENTATION, restauration → RESTAURATION, transport → LOGISTIQUE, impression → PUBLICITÉ ET SUPPORTS DE COMMUNICATION.
- Mode de paiement non renseigné dans le journal : laissé vide (comme les sorties historiques du CRM), rien d'inventé. Script : `docs/data/import_journal_operations_sorties_2026-12-30.sql` (refuse de s'exécuter deux fois).
- Harmonisation du passé (migration `20261230212745`) : 6 écritures de sortie sans lien vers leur sortie reliées ; 1 sortie à 0 F alignée sur son écriture (5 000 F) ; montant brut à 0 remis égal au net sur 30 écritures. Reste à arbitrer : un encaissement client du 30/09/2026 (net 180 000, brut 100 000), hors périmètre sorties.

## 30/12 — Corrections issues de la relecture ligne par ligne
- Finance : modifier une entrée ou un mouvement associé ne gonfle plus le montant (le formulaire reprenait le brut au lieu du net) ; KPI « Apports associés » compte aussi les nouveaux apports (`associate` / `APPORT_ASSOCIE`) ; bouton « Nouvelle entrée » en double retiré.
- Client : contrôle de superficie refuse NaN ; montants affichés sans « F CFA » répété ; « Confirmer l’acquisition ».
- Nouvelle acquisition : montants arrondis au franc comme en modification ; enregistrement de brouillon plein ne bloque plus l'étape suivante ; `min-h-dvh` ; boutons d'action à hauteur standard. La reprise automatique de soumission au rechargement est conservée (reprise après coupure voulue).
- Mail : répondeur et signature ne sont plus réécrits en base sans modification (texte par défaut corrigé, les `\n` littéraux n'étaient plus enregistrés) ; changer de dossier ne recharge plus dossiers et files ; fuite d'URL de pièce jointe fermée ; libellés `*` / (facultatif) du formulaire de boîte, hauteur h-10.
- Leads : mise à jour d'un lead conserve le lieu de résidence ; doublon et échec de statut affichent un message ; libellés (facultatif) du formulaire prospect ; textes d'aide de conversion retirés.
- Restent signalés, non traités : code mort de Leads (fiche/relances), recherche JSON non insensible aux accents (Finance, Client), rechargements concurrents de ClientDetail (15 requêtes séquentielles), 8 tables brutes de Finance, pagination des totaux Finance au-delà de 1000 lignes.

## 29/12 (après-midi) — Boîtes de dialogue centrées partout, tables partagées
- Boîtes de dialogue et alertes : le décalage dû au menu latéral n'est plus codé en dur (8 rem) mais lu dans la variable `--app-sidebar-w` posée par `MainLayout` (16 rem menu épinglé, 4 rem réduit, 0 sans menu). Pages publiques et connexion : boîtes centrées.
- Tables brutes remplacées par le composant partagé `@/components/ui/table` (recherche et pagination désactivées pour garder le comportement) : Budget personnel, Prestations indépendantes (technique), Confirmation de dossier, Analyses financières, Technicien terrain, Explorateur de schéma. Conservées : tableur d'Espace de travail et modèles HTML de mail/PDF.
- Audit ligne par ligne par sous-agents (EmailProfessional, NouvelleAcquisition, Leads, Finance, ClientDetail) toujours bloqué par la limite d'usage jusqu'à 17 h 50 UTC.

## 29/12 — Contrôle statique mobile et hauteurs de champs
- Rendu mobile réel impossible depuis l'environnement de travail (hôte de l'application bloqué, aucune dépendance installée) : contrôle par analyse du code. Tables brutes (8 fichiers) toutes dans un conteneur à défilement horizontal ; largeurs fixes ≥ 360 px uniquement derrière un point de rupture ou dans un tableau ; boîtes de dialogue limitées à 90 dvh avec défilement.
- Champs h-8/h-9 alignés sur h-10 dans AgriCapital 360 (réunion), Budget personnel, Agenda ; conservés dans les barres d'outils denses (Mail, cellules de tableau).
- À faire : remplacer les tables brutes restantes par le composant Table partagé ; audit ligne par ligne des grandes pages par sous-agents (limite d'usage atteinte jusqu'à 12 h 50 UTC) ; test visuel mobile sur appareil.

## 28/12 (soir) — Audit transversal : sécurité base, textes d'aide, hauteurs de champs
- Sécurité : accès anonyme retiré sur deux fonctions de déclencheur ; 9 index sur clés étrangères. Restent à décider (non modifiés, risque de casser le portail public) : 3 vues publiques SECURITY DEFINER, 4 fonctions publiques voulues (inscription, recruteurs, invitations réunion), protection des mots de passe divulgués à activer dans la console, 422 politiques permissives multiples.
- Interface : 63 textes d'aide retirés dans 40 fichiers (erreurs, statuts et avertissements juridiques conservés) ; descriptions de boîtes de dialogue masquées visuellement (accessibilité conservée).
- Champs : ClientForm et Profil alignés sur la hauteur standard des champs (h-10) ; plus de h-8/h-9 résiduels dans ces deux formulaires.
- Reste à auditer : pages à fort volume (EmailProfessional, NouvelleAcquisition, Leads, Finance) ligne par ligne.

## 28/12 (après-midi) — Base allégée, écritures inutiles supprimées
- Mesure : historique cron 25 Mo, réponses HTTP 24 Mo, journal 13 Mo, audit 13 Mo. Après purge et compactage : 0,7 Mo / 0,4 Mo / 0,2 Mo / 3,5 Mo.
- `actualiser_statut_client` réécrivait chaque client toutes les heures (≈40 triggers par fiche, 132 000 mises à jour cumulées) : l'UPDATE n'a plus lieu que si une valeur change.
- Audit : plus de ligne quand seul `updated_at` change ; lignes de bruit supprimées ; journal technique supprimé.
- Nettoyage planifié toutes les 6 h (historique cron 12 h, réponses HTTP 1 jour).
- Front : insertion inutile `inspiration_display_history` retirée ; journal d'activité actualisé toutes les 60 s onglet visible seulement.

## 28/12 (midi, suite) — Appels sans service externe, WhatsApp client
- Retrait du STUN Google et du relais public openrelay dans `buildIceServers` : seuls les serveurs internes (`turn-credentials` → coturn AgriCapital) sont utilisés. Le relais reste à démarrer sur un VPS (voir `docs/INTERNAL_TURN_INFRASTRUCTURE.md`) : sans lui, appels et réunions ne passent qu'en connexion directe.
- Yao Konan Emmanuel : WhatsApp aligné sur le numéro principal 0708804321 (2 fiches).

## 28/12 (midi) — OCR interne vérifié et branché partout
- Moteur `src/lib/localIdOcr.ts` (Tesseract embarqué dans `public/ocr/`, aucune clé ni service externe) testé en Chromium sur une carte d'identité de test : nom, prénoms, date et lieu de naissance, numéro de pièce, date de délivrance lus.
- Lieu de naissance : lecture de la mention « Né(e) le … à … ».
- Remplissage automatique complet (nom, prénoms, naissance, lieu, numéro) ajouté aux formulaires Propriétaire de terres et Bénéficiaire particulier, en plus de Client, Représentant, Documents du contrat et Demande de compte. Les champs déjà saisis ne sont jamais écrasés.
- Doublon téléphone : seul cas = Yao Konan Emmanuel (profil bénéficiaire + profil client), conforme à la règle ; aucune donnée modifiée. Fiches sans offre = bénéficiaires particuliers, conformes à la règle.

## 28/12 (matin) — Données, propriétaires de parcelles, OCR interne
- Doublon de téléphone : Yao Konan Emmanuel a deux fiches légitimes (profil bénéficiaire propriétaire + client PalmInvest/terrain propre) avec le même numéro : conforme à la règle ; rien modifié. Un même client peut porter le même numéro en principal et WhatsApp.
- Clients sans offre : Bolou Jean-Jacques Zagblé, Boukary Zongo, Yao Konan Emmanuel (profil) sont des bénéficiaires particuliers : sans offre par règle (voir §3). Aucun changement.
- 10 parcelles « sans propriétaire » : 9 sont des terrains propres de clients (mode_surface=propriete_client), 1 est la propriété directe de l'associé Jacques Kouakou KOUAME. Nouvelles colonnes parcelles.client_proprietaire_id et parcelles.associe_proprietaire_id, rattachement des 10 parcelles, trigger qui rattache automatiquement le client aux futures parcelles en propriété client. Parcelles.tsx affiche ce propriétaire.
- Dadegoulehé Darius et Vanié Bi Bertin : superficie_ha renseignée = total_hectares (1 ha), valeur inchangée. Yao Konan Emmanuel 0,4698 ha déclaré / 0,5 ha souscrit : volontaire (souscription personnalisée), inchangé.
- OCR interne : plus aucune clé ni service externe. Moteur Tesseract hébergé dans public/ocr (workflow manuel « Installer le moteur de lecture des pièces »), lecture dans le navigateur (src/lib/localIdOcr.ts), CSP : 'wasm-unsafe-eval'. La fonction analyze-id-document n'est plus appelée.

## 28/12 — Traçabilité lisible, schéma réel, Envoyés, appels, réunion, OCR
- Traçabilité : colonne activity_journal.est_technique (messages internes, participants, 17 000 lignes de mises à jour en masse du 07-09/12 masquées, rien supprimé) ; phrases métier (« Modification du client X ») via trigger BEFORE INSERT ; correctif audit_row_change (l'identifiant et le nom de la fiche étaient perdus à chaque modification) ; page en chronologie par jour, détail avant → après sans noms de colonnes techniques.
- Schéma de base de données : explorateur réel (RPC crm_schema_overview, tables, colonnes, clés étrangères, graphe des liaisons de la table choisie) dans Paramètres > Base de données > Schéma.
- Mail Envoyés : lignes alignées sur celles de la réception (objet, « À : », aperçu) ; regex de l'objet corrigée pour les objets sur plusieurs lignes.
- Appels : écran d'appel entrant « Appel de » + nom + photo + type ; statuts sans doublon avec le titre (« Appel vers / Appel de »).
- Réunion : le document partagé s'ouvre chez tous les participants, écran divisé uniquement quand un document est affiché.
- OCR : analyze-id-document accepte ANTHROPIC_API_KEY (prioritaire) ou LOVABLE_API_KEY ; secret à configurer côté Supabase si absent.

## 27/12 (soir) — Convention foncière : mode de signature, PV familial rectifié
- PV de consentement familial (annexe 2) : exigé UNIQUEMENT pour famille / groupement (correction d'une erreur).
- conventions_foncieres.mode_signature (physique | électronique), sélecteur « Mode de signature » dans l'onglet Parcelle ; (facultatif) sur les champs optionnels du formulaire propriétaire.
- Demande de compte relue : 6 rôles prestataires → modèles de prestation actifs en base, signature obligatoire côté fonction.
- /client : volontairement signature électronique seulement (le client signe à l'écran) ; signature physique = parcours interne du commercial.

## 27/12 — Signature bleue, modes Électronique/Physique, notifications compactes, Envoyés
- Signature manuscrite bleue partout (SignaturePad). Mode de signature : « Signature électronique » / « Signature physique ».
- Notifications : textes courts (Nouveau mail / De <nom>, Nouveau message client|interne / De <nom>), migration appliquée, sw.js nettoie titre/corps.
- Mail Envoyés : l'objet est la 1re ligne, « À : destinataire » la 2e ; la ligne ne peut plus se réduire à « … ».
- Mentions « (facultatif) » rétablies (règle : mention facultatif sur les champs optionnels, * sur les obligatoires) dans les formulaires que j'avais modifiés ; convention foncière relue (PDF Convention de mise en valeur) : annexe 2 PV de consentement exigée pour famille, groupement, personne morale ou autre.
- Reste : règle des champs (* obligatoires) sur tous les formulaires, convention foncière fidèle au document, vérif. demande de compte.

Relecture des 109 sections. Points encore ouverts (hors livraisons de ce jour), à ne pas déclarer validés sans essai réel :

- **Contrats / signature électronique** : aucun `contract_records` signé en production ; essai complet requis par type (physique, morale, famille, PalmTerroir, convention, attestation, procuration, trois prestations) via `/client` et `/nouvelle-acquisition` (mode en ligne). Cachet / signature direction / QR et partage OTP existent côté SQL et Edge ; l'envoi automatique de l'OTP par e-mail/SMS n'est pas fait.
- **Demande de compte** : le contrat de prestation conditionnel et la signature sont bien intégrés (`AccountRequest`, `submit-account-request`) — la mention « non clôturé » de la Phase 2 est obsolète ; reste l'essai réel soumission → approbation et l'OCR sur pièces réelles.
- **Convention foncière** : formulaire (`ProprietairesTerres`) avec champs et annexes conditionnelles présent ; les annexes « à fournir » restent traçables sans bloquer l'enregistrement initial. Mentions « facultatif / optionnel » retirées des formulaires (règle d'interface).
- **Organigramme** (Organisation → Organigramme) : hiérarchie PDG → DG → pôles → niveaux, photos, postes à pourvoir ; texte explicatif retiré. Aucun changement structurel nécessaire.
- **Appels / réunions** : essais sur deux appareils réels ; serveur TURN et secrets `TURN_SHARED_SECRET` / `TURN_URLS` non configurés.
- **Mail** : test mobile complet, transferts sur boîtes réelles ; les envois CRM antérieurs au 26/12 ne sont pas dans « Envoyés » (copie IMAP seulement à partir de cette date).
- **Tableau de bord** : fonction SQL d'agrégation par rôle (`crm_dashboard_kpis`) à étendre ; propriété de GPT.
- **Sécurité** : activer la protection contre les mots de passe compromis dans Supabase (action côté console) ; inventaire des fonctions SECURITY DEFINER : voir l'entrée précédente.
- **Bonus de référencement** : crédité en monnaie client du parrain (pourcentage et activation lus dans Paramètres > Offres) ; déduction directe sur l'échéance non implémentée.
- **Appareils réels / multi-profils** : les parcours métier ne sont validés qu'après essais physiques avec plusieurs profils.

# Formulaire client unique complet (pièces, signature à l'écran, contrat) — 27 décembre 2026

- Correction de la livraison précédente : `/client` n'est plus « allégé ». Le client remplit tous les champs, téléverse ses pièces et photos, signe à l'écran, génère son contrat à l'étape de confirmation et valide : tout est transmis en une fois. Même formulaire que `/nouvelle-acquisition` en mode « signature en ligne » ; seul le champ Commercial devient un contact.
- Nouvelle fonction Edge `public-acquisition` (verify_jwt=false, entrée contrôlée : types de fichiers, 8 Mo, limitation par adresse) : `upload` (pièces vers les buckets privés), `generate_contract` (transmet à `contract-workflow` sous un compte technique « formulaire public » qui n'a que `clients.create`, jamais exposé au navigateur), `submit` (création du dossier via `submit_public_acquisition`, déplacement des pièces vers `<compte technique>/clients/<client>/…`, liaison du contrat).
- Migrations `20261226234526_public_acquisition_gateway_support` (table `public_intake_system_user`, `finalize_public_acquisition`, permission technique dans `crm_user_has_app_permission`) et `20261227062128_public_acquisition_morale_fields`. `submit_public_acquisition` n'est plus exécutable par anon : seul le service passe.
- Personne morale : sigle, date de création, habilitation du représentant (statuts / PV / procuration), co-représentant ; ces champs alimentent l'annexe du contrat (`document-generator.ts`) et `clients.metadata.morale`.
- À tester sur le terrain avant annonce : parcours complet /client (physique, morale, famille), génération du PDF avec signature, rattachement dans Contrats. La fonction n'a pas pu être appelée depuis l'environnement de travail.

- Inventaire SQL (27/12) : fonctions SECURITY DEFINER du schéma public exécutables par `anon` = 5 : `list_public_recruiters`, `submit_public_client_intake`, `workspace_redeem_external_meeting_invite` (parcours publics voulus) et deux fonctions de déclencheur (retour `trigger`, non appelables en RPC). `submit_public_acquisition` et `finalize_public_acquisition` ne sont plus exécutables par anon.
- Reste à faire : organigramme, formulaires convention foncière et demande de compte, relecture intégrale de cette feuille de route, test terrain du moteur de contrats pour chaque type (physique, morale, famille, PalmTerroir, convention, attestation, procuration, prestations).

# Livraison 3.5.0 — 26 décembre 2026 · Ajustements ciblés du tableau de bord

- Performance par zone : retour aux graphiques horizontaux indépendants, chacun défilant de gauche à droite ; le code régional reste directement sous sa barre. Suppression de la liste récapitulative des codes et noms.
- Classement du mois : deux colonnes sur ordinateur, avec les quatre classements en pile à gauche et les quatre zones en tête en pile à droite. Présentation mobile inchangée.
- Données, calculs, classements, permissions et schéma Supabase inchangés ; aucune migration requise.
- Version synchronisée : 3.5.0 ; manifeste 20261226-v350 ; cache Service Worker agricapital-crm-v124.

# Client référent et bonus de référencement — 26 décembre 2026

- Étape 1 du dossier (`Etape0Offre`), entre « Mode d'enregistrement » et « Commercial » : case « Client référent » ; cochée, elle ouvre Nom, Prénoms, N° ID client (aucune mention « facultatif »). Enregistré dans `clients` (`has_referrer`, `referrer_name_snapshot`, `referrer_identifier_snapshot`), à la création et à la modification.
- Migration `20261226175947_bonus_referencement_client` : table `parametres_bonus_referencement` (activer / pourcentage par hectare, modifiable avec le droit `offres.manage_promotions`), registre `bonus_referencement`, déclencheur qui retrouve le référent par son N° ID client, déclencheur qui crée le bonus quand le dossier du client référé est validé : pourcentage = % paramétré × hectares apportés (plafonné à 100 %), pour la prochaine mensualité du référent.
- Paramètres > Offres : nouvel onglet « Bonus référencement » (activer / désactiver, pourcentage).
- Non fait : la déduction effective sur la prochaine mensualité (le calcul passe par `acquisition_current_payment_state`, `portal_days_for_amount` et `create-payment`, qui contrôlent le montant côté serveur) et l'unification du chemin /client avec /nouvelle-acquisition (les offres ne sont pas lisibles sans connexion : il faut une fonction publique dédiée).
- Moteur de contrats : les 9 modèles actifs (v3 / v1 attestation) existent dans le stockage ; aucun contrat n'a encore été signé en production (0 entrée dans `contract_signature_log`) : un essai de bout en bout par type reste à faire.

# Livraison CRM 3.3.6 — 26 décembre 2026 · Résilience PWA et Nouvel An

- Défaut corrigé : l’activation du service worker supprimait les caches précédents alors que des onglets pouvaient encore référencer des chunks Vite de l’ancienne version.
- Résilience : conservation de trois générations de caches au total ; recherche d’un ancien module JavaScript dans les caches conservés ; récupération de l’application sur le shell réseau après un échec d’import dynamique, avec une seule tentative automatique par version.
- Nouvel An : séquence plein écran responsive, décompte animé des six années précédentes jusqu’à la nouvelle année, transition de mise en scène, feux d’artifice pendant cinq secondes et vœux de la Direction d’AgriCapital.
- Accès à l’aperçu : rôle applicatif exact « pdg », une seule fois par année et par navigateur, avant le 1er janvier ; affichage de la campagne à tous les utilisateurs authentifiés du 1er au 10 janvier inclus.
- Versionnage : package.json, package-lock.json, src/lib/appVersion.ts, README, public/manifest-crm.json, index.html, public/sw.js (cache v109), CHANGELOG, roadmap et présent document. Version 3.3.6 ; manifeste 20261226-v336.
- Données : aucune migration ni modification de données métier ; caches applicatifs uniquement, IndexedDB et files offline conservés.

# Livraison CRM 3.3.5 — 26 décembre 2026 · Hyperliens enrichis et fiabilisation

- E-mails : insertion de liens sur une sélection exacte (mot, numéro, caractère ou groupe de caractères), avec texte visible conservé et destination cliquable.
- Messagerie client et échanges internes de l’espace de travail : éditeur enrichi en composition et modification ; affichage HTML assaini des liens et formats autorisés.
- Éditeur e-mail : préservation de la sélection lors de l’insertion d’un lien, y compris sur mobile.
- Tableau de bord : ajout du champ de superficie au type partagé des enregistrements géographiques mensuels ; correction des erreurs TypeScript liées aux hectares de plantation.
- Versionnement synchronisé : package.json, package-lock.json (version racine et paquet racine), src/lib/appVersion.ts, README.md, public/manifest-crm.json, index.html, public/sw.js (cache v108), CHANGELOG.md, roadmap.md et ce document. Version 3.3.5 ; manifeste 20261226-v335.
- Vérifications de livraison : TypeScript réussi ; ESLint sans erreur (avertissements existants) ; tests automatisés réussis, dont 5 tests de version ; build Vite réussi.
- Déploiement production Vercel : READY ; alias https://app.agricapital.ci ; deployment dpl_DJyxJfH3g2jekVXMhozAvATsBWj9 ; commit c3729f07e8debe617f4a9da114a3be5600328bf4.
- Point indépendant restant : le contrôle Supabase Preview échoue car certaines versions de migrations distantes ne sont pas présentes dans le dossier local. Aucun rejeu en bloc, db push global, changement de schéma ni modification des données métier n’a été effectué. Poursuivre la réconciliation sémantique dans docs/SUPABASE_MIGRATION_RECONCILIATION.md.

# Formulaire client unique par type, chargement après déploiement — 26 décembre 2026

- Le formulaire client est unique : le domaine /client est le même formulaire, sans connexion obligatoire. Il propose les trois types de client ; le RPC `submit_public_client_intake` (migration `20261226124727_public_client_intake_all_types_representant`) accepte désormais personne physique, personne morale, famille/groupement et le représentant (paramètre `p_representant`). Les pièces du représentant se joignent uniquement en saisie interne (le dépôt public ne téléverse pas de fichiers).
- Personne morale : dénomination, nature, forme juridique (SARL, SAS, Association, Fondation, Communauté religieuse, Groupement, Autre), RCCM, représentant légal obligatoire (option « Co-représentant »). Le nombre de membres ne concerne que la famille / le groupement. Changer de type vide les champs de l'autre type : aucun mélange.
- Écran d'erreur « Failed to fetch dynamically imported module » : cause = onglet ou cache d'application référençant des fichiers renommés par un déploiement. La récupération (rechargement unique, `src/lib/lazyImportRecovery.ts`) est maintenant aussi appliquée par l'écran d'erreur (`AppErrorBoundary`) ; le bouton « Réessayer » recharge la page dans ce cas.
- Appels/réunions : les identifiants du relais TURN interne (fonction `turn-credentials`) sont utilisés s'ils sont configurés ; sinon repli sur la configuration locale puis le relais public.
- Fonctions Edge (analyze-id-document, notification-dispatch, verify-independent-service-payment, sync-geography, anstat-rgph2021-import, senndo-test-send) : les versions déployées sur Supabase contenaient déjà les bonnes expressions ; seul le dépôt était erroné, il est aligné. Aucun redéploiement nécessaire.
- Reste : sigle, date de création, habilitation, qualité du représentant et co-représentant distinct du représentant légal (champs du contrat personne morale) — colonnes à créer et `contract-workflow` / `generate-contract` à mettre à jour puis redéployer ; organigramme ; convention foncière ; demande de compte ; inventaire SECURITY DEFINER.

# Livraison CRM 3.3.3 — 25 décembre 2026

- Ergonomie Leads/Prospects et Acquisition harmonisée : chaque valeur est affichée immédiatement à côté de son libellé.
- Actions Nouveau lead, Lien public et Nouveau prospect alignées ; icônes distinctes sur mobile, icône et libellé sur ordinateur.
- Export CSV regroupé avec les filtres de type Lead/Prospect.
- Messageries interne et client : menu d’actions au maintien prolongé, copie, édition limitée à 10 minutes, suppression logique et transfert multi-destinataires.
- Autorisations de modification/suppression validées par fonctions SQL dédiées ; pas d’ouverture générale des privilèges UPDATE de portail_messages.
- Version : 3.3.3 ; cache PWA agricapital-crm-v105 ; manifeste 20261225-v333.

# Formulaire client par type, envoyés, expressions régulières — 26 décembre 2026

- Formulaire client (`ClientForm`, création et modification interne) : ajout du type de client (personne physique, personne morale, famille / groupement informel). Personne morale : dénomination, nature, forme juridique, nombre de membres, représentant légal obligatoire. Famille : nom du groupe, nature, membres, représentant principal. Personne physique : cotitulaire ou mandataire optionnel. Le représentant, cotitulaire ou mandataire (identité, pièces, photo, coordonnées) est enregistré dans `client_cotitulaires_mandataires` ; il est rechargé à la modification. Le formulaire public reste réservé aux personnes physiques (le RPC `submit_public_client_intake` n'accepte que celles-ci).
- Mail : la copie de chaque message envoyé depuis le CRM est désormais déposée dans le dossier « Envoyés » du serveur (IMAP APPEND, `api/mail-dispatch.ts`) ; auparavant seuls les messages envoyés hors CRM y figuraient. Les messages envoyés avant ce correctif depuis le CRM n'ont pas été conservés (table `mail_scheduled_messages` vide) et ne peuvent pas être reconstitués.
- Mise en page de la liste des messages : expéditeur/destinataire et date sur une ligne protégée contre l'écrasement (les « … »).
- Correction d'une série d'expressions régulières écrites avec des barres obliques inversées doublées (`\\s`, `\\.`, `\\p{L}`, `\\u0300`, détection du dossier Envoyés, validation d'adresse, nettoyage de noms de fichiers, `Bearer\\s+`) dans 19 fichiers. Les fonctions Edge concernées (`verify-independent-service-payment`, `analyze-id-document`, `notification-dispatch`, `sync-geography`, `anstat-rgph2021-import`, `senndo-test-send`) doivent être redéployées pour que la correction prenne effet côté Supabase.
- Non traité dans ce lot : refonte de l'organigramme, inventaire des fonctions SQL SECURITY DEFINER exécutables par `authenticated`, relecture intégrale de la feuille de route.

# Appels internes, réunions, messagerie client, envoyés — 25 décembre 2026

- Appels internes (`InternalCallRoom`) : réécriture WebRTC en négociation parfaite par participant (décroché fiable, caméra activée en cours d'appel transmise), signaux `hello`/`accept` renvoyés jusqu'à connexion, appel de groupe (bouton « ajouter » : sonnerie chez l'invité, il peut quitter seul), état micro visible de l'autre côté, raccrochage propagé, son autoplay débloqué par un toucher. Boutons ronds, icônes seules, sur une seule ligne.
- Réseau : serveurs STUN + relais TURN. Variables `VITE_TURN_URLS`, `VITE_TURN_USERNAME`, `VITE_TURN_CREDENTIAL` (voir `.env.example`) ; à défaut, relais public Open Relay (le média reste chiffré DTLS-SRTP). À remplacer par un TURN propre en production.
- Réunions (`InternalMeetingRoom`) : boutons invisibles (blanc sur blanc) corrigés, barre d'icônes sur une ligne, lecture vidéo forcée, mêmes serveurs ICE que les appels.
- Messagerie client : plus aucune liste complète. Sans recherche : 40 conversations récentes ; avec recherche (2 caractères min.) : requête serveur limitée à 40 résultats (nom, prénoms, téléphone, identifiant). Filtre de saisie corrigé.
- Mail « Envoyés » : objet réel (en-tête décodé), destinataire affiché (« À : ») à la place de l'expéditeur.
- Tableau de bord non modifié. Aucune migration pour ce lot. Un seul déploiement.

# Tableau de bord — finances, superficies plantées et classements — 25 décembre 2026 · 3.3.2

- Les tuiles « Encaissé » et « À encaisser » sont retirées des indicateurs de tête et affichées dans le bloc Finances avec le CA prévisionnel et le taux de recouvrement en anneau.
- Les cartes métier restantes utilisent une grille responsive de 2 colonnes sur petit mobile, 3 sur tablette et 6 sur grand écran.
- Les barres de progression du trimestre affichent la part encaissée et l’écart restant ; couleurs selon le niveau atteint, vert lorsque la prévision est dépassée/atteinte.
- La superficie réellement plantée est affichée dans « Foncier & plantations ». Contrôle de production : 14 lignes de plantations, 14,5 ha bruts ; un chevauchement sur une parcelle (5 ha enregistrés pour 4 ha physiques) ; total net calculé 13,5 ha.
- Les classements sont visibles à nouveau : meilleure équipe, meilleure zone, meilleur commercial, meilleur technicien. Les activités sont affectées aux équipes de leur type ; le dernier mois actif est retenu lorsque le mois courant ne contient aucune activité.
- Les calculs financiers restent fondés sur les contrats validés et les paiements validés. Les requêtes clients, acquisitions et paiements sont également chargées pour les comptes ayant finance.view.
- Migration Supabase : aucune migration DDL requise pour ce lot. Les colonnes plantations.surface_reellement_plantee et parcelles.surface_totale_ha ainsi que les relations nécessaires existent déjà. Aucun enregistrement métier n’a été modifié.
- Réconciliation historique Supabase : aucun rejeu en bloc ni db push des migrations non classifiées. Le dossier docs/SUPABASE_MIGRATION_RECONCILIATION.md conserve les écarts historiques en attente d’analyse sémantique ; ce lot n’altère pas cet historique.
- Version 3.3.2 ; cache PWA agricapital-crm-v104 ; manifeste 20261225-v332. Le statut de déploiement est vérifié après le commit final.

# Promotions publiques, sécurité et performance SQL — 25 décembre 2026

- Page publique /remuneration : lit la promotion active (lecture anonyme déjà autorisée) ; les pourcentages de commission (comptant, recouvrement) baissent du taux de la promotion, le fixe par hectare ne change pas ; bandeau « Promotion en cours » ; mise à jour en direct.
- Supabase : 3 politiques RLS (profiles, workspace_objectives, workspace_reporting_lines) évaluent `auth.uid()` une seule fois par requête (migration appliquée, fichier aligné sur l'historique).
- Décisions de sécurité : `v_public_remuneration` reste en SECURITY DEFINER volontairement (l'accès anonyme à `offres` est interdit ; la vue n'expose que des valeurs dérivées). Les 3 fonctions publiques ouvertes à anon (formulaire d'intake, recruteurs publics, invitation de réunion externe) sont voulues. Les 152 fonctions ouvertes aux comptes connectés sont appelées par l'application : aucune révocation en bloc sans inventaire des appels `rpc(...)`.
- À faire dans le tableau de bord Supabase (non réalisable par SQL) : activer « Leaked password protection » (Auth → Sign In / Providers → mots de passe).
- Reste : fonction SQL d'agrégation du tableau de bord.

# Superficies foncières et cycle Push — 24 décembre 2026 · 3.2.9

- La page Clients ne lit plus les champs surface_fonciere_allouee_ha et surface_fonciere_restante_ha depuis les anciennes métadonnées. Elle calcule l'affecté à partir des lignes d'affectation réelles, et le restant depuis la superficie contractuelle active.
- AC_C000008 : contrat/acquisition 1 ha, affectation acquisition_lots 1 ha, plantation réelle 1 ha ; l'ancien champ de métadonnées 10 ha / 9 ha est incohérent et ne doit plus être affiché.
- L'abonnement Push n'est plus tenté automatiquement au démarrage ; seules les souscriptions locales existantes sont resynchronisées. Les refus du service Push navigateur ne génèrent plus de toast « Activation impossible ».
- Identité de l'application : AgriCapital 360, sans ancien identifiant PWA ac-teams. Version livrée 3.2.9 ; cache Service Worker v101.
# Tableau de bord — refonte compacte — 24 décembre 2026

- Existant conservé : tous les calculs, droits (`can(...)`) et sections détaillées sont inchangés ; seules l'entrée de page, le chargement et la carte changent.
- En-tête compact (photo, nom, rôle, heure, bouton Actualiser) à la place du grand bandeau ; actions rapides sur 3 colonnes en mobile.
- Nouvelle bande « Indicateurs clés » (2 colonnes mobile, 3 tablette, 6 bureau) : chaque tuile n'apparaît que si l'utilisateur a le droit correspondant (clients, leads/prospects, encaissé/reste à encaisser, impayés, propriétaires, surface plantée/à planter, interventions en retard) ; les tuiles d'alerte passent en rouge.
- Performance : dernier calcul conservé en mémoire (réaffichage immédiat au retour sur la page, actualisation silencieuse si > 1 min) ; carte des plantations chargée à la demande.
- Reste à faire : fonction SQL d'agrégation par rôle pour ne plus lire 29 tables entières (à concevoir avec GPT ; `crm_dashboard_kpis` existe).
- Livraison : branche `release/2026-12-24`, commits intermédiaires `[vercel skip]`, un seul déploiement à la fusion finale.

# Messagerie, Envoyés, commissions et Offres — 24 décembre 2026

- Base Supabase (projet App) : migration `20261224201241_commission_comptant_promo_duree` appliquée. `compute_commission_for_paiement` : fixe par hectare (10 000 PalmInvest/TerraPalm, 5 000 Flexible, 15 000 Essentielle) ; comptant = 3 % du montant encaissé ajouté à la commission d'acquisition (PARAM_COMMERCIAL_COMPTANT_TAUX) ; crédit = 2,5 % de chaque mensualité, arrêté après la dernière échéance (durée du contrat, 42 ou 36 mois) ; promotion en cours à la date du contrat = pourcentage de commission réduit du taux de la promotion, fixe inchangé. Aucune commission existante recalculée ; test à blanc sur les 19 paiements : aucune erreur, aucune ligne créée.
- Messagerie : style conversation (liste avec initiales, dernier message, heure, non-lus ; en-tête vert ; saisie sur une ligne, boutons icônes) ; retour compact sur mobile.
- Mail « Envoyés » : le serveur ne télécharge plus chaque message complet pour afficher la liste (cause des messages manquants) mais seulement l'objet décodé ; l'objet s'affiche sur 2 lignes au lieu de « … ». L'historique base (`mail_scheduled_messages`) est vide : les envois antérieurs ne sont visibles que via le dossier IMAP.
- Paramètres → Offres : textes explicatifs retirés ; la bannière de promotion indique qu'elle s'applique aussi aux % de commission.
- Tableau de bord : sources chargées par lots de 8. La refonte complète reste à faire : il lit 29 tables entières à chaque ouverture ; la bonne solution est une fonction SQL d'agrégation par rôle (`crm_dashboard_kpis` existe déjà, à étendre).
- Déploiement : Vercel a bloqué les builds (« Deployment rate limited — retry in 24 hours ») après plusieurs livraisons le même jour ; règle AGENTS.md : une seule livraison groupée par jour.

# Performance, popup des fêtes, réunions et agenda — 24 décembre 2026

- État Supabase vérifié (projet App) : modèles de contrat v3 actifs et importés, renommage « Chef d'équipe mobilisation foncière » appliqué, `submit-account-request` (v209) et `generate-contract` déployés par GPT. Aucune action restante sur les contrats côté base.
- Performance : le CRM ne précharge plus les ~50 écrans après la connexion (Dashboard, Clients, Leads, Messagerie seulement, en temps d'inactivité, jamais en connexion lente/économie de données). Cache de données : 1 minute (au lieu d'infini, source d'incohérences), conservé 15 minutes, aucun rechargement au retour sur l'onglet.
- Popup des fêtes : remplacé par une petite carte non bloquante (plus de fond sombre, plus de vidéo, plus de bouton flottant), affichée une seule fois par fête et par appareil, fermée seule après 12 s, jamais pendant une réunion/appel/connexion/page publique. Calcul du calendrier hégirien mis en cache et différé (il bloquait l'écran au démarrage).
- Réunions : la salle ne relance plus caméra, canal et connexions à chaque mise à jour de l'écran (callbacks lus via refs) ; le canal est libéré proprement à la sortie.
- Agenda : abonnement temps réel stable (n'est plus recréé à chaque chargement).
- À suivre : tableau de bord, Messagerie, Paramètres → Offres, promotions/commissions, liste « Envoyés ».

# Audit contrats, comptes prestataires et correctifs de session — 24 décembre 2026

- Modèles de contrat : le kit officiel v2 embarquait d'anciennes versions (comptant 4 %, « Lu et approuvé » dans le bloc Représentant). Les huit PDF ont été régénérés depuis les modèles Word finaux (`supabase/contract-kit/templates/`), `_shared/fields.json` recalibré (clés, zones de signature et photos identiques), `contract-template-seed` passe en **v3** (`official-kit/v3/`). La page Contrats relance l'import automatiquement si une clé officielle n'est pas active en version 3.
- `generate-contract` : imports corrigés vers `../_shared/contractEngine.ts` et `../_shared/fields.json` (le dépôt référençait des fichiers absents du dossier de la fonction).
- Demande de compte : les six postes prestataires (commercial, chef d'équipe commercial, technicien, chef d'équipe technique, mobilisateur foncier, chef d'équipe mobilisation foncière) passent par la signature d'un contrat de prestation : lecture du modèle, case « J'ai lu et j'accepte », signature. `submit-account-request` associe chaque poste au bon modèle (bug corrigé : tous recevaient le modèle commercial).
- « Superviseur de zone foncière » devient « Chef d'équipe mobilisation foncière » (code technique inchangé).
- Rechargements inutiles : l'écouteur d'authentification ne repasse plus en chargement quand la même session est ré-émise (retour sur l'onglet/l'application), cause de l'écran blanc/spinner infini.
- Reste à faire (non traité dans cette livraison) : refonte du tableau de bord, de la Messagerie, nettoyage de Paramètres → Offres, promotions appliquées aux pourcentages de commission, contrôle de la liste « Envoyés ». Voir `docs/INSTRUCTIONS_GPT_2026-12-24.md`.
- Version conservée à 3.2.7. Build/lint/tests non exécutables dans l'environnement de rédaction : à confirmer en CI Vercel.

# Correction — Catalogue Offres et rémunération — 24 décembre 2026

- Paramètres : retrait du bloc « Informations de l’App » et de la version installée.
- Paramètres → Rémunération : seuls les barèmes commerciaux, techniques et fonciers restent modifiables. Les prix, mensualités et durées ne sont plus dupliqués ici.
- Source de vérité : les commissions de recouvrement, durées et commissions comptant utilisées par le simulateur sont dérivées du catalogue `offres` via `v_public_remuneration`. La vue ne publie que les données calculatoires nécessaires, sans exposer les prix ni les mensualités bruts.
- Catalogue Offres : correction de l’enregistrement pour préserver séparément le prix comptant et le prix à échéancier ; édition directe de la mensualité et de la durée ; mise à jour limitée à l’offre sélectionnée ; suppression d’une fenêtre de détails orpheline et de mutations inutilisées.
- Supabase : suppression des paramètres dupliqués `PARAM_PRIX_*`, `PARAM_MENSUALITE_*` et `PARAM_DUREE_*` de `grille_remuneration`. Les données contractuelles restent dans `offres` et continuent de propager leurs valeurs aux simulateurs.
- Version applicative conservée à 3.2.7 ; cache PWA renouvelé pour cette livraison.

# Finalisation — Rémunération et popup des célébrations — 23 décembre 2026

- Paramètres → Rémunération : lecture des règles historiques et des paramètres `PARAM_*`, modification centralisée des barèmes, statut actif/inactif et relecture de confirmation en base. Aucun recalcul rétroactif des commissions historiques.
- Commercial : PalmInvest et TerraPalm = 10 000 FCFA/ha + 2,5 % de chaque mensualité encaissée pendant 42 mois ; comptant = 3 % du montant encaissé à la place du recouvrement ; bonus mensuel 10/15/20/25 ha = 15 000/25 000/35 000/50 000 FCFA, annulé dès 25 % d'impayés.
- PalmTerroir Essentielle = 15 000 FCFA/ha, sans mensualité ni recouvrement. PalmTerroir Flexible = 5 000 FCFA/ha + 2,5 % des mensualités encaissées pendant 36 mois.
- Technique : 5 000 FCFA par cycle complet validé (défrichage/nettoyage, préparation et mise en terre achevée) ; visites à 2 000/1 000/500 FCFA par ha et par mois, payées uniquement après réalisation et validation du compte rendu ; bonus annuel par tranche complète de 50 ha à 90/95/98 % de réussite au 12e mois.
- Foncier : 10 000 FCFA/ha mobilisé + 25 000 FCFA par tranche complète de 50 ha.
- Page publique : distinction Essentielle/Flexible, simulateurs alignés et cartes protégées contre les débordements.
- Popup : logo officiel, palette strictement vert AgriCapital #036E35, suppression des accents rouges/or et vidéo d'arrière-plan rendue visible derrière un voile léger.
- Migration additive `20261223220000_remuneration_public_page_parameters.sql` : 17 paramètres `PARAM_*` et description complète de l'intervention technique.
- Version conservée à **3.2.7** ; cache PWA renouvelé à `agricapital-crm-v97`.

# Livraison — Page publique /remuneration refondue — 23 décembre 2026

- Nouvelle page publique `/remuneration` (routes `/remuneration` et `/remuneration/:profile` inchangées) : Vue d'ensemble, Commercial, Technique et Foncier ; simulateurs à curseurs, graphiques (anneaux, barres, cumul sur 36 mois) et bonus annulé à 25 % d'impayés. `src/pages/RemunerationPublique.tsx` ne contient plus qu'un re-export vers `src/features/remuneration/RemunerationPage.tsx`.
- Moteur de calcul pur et testé : `src/features/remuneration/engine.ts` (aucun montant codé en dur), `types.ts`, `defaults.ts`, `format.ts`, `mapRows.ts`, `useRemunerationParams.ts`. Tests de parité avec l'Excel `AgriCapital_Bareme_Remuneration_v2` : commission par hectare 69 430 / 48 430 à crédit et 77 980 / 53 986 au comptant ; cumul 36 mois 17 669 675 FCFA ; 50 ha vendus par an = 803 600 FCFA.
- Règles reprises : mensualité unique par offre (56 600 PalmInvest, 36 600 TerraPalm), durée 42 mois (PalmInvest, TerraPalm) et 36 mois (PalmTerroir), recouvrement 2,5 % sur chaque mensualité encaissée pendant toute la durée, comptant 3 % (remplace le recouvrement), bonus mensuel par palier annulé à 25 % d'impayés. L'horizon de 36 mois du plan de vente est distinct de la durée des contrats.
- Données : la page lit `v_public_remuneration` et se rafraîchit en direct. Toute règle absente retombe sur `defaults.ts` : la page fonctionne avant et après la migration.
- **Migration à appliquer (additive, aucune règle existante modifiée) :** `supabase/migrations/20261223220000_remuneration_public_page_parameters.sql` — ajoute le type `parametre_simulateur`, 17 règles `PARAM_*` (`on conflict do nothing`), étend la politique anon `grille_remuneration_public_read` et la vue `v_public_remuneration` aux codes `PARAM_*`. Contrôle après application : `select count(*) from public.v_public_remuneration where code_regle like 'PARAM\_%'` doit renvoyer 17.
- Non modifié : `compute_commission_for_paiement` et les règles de commission réelles. À traiter séparément : commission comptant 3 % et arrêt du recouvrement au dernier mois de paiement (42 ou 36) dans le moteur SQL ; saisie des paramètres `PARAM_*` dans Paramètres → Rémunération.
- Version, manifeste et cache PWA inchangés. Vérifications locales : TypeScript de la fonctionnalité et tests de parité exécutés ; `npm run build` (typecheck, lint, tests) à confirmer en CI Vercel ; déploiement et migration à confirmer.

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

# Livraison 3.2.6 — Navigation globale et célébrations — 23 décembre 2026

- Portée globale : le gestionnaire HTTP commun ne relance plus la file de synchronisation sur focus ou visibilitychange. Le retour depuis un sélecteur de fichiers ou une autre application ne déclenche donc plus cette synchronisation.
- Navigation : les modules de pages sont préchargés après authentification ; React Router conserve l'écran précédent pendant les transitions de chargement des modules. Les données restent en arrière-plan et ne doivent pas bloquer l'interface.
- Célébrations : suppression de la condition profile.actif, qui pouvait empêcher l'affichage malgré une session authentifiée. La campagne planifiée s'ouvre 1,5 seconde après connexion, reste affichée jusqu'à fermeture explicite et utilise une nouvelle clé de session/événement.
- Version 3.2.6 : package, lockfile, appVersion, manifeste, URL de manifeste et cache PWA v92 alignés.
- Migration de schéma Supabase : aucune requise. Vérification du build et déploiement à confirmer.

# Livraison 3.2.5 — Mail et actualisation manuelle — 23 décembre 2026

- Mail professionnel : le dossier Envoyés récupère et analyse la source MIME des messages pour produire un aperçu du corps réel (texte ou HTML converti en texte), au lieu de réutiliser l’objet comme faux aperçu.
- Mail professionnel : les chargements de liste ne réinitialisent plus le détail du message ni l’UID sélectionné ; l’action Actualiser reste le déclencheur explicite de synchronisation.
- Suppression des événements automatiques `visibilitychange` et `online` qui relançaient la boîte lors du retour depuis une autre application ou le sélecteur de fichiers, ainsi que du polling Inbox toutes les 60 secondes.
- Service Worker : retrait des vérifications périodiques et des contrôles au retour au premier plan ; la mise à jour est demandée par l’action dédiée dans le CRM.
- Version 3.2.5 : package, lockfile, appVersion, manifeste, URL de manifeste et cache PWA v91 alignés.
- Migration de schéma Supabase : aucune requise. Contrôles de build/CI et déploiement à confirmer.

# Intervention — calendrier des célébrations et fenêtre flottante après connexion — 23 décembre 2026

- Le composant global `src/components/SeasonalCelebration.tsx` est réservé aux sessions authentifiées et aux profils actifs. La fenêtre modale apparaît cinq secondes après la connexion effective, après l'hydratation du profil et des rôles.
- La fenêtre s'ouvre au centre de l'écran sans déplacer le contenu, reste visible quinze secondes, puis se replie en pilule horizontale flottante. Une fermeture manuelle produit le même repli ; toucher la pilule rouvre la fenêtre.
- La pilule est déplaçable au pointeur ou au toucher, avec maintien dans les limites de l'écran afin de libérer les menus et commandes en bas à droite. Elle n'est jamais insérée dans le flux de page.
- Calendrier annualisé aligné sur LE GARROT : Noël (21 déc. 01 h → 25 déc. 01 h), annonce du Nouvel An (26 déc. 01 h → 31 déc. 23 h 59), vœux du 1er janvier (01 h → 23 h 59), Carême, Pâques, Ramadan, Aïd el-Fitr, Tabaski et fêtes fixes. Ramadan/Carême et fêtes mobiles ont une priorité explicite sur les fêtes ponctuelles.
- Les fenêtres sont calculées en heure de Côte d'Ivoire. Les dates islamiques utilisent le calendrier Umm al-Qura d'Intl et peuvent différer d'une journée des annonces officielles fondées sur l'observation lunaire.
- Livraison applicative 3.2.4 : modification UI uniquement, aucune migration Supabase ni donnée métier modifiée. Tests, TypeScript, lint, build, contrôle réel de connexion et déploiement Vercel : à confirmer avant clôture.

# Correctif critique — redirection après connexion — 22 décembre 2026

- Cause identifiée dans `src/hooks/useAuth.tsx` : le listener Supabase publiait immédiatement `user`, mais ne passait `loading` à `true` qu'après un `setTimeout(0)`. Pendant cette fenêtre, `ProtectedRoute` pouvait interpréter le profil et les rôles encore vides comme un compte non autorisé et renvoyer vers `/login`, alors que l'authentification venait de réussir.
- Correctif appliqué : activer l'état de chargement dans le même cycle que la réception de la session, avant de laisser le garde de route évaluer le profil et les rôles ; vider l'ancien profil uniquement lors d'un changement d'utilisateur. Le garde attend maintenant la fin de l'hydratation initiale avant toute décision de redirection.
- Aucun contournement de RLS, aucune permission ajoutée côté client et aucune modification de données.
- Vérifications CI, build, contrôle réel du parcours connexion → tableau de bord et publication Vercel : à confirmer après le commit. Ne pas déclarer la correction publiée avant le déploiement READY.

# AgriCapital CRM — feuille de route opérationnelle et mémoire durable

## 2026-12-26 — Formulaire client unique (/client = /nouvelle-acquisition) et bonus de référencement crédité

- `/client` et `/client/<téléphone commercial>` affichent désormais **le même formulaire** que `/nouvelle-acquisition` (`NouvelleAcquisition publicMode`), sans connexion : mêmes étapes, même parcours selon l'offre et le type de client. Seule différence : le champ « Commercial » est un champ contact ; le rapprochement avec le profil commercial est fait côté base, en silence. `PublicClient.tsx` supprimé.
- Mode public : pas de téléversement de pièces ni de génération/signature de contrat (l'équipe finalise et envoie le lien de signature). Création via la RPC `submit_public_acquisition` (offre, formule, superficie, type de personne, représentant, client référent), statut `a_valider`.
- Lecture anonyme (RLS) limitée aux offres actives et à leurs étapes/documents/contrats de formulaire (aucune colonne de commission).
- Bonus de référencement : à la validation du filleul, un crédit en **monnaie client** du parrain est créé (pourcentage × hectares d'une mensualité) ; il suit le mécanisme existant de monnaie client. Aucune écriture dans les paiements.
- Non fait / à vérifier : moteur de contrats et e-signature de bout en bout (0 contrat signé en production), champs personne morale (sigle, date de création, habilitation), organigramme, formulaires convention foncière et demande de compte.

## Phase 2 — formulaires client et demande de compte (en cours, 19 décembre 2026)

- Le formulaire client commun dispose d'un mode création interne dédié ; « Nouveau client » ouvre le formulaire client au lieu de détourner vers une souscription.
- La création utilise la table canonique `clients`, l'utilisateur créateur, le statut de validation normal et les contrôles RLS/géographiques existants. Les fichiers sont rattachés après création avec retour explicite en cas de pièce non enregistrée.
- Le référent client est réhydraté depuis la fiche, recherché dans les clients accessibles et sélectionné explicitement lorsqu'il existe plusieurs correspondances. Le formulaire public laisse le rapprochement au RPC sécurisé afin de ne pas exposer les fiches clients à `anon`.
- Correction du contrôle du téléphone commercial public : le motif vérifie maintenant des chiffres, et non le caractère littéral `\\d`.
- La demande de création de compte reçoit le premier lot d'implémentation : champs d'identité, recto/verso privés, OCR avec limite de débit publique, confirmation/correction manuelle, recruteur filtré par permission `utilisateurs.create` et périmètre géographique effectif.
- Les nouveaux champs sont ajoutés par une migration additive et les données d'identité sont reprises dans `profiles` à l'approbation. Les pièces recto/verso sont copiées vers le bucket privé `pieces-identite` sous le compte utilisateur.
- L'écran d'administration des demandes affiche le recto/verso privés et le recruteur associé ; l'approbation copie les pièces dans le bucket privé des identités et synchronise les données d'identité et de recruteur dans le profil.
- **Migration Phase 2 appliquée en production** : version Supabase `20261219230400` (`phase2_account_request_identity_recruiter`). Les colonnes d'identité, les pièces recto/verso, les données OCR et le recruteur existent dans `account_requests` et `profiles` ; la fonction Edge `submit-account-request` déployée utilise ces champs et `approve-account-request` transfère les pièces et données vers le profil.
- La fonction `list_public_recruiters` est maintenant ordonnée par niveau hiérarchique réel (`app_roles.niveau`) et filtrée par `utilisateurs.create`, compte actif et périmètre géographique. Contrôle en production : deux recruteurs éligibles remontent, PDG puis DG ; aucune demande de compte en attente n'a été créée pour ce test.
- Le formulaire public a été réordonné pour présenter l'identité (portrait, pièce recto/verso et OCR) avant les informations personnelles.
- **Non clôturé :** le contrat de prestation conditionnel et sa signature ne sont pas encore intégrés au formulaire de demande ; les tests réels de soumission/approbation et l'OCR sur pièces réelles restent à exécuter. CI du dernier commit en cours.
- Aucune publication de production n'est autorisée à ce stade.


## Phase 2 — harmonisation des formulaires (en cours, 19 décembre 2026)

- La branche `work/phase2-client-forms-20261219` démarre l'implémentation du parcours client unifié.
- `ClientForm` prend maintenant en charge un vrai mode création interne, distinct de la modification d'une fiche existante ; l'insertion utilise la table métier `clients`, le créateur connecté, le statut `a_valider` et les contrôles RLS/geo existants.
- Le bouton « Nouveau client » de la page Clients ouvre ce composant commun au lieu de détourner vers le parcours de souscription `/nouvelle-acquisition`.
- Les pièces jointes de création sont téléversées dans les buckets privés existants puis rattachées à la fiche ; les erreurs de pièces sont signalées séparément sans prétendre que le dépôt est complet.
- Les champs de client référent sont initialisés depuis la fiche, recherchés dans les clients existants, sélectionnables sans rapprochement arbitraire et persistés lors de la création/modification.
- Correction du motif d'expression régulière du lien commercial public dans `PublicClient.tsx` ; le formulaire public reste le même `ClientForm` et conserve le RPC canonique `submit_public_client_intake`.
- **À poursuivre avant de valider la phase 2 :** tests réels création/consultation/modification, pièces publiques et rapprochement commercial, contrôle des demandes publiques non rapprochées dans la file normale, OCR/identité et recruteur du formulaire de création de compte, contrats de prestation conditionnels, puis build/CI.
- Aucun déploiement de production déclenché. Aucun aperçu Vercel ne doit être conservé pour ce lot.


# Audit et réconciliation du socle AgriCapital 360 — 19 décembre 2026

- Projet confirmé : dépôt `AgriCapital-Web/CRM`, base Supabase `App` (`rfzfsmpsuempafhkqhra`), projet actif PostgreSQL 17.6.
- Données contrôlées et préservées : 16 clients, 19 demandes de compte, 21 profils et 26 attributions de rôles.
- Inventaire de migration actualisé : 733 fichiers SQL sur main avant cette intervention, 705 préfixes uniques, 23 préfixes dupliqués (28 occurrences supplémentaires) ; 1 274 versions distinctes Supabase avant la migration de sécurité de cette intervention.
- 939 migrations DB-only déjà archivées ; 102 migrations DB-only supplémentaires récupérées depuis l'historique Supabase dans `migration/recovered-sql-history/app/part-011.sql`. Les archives ne sont pas exécutables.
- Migration `20261219180435_phase1_scope_public_client_intakes.sql` appliquée : permission client effective et contrôle du périmètre géographique sur la politique RLS des demandes publiques. Table vide, aucune donnée touchée.
- Les deux vues d'organigramme sont en `security_invoker` ; la validation client vérifie permission et périmètre ; aucune table publique sans RLS et aucune fonction SECURITY DEFINER publique sans `search_path` fixé n'ont été relevées.
- Version : le cahier des charges mentionne 2.3.9, mais le manifeste PWA et le CHANGELOG déclarent déjà 4.0.0. La référence active est restaurée à 2.3.9 dans le paquet, le verrou npm, le code de build et le manifeste PWA, conformément au cahier des charges.
- **Phase 1 non clôturée** : les 472 versions Git-only, les 23 groupes de doublons et les 234 correspondances doivent encore être comparés sémantiquement ; baseline à restaurer sur une base de test ; revue des RPC mail et CI à confirmer.
- Aucun déploiement intermédiaire déclenché. La validation CI de la branche et les contrôles de build restent requis.


# Intervention UI — positionnement du support sur la page de connexion — 19 décembre 2026

- Déplacement du bloc « Support: +225 07 59 56 60 87 » au bord inférieur du panneau de connexion sur grand écran, avec positionnement absolu par rapport au panneau pleine hauteur.
- Sur mobile, le bloc conserve son placement en fin de colonne avec `mt-auto`.
- Fichier modifié : `src/pages/Login.tsx`.
- Aucun changement de schéma ni de données Supabase.
- Tests TypeScript/lint/Vitest/build, contrôle visuel navigateur et déploiement Vercel : à vérifier après le commit ; ne pas considérer la modification comme publiée avant un déploiement READY.

**Dernière mise à jour : 19 décembre 2026 — version de référence 4.0.0**  
**Référence à lire avant tout nouveau travail : ce document et le fichier `AGENTS.md`.**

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


## Reprise et finalisation des phases AgriCapital 360 — 19 décembre 2026

### Phase 1 — socle et navigation
- Les huit modules restent intégrés dans le même espace AgriCapital 360 ; les routes directes et alias sont conservés.
- La navigation est pilotée par les permissions disponibles et sélectionne le premier module accessible lorsque le module demandé ne l'est pas.
- Les cartes d'indicateurs superflues et le composant `TabInsights` ne sont plus présents dans l'en-tête des modules.
- Le contrôle statique du code et les contrôles CI sont effectués sur `main`.
- **Validation encore requise :** parcours visuel réel des huit modules sur téléphone et ordinateur, avec des comptes représentant les profils de permissions.

### Phase 2 — communication et collaboration
- Mail professionnel, messagerie interne, agenda unifié, appels et Drive restent accessibles par leurs routes directes.
- L'Agenda conserve les vues Jour, Semaine, Mois et Liste, les vues étendues, les invitations et les rappels.
- Le Drive accepte le glisser-déposer et l'import bureautique ; l'import d'images PNG/JPG/WEBP/GIF et leur aperçu privé sont maintenant pris en charge. Les PDF disposent également d'un aperçu à partir d'une URL signée du bucket privé.
- Les fichiers importés restent stockés dans le bucket privé `documents` ; l'aperçu utilise une URL signée temporaire.
- Les contrôles de sonnerie et de notifications Push sont présents dans le code.
- **Validation encore requise :** lecture Mail sur téléphone, tests d'appels audio/vidéo et notifications entre deux comptes et deux appareils, vérification des rappels Agenda et tests réels du Drive avec fichiers PDF et images.

### Phase 3 — organisation, RH, budgets et décision
- Les listes métier RH et les fiches de poste utilisent le composant partagé `@/components/ui/table`, avec recherche, export CSV et pagination.
- L'organigramme conserve sa présentation hiérarchique.
- Les formulaires de ligne budgétaire et de plan d'action sont présentés dans des fenêtres de saisie ; les montants des tableaux budgétaires ne se coupent plus sur plusieurs lignes.
- Le Centre de décision présente une synthèse plus compacte et des alertes sans le bloc explicatif redondant.
- Les permissions de lecture et de gestion restent vérifiées dans les composants et les politiques de données.
- **Validation encore requise :** contrôle avec des comptes RH, Finance et Direction ayant des droits différents ; vérification des états vides/erreurs et parcours visuel sur téléphone et ordinateur.

### Contrôle de livraison
- Les changements ont été commis directement sur `main`. Aucun déploiement Vercel n'a été déclaré.
- GitHub Actions sur le commit `15a66352aa115539a2fc6b4be7c565d1edbdccfa` : contrôle qualité et synchronisation réussis ; sécurité des dépendances réussie ; 48 tests Vitest réussis sur 12 fichiers ; TypeScript et build de production réussis.
- Vercel : déploiement `dpl_7fDXZ4gLXCtTkgicyofvLAvXThde`, projet `crm`, branche `main`, état `READY`, cible `production`, alias `app.agricapital.ci`. Le domaine répond HTTP 200 et sert les bundles de cette révision.
- Les validations physiques sur appareils et les contrôles avec plusieurs profils utilisateurs restent à réaliser avant de considérer les parcours métier comme totalement validés.


## Moteur contractuel — état d'implémentation au 19 décembre 2026

- Les tables `contract_records`, `contract_approvals`, `document_share_links`, `document_share_recipients` et `document_share_access_events` existent en production ; aucune donnée contractuelle n'y a encore été créée (0 dossier lors du contrôle).
- Migration `20261219230501_contract_workflow_service_access` appliquée : fonction de contrôle de périmètre client réservée à `service_role`.
- Migration `20261219230720_sort_public_recruiters_hierarchy` appliquée : classement hiérarchique des recruteurs.
- Le service `supabase/functions/contract-workflow/index.ts` est présent dans `main` et couvre dans son code la liste filtrée, le brouillon, la mise à jour, la soumission, les décisions séquentielles et la révocation d'un lien existant. **Cette Edge Function n'est pas encore déployée** et aucun écran métier ne l'appelle.
- Restent à construire : catalogue des modèles officiels, génération PDF à partir des modèles, signature, approbation finale avec cachet/signature direction/QR, partage nominatif OTP et visionneuse, intégration Drive et portail client. Les modèles officiels de prestation Technicien et Mobilisateur foncier ne figurent pas dans `docs/` ; aucune clause n'est inventée pour les remplacer.


## Correctif du moteur de validation contractuelle — 20 décembre 2026

- Migration Supabase `20261220081536_finalize_contract_approval_atomically` appliquée sur le projet CRM.
- Nouvelle RPC privée `private.finalize_contract_approval`, exécutable uniquement par `service_role`, avec verrouillage du dossier et traitement atomique de l'étape d'approbation.
- La dernière approbation passe le dossier à `approved` et renseigne `approved_at` / `approved_by`. Les étapes intermédiaires conservent `in_review` ; un refus conserve son motif et passe à `rejected`.
- Edge Function `contract-workflow` mise à jour et déployée en version 2 ; le contrôle de permission de chaque étape reste effectué côté serveur avant l'appel RPC.
- Vérification SQL : fonction présente, `SECURITY INVOKER` (non SECURITY DEFINER), `search_path` fixé ; droits d'exécution révoqués pour `public`, `anon` et `authenticated`, accordés à `service_role`.
- Limite restante : la génération du PDF final, le sceau/signature officielle, le QR vérifiable et l'interface complète de gestion des contrats ne sont pas livrés par ce correctif. Aucun modèle juridique n'est inventé.
- Le test de bout en bout avec un dossier réel reste à effectuer, car aucun `contract_records` n'existe encore en base.


## Renforcement des RPC de dispatch Mail — 20 décembre 2026

- Migration Supabase `20261220084011_restrict_mail_dispatch_rpcs_to_service_role` appliquée.
- Les neuf RPC de dispatch/répondeur/transfert qui exigent le secret Vault `mail_dispatch_secret` ne sont désormais exécutables que par `service_role`.
- Vérification effective des privilèges après migration : `anon_exec=false`, `authenticated_exec=false`, `service_exec=true` pour les neuf fonctions.
- Les RPC publiques de parcours utilisateur et les fonctions d'invitation par jeton n'ont pas été modifiées.
- L'audit Supabase reste ouvert pour les autres fonctions SECURITY DEFINER et les paramètres Auth ; aucune révocation globale n'a été appliquée.


## Réconciliation des artefacts Phase 1 — 20 décembre 2026

- Comparaison ciblée des branches historiques : les branches fortement divergentes ne sont pas fusionnées en bloc ; les fichiers sont comparés et intégrés sélectivement.
- Les trois artefacts d'inventaire de la branche `work/phase1-agricapital360` sont conservés dans `docs/data/` : manifeste Git/migrations, carte des objets et baseline de schéma.
- Ces fichiers sont datés du 19 décembre 2026. La carte des objets indique explicitement une extraction best-effort, non une preuve d'équivalence sémantique ; elle sert à prioriser les écarts et non à exécuter des migrations.
- La migration `20261219172855_allow_scoped_review_of_unassigned_public_clients.sql` est déjà présente sur `main` ; elle n'a pas été dupliquée.
- La réconciliation complète de l'ensemble des branches et des historiques SQL reste ouverte ; aucune branche n'a été supprimée.


## Alignement du dispatch Mail après restriction des RPC — 20 décembre 2026

- Le contrôle des appels a montré que `api/mail-dispatch.ts` utilisait encore la clé publique alors qu'il appelle les RPC de dispatch réservées à `service_role`.
- Le service serveur utilise désormais exclusivement `SUPABASE_SERVICE_ROLE_KEY`, sans repli vers une clé publique ; il échoue explicitement si la clé serveur manque.
- La variable `SUPABASE_SERVICE_ROLE_KEY` est configurée dans l'environnement Production Vercel du projet CRM (présence vérifiée sans lire ni exposer sa valeur).
- Le secret cron `MAIL_CRON_SECRET` continue de protéger le point d'entrée HTTP ; aucune clé privilégiée n'est envoyée au navigateur.


## Consolidation des phases 1, 2, 3 et socle de la phase 4 — 20 décembre 2026

### Phase 1 — navigation et réunions
- Les huit modules du workspace 360 restent accessibles par leurs onglets dédiés.
- Les libellés de navigation restent visibles sur petits écrans.
- Les textes d'aide redondants ont été retirés des formulaires de réunion et de l'agenda.
- Les contrôles visuels sur appareils physiques restent à effectuer après publication.

### Phase 2 — Mail, Drive et agenda
- La messagerie professionnelle utilise désormais trois colonnes simultanées sur grand écran : dossiers, liste des messages et lecteur. Sur mobile, la liste et le lecteur restent séquentiels.
- Le Drive accepte un chemin de dossier (folder_path) pour classer les documents, filtrer la bibliothèque et conserver ce classement lors de l'enregistrement ou de l'import.
- La migration ajoute le champ de dossier sans supprimer ni déplacer les documents existants.
- Les aperçus PDF et images privés déjà présents sont conservés.

### Phase 3 — organisation, RH, budget et décision
- Les tableaux métier existants continuent d'utiliser le composant de tableau partagé.
- Les montants des budgets restent non sécables et les tableaux sont contenus dans leurs zones de défilement, sans élargir la page.
- Les formulaires et dialogues conservent leurs mises en page adaptatives.
- Les vérifications sur données réelles et sur appareils physiques restent nécessaires après publication.

### Phase 4 — premier parcours contractuel intégré
- Route /contrats ajoutée avec dossiers, modèles versionnés, collecte numérique ou scan papier, pièces PDF/signature, soumission et visas séquentiels.
- Les sept PDF officiels déjà présents dans docs/ ont été importés dans le bucket privé contracts (7 fichiers, version 1). Le seed idempotent reste disponible pour rétablir le catalogue si nécessaire.
- Les validations sont atomiques : la dernière étape passe le dossier à approved, fixe le document validé et génère un code de vérification.
- Route publique /verification-contrat et QR de vérification ajoutés.
- Partage nominatif par e-mail avec lien à durée limitée, OTP à 6 chiffres, cinq tentatives maximum, journalisation et révocation ; le code OTP doit être transmis séparément au destinataire.
- Le lecteur public affiche un filigrane visuel. Il ne s'agit pas d'un filigrane incorporé dans les octets du PDF.

### Limites restant à traiter
- Le PDF final doit encore être rempli/préparé à partir du modèle officiel puis joint au dossier. Le moteur ne remplit pas encore automatiquement les champs du PDF.
- L'image de signature est conservée séparément ; l'intégration graphique et la signature électronique certifiée dans le PDF ne sont pas automatisées.
- L'OTP n'est pas envoyé automatiquement par e-mail/SMS ; le créateur le communique par un canal distinct.
- Aucun modèle officiel Technicien ou Mobilisateur foncier n'a été trouvé ; ces contrats ne sont pas proposés.
- Aucun dossier contractuel client réel n'existait lors du contrôle. Le circuit SQL a été testé dans une transaction annulée ; le parcours complet avec utilisateur réel reste à tester.


## Réconciliation de la migration interne des modèles contractuels — 20 décembre 2026

- La version Supabase `20261220091039_secure_internal_contract_template_seed` était appliquée en production mais son fichier SQL manquait dans `main`.
- La définition réelle des fonctions `private.verify_contract_template_seed_secret(text)` et `public.verify_contract_template_seed_secret(text)` a été relue dans PostgreSQL et archivée sous `supabase/migrations/20261220091039_secure_internal_contract_template_seed.sql`.
- La fonction SECURITY DEFINER est confinée au schéma privé, avec `search_path=pg_catalog`, et exécutable uniquement par `service_role`. Le wrapper public est également limité à `service_role`.
- Aucune réexécution de cette migration n'a été effectuée : la version est déjà présente dans l'historique Supabase.
- Les contrôles de build et de publication du dernier commit restent à confirmer.


## Import effectif des modèles officiels — 20 décembre 2026
- Les sept modèles PDF (acquisition personne physique/morale, convention de mise en valeur, PalmTerroir, prestation commerciale, attestation foncière, procuration) sont présents dans le bucket privé contracts.
- Les sept lignes de catalogue correspondantes sont actives dans contract_templates.
- L'import a été déclenché côté serveur par pg_net avec un secret aléatoire conservé dans Supabase Vault ; aucun secret n'a été exposé au navigateur.
- Le circuit de soumission et le dernier visa ont été retestés via les wrappers RPC publics réservés à service_role, dans une transaction annulée.


## Synchronisation du seed et des RPC de contrat — 20 décembre 2026
- Le secret d'import des modèles est généré dans Supabase Vault ; sa validation passe par une fonction privée puis un wrapper public exécutable uniquement par service_role.
- Les RPC de soumission et de validation finale ont également un wrapper public service_role-only pour leur appel depuis les Edge Functions.
- Les migrations 20261220091039 et 20261220091303 sont appliquées et versionnées.
- Les sept modèles PDF officiels sont importés dans le stockage privé ; contrôle base : 7 modèles actifs, 7 objets privés, aucun dossier contractuel client créé.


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

 
## Livraison complémentaire — 21 décembre 2026

- Les deux migrations de contrat appliquées directement en production (`20261221103254`, `20261221103729`) ont été récupérées et réintégrées dans le dépôt.
- La nouvelle migration `20261221124219` rend atomique l'enregistrement de l'approbation finale et de l'empreinte SHA-256 du PDF validé.
- Le contrôle OTP de partage documentaire est maintenant consommé par la RPC SQL atomique `consume_contract_share_otp`.
- Le secret du worker mail `MAIL_CRON_SECRET` a été synchronisé depuis Supabase Vault vers les variables Vercel de production. La clé `MAIL_CREDENTIALS_ENCRYPTION_KEY` n'a pas été remplacée : trois boîtes mail existent et une rotation non maîtrisée rendrait leurs mots de passe chiffrés illisibles.
- Les phases de formulaires client/public, d'identité et de recrutement sont présentes sur `main`. Les branches de travail Phase 1/2 contrôlées sont derrière `main` et ne contiennent pas de commits supplémentaires à fusionner.
- Les 104 branches secondaires sont divergentes pour une part importante ; seules les modifications encore absentes et compatibles doivent être reprises. Aucune fusion de masse ou suppression de branche n'est autorisée sans comparaison de contenu.
- La réconciliation des migrations reste sémantique : 473 versions Git-only et 1 040 versions DB-only à classifier. Les identifiants seuls ne justifient pas de rejouer les scripts.

 
## Complément de phase 4 — 21 décembre 2026

- Le seed privé charge désormais les deux actifs officiels de validation (signature image de la Direction et cachet AgriCapital) dans `contracts/system/approval/`.
- Au visa final, `contract-workflow` conserve le PDF original et ajoute une annexe de certification avec QR, code, référence, date, signature de Direction, cachet et empreinte du PDF source.
- Le PDF final est stocké dans un nouvel objet privé. La transaction SQL enregistre ensemble l'approbation, le chemin final, le code de vérification, l'empreinte SHA-256 et le valideur.
- Le lecteur public de vérification affiche l'empreinte SHA-256 du fichier publié. Le partage OTP consomme désormais le code via une RPC atomique.
- Le remplissage automatique des sept modèles PDF plats et l'envoi automatique de l'OTP par e-mail/SMS restent ouverts. Le PDF final préparé et signé par les parties doit encore être téléversé avant soumission.


## Reprise d'exécution des phases 1 à 4 — 21 décembre 2026

### Corrections effectivement appliquées
- Le test `src/test/app-version.test.ts` utilise désormais une expression régulière correcte pour valider trois segments numériques d'un chiffre. La version courante n'est pas figée ; la règle de progression et de report reste celle documentée dans `AGENTS.md`.
- Les deux fichiers de migration des demandes de compte ont été renommés avec les identifiants réellement présents dans `supabase_migrations.schema_migrations` : `20261221161329` et `20261221161650`. Aucun SQL n'a été rejoué en production.
- `docs/SUPABASE_MIGRATION_RECONCILIATION.md` a été actualisé avec l'instantané recalculé après cette correction.

### Comparaison des branches
- Les 104 branches secondaires présentes au moment du contrôle ont été comparées à `main` via les métadonnées GitHub (commits en avance/en retard et liste des fichiers divergents).
- Les branches de travail `work/phase1-reconciliation-20261219`, `work/phase2-client-forms-20261219` et `work/phase-1-foundation-20261219` sont derrière `main` et n'apportent aucun commit supplémentaire.
- Les branches divergentes contiennent de nombreux commits et fichiers historiques en avance, mais sont également très en retard sur `main`. Les branches représentatives liées aux formulaires, à la messagerie et aux phases 1–3 ont été inspectées au niveau des fichiers : les variantes identifiées sont anciennes, recouvertes ou moins complètes que les fichiers actuels. Aucune fusion globale ni reprise automatique n'a été faite.
- Cette comparaison de branches n'est pas une revue ligne par ligne de chacun des 104 historiques de commits ; les changements isolés encore utiles doivent être validés individuellement avant fusion.

### CI et audit de dépendances
- Le workflow `Vérification et synchronisation du projet` du commit `7b6cf9275bb8f257440d24f3c3a08dc27e16c5e6` est terminé avec succès : TypeScript, tests, build de production et lint.
- Le workflow `Security dependency remediation` du même commit est terminé avec succès : vérification applicative et audit des dépendances propres.
- Le workflow `Check Supabase Data API grants` est également terminé avec succès.
- Le contrôle des tests a corrigé une régression de test, pas une modification de la version applicative.

### Contrôles Supabase
- Aucun problème de sévérité critique n'a été remonté par le contrôle courant.
- Des avertissements restent ouverts : fonctions SECURITY DEFINER exécutables par authenticated, trois RPC publiques SECURITY DEFINER, politiques RLS permissives multiples et protection des mots de passe compromis désactivée.
- Les trois RPC publiques correspondent à des parcours publics (annuaire des recruteurs, soumission client publique et échange de jeton d'invitation). Leurs droits ne doivent pas être retirés sans tests de parcours et analyse de leur logique interne.
- Les avertissements portant sur les fonctions et politiques ne sont pas déclarés résolus par le simple succès du workflow de grants.

### État de clôture
- Les parcours publics de demande de compte, OCR, sélection de recruteur, signature et création de dossier contractuel sont présents dans le code ; les Edge Functions concernées sont actives.
- Le moteur contractuel sait produire une annexe de renseignements et intégrer une image de signature. Les sept modèles officiels sont des PDF plats sans champs AcroForm ; le remplissage positionnel de leur corps exige une cartographie de chaque modèle et une validation visuelle/juridique. Il n'est pas déclaré terminé.
- Aucun parcours E2E complet avec identité réelle n'a été exécuté ; aucun dossier contractuel de test n'a été créé dans la base de production.
- Le déploiement Vercel de production reste bloqué par le quota de déploiements du compte. Aucun déploiement de production n'a été lancé.
- La réconciliation sémantique complète des migrations historiques, la revue exhaustive des fonctions/politiques RLS, les tests E2E réels et le rendu positionnel des PDF restent des critères de clôture ouverts.


## Reprise complémentaire des quatre phases — 21 décembre 2026, lot 2.4.0

### Correction de la règle de version
Les mentions historiques de la version 2.3.9 dans les relevés du 19 décembre décrivent uniquement l'instantané de cette date. Elles ne constituent pas un verrouillage de version. La règle normative est celle de `AGENTS.md` : progression sur trois segments d'un chiffre, avec report lorsqu'un segment atteint 9. La livraison fonctionnelle de ce lot passe de 2.3.9 à **2.4.0** ; 2.3.10 reste interdit. Un helper et des tests vérifient notamment 2.3.9 → 2.4.0 et 2.9.9 → 3.0.0.

### Phase 4 — partage documentaire par OTP e-mail
- Le parcours `create_share` envoie désormais le code OTP au destinataire autorisé par e-mail, via Senndo (clé déjà présente dans Vault) avec repli Resend si Senndo n'est pas configuré.
- Le lien privé reste remis au créateur dans le CRM ; le code n'est ni retourné dans la réponse API ni affiché dans l'interface. Les deux facteurs sont donc transmis par des canaux distincts.
- En cas d'échec de livraison, le partage, son destinataire et son événement sont supprimés ; aucun lien inutilisable n'est conservé.
- La page Contrats affiche le destinataire et l'expiration du code, sans révéler le code.
- **État :** code intégré dans le lot 2.4.0 ; validation CI, publication de l'Edge Function et essai réel de délivrance restent nécessaires. Aucun e-mail de test n'a été envoyé à un destinataire réel pendant cet audit.

### Réconciliation sémantique supplémentaire
Huit migrations Git-only récentes ont été rapprochées des objets PostgreSQL actuels et des versions DB-only ultérieures :
- Les migrations Finance `20261218153000`, `20261218160000`, `20261218163000`, `20261218170000` et `20261218180000` ont leurs tables, colonnes, index et politiques présents ; les corps finaux de `finance_review_expense_request`, `finance_expense_approval_route`, `finance_submit_expense_request`, `finance_can_manage` et `finance_save_paid_expense` correspondent aux versions successives les plus récentes. Les définitions intermédiaires remplacées sont classées « supersédées », pas « à rejouer ».
- `20261219090000_unified_contract_document_engine.sql` : les cinq tables contractuelles et de partage sont présentes, avec RLS et index attendus.
- `20261219120000_public_client_intake_and_referrals.sql` : la table `public_client_intakes`, ses colonnes/index et sa politique de gestion autorisée sont présents.
- `20261219133000_public_client_same_validation_pipeline.sql` : le corps Git n'est pas le corps final en production. L'historique contient la migration DB-only `20261219125823_public_client_referrer_ambiguity_safe_match_20261219`, qui ajoute le rapprochement non ambigu des référents, puis `20261219165202` qui durcit le `search_path`. Le script Git ancien est donc classé « remplacé par une version de production plus récente » ; il ne doit pas être rejoué.

### Sécurité Supabase — revue ciblée
- Les 150 fonctions SECURITY DEFINER exécutables par `authenticated` restent un avertissement. Le contrôle a identifié 120 fonctions dont le corps contient un contrôle d'identité ou de permission explicite. Les 30 autres n'ont pas toutes un marqueur direct : plusieurs délèguent à des helpers de profil ou à des RPC métier contrôlées ; leur revue individuelle complète reste ouverte.
- Les trois RPC SECURITY DEFINER exécutables par `anon` correspondent aux parcours publics identifiés : annuaire des recruteurs, dépôt client public et échange d'invitation externe par jeton. Aucun retrait global n'est effectué.
- Les avertissements de politiques RLS permissives multiples restent ouverts. Les premières collisions observées comprennent des politiques de périmètre métier combinées aux politiques globales du PDG ou aux politiques « propriétaire/lecteur » ; chaque combinaison doit être évaluée sur son expression effective avant modification.
- La protection des mots de passe compromis est toujours désactivée. Le réglage doit être activé dans la configuration Auth Supabase ; aucune action de configuration Auth correspondante n'est disponible via les outils connectés de cette session.

### État des phases
Les phases 1 à 3 conservent leurs améliorations de code et leurs contrôles CI précédents, mais ne sont pas déclarées 100 % tant que les tests sur appareils réels, les parcours utilisateur complets et les permissions n'ont pas été vérifiés. La phase 4 progresse avec l'envoi OTP, mais le remplissage positionnel des PDF officiels plats, la validation juridique/visuelle de chaque modèle et le test E2E réel restent bloquants. Le déploiement Vercel reste suspendu au quota de déploiements ; aucun déploiement intermédiaire n'a été lancé.


## Contrôles complémentaires des phases 1 à 3 — lot 2.4.0, 21 décembre 2026

### Phase 1 — appels, réunions et notifications
- Les composants d'appel individuel et de réunion utilisent maintenant trois serveurs STUN Google et un pool ICE de 10 candidats pour améliorer la découverte de chemins directs.
- **Limite réseau :** aucun serveur TURN ni secret TURN n'est configuré dans Supabase Vault ; la table \`internal_meeting_provider_config\` ne contient pas de configuration. Les appels peuvent donc échouer derrière certains NAT ou pare-feux. Les tests audio/vidéo entre deux appareils restent obligatoires ; la configuration TURN reste à fournir avant de garantir la connectivité sur tous les réseaux.
- État push vérifié en base : 29 abonnements enregistrés, dont 15 actifs, répartis sur 3 comptes. Les 14 abonnements inactifs ne sont pas réactivés artificiellement ; il faut une nouvelle autorisation sur les appareils concernés.
- Le test de réception push en navigateur fermé/PWA fermée et l'essai réel de sonnerie/acceptation/refus restent ouverts.

### Phase 2 — Mail, Drive et agenda
- Trois boîtes Mail professionnelles sont reliées à des profils ; une liste de distribution est active avec quatre membres.
- Le transfert de la boîte de direction est activé ; 62 événements de transfert sont journalisés, dont 7 marqués comme transférés. Sept messages programmés et deux réponses automatiques sont enregistrés comme envoyés.
- Les tâches planifiées Mail, notifications et rappels Agenda sont actives dans pg_cron, à une fréquence de cinq minutes.
- Drive possède le champ \`folder_path\`, le filtrage par dossier/type, l'aperçu privé par URL signée des PDF et images et une pagination interactive de 25 documents par page (chargement actuel plafonné à 500 documents).
- Agenda propose les rappels et les vues de calendrier. Trois rappels existent en base : un en attente, un envoyé et un annulé.
- Le test mobile complet de lecture/réponse Mail, l'aperçu sur appareils réels, la vérification des transferts sur boîtes réelles et les notifications Agenda restent à faire.

### Phase 3 — organisation, RH, budgets et décision
- La page Collaborateurs & suivi RH utilise maintenant une pagination serveur par lots de 25, avec comptage exact et filtres de périmètre appliqués dans la requête ; les onglets Congés, Objectifs, Évaluations et Journal d'audit ont chacun leurs contrôles Précédent/Suivant.
- Le journal d'audit général dispose déjà d'une pagination par 50 ; le widget Activité récente affiche les cinq dernières actions et renvoie vers la traçabilité complète.
- Les données de production consultées au moment du contrôle sont peu nombreuses : 1 tâche, 1 événement, 0 demande de congé, 0 objectif, 0 évaluation, 0 décision RH, 1 document Drive, 1 notification et 17 427 entrées du journal d'activité (toutes avec détail).
- Les KPI de l'aperçu lisent au plus 500 tâches/événements ; les volumes actuels (1 et 1) ne sont pas tronqués. La comparaison des KPI avec des comptes réels de chaque profil de permission reste à effectuer.

### Conditions restantes avant clôture à 100 %
- Tests physiques multi-appareils des appels, des caméras/microphones et des notifications push.
- Configuration d'un relais TURN fiable pour les réseaux qui ne permettent pas les connexions WebRTC directes.
- Tests Mail/Drive/Agenda et RH avec plusieurs profils réels, y compris les refus d'accès attendus.
- Audit responsive visuel de tous les formulaires et tableaux métier.
- Réconciliation complète des migrations historiques et revue exhaustive des fonctions SECURITY DEFINER et des politiques RLS.
- Pour la phase 4 : déploiement de la nouvelle Edge Function OTP, essai de réception réel et cartographie visuelle/juridique des sept PDF plats.
- Publication Vercel impossible tant que le quota quotidien du compte n'est pas rétabli.


## Validation finale du lot 2.4.0 et correction d'accès RH — 21 décembre 2026

### Résultats CI sur le code applicatif
- Commit de code testé : e1582dbd4ce5f1f810e8b150fb7ab4a8227b35bb.
- TypeScript : réussi.
- Tests : 14 fichiers, 55 tests réussis.
- Build de production : réussi.
- Lint : réussi sans erreur ; 3 268 avertissements existants restent à réduire.
- Audit npm : 0 vulnérabilité (info, low, moderate, high, critical).
- Le statut Vercel reste en échec pour quota de déploiements quotidien ; aucune publication de production n'est confirmée.

### Correction RLS RH — trois migrations appliquées
Les permissions RH accordées par role_permissions à assistant_rh n'étaient pas reflétées par plusieurs politiques qui utilisaient une liste de rôles codée en dur. Les règles concernées sont désormais alignées sur private.crm_has_role_permission(text), wrapper qui vérifie le compte courant et qui est exécutable par authenticated. Les règles couvrent :
- demandes de congés (lecture et validation) ;
- objectifs (lecture et gestion) ;
- évaluations (lecture et gestion) ;
- journal de décision RH (lecture) ;
- annuaire des profils et lignes hiérarchiques (lecture/gestion).

Les deux migrations initiales ont été immédiatement corrigées par une troisième migration : la fonction crm_user_has_role_permission(uuid,text) n'est volontairement pas exécutable par authenticated, car elle permettrait de sonder les permissions d'un autre utilisateur. La version finale utilise crm_has_role_permission(text), limitée à l'utilisateur courant.

### Test RLS transactionnel
- Le rôle assistant_rh a été ajouté temporairement à un compte de test dans une transaction, puis retiré par rollback.
- Avec les permissions RH simulées, le compte a pu lire les 21 profils et les enregistrements RH de test, puis mettre à jour une demande de congé et un objectif.
- Avec un compte technicien, les mêmes lignes temporaires appartenant au PDG étaient invisibles ; le technicien ne voyait que son propre profil.
- Les demandes, objectifs, évaluations, entrées d'audit et affectations de rôle de test ont tous été annulés. Contrôle après rollback : zéro ligne résiduelle.
- Aucun utilisateur actif n'est actuellement affecté au rôle assistant_rh ; le scénario a donc été simulé transactionnellement, pas testé avec un compte RH réel.

### Reste à clôturer
La phase 3 est désormais corrigée sur le décalage matrice de permissions/RLS et dispose d'une pagination des tableaux RH. Elle ne peut pas être déclarée 100 % tant que les profils réels, les flux de décision non vides et les formulaires mobiles n'ont pas été testés. Les blocages multi-appareils/TURN, les PDF plats, les migrations historiques restantes, les avertissements de sécurité Supabase et le quota Vercel demeurent ouverts.


## État de livraison après réconciliation RH — 21 décembre 2026

- Commit applicatif et migrations/documentation : 01418dcc9b045de3b4d685f6aa2bc53d04b0d3f4.
- Vérification GitHub Actions : réussite ; TypeScript, 55 tests sur 14 fichiers, build de production et lint sans erreur.
- Sécurité dépendances : npm audit 0 vulnérabilité (0 info, low, moderate, high et critical).
- Contrôle des grants Data API : réussi.
- Supabase : aucune alerte critique détectée. Les avertissements SECURITY DEFINER/RLS et la protection des mots de passe compromis restent à traiter.
- Le code OTP 2.4.0 n'est pas encore actif en production : l'Edge Function déployée est toujours la version 28. Le déploiement backend est retenu jusqu'à ce que le frontend Vercel puisse être publié dans le même lot, afin de ne pas créer une incompatibilité avec l'ancienne interface.
- Vercel retourne toujours l'échec de quota quotidien (build-rate-limit). Aucun déploiement production n'a été réalisé.


## Contrôle financier multi-profils — 21 décembre 2026

Les fonctions de gestion financière et les politiques RLS ont été testées en lecture sous plusieurs identités authentifiées simulées, sans modifier les données :

| Profil | finance_can_manage | Dépenses visibles | Transactions visibles | Paiements visibles |
|---|---:|---:|---:|---:|
| PDG | Oui | 139 | 178 | 2 |
| DG | Oui | 139 | 178 | 2 |
| Comptable | Oui | 139 | 178 | 2 |
| Commercial | Non | 0 | 0 | 0 |
| Technicien | Non | 30 (périmètre autorisé) | 0 | 0 |

Les volumes réels présents au moment du contrôle sont : 139 dépenses (134 payées, 1 impayée, 4 partielles), 178 transactions, 2 lots de paiement et 2 paiements réussis. Les demandes de dépenses, budgets départementaux, propositions du centre de décision et traitements de paie sont actuellement vides. Les permissions et périmètres ont donc été vérifiés en lecture, mais les workflows budgétaires, de décision et de demande de dépense ne disposent pas encore de dossiers réels permettant un test E2E complet.



## Correctifs financiers et fiabilité des paiements — 21 décembre 2026

### Nettoyage des opérations de test en production
- Suppression des deux décaissements PENTEST i1011 de 100 FCFA, de leurs écritures miroir dans `finance_transactions` et de leurs événements d'audit associés.
- Suppression du paiement de commission de test PENTEST-i1037 de 1 FCFA dans `portefeuille_versement_paiements`, suppression de son écriture de journal et restauration du versement de YAO KONAN JEAN-MARIE à 5 000 FCFA dus / 0 FCFA payé / statut `valide`. La commission de 5 000 FCFA n'est pas supprimée.
- Contrôle après nettoyage : aucune des références de test concernées ne subsiste ; le total des décaissements confirmés dans `finance_payouts` est revenu à 0 FCFA.

### Paiements clients confirmés par la direction
- TIONON MADOU : ajout du complément de paiement initial de 50 000 FCFA, validé le 21/12/2026. Le total payé atteint 200 000 FCFA pour un paiement initial de 200 000 FCFA ; solde restant 0 FCFA.
- KOUAME FERDINAND KOUAKOU : le paiement de 14 000 FCFA déjà créé le 21/12/2026 à 15:28 était resté en attente et n'était donc pas intégré au cumul validé. Il a été confirmé comme reçu et validé, avec la mention de rattrapage des deux mensualités. Le cumul mensuel validé est de 14 000 FCFA, soit deux mensualités de 7 000 FCFA.

### Prévention des doublons et des écritures de test
- Le composant `ClientPaymentWorkspace` affiche maintenant les paiements en attente dans la fiche financière au lieu de les laisser invisibles dans le suivi courant.
- Une tentative de reprise réutilise le paiement en attente existant uniquement si le montant correspond ; un montant différent est bloqué avec une explication explicite. Le paiement en attente n'est plus écrasé silencieusement.
- Migration `20261221175500_block_test_financial_entries_in_production` appliquée et validée : contraintes anti-test sur `finance_payouts`, `finance_transactions`, `portefeuille_versement_paiements`, `paiements` et `finance_payout_batches`. Les cinq contraintes sont validées ; zéro ligne existante ne viole les règles.
- Contrôles de production après migration : zéro décaissement PENTEST, zéro écriture miroir de test, zéro paiement de commission PENTEST, zéro montant de décaissement confirmé résiduel ; solde initial de TIONON MADOU = 0 FCFA ; cumul mensuel validé de KOUAME FERDINAND KOUAKOU = 14 000 FCFA.
- Code de visibilité/reprise du paiement : commit `61a2f77b9bafaaa90c9b3fdae6923661d7eabaa0`. Migration et garde de production : commit `1249517d68ef1f689640df23cab94bfbaf0db4ca`.

### Publication et phases
- Ces correctifs sont intégrés à `main` et la migration est appliquée en production. La CI doit encore être contrôlée après les commits de ce lot.
- Aucun déploiement Vercel n'est déclaré : le quota quotidien de déploiement indiqué dans les contrôles précédents reste un blocage à re-vérifier avant la publication groupée.
- La phase 4 n'est pas déclarée terminée : le rendu final de chaque modèle doit encore être validé visuellement et juridiquement ; l'essai réel de réception OTP et le parcours E2E complet restent requis. Les étapes nécessitant une validation juridique ou un destinataire réel ne sont pas simulées.


## Moteur de génération contractuelle dynamique — lot 2.5.0

### Clarification fonctionnelle validée
Le besoin ne porte pas sur les champs AcroForm. Les formulaires CRM sont la source des données : ils sont enregistrés dans `clients` et `acquisitions`, puis le moteur construit le document contractuel correspondant à l'offre et à la formule.

### Implémentation préparée sur `feature/contract-engine-2-5-0`
- Les sept modèles PDF officiels déjà présents dans le stockage privé `contracts/system/templates` sont conservés comme corps juridiques complets. Leurs pages, clauses et tableaux d'origine ne sont ni aplatis ni remplacés.
- Le nouveau générateur ajoute au même PDF une annexe contractuelle paginée et structurée : identité du client, qualité juridique, cotitulaire/mandataire, offre, formule, mode de gestion, superficie, références foncières, montants par hectare et totaux, paiement initial, mensualités et tableau d'échéancier.
- Le contexte est chargé depuis les enregistrements réels `clients`, `acquisitions`, `client_cotitulaires_mandataires`, `parcelles` et les référentiels géographiques. Le PDF n'est donc pas construit uniquement à partir de champs ressaisis dans le module Contrats.
- La création d'un dossier depuis une fiche client route automatiquement PalmInvest et TerraPalm vers le modèle personne physique/morale approprié, et PalmTerroir vers son modèle dédié.
- Dans le formulaire de nouvelle acquisition, le contrat officiel est généré avant signature à partir d'un instantané des données du formulaire et des montants recalculés avec la promotion active ; le PDF peut être téléchargé, signé puis téléversé dans la même étape.
- Une empreinte du contenu contractuel empêche la soumission si l'offre, la formule, l'identité, la superficie ou les montants ont changé depuis la génération ou la signature.
- Après l'enregistrement du client, le PDF signé est copié dans le stockage contractuel privé, relié au client, enregistré comme contrat papier signé puis soumis automatiquement au circuit d'approbation. Les actions de génération, liaison et soumission sont conçues pour être reprises sans créer de doublons.
- La génération du brouillon est autorisée avant signature. Après saisie de la signature, le document généré antérieurement est invalidé et doit être régénéré ; la soumission reste impossible sans PDF complet et signature.
- Pour PalmTerroir, l’annexe qualifie AgriCapital de promoteur de l’offre et conserve la facturation distincte et progressive des intrants, sans inventer d’exclusivité d’approvisionnement.
- Les modèles technicien et mobilisateur foncier ne sont pas disponibles dans la bibliothèque officielle. Le système refuse désormais de substituer le modèle de prestation commerciale à ces contrats, afin de ne pas produire de clauses inadaptées.
- Aucun changement de schéma n'est requis : `contract_records`, les snapshots JSON, les chemins de stockage, le hash de validation et le versionnement de génération existent déjà.
- Version applicative préparée : 2.5.0 ; cache service worker : agricapital-crm-v81.

### Contrôles et livraison
- Les sept modèles officiels actifs ont été vérifiés dans `contract_templates`.
- Les données de formule et d'échéancier ont été vérifiées sur les acquisitions réelles ; aucun montant ou terme manquant n'est inventé.
- CI applicative vérifiée sur le commit précédent du lot : TypeScript, tests, build de production et lint réussis. Le workflow CI inclut désormais un contrôle Deno du moteur Edge et un test d’exécution du générateur PDF sur un modèle synthétique ; le dernier commit doit encore terminer ces contrôles avant fusion.
- La fonction Edge `contract-workflow` doit être déployée en même temps que le frontend. Le dernier contrôle de production la donnait en version 28 ; ne pas annoncer sa mise à jour avant contrôle après publication.
- Le test de réception OTP par e-mail doit être réalisé avec une adresse de destinataire autorisée. Aucun partage ni dossier de test n'est créé en production pour simuler cette réception.
- Les modèles juridiques technicien et mobilisateur restent une dépendance documentaire à fournir par la direction/juridique ; aucune clause n'est inventée pour les remplacer.


### Relais média interne AgriCapital — 22 décembre 2026
- Le client d'appel n'utilise plus les serveurs STUN publics. Il demande des identifiants TURN temporaires à l'Edge Function `turn-credentials` avant d'établir la signalisation.
- L'Edge Function est déployée avec JWT obligatoire ; elle vérifie l'utilisateur et signe des identifiants TURN REST HMAC-SHA1 limités à 10 minutes à partir du secret serveur `TURN_SHARED_SECRET`.
- Le code d'infrastructure coturn auto-hébergé est ajouté : Docker Compose, ports TURN/TLS et plage de relais, scripts firewall/installation, modèle d'environnement et documentation d'exploitation.
- Cache PWA incrémenté à `agricapital-crm-v82` pour diffuser la nouvelle logique d'appel.
- **Non activé en production :** le VPS, l'IPv4 publique, le DNS TURN, le certificat TLS et les secrets Edge Function ne sont pas configurés. Le client bloque volontairement les appels tant que le relais interne n'est pas disponible ; aucun repli sur STUN/TURN tiers n'est autorisé.
- Réception à faire avant fermeture : démarrer coturn sur le VPS AgriCapital, définir `TURN_SHARED_SECRET`, `TURN_URLS` et `TURN_CREDENTIAL_TTL=600` dans les secrets Edge Function, puis tester deux réseaux distincts et vérifier un candidat ICE `relay`.


## Popup de célébrations annuelles — 22 décembre 2026

- Ajout du composant public `src/components/SeasonalCelebration.tsx`, monté sur l’écran de connexion CRM uniquement ; aucun écran métier authentifié, module d’administration ou espace de travail n’est recouvert.
- Réutilisation de la vidéo fournie dans `public/505006117_1797931391123254.mp4` comme arrière-plan vidéo muet, en boucle et adapté au cadre du popup.
- Même comportement que Vitrine et LE GARROT : détection de la date locale Côte d’Ivoire (Africa/Abidjan), calendrier civil/familial, fêtes mobiles de Pâques et calendrier hégirien Umm al-Qura indicatif ; ouverture automatique une fois par événement et par session, fermeture automatique après 8 secondes, fermeture manuelle/Échap/clic extérieur, puis lanceur horizontal persistant en bas à droite pour réouverture.
- Interface compacte et responsive, vidéo contenue sans débordement, prise en compte des zones de sécurité mobiles et de `prefers-reduced-motion`.
- Fichiers : `src/components/SeasonalCelebration.tsx`, `src/components/seasonal-celebration.css`, `src/pages/Login.tsx` et cette feuille de route.
- Aucune migration Supabase ni modification de données requise. Tests TypeScript/lint/Vitest/build, contrôle visuel mobile/ordinateur et déploiement Vercel READY à effectuer avant clôture.


## Livraison corrective 3.3.3 — Mail, session et PWA — 23 décembre 2026

- **Envoyés** : l'onglet lit maintenant le dossier IMAP identifié par `\\Sent` (ou son nom équivalent) dans la boîte sélectionnée. Il affiche ainsi les messages envoyés directement depuis le webmail TPeCloud, même lorsqu'aucune ligne n'existe dans la file d'envoi CRM.
- **Configuration Mail** : un seul formulaire rassemble l'adresse, le mot de passe, le nom affiché, le port SMTP, la signature et le répondeur. Le bouton unique est « Se connecter ». La reconnexion/ajout de boîte passe par cette même fenêtre.
- **Répondeur** : un seul objet et un seul corps, un contrôle Activer/Désactiver et une sauvegarde automatique après saisie. Les mêmes champs alimentent le modèle de réponse manuelle. Les anciens boutons d'enregistrement et les blocs en double sont supprimés.
- **Signature** : les champs de signature sont enregistrés automatiquement sur la boîte active, sans modifier les champs globaux du profil.
- **Photo** : aperçu miniature de la photo du profil par défaut ; le remplacement est stocké dans un bucket privé et dans `mailbox_connections.mailbox_photo_path`, isolé par utilisateur et identifiant de boîte. Aucun changement de photo de profil ni des autres boîtes.
- **Rechargements** : aucun rechargement automatique sur `controllerchange` ni sur erreur de chargement dynamique. Une nouvelle version attend l'action explicite « Mettre à jour – V x.y.z ». Le rechargement n'a lieu qu'après cette action volontaire.
- **Version** : correctif 3.3.2 → 3.3.3 ; manifeste, paquet, verrou, Service Worker et libellé de mise à jour alignés ; cache `agricapital-crm-v88`.
- **Migration Supabase appliquée** : `20261223170000_add_mailbox_specific_profile_photos` ; colonne, bucket privé et politiques de stockage limitées au propriétaire de la boîte.



# Intégration de la signature électronique — 24 décembre 2026

- Analyse confirmée du schéma de production : réutilisation de `contract_records`, `contract_approvals`, `document_share_links`, `document_share_recipients` et `document_share_access_events`. Aucun second registre de contrats n'a été créé.
- Migration Supabase appliquée : `20261224120000_contract_e_signature_assets_and_audit`. Elle crée les buckets privés `contract-templates` et `contract-inputs`, ajoute le journal `contract_signature_log` avec FK vers `contract_records`, active sa RLS sans accès direct client, et limite les dépôts `contract-inputs` au dossier de l'utilisateur authentifié.
- Contrôle de schéma : `contract_records` contient déjà `contract_data`, `identity_portrait_path`, `identity_front_path`, `identity_back_path`, `signature_path`, `signed_at`, `generated_document_path`, `validated_document_path` et les métadonnées nécessaires au rattachement documentaire. `contract_approvals` et le partage documentaire existent déjà.
- Reste impérativement à faire avant livraison : installer les 8 PDF vierges et Kalam-Regular.ttf dans Storage ; intégrer et déployer `generate-contract` avec lecture RLS via `asUser`, contrôle de permission de génération, contrôle des chemins et verrouillage des contrats signés ; raccorder le parcours CRM/portail (aperçu, acceptation, signature par le client/mandataire/cotitulaire, attente des signatures requises, rattachement du PDF) ; ajouter les champs de formulaire manquants ; tests des 8 modèles et vérification de build.
- État de livraison : migration DB appliquée ; code applicatif et déploiement non livrés à cette étape. Aucun déploiement Vercel ni déploiement Edge intermédiaire n'a été lancé. Version applicative conservée à 3.2.7.


# Cartographie relationnelle de la base — 26 décembre 2026

- Paramètres → Base de données → Schéma : remplacement du schéma illustratif statique par une cartographie interactive issue des catalogues PostgreSQL réels.
- Métadonnées exposées par `public.get_database_schema()` : tables, vues, colonnes, types, nullabilité, PK, FK et règles de suppression/mise à jour. Fonction limitée aux utilisateurs authentifiés ; aucune donnée métier ni secret retourné.
- Interface : regroupement fonctionnel, recherche table/colonne, filtre par domaine, zoom, sélection d'une table, détail des colonnes et navigation entre relations, export SVG et actualisation.
- Palette AgriCapital : vert #036E35, accent doré et couleurs distinctes par domaine. Mise en page adaptée aux écrans mobiles et aux grands écrans.
- Migration : `20261226210000_database_schema_introspection.sql`. Aucun changement des données métier.
- Vérifications de build et déploiement à effectuer avant livraison finale.

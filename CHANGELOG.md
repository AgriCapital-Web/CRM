# Journal des versions AgriCapital 360

Ce journal est maintenu à chaque livraison. Chaque entrée précise les changements fonctionnels, les éventuelles migrations, les vérifications et le statut de production.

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
- Validation applicative GitHub Actions : réussite (`Vérifier AgriCapital 360`). Le workflow complémentaire d'audit dépendances a terminé en échec sur l'exigence d'un audit npm sans vulnérabilités ; les avis dépendances restants doivent être traités séparément. Déploiement Vercel de production : `READY`, déploiement `dpl_vSeXuqf8E83rMogEqoxdWmFZkZzc`, commit `7af74096bb22f70aa26d48314b9d6faf2c1cf65e`, alias `https://app.agricapital.ci`.

## Politique de versionnement
- Toute livraison doit mettre à jour simultanément `package.json`, `package-lock.json`, le manifeste PWA, le libellé visible, le cache du service worker, ce journal et `docs/CRM_OPERATING_ROADMAP.md`.
- Les migrations Supabase sont ajoutées uniquement lorsqu’un changement de schéma ou de données métier le nécessite. Elles sont documentées avec leur nom et leur résultat de vérification.
- Une version n’est déclarée en production qu’après un déploiement Vercel `READY` et le contrôle de la version servie par le domaine de production.


## Préparation de sortie Supabase — 2 décembre 2026 (hors version applicative)

- Périmètre : AgriCapital 360 et Vitrine, avec maintien de deux bases distinctes.
- Récupération et archivage des 22 sources Edge actives absentes du dépôt CRM. Les 37 dossiers de fonctions du dépôt Vitrine correspondent aux 37 fonctions actives par nom ; leurs versions déployées restent à comparer.
- Création du plan de migration dans `docs/SUPABASE_EXIT_PLAN.md` et du rapport de rapprochement des historiques dans `docs/SUPABASE_MIGRATION_RECONCILIATION.md`.
- Écarts relevés : CRM 630 fichiers SQL / 1 148 entrées historiques ; Vitrine 77 fichiers SQL / 47 entrées historiques. Aucun rejeu des migrations n'est autorisé avant rapprochement sémantique.
- TPEcloud cPanel reste à confirmer par écrit pour PostgreSQL, version, accès sécurisé, Node.js, workers, cron, sauvegardes et restauration. Aucune bascule ni modification des bases de production n'a été effectuée.

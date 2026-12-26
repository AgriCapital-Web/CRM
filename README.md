# AgriCapital 360

**Signature officielle :** La plateforme métier intelligente d’AgriCapital.

AgriCapital 360 est la plateforme métier intégrée d’AgriCapital SARL. Elle réunit les opérations commerciales, les clients, le foncier et les plantations, les paiements, la finance, les équipes, les documents et les outils de pilotage dans un environnement sécurisé.

**Fondateur et Président-Directeur Général (PDG) :** Inocent KOFFI.

**Version de l’application :** 3.4.0

## Stack

- Vite
- React + TypeScript
- Supabase
- shadcn/ui
- Tailwind CSS
- PWA / IndexedDB / synchronisation offline

## Développement

```bash
npm install
npm run dev
```

## Vérifications

```bash
npm run build
npm run typecheck
npm run lint
npm run test
```

Le projet est conçu pour fonctionner en mode offline-first : les écritures compatibles sont mises en file localement et synchronisées au retour du réseau.

## Moteur contractuel et documentaire unifié

Le socle de données contractuel est défini dans `supabase/migrations/20261219090000_unified_contract_document_engine.sql`. Il centralise les conventions foncières, acquisitions, accompagnement agricole et contrats de prestataires, avec modes en ligne / scan papier, pièces d’identité, signature, métadonnées OCR, versions de documents et validation séquentielle. Les liens documentaires privés disposent d’une liste nominative de destinataires, d’une révocation et d’un journal d’accès.

Les huit modèles contractuels officiels v3 sont présents dans le Storage privé `contract-templates/official-kit/v3/`, avec la police Kalam. Les huit clés v3 sont actives dans `contract_templates`; une copie de compatibilité est conservée dans le bucket `contracts`. Le parcours de génération utilise le moteur PDF partagé et le catalogue de champs `supabase/functions/_shared/fields.json`. La recette de bout en bout reste suivie dans `docs/CONTRACT_DOCUMENT_ENGINE_ROADMAP.md` et `docs/CRM_RECOVERY_3.2.8.md`.

Le formulaire public `/client` réutilise le composant métier `ClientForm` du CRM en mode public : le contact du commercial est saisi au téléphone, puis rapproché côté serveur avec un compte commercial actif. Les demandes sont reçues dans `public_client_intakes`, sans accès direct du rôle `anon` à la table métier `clients`. Le formulaire interne conserve ses modes création, consultation et modification. Le formulaire commun propose également la déclaration d’un client référent ; le rapprochement est enregistré pour vérification.

Le socle complémentaire du parcours client public est également présent dans la base : `public_client_intakes` reçoit les demandes en attente de traitement, avec résolution du commercial par téléphone côté serveur, tandis que les fiches `clients` disposent des champs de rattachement d'un client référent. La table de demandes n'accorde aucun accès direct au rôle `anon`. La route publique, le composant partagé et la réception serveur sont intégrés. L’affichage et le traitement des demandes en attente dans le CRM, l’envoi public des pièces jointes et les circuits de validation doivent encore être finalisés.

## Versionnement AgriCapital 360

La version suit la convention décimale AgriCapital à trois segments (MAJEUR.MINEUR.CORRECTIF), chaque segment allant de 0 à 9. Lorsqu’un segment atteint 9, il revient à 0 et l’incrément est reporté au segment de gauche : **2.3.8 → 2.3.9 → 2.4.0 → … → 2.9.9 → 3.0.0**. La notation **2.3.10 est interdite** dans cette convention. La version courante n’est jamais figée : elle évolue à chaque livraison selon l’ampleur du changement. Les tests doivent contrôler la règle, jamais imposer une version fixe.

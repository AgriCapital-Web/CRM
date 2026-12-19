# AgriCapital 360

**Signature officielle :** La plateforme métier intelligente d’AgriCapital.

AgriCapital 360 est la plateforme métier intégrée d’AgriCapital SARL. Elle réunit les opérations commerciales, les clients, le foncier et les plantations, les paiements, la finance, les équipes, les documents et les outils de pilotage dans un environnement sécurisé.

**Fondateur et Président-Directeur Général (PDG) :** Inocent KOFFI.

**Version de l’application :** 4.0.1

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

Les modèles officiels et leurs clauses ne sont pas embarqués par défaut : ils seront intégrés après réception et validation des fichiers AgriCapital. Voir `docs/CONTRACT_DOCUMENT_ENGINE_ROADMAP.md` pour le périmètre et les contrôles restants.

Le socle complémentaire du parcours client public est également présent dans la base : `public_client_intakes` reçoit les demandes en attente de traitement, avec résolution du commercial par téléphone côté serveur, tandis que les fiches `clients` disposent des champs de rattachement d'un client référent. La table de demandes n'accorde aucun accès direct au rôle `anon`. Cette migration de données est appliquée ; les écrans, la réception serveur et le traitement CRM restent à intégrer avant publication du parcours `/client`.

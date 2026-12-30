# Intégration FeexPay — AgriCapital 360

## État préparé

Le connecteur serveur `feexpay-payment` est préparé. Il reste inactif tant que les secrets ne sont pas ajoutés et que `FEEXPAY_ENABLED` n'est pas réglé sur `true`. KKiaPay n'est plus proposé pour les nouveaux encaissements CRM ; ses tables, événements et fonctions historiques restent conservés pour l'audit et les anciens règlements.

## Secrets à ajouter dans Supabase

Projet `rfzfsmpsuempafhkqhra` → **Edge Functions → Secrets**.

| Secret | Valeur |
|---|---|
| `FEEXPAY_API_KEY` | Clé privée API FeexPay (jamais dans le navigateur) |
| `FEEXPAY_SHOP_ID` | Identifiant public de la boutique |
| `FEEXPAY_WEBHOOK_SECRET` | Secret aléatoire fort, identique à celui du webhook FeexPay |
| `FEEXPAY_ENV` | `sandbox` pour les essais, puis `production` |
| `FEEXPAY_ENABLED` | Laisser `false` jusqu'à validation, puis passer à `true` |

Ne jamais ajouter la clé privée dans `VITE_*`, GitHub ou le navigateur.

## Webhook marchand

URL à renseigner dans la boutique FeexPay :

`https://rfzfsmpsuempafhkqhra.supabase.co/functions/v1/feexpay-payment`

Événements : `transaction.successful` et `transaction.failed`.
Authentification : **Bearer**, avec la même valeur que `FEEXPAY_WEBHOOK_SECRET`.

Le serveur vérifie ensuite le statut directement auprès de FeexPay, contrôle la devise et le montant, rattache la référence au paiement AgriCapital et finalise le règlement de manière idempotente. Le retour navigateur ne valide jamais un paiement.

## Canaux Côte d'Ivoire préparés

- Orange Money : `orange_ci`
- Wave : `wave_ci`
- MTN Money : `mtn_ci`
- Moov Money : `moov_ci`
- Carte Visa/Mastercard : `card`

Le numéro Mobile Money est transmis au format ivoirien international `225XXXXXXXXXX`. Les paiements Wave/Orange et cartes peuvent rediriger vers la page hébergée FeexPay. Les paiements MTN/Moov restent en attente jusqu'au statut final du fournisseur.

Pour les cartes, FeexPay documente des frais payés par le client de 3,5 % pour une carte UEMOA et 3,9 % hors UEMOA. Ces frais ne sont pas ajoutés une seconde fois par AgriCapital.

## Essais et mise en production

### Scénarios sandbox documentés

Utiliser uniquement les numéros de test fournis par FeexPay, en respectant le format de chaque réseau. En sandbox, les deux derniers chiffres pilotent le résultat :
- **00** : succès immédiat ;
- **01** : échec pour solde insuffisant ;
- **05** : attente puis succès (environ 20 secondes) ;
- **06** : attente puis échec ;
- **02** : erreur HTTP 503 ;
- **03** : échec après délai ;
- **04** : numéro invalide.

Les numéros réels ne fonctionnent pas en sandbox. En production, MTN, Wave et Orange répondent d'abord `PENDING` : le webhook est indispensable pour la confirmation finale. Les paiements par carte nécessitent l'activation/KYC carte du compte marchand en production.

1. Créer/valider la boutique et récupérer la clé privée et le Shop ID.
2. Enregistrer les secrets avec `FEEXPAY_ENV=sandbox` et `FEEXPAY_ENABLED=false`.
3. Configurer le webhook puis activer `FEEXPAY_ENABLED=true` pour les essais.
4. Tester les statuts `SUCCESSFUL`, `FAILED`, `PENDING`, les doublons webhook et les montants incorrects.
5. Après validation du compte marchand, remplacer la clé sandbox par la clé de production, régler `FEEXPAY_ENV=production` et conserver `FEEXPAY_ENABLED=true`.

Documentation officielle : https://docs.feexpay.me/

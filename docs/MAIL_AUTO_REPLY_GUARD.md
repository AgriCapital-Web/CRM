# Protection du répondeur automatique Mail

Le traitement est exécuté en arrière-plan par le worker `api/mail-dispatch.ts`, appelé par le cron Mail existant (une fois par minute).

## Politique de réponse

Le worker analyse chaque message avant toute tentative d'envoi. Le filtre est volontairement fermé en cas de doute : seules les correspondances individuelles classées `primary` peuvent recevoir une réponse automatique.

Sont exclus :
- les expéditeurs techniques et adresses de type no-reply, notifications, alertes, newsletter, marketing, campagnes, promotions, bounce et mailer-daemon ;
- les messages portant des en-têtes d'automatisation ou de diffusion (`Auto-Submitted`, `Precedence`, `List-Id`, `List-Unsubscribe`, `X-Auto-Response-Suppress`, identifiants de campagne, etc.) ;
- les confirmations, alertes, rapports automatiques, codes de vérification et erreurs de livraison ;
- les campagnes détectées par leurs sujets, liens de désinscription et formulations de diffusion ;
- les messages internes AgriCapital, les messages émis par la boîte elle-même, les adresses invalides et les messages antérieurs à l'activation du répondeur.

Les cas ambigus sont classés `uncertain` et ne déclenchent aucune réponse. Le motif du blocage est conservé dans le journal du répondeur.

## Anti-boucle et anti-duplication

Les réponses émises portent les en-têtes `Auto-Submitted: auto-replied`, `X-Auto-Response-Suppress: All` et `X-AgriCapital-Auto-Reply: 1`. Le worker conserve le verrou, la déduplication par UID et la fenêtre anti-répétition de 48 heures par expéditeur et objet.

## Tests

Les règles sont couvertes par `src/test/mail-auto-reply-guard.test.ts` : correspondance humaine, adresses techniques, en-têtes de listes, campagnes, promotions, notifications, erreurs de livraison et cas ambigus.

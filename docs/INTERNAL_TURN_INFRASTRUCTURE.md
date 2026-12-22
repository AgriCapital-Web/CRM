# Relais média TURN interne — AgriCapital

## Architecture retenue

Les appels audio/vidéo du CRM utilisent exclusivement un relais TURN exploité par AgriCapital. Aucun serveur STUN/TURN public ou fournisseur de relais externe n'est configuré dans le client.

- **Relais média :** coturn auto-hébergé sur un VPS AgriCapital, Docker Compose, réseau hôte.
- **Transport :** TURN/UDP et TURN/TCP sur 3478 ; TURN/TLS sur 5349.
- **Plage relais :** 49160–49200 UDP/TCP.
- **Authentification :** TURN REST avec secret partagé serveur à serveur ; identifiants temporaires de 10 minutes signés HMAC-SHA1.
- **Émission des identifiants :** Edge Function Supabase `turn-credentials`. Elle valide elle-même soit le JWT d'un membre connecté, soit le hash d'une invitation externe déjà échangée, encore valide et non révoquée. La passerelle JWT de cette fonction est désactivée uniquement pour permettre le parcours invité ; l'authentification applicative reste obligatoire.
- **Confidentialité :** le secret statique reste sur le VPS et dans les secrets Edge Function ; il n'est jamais envoyé au navigateur. Les identifiants temporaires sont liés à l'UUID du membre ou à l'invitation et expirent.
- **Média :** WebRTC chiffre les flux avec DTLS-SRTP. Le relais transporte les paquets chiffrés sans les déchiffrer.

Tous les parcours — appels internes, réunions internes et invités externes — utilisent exclusivement les identifiants TURN émis par l'infrastructure AgriCapital. Aucun serveur STUN/TURN public n'est utilisé en secours. Vercel et Supabase Edge Functions ne relaient pas les flux média.

## État de livraison

Le code client et les deux parcours d'émission des identifiants (membre et invité) sont ajoutés au dépôt. L'Edge Function est déployée ; elle vérifie le JWT membre ou l'invitation invitée dans son code. Le service coturn est prêt à être installé, mais il n'est pas encore démarré : aucune adresse IP publique, aucun serveur VPS, aucun DNS TURN ni certificat TLS n'ont été fournis ou configurés. Ne pas annoncer les appels TURN opérationnels avant le test de connectivité réel.

## Pré-requis d'infrastructure

1. Un VPS Linux administré par AgriCapital avec IPv4 publique stable, Docker Engine et Docker Compose.
2. Un enregistrement DNS A `turn.agricapital.ci` pointant vers l'IPv4 du VPS (ou remplacer ce nom partout par le nom TURN choisi).
3. Certificat TLS valide pour ce nom. Exemple Let's Encrypt : ouvrir temporairement TCP 80, puis émettre le certificat HTTP-01.
4. Autoriser dans le pare-feu du VPS **et** dans le pare-feu réseau du fournisseur : TCP/UDP 3478, TCP 5349, UDP/TCP 49160–49200.
5. Le VPS doit être directement joignable sur son IPv4 publique. En cas de NAT, configurer le mappage public/privé approprié dans coturn avant de démarrer.

## Installation sur le VPS

Depuis une copie du dépôt :

```bash
cd infra/turn
cp .env.example .env
openssl rand -hex 32
```

Renseigner dans `infra/turn/.env` :
- `TURN_REALM` : nom DNS TURN.
- `TURN_TLS_DOMAIN` : même nom DNS.
- `TURN_PUBLIC_IP` : IPv4 publique du VPS.
- `TURN_SHARED_SECRET` : valeur générée par `openssl rand -hex 32`.
- Ne jamais committer le fichier `.env`.

Ouvrir les ports (après vérification des règles SSH existantes) :

```bash
bash scripts/open-internal-turn-firewall.sh
```

Installer/renouveler le certificat Let's Encrypt pour le nom TURN, puis lancer :

```bash
bash scripts/install-internal-turn.sh
```

Le script vérifie les variables, DNS, certificat et Docker avant de lancer coturn.

## Configuration Supabase

Dans les secrets du projet Supabase `rfzfsmpsuempafhkqhra`, définir :

- `TURN_SHARED_SECRET` : exactement la même valeur que sur le VPS.
- `TURN_URLS` : `turn:turn.agricapital.ci:3478?transport=udp,turn:turn.agricapital.ci:3478?transport=tcp,turns:turn.agricapital.ci:5349?transport=tcp`.
- `TURN_CREDENTIAL_TTL` : `600`.

Ne pas mettre ces valeurs secrètes dans `VITE_*`, le dépôt, le code navigateur ou les logs. Après configuration, redéployer l'Edge Function `turn-credentials` si la plateforme ne recharge pas les secrets automatiquement.

## Contrôles obligatoires avant activation

- Vérifier les journaux coturn et l'écoute sur 3478/UDP, 3478/TCP et 5349/TCP.
- Vérifier l'accès depuis deux réseaux réellement distincts (ex. réseau mobile et réseau fixe), pas seulement deux onglets du même LAN.
- Dans les outils WebRTC des deux navigateurs, vérifier que le candidat sélectionné est de type `relay`, avec adresse de relais du VPS AgriCapital.
- Tester audio bidirectionnel, vidéo, coupure/rétablissement du réseau, refus, raccrochage et expiration des identifiants.
- Vérifier qu'aucun candidat STUN/TURN public n'est utilisé.
- Ne pas déclarer la phase Appels terminée avant ces tests.

## Exploitation et sécurité

- Restreindre l'accès SSH aux administrateurs autorisés ; ne jamais exposer le CLI coturn.
- Surveiller CPU, mémoire, bande passante, ports relais et journaux.
- Renouveler le certificat TLS automatiquement et redémarrer coturn après renouvellement.
- Faire tourner le secret TURN en synchronisant le changement sur le VPS et Supabase.
- Prévoir capacité réseau : le trafic média relayé traverse le VPS, en entrée et en sortie.
- Ne jamais enregistrer les contenus audio/vidéo au niveau du relais.

#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TURN_DIR="$ROOT/infra/turn"
ENV_FILE="$TURN_DIR/.env"

if [[ ! -f "$ENV_FILE" ]]; then
  echo "Fichier absent: $ENV_FILE"
  echo "Copiez .env.example vers .env et renseignez IP publique, domaine et secret."
  exit 1
fi

set -a
# shellcheck disable=SC1090
source "$ENV_FILE"
set +a

for key in TURN_REALM TURN_TLS_DOMAIN TURN_PUBLIC_IP TURN_SHARED_SECRET; do
  if [[ -z "${!key:-}" || "${!key}" == REPLACE_* ]]; then
    echo "Variable obligatoire non configurée: $key"
    exit 1
  fi
done

if [[ "${#TURN_SHARED_SECRET}" -lt 32 ]]; then
  echo "TURN_SHARED_SECRET doit contenir au moins 32 caractères."
  exit 1
fi

command -v docker >/dev/null || { echo "Docker Engine doit être installé."; exit 1; }
docker compose version >/dev/null || { echo "Le plugin Docker Compose est requis."; exit 1; }
command -v getent >/dev/null || { echo "getent est requis pour vérifier le DNS."; exit 1; }

if ! getent ahostsv4 "$TURN_TLS_DOMAIN" >/dev/null; then
  echo "Le DNS A de $TURN_TLS_DOMAIN ne résout pas depuis ce serveur."
  exit 1
fi

CERT="/etc/letsencrypt/live/$TURN_TLS_DOMAIN/fullchain.pem"
KEY="/etc/letsencrypt/live/$TURN_TLS_DOMAIN/privkey.pem"
if [[ ! -s "$CERT" || ! -s "$KEY" ]]; then
  echo "Certificat TLS absent. Installez d'abord un certificat Let's Encrypt pour $TURN_TLS_DOMAIN."
  echo "Le port TCP 80 doit être accessible temporairement pour le challenge HTTP-01."
  exit 1
fi

cd "$TURN_DIR"
docker compose config -q
docker compose pull
docker compose up -d
docker compose ps
echo "Coturn démarré. Vérifiez ensuite les ports UDP/TCP et le test ICE depuis deux réseaux distincts."

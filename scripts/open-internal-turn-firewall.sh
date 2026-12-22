#!/usr/bin/env bash
set -Eeuo pipefail

if ! command -v ufw >/dev/null; then
  echo "UFW n'est pas installé. Ouvrez les ports suivants dans le pare-feu de l'hébergeur:"
  echo "3478/udp, 3478/tcp, 5349/tcp, 49160-49200/udp et 49160-49200/tcp."
  exit 0
fi

ufw allow 3478/udp comment 'AgriCapital TURN UDP'
ufw allow 3478/tcp comment 'AgriCapital TURN TCP'
ufw allow 5349/tcp comment 'AgriCapital TURN TLS'
ufw allow 49160:49200/udp comment 'AgriCapital TURN relay UDP'
ufw allow 49160:49200/tcp comment 'AgriCapital TURN relay TCP'
ufw status numbered

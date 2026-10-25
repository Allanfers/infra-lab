#!/usr/bin/env bash
# docker compose do NetBox com os segredos de secrets/netbox.env no ambiente.
# O sops decifra só em memória, para este processo; os containers recebem os valores como variáveis
# de ambiente, que o Docker guarda na configuração deles (docker inspect).
# Uso: ./compose.sh up -d | ps | logs -f netbox | down ...
set -euo pipefail
cd "$(dirname "$0")"
exec sops exec-env ../../secrets/netbox.env "$(printf '%q ' docker compose "$@")"

#!/usr/bin/env bash
# docker compose do MySQL com os segredos de secrets/mysql.env no ambiente.
# O sops decifra só em memória, para este processo; o container recebe os valores como variáveis
# de ambiente, que o Docker guarda na configuração dele (docker inspect).
# Uso: ./compose.sh up -d | ps | exec mysql ... | down ...
set -euo pipefail
cd "$(dirname "$0")"
exec sops exec-env ../../secrets/mysql.env "$(printf '%q ' docker compose "$@")"

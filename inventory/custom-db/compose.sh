#!/usr/bin/env bash
# docker compose do MySQL com os segredos de secrets/mysql.env no ambiente.
# O sops decifra só em memória, para este processo; nada é gravado em disco.
# Uso: ./compose.sh up -d | ps | exec mysql ... | down ...
set -euo pipefail
cd "$(dirname "$0")"
exec sops exec-env ../../secrets/mysql.env "$(printf '%q ' docker compose "$@")"

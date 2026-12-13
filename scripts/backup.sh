#!/usr/bin/env bash
# Backup dos bancos do inventário (NetBox/Postgres e MySQL), cifrado com age, e do state do OpenTofu em ~/backups.
# Os dumps têm dados sensíveis (hashes de senhas e tokens): cifrados, podem sair do notebook.
# Restaurar: age -d -i ~/.config/sops/age/keys.txt <arquivo>.sql.gz.age | gunzip | ...
set -euo pipefail
cd "$(dirname "$0")/.."

destino=${BACKUP_DIR:-$HOME/backups}
quando=$(date +%F-%H%M)
destinatario=$(yq '.creation_rules[0].age' .sops.yaml)   # mesma chave pública do sops
mkdir -p "$destino" && chmod 700 "$destino"
umask 077

dump() {   # nome, comando de dump
  local arquivo="$destino/$1-$quando.sql.gz.age"
  eval "$2" | gzip | age -r "$destinatario" -o "$arquivo"
  # o arquivo precisa decifrar e descompactar, e o dump terminar com a marca de conclusão
  age -d -i "${SOPS_AGE_KEY_FILE:-$HOME/.config/sops/age/keys.txt}" "$arquivo" | gunzip | tail -n 5 \
    | grep -qE "$3" || { echo "ERRO: dump incompleto: $arquivo" >&2; exit 1; }
  echo "ok  $arquivo ($(du -h "$arquivo" | cut -f1))"
}

dump netbox "docker exec netbox-postgres-1 pg_dump -U netbox netbox" "PostgreSQL database dump complete"
# sem --databases: o dump não tem CREATE DATABASE/USE e pode ser restaurado em outro banco
dump mysql 'docker exec custom-db-mysql-1 sh -c '\''MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysqldump -u root --single-transaction --routines --events --triggers inventario'\''' "Dump completed"

# State do OpenTofu: já é cifrado pelo próprio tofu (bloco encryption), basta copiar.
for state in iac/tofu/envs/*/terraform.tfstate; do
  [ -f "$state" ] || continue
  amb=$(basename "$(dirname "$state")")
  arquivo="$destino/tfstate-$amb-$quando.json"
  cp "$state" "$arquivo"
  jq -e '.encryption_version // .meta' "$arquivo" >/dev/null || { echo "ERRO: state de $amb não está cifrado" >&2; exit 1; }
  echo "ok  $arquivo ($(du -h "$arquivo" | cut -f1))"
done

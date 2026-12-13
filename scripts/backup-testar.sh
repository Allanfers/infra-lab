#!/usr/bin/env bash
# Teste de restauração: restaura o backup mais recente em bancos de TESTE e compara com os bancos reais.
# "Backup que nunca foi restaurado não é backup." (docs/manuais/backup-e-recuperacao.md)
set -euo pipefail
destino=${BACKUP_DIR:-$HOME/backups}
chave=${SOPS_AGE_KEY_FILE:-$HOME/.config/sops/age/keys.txt}
ultimo() { ls -1t "$destino"/"$1"-*.sql.gz.age | head -1; }
ler() { age -d -i "$chave" "$1" | gunzip; }
falhas=0
compara() {   # descrição, valor real, valor restaurado
  if [ "$2" = "$3" ]; then echo "  ok     $1: $3"; else echo "  FALHA  $1: real=$2 restaurado=$3"; falhas=1; fi
}

pg="docker exec -i netbox-postgres-1 psql -U netbox -qAt"
nb=$(ultimo netbox); echo "== NetBox: $(basename "$nb")"
$pg -d postgres -c "DROP DATABASE IF EXISTS netbox_teste" -c "CREATE DATABASE netbox_teste"
ler "$nb" | $pg -d netbox_teste -v ON_ERROR_STOP=1 >/dev/null
for q in "SELECT string_agg(username, ',' ORDER BY username) FROM users_user" \
         "SELECT count(*) FROM users_token" \
         "SELECT count(*) FROM django_migrations"; do
  compara "$q" "$($pg -d netbox -c "$q")" "$($pg -d netbox_teste -c "$q")"
done
$pg -d postgres -c "DROP DATABASE netbox_teste"

my='docker exec -i custom-db-mysql-1 sh -c "MYSQL_PWD=\"\$MYSQL_ROOT_PASSWORD\" mysql -u root -N"'
mq() { eval "$my" <<<"$1"; }
ms=$(ultimo mysql); echo "== MySQL: $(basename "$ms")"
mq "DROP DATABASE IF EXISTS inventario_teste; CREATE DATABASE inventario_teste;"
ler "$ms" | eval "${my%\"} inventario_teste\""
q="SELECT GROUP_CONCAT(hostname ORDER BY id) FROM teste_hosts"
compara "teste_hosts" "$(mq "USE inventario; $q")" "$(mq "USE inventario_teste; $q")"
mq "DROP DATABASE inventario_teste;"

[ $falhas = 0 ] && echo "== restauração OK" || { echo "== restauração com FALHAS"; exit 1; }

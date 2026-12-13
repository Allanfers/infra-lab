#!/usr/bin/env bash
# Sobe, para ou mostra o estado do lab inteiro: NetBox, MySQL e as VMs do libvirt.
# Ordem de subida: NetBox (fonte do inventário do tofu e do Ansible) → MySQL → VMs; a descida é o inverso.
# Não roda tofu apply nem Ansible: só liga o que já existe. Os dados ficam nos volumes e discos.
# Uso: scripts/lab.sh up | down | status       VMs: LAB_VMS="app01 db01 mcp01" (padrão)
set -euo pipefail
cd "$(dirname "$0")/.."

vms=${LAB_VMS:-app01 db01 mcp01}
estado() { virsh domstate "$1" 2>/dev/null || echo "inexistente"; }

up() {
  echo "== NetBox";  inventory/netbox/compose.sh up -d
  echo "== MySQL";   inventory/custom-db/compose.sh up -d --wait
  echo "== VMs"
  for vm in $vms; do
    case $(estado "$vm") in
      running)     echo "$vm já está ligada" ;;
      inexistente) echo "AVISO: $vm não existe no libvirt (crie com: mise run tofu dev apply)" >&2 ;;
      *)           virsh start "$vm" ;;
    esac
  done
}

down() {
  echo "== VMs"
  for vm in $vms; do
    [ "$(estado "$vm")" = running ] && virsh shutdown "$vm" >/dev/null && echo "desligando $vm"
  done
  for vm in $vms; do   # espera o desligamento limpo (até 60 s por VM)
    for _ in $(seq 60); do [ "$(estado "$vm")" = running ] || break; sleep 1; done
    [ "$(estado "$vm")" = running ] && echo "AVISO: $vm ainda ligada; se acabou de ligar, ignora o ACPI durante o boot: rode de novo (ou virsh destroy $vm para forçar)" >&2
  done
  echo "== MySQL";   inventory/custom-db/compose.sh down
  echo "== NetBox";  inventory/netbox/compose.sh down
}

status() {
  echo "== Containers"
  docker ps --format '{{.Names}}\t{{.Status}}' | grep -E '^(netbox|custom-db)-' || echo "nenhum container do lab no ar"
  echo "== VMs"
  for vm in $vms; do printf '%s\t%s\n' "$vm" "$(estado "$vm")"; done
}

case ${1:-} in
  up|down|status) "$1" ;;
  *) echo "uso: $0 up | down | status" >&2; exit 2 ;;
esac

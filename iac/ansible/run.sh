#!/usr/bin/env bash
# Comandos do Ansible no ambiente do uv, com o token do NetBox (secrets/netbox.yaml) no ambiente,
# para o inventário dinâmico. O sops decifra só em memória.
# Uso: iac/ansible/run.sh ansible-playbook playbooks/site.yml | ansible-inventory --graph | ...
set -euo pipefail
raiz=$(cd "$(dirname "$0")/../.." && pwd)
cd "$raiz/iac/ansible"
cmd=$(printf '%q ' uv run --frozen "$@")
exec sops exec-env "$raiz/secrets/netbox.yaml" \
  "NETBOX_API=\"\$netbox_url\" NETBOX_TOKEN=\"\$netbox_api_token\" $cmd"

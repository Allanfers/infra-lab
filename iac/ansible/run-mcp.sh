#!/usr/bin/env bash
# Ansible com os segredos do MCP além dos que o run.sh já carrega (token do NetBox do inventário):
#   secrets/mcp.env         token do lab-hello e credencial de leitura do GHCR
#   secrets/netbox-mcp.env  tokens do netbox-mcp (NETBOX_MCP_*), se o arquivo existir
# O sops decifra só em memória; os dois exec-env ficam encadeados.
# Uso: iac/ansible/run-mcp.sh ansible-playbook playbooks/site.yml --tags mcp [--check]
set -euo pipefail
raiz=$(cd "$(dirname "$0")/../.." && pwd)
cmd=$(printf '%q ' "$raiz/iac/ansible/run.sh" "$@")
if [[ -f "$raiz/secrets/netbox-mcp.env" ]]; then
  cmd=$(printf '%q ' sops exec-env "$raiz/secrets/netbox-mcp.env" "$cmd")
fi
exec sops exec-env "$raiz/secrets/mcp.env" "$cmd"

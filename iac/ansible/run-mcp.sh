#!/usr/bin/env bash
# Ansible com os segredos do MCP (secrets/mcp.env: token do lab-hello e credencial de leitura
# do GHCR) além dos que o run.sh já carrega (NetBox). O sops decifra só em memória.
# Uso: iac/ansible/run-mcp.sh ansible-playbook playbooks/site.yml --tags mcp [--check]
set -euo pipefail
raiz=$(cd "$(dirname "$0")/../.." && pwd)
cmd=$(printf '%q ' "$raiz/iac/ansible/run.sh" "$@")
exec sops exec-env "$raiz/secrets/mcp.env" "$cmd"

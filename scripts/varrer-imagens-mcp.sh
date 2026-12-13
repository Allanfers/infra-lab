#!/usr/bin/env bash
# Varre com Trivy cada imagem do estado desejado dos servidores MCP (role_mcp.yml): a própria e as
# de terceiros. Vulnerabilidades são publicadas depois do build, então o que já está implantado
# precisa ser varrido de novo (agendado no workflow mcp-imagens). Mesmo gate do mcp-servers.
# A imagem do GHCR é privada: no notebook, mise run mcp:varredura (TRIVY_USERNAME/PASSWORD do
# secrets/mcp.env); no CI, docker login pelo GITHUB_TOKEN.
set -euo pipefail
raiz=$(cd "$(dirname "$0")/.." && pwd)
estado="$raiz/iac/ansible/inventories/group_vars/role_mcp.yml"

mapfile -t imagens < <(grep -oE '^[[:space:]]*imagem:[[:space:]]*[^[:space:]#]+' "$estado" | awk '{print $2}' | sort -u)
[[ ${#imagens[@]} -gt 0 ]] || { echo "ERRO: nenhuma imagem em $estado" >&2; exit 2; }

status=0
for imagem in "${imagens[@]}"; do
  echo "== $imagem"
  trivy image --quiet --skip-version-check --exit-code 1 --severity CRITICAL,HIGH --ignore-unfixed \
    "$imagem" || status=1
done
exit "$status"

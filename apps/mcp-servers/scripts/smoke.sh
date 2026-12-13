#!/usr/bin/env bash
# Teste de fumaça de um servidor MCP remoto:
#   1) tools/list e comparação com o contrato (nome + inputSchema de cada tool)
#   2) uma chamada tools/call
# Uso: smoke.sh <url-do-endpoint-mcp> <contrato.json>
# Variáveis:
#   INSPECTOR_VERSION  versão fixada do @modelcontextprotocol/inspector (obrigatória)
#   MCP_AUTH_TOKEN     token Bearer (opcional)
#   SMOKE_TOOL         tool a chamar (opcional; sem ela, só lista)
#   SMOKE_ARGS         argumentos em JSON (padrão: {})
#   GRAVAR_CONTRATO=1  grava o contrato em vez de comparar
set -euo pipefail

url="${1:?uso: smoke.sh <url> <contrato.json>}"
contrato="${2:?uso: smoke.sh <url> <contrato.json>}"
inspector="@modelcontextprotocol/inspector@${INSPECTOR_VERSION:?defina INSPECTOR_VERSION}"

# --stored-auth-only: nunca inicia OAuth interativo (abriria o navegador ao receber 401)
args=(--cli "$url" --transport http --format json --stored-auth-only)
if [[ -n "${MCP_AUTH_TOKEN:-}" ]]; then
  args+=(--header "Authorization: Bearer ${MCP_AUTH_TOKEN}")
fi

atual="$(mktemp)"
trap 'rm -f "$atual"' EXIT

npx -y "$inspector" "${args[@]}" --method tools/list \
  | jq -S '[.result.tools[] | {name, inputSchema}] | sort_by(.name)' > "$atual"

if [[ "${GRAVAR_CONTRATO:-0}" == "1" ]]; then
  cp "$atual" "$contrato"
  echo "Contrato gravado em $contrato"
  exit 0
fi

if ! diff -u "$contrato" "$atual"; then
  echo "ERRO: tools/list difere do contrato $contrato" >&2
  exit 1
fi
echo "OK: contrato confere"

if [[ -n "${SMOKE_TOOL:-}" ]]; then
  npx -y "$inspector" "${args[@]}" --method tools/call \
    --tool-name "$SMOKE_TOOL" --tool-args-json "${SMOKE_ARGS:-{\}}" \
    | jq -e '.result' > /dev/null
  echo "OK: tools/call $SMOKE_TOOL respondeu"
fi

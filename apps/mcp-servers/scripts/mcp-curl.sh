# Funções para falar MCP (revisão 2026-07-28) com curl. Carregue com: source <arquivo>
MCP_URL="${MCP_URL:-http://127.0.0.1:8100/mcp}"

_mcp() {  # _mcp <metodo> <params-json> [cabecalhos-extras...]
  local metodo=$1 params=$2; shift 2
  local meta='{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientInfo":{"name":"curl","version":"0"},"io.modelcontextprotocol/clientCapabilities":{}}'
  local corpo
  corpo=$(jq -cn --arg m "$metodo" --argjson p "$params" --argjson meta "$meta" \
    '{jsonrpc:"2.0", id:1, method:$m, params:($p + {_meta:$meta})}')
  curl -sS -X POST "$MCP_URL" \
    -H 'Content-Type: application/json' \
    -H 'Accept: application/json, text/event-stream' \
    -H 'MCP-Protocol-Version: 2026-07-28' \
    -H "Mcp-Method: $metodo" "$@" \
    -d "$corpo" | jq
}

mcp_list() { _mcp tools/list '{}'; }

mcp_call() {  # mcp_call <tool> [argumentos-json]
  local tool=$1 args=${2:-'{}'}
  _mcp tools/call "$(jq -cn --arg n "$tool" --argjson a "$args" '{name:$n, arguments:$a}')" \
    -H "Mcp-Name: $tool"
}

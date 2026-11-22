# Fase 1 — Servidor MCP em container no notebook

> Escrever o servidor `lab-hello` com FastMCP, rodá-lo em container publicado em `127.0.0.1:8100`, testar o protocolo à mão e conectar o Claude Code. Tópicos 12 e 2. Estado em 02/11/2026; execução em 09–15/11/2026 registrada na seção 9.

Conceitos e tudo o que foi observado na execução: `docs/fundamentos_para_estudo/mcp/mcp-e-fastmcp-na-pratica.md`.

---

## 1. Objetivo e critérios de pronto

```
Claude Code ──POST /mcp──▶ 127.0.0.1:8100 ──▶ container lab-hello (FastMCP, porta 8000)
Inspector CLI ─────────────┘                    ├─ tool eco(texto)
curl ──────────────────────┘                    ├─ tool hora_do_servidor()
                                                └─ rota GET /health
```

A fase está pronta quando:

- [ ] `curl http://127.0.0.1:8100/health` devolve `{"status":"ok",...}`.
- [ ] A CLI do Inspector lista as duas tools e chama `eco`.
- [ ] `apps/mcp-servers/lab-hello/contrato/tools.json` existe e o script de fumaça passa.
- [ ] O Claude Code mostra `lab-hello` conectado em `/mcp` e usa a tool `eco` quando pedido.
- [ ] Você sabe qual revisão do protocolo o seu Claude Code usa (passo 4.12).
- [ ] RAM do container anotada na seção 6 do `00-visao-geral.md`.

## 2. Pré-requisitos

| Item | Como conferir | Saída esperada |
|---|---|---|
| Docker Engine e Compose no notebook | `docker compose version` | `Docker Compose version v2.x` ou mais nova (no lab: v5.6.1, Engine 29.9.2) |
| mise e uv | `mise --version` · `uv --version` | `2026.10.19` · `uv 0.13.5` |
| `jq` | `jq --version` | qualquer 1.7+ |
| Branch nova | `git switch -c feat/mcp-lab-hello` | — |

## 3. O que muda no repositório

| Arquivo | Novo/alterado |
|---|---|
| `apps/mcp-servers/README.md` | novo |
| `apps/mcp-servers/scripts/smoke.sh` | novo |
| `apps/mcp-servers/scripts/mcp-curl.sh` | novo (funções `mcp_list`/`mcp_call` para o passo 4.5; acrescentado na execução) |
| `apps/mcp-servers/lab-hello/{pyproject.toml,uv.lock,src/server.py,Dockerfile,compose.yaml,.dockerignore}` | novos |
| `apps/mcp-servers/lab-hello/contrato/tools.json` | novo (gerado) |
| `.mcp.json` | novo |
| `mise.toml` | `node` em `[tools]` + tasks `mcp:hello:*` |

---

## 4. Caminho A — passo a passo explicado

### 4.1 Criar a estrutura

```bash
mkdir -p apps/mcp-servers/scripts apps/mcp-servers/lab-hello/{src,tests,contrato}
```

Por que `apps/` separado de `iac/` e `platform/`: tudo em `apps/mcp-servers/` é **código que vira imagem**. O que diz onde e como a imagem roda fica em `iac/` e `platform/`. A fase 2 usa essa fronteira para disparar workflows diferentes.

### 4.2 Projeto Python do servidor

`apps/mcp-servers/lab-hello/pyproject.toml`:

```toml
[project]
name = "mcp-lab-hello"
version = "0.1.0"
description = "Servidor MCP de estudo do infra-lab"
requires-python = ">=3.14"
dependencies = [
    "fastmcp==4.1.5",
]

[dependency-groups]
dev = [
    "pytest",
    "pytest-asyncio",
    "ruff",
]

[tool.pytest.ini_options]
asyncio_mode = "auto"
asyncio_default_fixture_loop_scope = "function"
pythonpath = ["src"]

[tool.ruff]
line-length = 100
```

```bash
cd apps/mcp-servers/lab-hello
uv lock
```

O que acontece:

- `uv lock` resolve todas as dependências (diretas e transitivas) e grava as versões exatas com hashes no `uv.lock`. É o mesmo princípio de versão fixada do resto do lab: o `pyproject.toml` diz o que você quer, o `uv.lock` diz exatamente o que será instalado.
- `fastmcp` fica com `==` porque é a dependência central e muda rápido. As de desenvolvimento ficam livres no `pyproject.toml` e fixas no `uv.lock`.
- A 4.1.5 saiu depois da pesquisa inicial (o próprio FastMCP avisa no banner de inicialização). O código deste documento foi executado e testado com 4.1.4 e 4.1.5 em 02/11/2026 (Python 3.13, que é o que havia no ambiente de teste; o lab usa 3.14). Antes de fixar outra versão, leia o changelog.
- O FastMCP 4.1.5 instala o SDK oficial `mcp` 2.3.0 como dependência.
- Sem `[build-system]`, o uv trata o projeto como aplicação: instala as dependências, não empacota o próprio código.

Saída esperada: `Resolved N packages` e um arquivo `uv.lock` novo.

### 4.3 O servidor

`apps/mcp-servers/lab-hello/src/server.py`:

```python
"""Servidor MCP de estudo do infra-lab: duas tools simples e um health check."""

import os
from datetime import UTC, datetime

from fastmcp import FastMCP
from fastmcp.server.auth import StaticTokenVerifier
from starlette.requests import Request
from starlette.responses import JSONResponse


def _autenticacao() -> StaticTokenVerifier | None:
    """Ativa token estático só se MCP_AUTH_TOKEN existir (fase 3). Sem ela, servidor aberto."""
    token = os.environ.get("MCP_AUTH_TOKEN")
    if not token:
        return None
    return StaticTokenVerifier(tokens={token: {"sub": "claude-code", "client_id": "infra-lab"}})


mcp = FastMCP("lab-hello", auth=_autenticacao())


@mcp.tool
def eco(texto: str) -> str:
    """Devolve o texto recebido, sem alteração."""
    return texto


@mcp.tool
def hora_do_servidor() -> str:
    """Hora atual do servidor em ISO 8601, fuso UTC."""
    return datetime.now(UTC).isoformat()


@mcp.custom_route("/health", methods=["GET"])
async def health(request: Request) -> JSONResponse:
    return JSONResponse({"status": "ok", "servidor": "lab-hello"})


if __name__ == "__main__":
    mcp.run(
        transport="http",
        host=os.environ.get("MCP_HOST", "0.0.0.0"),
        port=int(os.environ.get("MCP_PORT", "8000")),
    )
```

Como cada parte funciona:

| Trecho | Mecanismo |
|---|---|
| `@mcp.tool` | O FastMCP lê a assinatura (`texto: str`) e a docstring e gera o JSON Schema de entrada e a descrição que o modelo vê em `tools/list`. Mudar o nome do parâmetro muda o contrato. |
| `auth=...` | Com um verificador, toda requisição ao `/mcp` precisa de `Authorization: Bearer <token>`. Fica desligado nesta fase; a fase 3 liga só definindo a variável, sem mudar código. |
| `@mcp.custom_route` | Rota HTTP comum servida pelo mesmo processo. Não passa pela autenticação, por desenho do FastMCP. |
| `transport="http"` | Streamable HTTP. O endpoint MCP padrão é `/mcp`. |
| `host` / `port` por variável | A mesma imagem serve no notebook e na VM, mudando só o ambiente. |

### 4.4 Rodar sem container (entender as camadas)

Antes do Docker, rode direto, para separar problema de código de problema de container:

```bash
uv sync
MCP_HOST=127.0.0.1 MCP_PORT=8100 uv run python src/server.py
```

Esperado: um log de inicialização com a URL `http://127.0.0.1:8100/mcp`. Em outro terminal:

```bash
curl -sS http://127.0.0.1:8100/health
```

Esperado: `{"status":"ok","servidor":"lab-hello"}`. Pare com `Ctrl+C`.

### 4.5 O protocolo à mão com curl

Com o servidor rodando (passo 4.4), envie um `tools/list` no formato da revisão 2026-07-28:

```bash
curl -sS -X POST http://127.0.0.1:8100/mcp \
  -H 'Content-Type: application/json' \
  -H 'Accept: application/json, text/event-stream' \
  -H 'MCP-Protocol-Version: 2026-07-28' \
  -H 'Mcp-Method: tools/list' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{"_meta":{
        "io.modelcontextprotocol/protocolVersion":"2026-07-28",
        "io.modelcontextprotocol/clientInfo":{"name":"curl","version":"0"},
        "io.modelcontextprotocol/clientCapabilities":{}}}}'
```

Esperado: um JSON (ou eventos `data:` de SSE) com `result.tools` contendo `eco` e `hora_do_servidor`, cada uma com `inputSchema`.

Repare na resposta: além de `tools`, ela traz campos da revisão nova (`resultType`, `ttlMs`, `cacheScope`) e o `serverInfo` dentro do `_meta`. Cada tool vem com `inputSchema` (o contrato de entrada, com `additionalProperties: false`) e `outputSchema` gerado a partir do tipo de retorno `-> str`.

Agora os experimentos, um de cada vez. A coluna "Observado" é o resultado real com FastMCP 4.1.4/4.1.5 em 02/11/2026:

| Experimento | Mudança no comando | Observado | Explicação |
|---|---|---|---|
| Sem versão | Remova `MCP-Protocol-Version` | `400`, `-32600 Bad Request: Missing session ID` | Sem o cabeçalho, o servidor trata o cliente como da geração de 2025, que exige sessão criada por `initialize`. É a compatibilidade com as duas eras funcionando. |
| Cabeçalho divergente | `Mcp-Method: tools/call` com corpo `tools/list` | `400`, `-32020 mcp-method header does not match the request body's method` | Regra `HeaderMismatch`: cabeçalho e corpo precisam bater |
| Sem `Mcp-Method` | Remova `Mcp-Method` | `400`, mesmo erro `-32020` | Na revisão nova o cabeçalho é obrigatório |
| `tools/call` sem `Mcp-Name` | `tools/call` sem o cabeçalho `Mcp-Name: <tool>` | `400`, `-32020 mcp-name header does not match the request body's 'name' parameter` | Na revisão nova, `tools/call` também leva o nome da tool em cabeçalho (observado na execução de 09/11/2026) |
| `Accept` incompleto | `Accept: application/json` | `406 Not Acceptable` | O cliente precisa aceitar JSON e SSE |
| Versão 2025 sem handshake | `MCP-Protocol-Version: 2025-11-25`, sem `_meta` | `400`, `Missing session ID` | Na era 2025 a primeira chamada tem de ser `initialize` |

### 4.6 Script de fumaça e contrato

`apps/mcp-servers/scripts/smoke.sh`:

```bash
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
```

```bash
chmod +x apps/mcp-servers/scripts/smoke.sh
```

Como funciona:

- O Inspector com `--format json` imprime um único objeto JSON; o `jq` extrai só nome e schema de entrada de cada tool e ordena, para que a comparação não dependa da ordem.
- `diff -u` mostra exatamente o que mudou na interface vista pelo modelo.
- `--tool-args-json` passa o objeto sem conversão de tipo.
- `--stored-auth-only` é necessário: quando o servidor responde 401 com `WWW-Authenticate: Bearer`, o Inspector tenta iniciar OAuth interativo. Sem a flag, num terminal ele abriria o navegador; no CI ele falha com uma mensagem sobre TTY.
- Os códigos de saída do Inspector propagam pelo `set -e`.

Comportamento observado com Inspector 2.13.0 em 02/11/2026:

| Situação | Código de saída | Erro em stderr (`.error.code`) |
|---|---|---|
| Tudo certo | 0 | — |
| Token errado ou ausente | 3 | `auth_required` |
| Servidor fora do ar | 4 | `unreachable` |
| Tool inexistente | 4 | `tool_not_found` |
| Tool respondeu `isError: true` (ex.: argumento de tipo errado) | 5 | `tool_is_error` |
| Contrato diferente | 1 | (do próprio script) |

A documentação do Inspector associa "tool não encontrada" ao código 5; na 2.13.0 saiu 4, e o 5 apareceu para `tool_is_error`. Não dependa do número para distinguir esses dois casos; use o `.error.code` do JSON em stderr.

Limitação conhecida: o token passado em `--header` aparece na lista de processos (`ps`) enquanto o comando roda. Aceitável no lab.

### 4.7 Node para o Inspector

O Inspector é um pacote npm. No `mise.toml`, em `[tools]`, acrescente o Node com versão exata:

```bash
mise ls-remote node 22 | tail -3
```

Escolha a mais recente da linha 22 e fixe a versão exata, por exemplo `node = "22.23.4"`. Depois:

```bash
mise install
npm view @modelcontextprotocol/inspector version
```

A segunda linha mostra a versão atual do Inspector (em 02/11/2026: `2.13.0`). Fixe-a no ambiente das tasks (passo 4.10) como `INSPECTOR_VERSION`.

O script de fumaça foi executado com Node 22.23.4 e Inspector 2.13.0. Uma fonte comunitária cita Node 22.19 como mínimo; a combinação testada atende.

Execução (10/11/2026): Node 22.23.4 é de 20/10/2026 (correção de segurança da linha LTS 22). O Inspector 2.14.0 saiu em 05/11/2026 e ficou de fora pela regra de espera mínima de 7 dias (`docs/manuais/versoes-e-dependencias.md`); fica a atualização, em commit próprio, para a fase 2.

Atenção: em chamadas ad hoc (URL na linha de comando) o Inspector negocia a era `legacy` do protocolo (geração 2025, com sessão), a menos que se passe `--protocol-era modern`. O smoke, portanto, testa a geração 2025. Ver seção 7.2 de `mcp-e-fastmcp-na-pratica.md`.

### 4.8 Imagem

`apps/mcp-servers/lab-hello/Dockerfile`:

```dockerfile
FROM python:3.14.9-slim@sha256:<digest-python>
COPY --from=ghcr.io/astral-sh/uv:0.13.5@sha256:<digest-uv> /uv /bin/uv

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    UV_PYTHON_DOWNLOADS=never

WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev

COPY src/ ./src/

USER 65534
EXPOSE 8000
CMD ["/app/.venv/bin/python", "src/server.py"]
```

`apps/mcp-servers/lab-hello/.dockerignore`:

```
.venv
**/__pycache__
tests
contrato
```

Para obter os digests (o lab não usa tag solta):

```bash
docker buildx imagetools inspect python:3.14.9-slim | grep -m1 Digest
docker buildx imagetools inspect ghcr.io/astral-sh/uv:0.13.5 | grep -m1 Digest
```

Esperado: uma linha `Digest: sha256:...` para cada. Cole no `FROM` e no `COPY --from`.

| Linha | Motivo |
|---|---|
| `COPY --from=...uv` | Usa o binário do uv da mesma versão do lab, sem instalar via pip |
| `PYTHONDONTWRITEBYTECODE=1` | O container roda com sistema de arquivos somente leitura (passo 4.9); o Python não tenta gravar `.pyc` |
| `UV_PYTHON_DOWNLOADS=never` | Garante uso do Python da imagem base |
| `COPY pyproject.toml uv.lock` antes de `src/` | Mudar o código não invalida a camada de dependências; o build fica rápido |
| `uv sync --frozen` | Falha se o `uv.lock` estiver desatualizado, em vez de resolver de novo |
| `USER 65534` | Usuário `nobody`: o processo não roda como root |

~~⚠ Verificar: se a tag `0.13.5` existe em `ghcr.io/astral-sh/uv`.~~ **Resolvido (10/11/2026):** existe, digest `sha256:32a7bb39…a6ff`, release de 22/10/2026. A base usa `3.14.9-slim` (e não `3.14-slim`) para casar com o `mise.toml`.

O `.dockerignore` usa `**/__pycache__`: um padrão sem `**/` vale só para a raiz do contexto, e o `src/__pycache__` gerado ao rodar o passo 4.4 entraria na imagem (observado na execução).

### 4.9 Compose de desenvolvimento

`apps/mcp-servers/lab-hello/compose.yaml`:

```yaml
services:
  lab-hello:
    build: .
    image: mcp-lab-hello:dev
    ports:
      - "127.0.0.1:8100:8000"
    environment:
      MCP_HOST: "0.0.0.0"
      MCP_PORT: "8000"
      FASTMCP_SHOW_SERVER_BANNER: "false"
      FASTMCP_CHECK_FOR_UPDATES: "off"
    read_only: true
    tmpfs:
      - /tmp
    cap_drop: [ALL]
    security_opt:
      - "no-new-privileges:true"
    mem_limit: 256m
    healthcheck:
      test: ["CMD", "python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health')"]
      interval: 30s
      timeout: 5s
      retries: 3
      start_period: 15s
      start_interval: 1s
```

`start_period` + `start_interval` (Docker Engine 25+): na partida o healthcheck roda a cada 1 s, em vez de esperar o primeiro `interval` de 30 s. Sem eles, o `up --wait` levava 32 s; com eles, cerca de 7 s (observado na execução).

Por que `0.0.0.0` dentro e `127.0.0.1` fora: dentro do container, escutar em 127.0.0.1 tornaria o serviço inalcançável pelo mapeamento de porta, porque o Docker entrega o tráfego na interface de rede do container. Quem limita a exposição é o lado esquerdo de `ports`: só o loopback do notebook.

| Opção | Efeito |
|---|---|
| `read_only: true` | Sistema de arquivos do container somente leitura; `/tmp` em memória |
| `cap_drop: [ALL]` | Remove todas as *capabilities* do kernel (permissões especiais de root) |
| `no-new-privileges` | Impede ganho de privilégio por binários setuid |
| `mem_limit` | Teto de memória; acima disso o kernel mata o processo |
| `FASTMCP_SHOW_SERVER_BANNER=false` | Tira o banner decorativo do log |
| `FASTMCP_CHECK_FOR_UPDATES=off` | O FastMCP consulta o PyPI ao iniciar para avisar de versão nova; desligado, o container não faz chamada de saída e o comportamento não depende de rede |

As duas variáveis `FASTMCP_*` foram conferidas no código-fonte do FastMCP 4.1.5 (`fastmcp/settings.py`).

```bash
docker compose up -d --build --wait
docker compose ps
docker stats --no-stream lab-hello-lab-hello-1
```

Esperado: estado `healthy` e o consumo de memória. Anote o valor na seção 6 do `00-visao-geral.md`. Se o container não ficar saudável, `docker compose logs` mostra o motivo (ver seção 7).

### 4.10 Tasks do mise

Acrescente ao `mise.toml`, seguindo o padrão das tasks existentes:

```toml
[tasks."mcp:hello:up"]
description = "Sobe o servidor MCP lab-hello em 127.0.0.1:8100"
dir = "apps/mcp-servers/lab-hello"
run = "docker compose up -d --build --wait"

[tasks."mcp:hello:down"]
description = "Para o servidor MCP lab-hello"
dir = "apps/mcp-servers/lab-hello"
run = "docker compose down"

[tasks."mcp:hello:logs"]
description = "Logs do lab-hello"
dir = "apps/mcp-servers/lab-hello"
run = "docker compose logs -f"

[tasks."mcp:hello:smoke"]
description = "Fumaça e contrato do lab-hello local"
env = { INSPECTOR_VERSION = "2.13.0", SMOKE_TOOL = "eco", SMOKE_ARGS = '{"texto":"fumaca"}' }
run = "apps/mcp-servers/scripts/smoke.sh http://127.0.0.1:8100/mcp apps/mcp-servers/lab-hello/contrato/tools.json"

[tasks."mcp:hello:contrato"]
description = "Regrava o contrato do lab-hello a partir do servidor local"
env = { INSPECTOR_VERSION = "2.13.0", GRAVAR_CONTRATO = "1" }
run = "apps/mcp-servers/scripts/smoke.sh http://127.0.0.1:8100/mcp apps/mcp-servers/lab-hello/contrato/tools.json"
```

As chaves `description`, `dir`, `env` (tabela inline) e `run` são as da referência de tasks do mise. `dir` é relativo à raiz do projeto; `env` vale só para os comandos daquela task. Se as tasks atuais do lab usarem outro estilo (por exemplo, arquivos em `.mise/tasks/`), siga o estilo existente.

### 4.11 Inspector, contrato e fumaça

```bash
mise run mcp:hello:contrato
cat apps/mcp-servers/lab-hello/contrato/tools.json
mise run mcp:hello:smoke
```

Esperado:

- O contrato com as duas tools, ordenadas por nome, cada uma com `inputSchema` (`eco` com propriedade `texto` do tipo `string`).
- `OK: contrato confere` e `OK: tools/call eco respondeu`.

Para ver o mecanismo do contrato funcionando, mude o parâmetro de `eco` para `mensagem` no `server.py`, rode `mise run mcp:hello:up` e `mise run mcp:hello:smoke`. O diff mostra a mudança e o script falha. Desfaça a mudança.

Exploração interativa (opcional): `npx @modelcontextprotocol/inspector@<versão> --tui http://127.0.0.1:8100/mcp`.

### 4.12 Conectar o Claude Code

Crie `.mcp.json` na raiz do repositório, **à mão**:

```json
{
  "mcpServers": {
    "lab-hello": {
      "type": "http",
      "url": "${MCP_LAB_HELLO_URL:-http://127.0.0.1:8100/mcp}"
    }
  }
}
```

| Campo | Motivo |
|---|---|
| `"type": "http"` | Sem ele o Claude Code trata a entrada como stdio e a ignora |
| `${VAR:-padrão}` | Expansão de variável do Claude Code; permite trocar o destino sem editar o arquivo |

Teste:

1. Abra o Claude Code na raiz do repositório. Servidores de escopo de projeto pedem aprovação no primeiro uso: aprove `lab-hello`.
2. Rode `/mcp`. Esperado: `lab-hello` conectado, com 2 tools.
3. Peça: "use a tool eco do lab-hello com o texto 'teste do lab'". Esperado: o Claude Code pede permissão para a tool e devolve o mesmo texto.
4. No terminal: `claude mcp list`. Esperado: `lab-hello` com status de conexão.

### 4.13 Qual revisão do protocolo o Claude Code usa

Num **terminal separado** (precisa de sudo):

```bash
sudo tcpdump -A -s 0 -i lo 'tcp port 8100'
```

No Claude Code, peça de novo a chamada de `eco`. No tcpdump, procure nas requisições:

| Se aparecer | Significa |
|---|---|
| `MCP-Protocol-Version: 2026-07-28` e `Mcp-Method:` | Revisão nova, sem sessão |
| `Mcp-Session-Id:` e um `initialize` no início | Revisão de 2025, com sessão |

Funciona porque o tráfego é HTTP sem TLS no loopback. Anote o resultado e a versão do Claude Code (`claude --version`) no `estado-atual.md`.

**Alternativa sem sudo (usada na execução, 15/11/2026):** um proxy HTTP de log em `127.0.0.1:8199` repassando para a 8100, com o Claude Code apontado para ele por `MCP_LAB_HELLO_URL=http://127.0.0.1:8199/mcp claude -p "..." --allowedTools mcp__lab-hello__eco`. Resultado com o Claude Code 2.1.325: **revisão 2026-07-28, sem sessão**. Sequência: `server/discover` → `prompts/list` → `resources/list` → `tools/list` → `tools/call` com `Mcp-Name: eco`; todas com `MCP-Protocol-Version: 2026-07-28` e `Mcp-Method`, nenhuma com `Mcp-Session-Id`. Na revisão nova, `server/discover` ocupa o lugar do `initialize`.

### 4.14 Exercício: proteção de Host e Origin

Acrescente ao `environment` do `compose.yaml`:

```yaml
      FASTMCP_HTTP_HOST_ORIGIN_PROTECTION: "true"
      FASTMCP_HTTP_ALLOWED_HOSTS: '["127.0.0.1:8100","localhost:8100"]'
```

```bash
mise run mcp:hello:up
mise run mcp:hello:smoke                         # deve continuar passando
curl -sS -o /dev/null -w '%{http_code}\n' -X POST http://127.0.0.1:8100/mcp \
  -H 'Host: atacante.example' -H 'Content-Type: application/json' -d '{}'
curl -sS -o /dev/null -w '%{http_code}\n' -X POST http://127.0.0.1:8100/mcp \
  -H 'Origin: http://atacante.example' -H 'Content-Type: application/json' -d '{}'
```

Observado em 02/11/2026 (FastMCP 4.1.4/4.1.5):

| Requisição | Proteção desligada (padrão) | Proteção ligada |
|---|---|---|
| `Host: 127.0.0.1:8100` | 200 | 200 |
| `Host: atacante.example` | 200 | `421 Misdirected Request` |
| `Origin: http://atacante.example` | 200 | `403 Forbidden Origin` |

A lista `allowed_hosts` funcionou tanto com porta (`"127.0.0.1:8100"`) quanto sem (`"127.0.0.1"`). ~~Prefira com porta: é mais restritiva.~~ **Corrigido na execução (15/11/2026):** a comparação ignora a porta. Com a lista `["127.0.0.1:8100","localhost:8100"]`, `Host: 127.0.0.1:9999` e `Host: 127.0.0.1:8000` passam; só hostname fora da lista leva `421`. Por isso o healthcheck interno (`127.0.0.1:8000`) continua passando. A proteção vale também para o `/health`.

Execução: com a proteção ligada, o curl acima com `Host` permitido devolveu `400` e não `200`, porque não manda os cabeçalhos MCP (rejeição do protocolo, depois de passar pela proteção). Com cabeçalhos completos (`mcp_list` de `mcp-curl.sh`), `200`.

**Para a fase 3:** na `mcp01` o cliente envia `Host: 10.10.10.13:8100`, que hoje leva `421`. A lista precisa incluir `10.10.10.13` (e, na fase 5, `mcp01.lab.internal`).

O primeiro resultado da coluna "desligada" é o motivo do exercício: sem a proteção, qualquer `Host` é aceito, que é exatamente a condição para um ataque de DNS rebinding.

Mantenha a proteção ligada depois do exercício.

### 4.15 Commit e PR

```bash
git add apps/mcp-servers .mcp.json mise.toml
git commit -m "feat(mcp): servidor lab-hello local com contrato e fumaça"
git push -u origin feat/mcp-lab-hello
gh pr create --fill
```

O CI atual roda os controles de sempre (gitleaks, lint). O CI específico do código MCP vem na fase 2.

---

## 5. Caminho B — empacotado

### 5.1 Pedido para o Claude Code

Cole no Claude Code, na raiz do repositório:

```text
Implemente a fase 1 do plano docs/03.5-plano-implantacao-mcp-remoto/fase-1-servidor-local.md.

Regras:
- Leia o documento inteiro antes de começar e siga os nomes, portas e caminhos dele.
- Branch feat/mcp-lab-hello; ao final, abra o PR com CI verde.
- Fixe versões como o resto do lab: digests das imagens base (python:3.14-slim e
  ghcr.io/astral-sh/uv:0.13.5), Node exato no mise.toml, versão exata do
  @modelcontextprotocol/inspector nas tasks.
- Siga o formato das tasks já existentes no mise.toml.
- Resolva os pontos marcados "⚠ Verificar" testando de verdade, e registre o
  resultado como comentário no arquivo afetado.
- Não rode nada que precise de sudo; me diga o comando e eu rodo no meu terminal.
- Ao final: rode mise run mcp:hello:up, mcp:hello:contrato e mcp:hello:smoke,
  me mostre a saída e o consumo de memória do container (docker stats --no-stream),
  e atualize a seção 6 do 00-visao-geral.md com o valor medido.
```

### 5.2 Depois do Claude Code

```bash
mise run mcp:hello:up && mise run mcp:hello:smoke
```

Faça você mesmo os passos 4.12 (aprovar o servidor no Claude Code) e 4.13 (tcpdump com sudo), que dependem de interação.

---

## 6. Verificação

| Teste | Comando | Esperado |
|---|---|---|
| Container saudável | `docker compose -f apps/mcp-servers/lab-hello/compose.yaml ps` | `healthy` |
| Health | `curl -sS http://127.0.0.1:8100/health` | `{"status":"ok",...}` |
| Não exposto na rede | `ss -ltnp \| grep 8100` | só `127.0.0.1:8100` |
| Contrato e fumaça | `mise run mcp:hello:smoke` | duas linhas `OK` |
| Cliente real | `/mcp` no Claude Code | `lab-hello` conectado |

## 7. Problemas comuns

| Sintoma | Causa provável | Ação |
|---|---|---|
| `port is already allocated` | Outro serviço na 8100 | `ss -ltnp \| grep 8100`; trocar a porta no compose e no `.mcp.json` |
| Container reinicia com erro de escrita | Biblioteca tentando gravar com `read_only` | `docker compose logs`; adicionar `tmpfs` para o diretório citado ou remover `read_only` e registrar o motivo |
| Claude Code não lista o servidor | `"type": "http"` ausente, ou servidor não aprovado | Conferir o JSON; `/mcp` mostra o estado |
| Inspector sai com código 4 | Servidor fora do ar ou URL sem `/mcp` | `curl` no `/health`; conferir a URL |
| Smoke falha no diff após mudança intencional | Contrato desatualizado | `mise run mcp:hello:contrato` e commit do novo `tools.json` |
| Smoke falha após o passo 4.14 com `421` | `Host` usado pelo cliente fora de `allowed_hosts` | Incluir o valor exato que o cliente envia (`127.0.0.1:8100` e `localhost:8100`) |
| Inspector sai com código 3 | Token errado, ou o servidor exige token e ele não foi passado | Conferir `MCP_AUTH_TOKEN`; sem `--stored-auth-only` o Inspector tentaria OAuth interativo |

## 8. Reverter

```bash
mise run mcp:hello:down
docker image rm mcp-lab-hello:dev
```

Remova a entrada `lab-hello` do `.mcp.json` se não for continuar.

---

## 9. Registro da execução (09–15/11/2026)

Caminho A, branch `feat/mcp-lab-hello`.

| Critério de pronto | Situação |
|---|---|
| `/health` responde | ✅ |
| Inspector CLI lista as tools e chama `eco` | ✅ |
| `contrato/tools.json` existe e o smoke passa | ✅ (exercício `texto` → `mensagem` falhou como esperado) |
| Claude Code mostra `lab-hello` conectado | ✅ aprovado, `Connected`; `eco` com "teste do lab" devolveu "teste do lab" (Claude Code 2.1.325, `claude -p`) |
| Revisão do protocolo do Claude Code (4.13) | ✅ 2026-07-28, sem sessão, `server/discover` no início (por proxy de log, sem sudo; o tcpdump fica como passo operacional opcional) |
| RAM anotada | ✅ ~79 MiB ocioso |
| Proteção Host/Origin (4.14) | ✅ ligada: `Host: atacante.example` → 421, `Origin: http://atacante.example` → 403; smoke e Claude Code continuam funcionando |

**Fase 1 concluída em 15/11/2026.**

Diferenças em relação ao texto original, já incorporadas acima:

- `Mcp-Name` obrigatório em `tools/call` (4.5); exit 5 `tool_is_error` (4.6); era `legacy` por padrão no Inspector (4.7).
- Base `python:3.14.9-slim`, `.dockerignore` com `**/__pycache__` (4.8); `start_period`/`start_interval` no healthcheck (4.9).
- Python 3.14.9 (o levantamento tinha usado 3.13): sem ajustes.
- `allowed_hosts` ignora a porta; a proteção também vale para o `/health` (4.14).

Para a fase 2: `version=` no `FastMCP(...)` (o `serverInfo.version` mostra a versão do FastMCP), build em dois estágios (o binário `uv` ocupa 41 MB na imagem), smoke também com `--protocol-era modern`, FastMCP 4.1.6 e Inspector 2.14.0. Lista completa na seção 8 de `mcp-e-fastmcp-na-pratica.md`.

## 10. Fontes

Consultadas em 01 e 02/11/2026.

- FastMCP — executar servidor (`transport="http"`, endpoint `/mcp`, `custom_route`): https://gofastmcp.com/v3/deployment/running-server
- FastMCP — deploy HTTP (Host/Origin por variável de ambiente; rotas próprias fora da autenticação): https://gofastmcp.com/deployment/http.md
- FastMCP — `StaticTokenVerifier`: https://gofastmcp.com/servers/auth/verifiers
- FastMCP releases (4.1.4 de 26/10/2026; 4.1.5 detectada pelo aviso de atualização em 02/11/2026): https://github.com/PrefectHQ/fastmcp/releases
- Execução local do código deste documento em 02/11/2026: FastMCP 4.1.4 e 4.1.5, `mcp` 2.3.0, Inspector 2.13.0, Node 22.23.4 (resultados registrados nos passos 4.5, 4.6 e 4.14)
- MCP — Streamable HTTP 2026-07-28 (cabeçalhos, `Accept`, `HeaderMismatch`): https://modelcontextprotocol.io/specification/draft/basic/transports/streamable-http.md
- MCP Inspector — CLI (`--format json`, `--tool-args-json`, códigos de saída): https://modelcontextprotocol.io/docs/2026-07-28/tools/inspector/cli.md
- Claude Code — MCP (`type: http`, expansão `${VAR:-padrão}`, aprovação no escopo de projeto): https://code.claude.com/docs/en/mcp (consultada via espelho comunitário: https://glama.ai/mcp/servers/@marc-shade/universal-ai-chat/blob/3d65574a888705c4f462b8331a186f0721e0e115/docs/claude-code-mcp-docs.md)
- Versão mínima de Node do Inspector (fonte comunitária, Arize): https://arize.com/docs/api-clients/mcp/connect.md
- mise — configuração de tasks (`description`, `dir`, `env`, `run`): https://mise.jdx.dev/tasks/task-configuration.html

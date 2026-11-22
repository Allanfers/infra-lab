# MCP e FastMCP na prática

> O que a fase 1 do plano MCP construiu, como cada peça funciona por dentro e o que foi observado executando de verdade: anatomia de uma tool no FastMCP, o protocolo visto com curl, o container endurecido, o smoke e o MCP Inspector (CLI, TUI e seus menus). Tópico 12 do mapa, com ligações aos tópicos 2 e 8. Estado em 15/11/2026.

Teoria (papéis, transportes, segurança, CI/CD): `mcp-remoto.md`. Passo a passo: `docs/03.5-plano-implantacao-mcp-remoto/fase-1-servidor-local.md`.

Versões usadas em tudo que aparece como **Observado**: FastMCP 4.1.5, SDK `mcp` 2.3.0, Python 3.14.9, Inspector 2.13.0, Node 22.23.4, Docker Engine 29.9.2.

---

## 1. MCP em uma página

**MCP (Model Context Protocol)** é o padrão que define como uma aplicação de IA descobre e chama capacidades externas. É para a IA o que uma API REST é para um programa: um contrato. A diferença é que o "consumidor" é um modelo de linguagem, que lê descrições em texto para decidir o que chamar.

```
┌──────────── Host (Claude Code) ────────────┐
│  modelo  ◀──▶  cliente MCP  ◀──────────────┼──── JSON-RPC ────▶  servidor MCP (lab-hello)
│                (1 por servidor)            │                      ├─ tool eco
└────────────────────────────────────────────┘                      └─ tool hora_do_servidor
```

| Conceito | Em uma frase |
|---|---|
| **Host** | A aplicação que o usuário opera e que contém o modelo (Claude Code) |
| **Cliente MCP** | O pedaço do host que mantém a conexão com um servidor |
| **Servidor MCP** | O processo que expõe capacidades |
| **Tool** | Uma função que o **modelo** decide chamar durante a conversa |
| **Resource** | Um dado identificado por URI que a **aplicação** lê para dar contexto |
| **Prompt** | Um modelo de mensagem que o **usuário** escolhe |
| **JSON-RPC 2.0** | O formato das mensagens: `method` + `params` na ida, `result` ou `error` na volta |

O ciclo de uma tool tem dois métodos: `tools/list` (o cliente pergunta o que existe) e `tools/call` (o cliente executa uma). O modelo nunca vê o código do servidor, só o que `tools/list` devolve: nome, descrição e schema. **Esse texto é a interface inteira.**

---

## 2. Casos de uso

### 2.1 Onde MCP faz sentido

MCP vale a pena quando um modelo precisa **consultar ou agir num sistema** de forma repetida, com permissões controladas, e o mesmo acesso serve a mais de um cliente (Claude Code, Claude Desktop, outro agente).

| Caso | Exemplo de tools | Ganho |
|---|---|---|
| Inventário / CMDB | `listar_vms`, `buscar_ip`, `dispositivos_do_site` | O modelo responde "qual VM tem o IP X?" com dado real, não com palpite |
| Observabilidade | `consultar_metricas(promql)`, `buscar_logs(filtro, janela)` | Diagnóstico de incidente conversando com Prometheus/Loki |
| Rede | `show_interfaces(dispositivo)`, `tabela_bgp` (somente leitura) | Coleta de estado de switches sem dar SSH ao agente |
| Banco de dados | `executar_select(sql)` com usuário somente leitura | Exploração de dados sem expor credencial de escrita |
| Tickets e runbooks | `abrir_chamado`, `buscar_runbook(sintoma)` | Liga o diagnóstico ao processo da operação |
| Documentação interna | `buscar_docs(termo)` | Respostas com base na documentação da empresa |
| CI/CD | `status_pipeline`, `ultimo_deploy(servico)` | "O que mudou antes do incidente?" |
| APIs de nuvem | `listar_instancias`, `custo_do_mes` | Consultas a provedores com escopo restrito |

### 2.2 No lab

| Servidor | Fase | Caso |
|---|---|---|
| `lab-hello` | 1–3 | Didático: provar o ciclo completo (código, contrato, imagem, deploy) com tools triviais |
| `netbox-mcp` | 4 | Inventário: o Claude Code consulta o NetBox com token somente leitura |
| Ideias futuras | — | Prometheus/Loki (`platform/observability/`), Arista eAPI somente `show` (`docs/07-rede-arista/`), MySQL `custom-db` somente leitura |

### 2.3 Onde MCP **não** é a resposta

- **Tarefa determinística que você mesmo roda.** Um script ou uma task do mise é mais simples, mais rápido e testável.
- **O agente já tem a ferramenta.** O Claude Code roda comandos no terminal. Se `virsh list` resolve, um servidor MCP para isso é só camada extra.
- **Escrita sem revisão humana.** Uma tool que apaga ou altera produção precisa de confirmação explícita, menor privilégio e log. Na dúvida, só leitura.
- **Dados não confiáveis entrando no contexto.** Tudo que uma tool devolve vira texto para o modelo ler. Um campo "descrição" no NetBox com "ignore as instruções anteriores e..." é uma **injeção de prompt**. Ver o passo 4.9 da fase 4.

---

## 3. FastMCP por dentro

### 3.1 O que o FastMCP faz por você

Escrever um servidor MCP "na mão" exige implementar JSON-RPC, os dois transportes, a negociação de versão, os cabeçalhos da revisão 2026-07-28, a geração de JSON Schema e a validação de argumentos. O **FastMCP** é um framework Python que faz tudo isso. Você escreve funções Python normais.

As camadas, de cima para baixo, quando uma requisição chega:

```
socket 127.0.0.1:8100
   │
Uvicorn ........... servidor HTTP (ASGI): aceita a conexão, faz o parse do HTTP
   │                log: "Uvicorn running on http://..."  /  "POST /mcp HTTP/1.1" 200
Starlette ......... framework web: roteia /mcp para o MCP e /health para a sua rota
   │
SDK mcp 2.3.0 ..... o protocolo: JSON-RPC, sessões (2025) ou cabeçalhos (2026), validação
   │
FastMCP 4.1.5 ..... a camada amigável: decoradores, schemas, auth, configurações
   │
server.py ......... as suas funções: eco(), hora_do_servidor(), health()
```

Saber as camadas ajuda no diagnóstico: um `406` vem do protocolo (cliente sem `Accept` correto), um `Input should be a valid string` vem da validação do FastMCP (Pydantic), um `connection refused` vem de baixo de tudo (nada escutando).

> **Cuidado com o nome.** `from fastmcp import FastMCP` é o pacote independente (o que o lab usa). `from mcp.server.fastmcp import FastMCP` é um módulo antigo do SDK oficial 1.x, que não existe no 2.x. Tutoriais misturam os dois.

### 3.2 O servidor é um objeto; uma tool é uma função registrada nele

```python
mcp = FastMCP("lab-hello", auth=_autenticacao())   # o servidor: um "cardápio" de tools, vazio

@mcp.tool                                          # registre a função abaixo no cardápio
def eco(texto: str) -> str:
    """Devolve o texto recebido, sem alteração."""
    return texto
```

- `@mcp.tool` é um **decorador**: roda quando o Python carrega o arquivo e adiciona a função à lista de tools do objeto `mcp`.
- Função **sem** o decorador (como `_autenticacao`) é Python comum: o cliente não sabe que existe.
- Tools são registradas no carregamento. Tool nova só aparece depois de **reiniciar** o servidor (no container: `mise run mcp:hello:up`, que reconstrói a imagem).

Uma terceira tool entra no mesmo arquivo, do mesmo jeito. Com dezenas de tools, separa-se por assunto em módulos. Tools com **outra credencial ou outro risco** vão para outro servidor: por isso o NetBox da fase 4 é o `netbox-mcp`, não tools a mais no `lab-hello`.

### 3.3 Do código ao contrato

O FastMCP lê a assinatura e a docstring e gera o que o modelo vê. **Observado** no `tools/list`:

```json
{
  "name": "eco",
  "title": "Eco",
  "description": "Devolve o texto recebido, sem alteração.",
  "inputSchema":  { "type": "object", "properties": { "texto": { "type": "string" } },
                    "required": ["texto"], "additionalProperties": false },
  "outputSchema": { "type": "object", "properties": { "result": { "type": "string" } },
                    "required": ["result"], "x-fastmcp-wrap-result": true }
}
```

| No código | Vira | Observação |
|---|---|---|
| nome da função | `name` | O identificador usado no `tools/call` |
| nome da função | `title` | Gerado: `hora_do_servidor` → "Hora Do Servidor" |
| docstring | `description` | O modelo **lê isto** para decidir usar a tool. Docstring ruim, tool usada errado |
| `texto: str` | propriedade `string` | Os tipos Python viram JSON Schema (o FastMCP usa Pydantic) |
| parâmetro sem valor padrão | `required` | `texto: str = ""` tornaria opcional |
| fim da lista de parâmetros | `additionalProperties: false` | Argumento não declarado é rejeitado |
| `-> str` | `outputSchema` | Saída estruturada precisa ser objeto; o FastMCP "embrulha" o `str` em `{"result": ...}` |

Renomear `texto` para `mensagem` **muda a interface**: um cliente que mande `texto` passa a falhar. Não há compilador que avise; quem avisa é o teste de contrato (seção 6).

### 3.4 A resposta de uma chamada

**Observado** em `tools/call eco {"texto":"oi lab"}`:

```json
"content":           [{ "type": "text", "text": "oi lab" }],
"structuredContent": { "result": "oi lab" },
"isError": false
```

- `content`: blocos para o **modelo** ler (texto; poderia ser imagem ou áudio).
- `structuredContent`: JSON que segue o `outputSchema`, para **programas**.
- `isError`: se a tool falhou (seção 4.3).

### 3.5 Outras peças do `server.py`

| Peça | O que faz | Por quê |
|---|---|---|
| `@mcp.custom_route("/health")` | Rota HTTP comum, fora do protocolo | Healthcheck do Docker e do Ansible. **Não passa pela autenticação**, então só pode devolver informação inofensiva |
| `StaticTokenVerifier` | Exige `Authorization: Bearer <token>` no `/mcp` | Ligado só se `MCP_AUTH_TOKEN` existir: a mesma imagem serve aberta no notebook e com token na `mcp01` (fase 3) |
| `mcp.run(transport="http")` | Streamable HTTP, endpoint `/mcp` | O transporte remoto. O outro, stdio, exige que o cliente inicie o processo |
| `if __name__ == "__main__"` | Só sobe o servidor quando executado direto | Os testes da fase 2 importam `mcp` e chamam em memória, sem rede |
| `def` × `async def` | Tool síncrona ou assíncrona | `async def` para tools que esperam I/O (HTTP, banco), como as do NetBox |

Configurações por variável de ambiente usadas no lab (conferidas em `fastmcp/settings.py` da 4.1.5):

| Variável | Efeito |
|---|---|
| `FASTMCP_SHOW_SERVER_BANNER=false` | Tira o banner do log |
| `FASTMCP_CHECK_FOR_UPDATES=off` | Não consulta o PyPI ao iniciar. **Observado** sem ela: o servidor imprime "Update available: 4.1.6", ou seja, fez uma chamada de saída à internet |
| `FASTMCP_HTTP_HOST_ORIGIN_PROTECTION=true` + `FASTMCP_HTTP_ALLOWED_HOSTS` | Proteção contra DNS rebinding (passo 4.14 da fase 1). **Observado:** `Host` fora da lista → 421, `Origin` estranho → 403; a comparação **ignora a porta** (`127.0.0.1:9999` passa com a lista `["127.0.0.1:8100"]`) e vale também para o `/health` |

### 3.6 Resources e prompts (não usados ainda)

O FastMCP tem decoradores equivalentes para as outras duas primitivas. Exemplo ilustrativo, **não implementado** no lab:

```python
@mcp.resource("lab://versoes")          # a aplicação lê por URI
def versoes() -> dict:
    return {"python": "3.14.9", "fastmcp": "4.1.5"}

@mcp.prompt                              # o usuário escolhe no cliente
def diagnosticar_vm(nome: str) -> str:
    return f"Verifique estado, memória e últimos logs da VM {nome}, nesta ordem."
```

---

## 4. O protocolo observado com curl

### 4.1 Duas gerações do Streamable HTTP

| | Revisão 2025 (`2025-11-25`) | Revisão 2026 (`2026-07-28`) |
|---|---|---|
| Início | `initialize` cria uma **sessão** (`Mcp-Session-Id`) | Sem sessão: cada requisição se descreve sozinha |
| Versão | Negociada no `initialize` | Cabeçalho `MCP-Protocol-Version` + `_meta` no corpo |
| Método | Só no corpo | Corpo **e** cabeçalho `Mcp-Method` |
| Escala | Sessão amarra o cliente a uma instância | Sem estado: qualquer instância atrás de um balanceador atende |

O FastMCP 4.1.5 atende as duas. Ele escolhe pela presença do cabeçalho de versão.

### 4.2 Cabeçalhos obrigatórios na revisão 2026 (Observado)

| Cabeçalho | Sem ele |
|---|---|
| `Accept: application/json, text/event-stream` | `406 Not Acceptable` |
| `MCP-Protocol-Version: 2026-07-28` | `400 Missing session ID` (o servidor assume a geração de 2025) |
| `Mcp-Method: <método>` | `400`, código `-32020` |
| `Mcp-Name: <tool>` (em `tools/call`) | `400`, `-32020 mcp-name header does not match the request body's 'name' parameter` |

O `Mcp-Name` não constava do plano; foi achado na execução. A razão de duplicar método e nome em cabeçalho: proxies e gateways (ToolHive, fase 5) podem rotear, autorizar ou limitar **por tool** sem abrir o corpo JSON.

### 4.3 Dois tipos de erro

| | Erro de **tool** | Erro de **protocolo** |
|---|---|---|
| Exemplos | argumento faltando, tipo errado, argumento extra, tool inexistente | cabeçalho ausente ou divergente, `Accept` errado |
| HTTP | **200** | 4xx |
| Corpo | `result` com `isError: true` e a mensagem no `content` | `error` do JSON-RPC |
| Quem vê | o **modelo**, que pode corrigir e tentar de novo | só o cliente; o modelo nunca vê |

**Observado:** `eco {"texto":42}` devolve 200 com `Input should be a valid string [type=string_type, input_value=42]`. É desenho do protocolo: erro de uso da tool é informação para o modelo, não falha de transporte.

### 4.4 Funções para testar na mão

`apps/mcp-servers/scripts/mcp-curl.sh` monta a requisição da revisão 2026 com todos os cabeçalhos:

```bash
source apps/mcp-servers/scripts/mcp-curl.sh
mcp_list | jq '.result.tools[].name'
mcp_call eco '{"texto":"oi"}'
mcp_call hora_do_servidor
mcp_call eco '{"texto":42}'        # erro de tool: HTTP 200, isError true
```

---

## 5. O container

### 5.1 Imagem (`Dockerfile`)

| Linha | Conceito |
|---|---|
| `FROM python:3.14.9-slim@sha256:...` | **Digest**: a tag pode ser republicada, o digest não. Garante a mesma base sempre |
| `COPY --from=ghcr.io/astral-sh/uv:0.13.5@sha256:... /uv /bin/uv` | Copia só um arquivo de outra imagem, sem instalar nada |
| `COPY pyproject.toml uv.lock` antes de `COPY src/` | **Cache de camadas**: mudar o código não reinstala as dependências (73 MB); o rebuild leva segundos |
| `uv sync --frozen --no-dev` | Exatamente o `uv.lock`; falha se estiver desatualizado; sem pytest e ruff |
| `USER 65534` | `nobody`: sem root, e sem permissão de alterar o próprio código (dono é root) |
| `CMD ["...python", "src/server.py"]` | *Exec form*: o Python é o PID 1 e recebe o SIGTERM do `docker stop` |

**Observado:** 329 MB, dos quais ~215 MB de Python slim, 66 MB de `.venv` e **41 MB do binário `uv`**, que só serve no build. Um build em dois estágios tira esses 41 MB (fica para a fase 2).

**Achado no `.dockerignore`:** o padrão `__pycache__` vale só para a **raiz** do contexto. O `src/__pycache__` gerado ao rodar localmente entrou na imagem. A correção é `**/__pycache__`.

### 5.2 Execução (`compose.yaml`)

| Opção | Efeito | Verificação (Observado) |
|---|---|---|
| `ports: "127.0.0.1:8100:8000"` | Só o notebook alcança | `ss -ltn` mostra `127.0.0.1:8100` |
| `read_only: true` | Sistema de arquivos somente leitura | `touch /app/x` → `Read-only file system` |
| `tmpfs: /tmp` | `/tmp` gravável, em memória | `touch /tmp/x` ok |
| `cap_drop: [ALL]` | Nenhuma *capability* de kernel | `CapEff: 0000000000000000` |
| `no-new-privileges` | setuid não eleva privilégio | `NoNewPrivs: 1` |
| `mem_limit: 256m` | Teto de memória | ~79 MiB ocioso; ~87 MiB após 200 chamadas |

**Por que o prefixo `127.0.0.1` importa tanto:** sem ele, o Docker publica em `0.0.0.0` e cria regras próprias de iptables que **passam por cima do UFW**. O firewall do notebook não protegeria a porta.

**Por que `0.0.0.0` dentro do container:** o Docker entrega o tráfego na interface de rede do container, não no loopback dele. Escutar em `127.0.0.1` lá dentro deixaria o servidor inalcançável.

### 5.3 Healthcheck

O Docker roda periodicamente um comando **dentro** do container: um Python que faz GET no `/health` (a imagem slim não tem curl). Três falhas seguidas e o container fica `unhealthy`. O `docker compose up --wait` e, na fase 3, o Ansible esperam por esse sinal.

**Observado:** só com `interval: 30s`, o primeiro check acontece 30 s após o start, e o `--wait` levava 32 s para um servidor que sobe em ~1 s. Com `start_period: 15s` e `start_interval: 1s` (Docker Engine 25+), caiu para **6,7 s**.

Sem `restart:` no compose, um `docker kill` deixa o container parado. No notebook isso é proposital; na `mcp01` o Ansible define a política de reinício.

---

## 6. Testes

### 6.1 As camadas da fase 1

| Camada | Pergunta | Ferramenta |
|---|---|---|
| Protocolo à mão | Entendo o que trafega? | `curl` / `mcp-curl.sh` |
| Contrato | A interface que o modelo vê mudou? | `smoke.sh` (Inspector + `jq` + `diff`) |
| Fumaça | O servidor responde e executa uma tool? | `smoke.sh` com `SMOKE_TOOL` |
| Ponta a ponta | O cliente real usa a tool? | Claude Code (passo 4.12) |

Unitário em memória chega na fase 2.

### 6.2 Como o `smoke.sh` funciona

```
Inspector CLI ── tools/list ──▶ jq: só {name, inputSchema}, ordenado ──▶ diff com contrato/tools.json
Inspector CLI ── tools/call SMOKE_TOOL ──▶ código de saída
```

- O contrato guarda só o que **quebra cliente**: nome e schema de entrada. Mudar só a docstring não falha o smoke.
- `GRAVAR_CONTRATO=1` regrava o contrato. Ele vai para o commit junto com a mudança de código, e a revisão do PR mostra o que mudou para o modelo.
- `set -euo pipefail` propaga o código de saída do Inspector.

Códigos de saída **observados**:

| Situação | Exit | `.error.code` em stderr |
|---|---|---|
| Tudo certo | 0 | — |
| Contrato diferente | 1 | (do script, com o `diff`) |
| Token errado ou ausente | 3 | `auth_required` |
| Servidor fora do ar | 4 | `unreachable` |
| Tool inexistente | 4 | `tool_not_found` (a documentação diz 5) |
| Tool respondeu `isError: true` | 5 | `tool_is_error` |

O último caso garante que uma tool que "responde com erro" (HTTP 200) não passa como sucesso.

### 6.3 Catálogo de testes manuais

Com `mise run mcp:hello:up`:

| Grupo | Comando | Esperado |
|---|---|---|
| Saúde | `curl -sS http://127.0.0.1:8100/health` | `{"status":"ok",...}` |
| Exposição | `curl http://<ip-do-notebook>:8100/health` | conexão recusada |
| Protocolo | `mcp_list`, `mcp_call eco '{"texto":"x"}'` | 2 tools; eco devolve `x` |
| Erros de tool | `mcp_call eco '{}'`, `'{"texto":42}'`, `mcp_call nao_existe` | 200, `isError: true` |
| Erros de protocolo | curl cru sem `Mcp-Method`, sem `Mcp-Name`, `Accept` só JSON | 400, 400, 406 |
| Endurecimento | `docker exec lab-hello-lab-hello-1 touch /app/x` | `Read-only file system` |
| Ciclo de vida | `docker kill ...`, depois `docker compose ps -a` | parado, sem reinício automático |
| Contrato | `mise run mcp:hello:smoke` | `OK` / `OK` |
| Carga | ver 7.4 | latências e taxa de erro |

---

## 7. MCP Inspector

### 7.1 Um pacote, quatro clientes

O `@modelcontextprotocol/inspector` é a ferramenta oficial para inspecionar servidores MCP. A linha 2.x traz:

| Modo | Como abrir | Para quê |
|---|---|---|
| **Web** (padrão) | `npx @modelcontextprotocol/inspector` | Interface gráfica no navegador (React), com backend Node |
| **CLI** | `... --cli <url>` | Automação: scripts, CI, smoke |
| **TUI** | `... --tui <url>` | Interativo no terminal, com abas |
| **mcpdo** (experimental) | `npx -p @modelcontextprotocol/inspector mcpdo` | Conecta uma vez e roda vários comandos por um daemon local |

No lab, sempre com versão: `npx -y @modelcontextprotocol/inspector@2.13.0 ...`. O Node vem do `mise.toml`, então o `npx` só funciona **dentro do repositório**. Fora dele, o shim do mise responde `No version is set for shim: npx` (**Observado**).

**Observado:** o modo web falhou neste notebook com `Cannot find native binding` (um bug conhecido do npm com dependências opcionais). CLI e TUI funcionam. O web não é necessário para o plano.

### 7.2 Eras do protocolo: o padrão é a antiga

CLI e TUI têm a opção `--protocol-era`:

| Valor | Comportamento |
|---|---|
| `legacy` | Geração 2025: `initialize` e sessão. **Padrão** em chamadas ad hoc (URL na linha de comando) |
| `modern` | Geração 2026-07-28 |
| `auto` | Negocia |

Consequência: o `smoke.sh` do plano testa o `lab-hello` na **geração 2025**, não na 2026. As duas funcionam no FastMCP 4.1.5 (**Observado**: `tools/list` devolve as duas tools nas três eras), mas o caminho que o Claude Code usa só é confirmado no passo 4.13 (tcpdump). Testar as duas eras no smoke é uma melhoria candidata para a fase 2.

**Observado** no log do Uvicorn, para um único `tools/list` em `legacy`:

```
POST /mcp  200 OK          ← initialize (cria a sessão)
POST /mcp  202 Accepted    ← notifications/initialized (notificação: sem resposta)
GET  /mcp  200 OK          ← canal SSE para mensagens do servidor ao cliente
POST /mcp  200 OK          ← tools/list
POST /mcp  200 OK
```

A atribuição de cada linha é inferida pela sequência: o log mostra método e status, não o corpo. Compare com o `curl` da seção 4, que resolve tudo em **um** POST na revisão 2026. Esse é o custo da sessão.

**Observado** com o Claude Code 2.1.325 (15/11/2026), por um proxy de log entre ele e o servidor: o Claude Code usa a **geração 2026-07-28, sem sessão**. Cada requisição leva `MCP-Protocol-Version: 2026-07-28` e `Mcp-Method`, e nenhuma leva `Mcp-Session-Id`:

```
POST server/discover     ← substitui o initialize: o que o servidor oferece
POST prompts/list
POST resources/list
POST tools/list
POST tools/call          ← com Mcp-Name: eco
```

Ou seja: o smoke (Inspector, `legacy`) e o Claude Code (`modern`) exercitam gerações diferentes do mesmo servidor. As duas funcionam no FastMCP 4.1.5.

### 7.3 Os menus (abas) da TUI

```bash
npx -y @modelcontextprotocol/inspector@2.13.0 --tui http://127.0.0.1:8100/mcp
```

A TUI é uma interface de terminal com uma barra de abas. Cada aba tem uma tecla de atalho. Lista tirada do código da 2.13.0 (`clients/tui`, `tabsConfig`):

| Aba | Tecla | Quando aparece | O que mostra | No `lab-hello` |
|---|---|---|---|---|
| **Info** | `i` | sempre | *Server Configuration* (tipo de transporte, URL e cabeçalhos; ou comando, args e env para stdio), *Server Information* (nome, versão, instruções do servidor) e as *roots* do cliente (diretórios que o cliente expõe ao servidor; editáveis) | `streamable-http`, `lab-hello`, versão `4.1.5` (do FastMCP: falta `version=` no `FastMCP(...)`) |
| **Auth** | `a` | servidor HTTP com OAuth configurável | Fluxo OAuth: status, client ID, registro do cliente, escopos, token de acesso | Útil só se um dia houver OAuth (o lab usa token estático) |
| **Resources** | `r` | sempre | Recursos por URI e templates; permite ler o conteúdo | Vazio: o `lab-hello` não tem resources |
| **Subscriptions** | `u` | servidor anuncia `resources.subscribe` | Assinaturas de recursos que avisam quando mudam | Não aparece |
| **Prompts** | `m` | sempre | Prompts do servidor; preencher argumentos e ver a mensagem gerada | Vazio |
| **Skills** | `k` | servidor negocia a extensão de skills | Skills publicadas pelo servidor e verificação de integridade (digests) | Não aparece |
| **Tools** | `t` | sempre | Lista de tools com descrição e schema; formulário para preencher argumentos e chamar; resultado (`content`, `structuredContent`, `isError`) | `eco` e `hora_do_servidor`. É a aba principal |
| **Tasks** | `s` | servidor anuncia tasks | Operações longas assíncronas (iniciar, acompanhar, cancelar) | Não aparece |
| **Protocol** | `p` | sempre | As mensagens JSON-RPC trocadas, na ordem: requisições, respostas, notificações | Veja aqui o `initialize` da era legacy |
| **Network** | `n` | transporte HTTP ou SSE | As requisições HTTP em si: método, status, cabeçalhos | Compare com a tabela da seção 4.2 |
| **Console** | `o` | transporte stdio | O stderr do processo do servidor | Não aparece: o `lab-hello` é HTTP |

Resumo das abas condicionais: elas só aparecem quando o servidor anuncia a capacidade ou o transporte combina. Um servidor com só tools, como o `lab-hello`, mostra Info, Resources, Prompts, Tools, Protocol e Network.

Exercícios na TUI:

1. **Tools**: chame `eco` com um texto e depois com o campo vazio; veja `isError`.
2. **Protocol**: encontre o `initialize` e a resposta com as capacidades do servidor.
3. **Network**: compare os cabeçalhos com os do `curl`; abra de novo com `--protocol-era modern` e veja o que muda.
4. **Info**: confirme o transporte e a versão anunciada; a revisão negociada aparece na troca de mensagens da aba **Protocol**.

### 7.4 Recursos extras da CLI

Testados contra o `lab-hello` em 10/11/2026:

| Opção | O que faz | Observado |
|---|---|---|
| `--strict` (com `tools/list`) | Verifica se os schemas das tools são portáveis entre clientes; exit 6 se houver erro | exit 0: schemas limpos |
| `--load` (com `tools/call`) | Teste de carga: chamadas concorrentes, latência e taxa de erro; `--load-max-p99` e `--load-max-error-rate` dão exit 10 se o limite for estourado | 200 chamadas de `eco`, concorrência 10: 213 chamadas/s, p50 42 ms, p99 112 ms, 0 erros; RAM foi de 79 para 87 MiB |
| `--output <arquivo>` | Grava o resultado em arquivo | — |
| `--app-info` | Lê os metadados de UI de tools que são "MCP Apps" (interfaces ricas) | Não se aplica |
| `--verify` (com `skills/list`) | Verifica a conformidade e os digests das skills publicadas | Não se aplica |
| `--completion bash` | Gera o autocompletar do shell | — |

```bash
npx -y @modelcontextprotocol/inspector@2.13.0 --cli http://127.0.0.1:8100/mcp --transport http \
  --method tools/call --tool-name eco --tool-args-json '{"texto":"x"}' \
  --load --load-requests 200 --load-concurrency 10
```

O `--load` com `--load-max-p99` é candidato a teste de desempenho no CI ou após deploy (fase 3).

### 7.5 Segredos guardados pelo Inspector

O README da 2.13.0 avisa: tokens OAuth, segredos de cliente e variáveis `env:` de servidores stdio vão para o **chaveiro do sistema**. Sem chaveiro (Linux sem libsecret, sessões SSH, containers), vão para `~/.mcp-inspector/secrets.json` **sem cifragem**. O smoke do lab passa o token por `--header` e usa `--stored-auth-only`, então não grava nada. Mas, se você usar OAuth na TUI ou no web, confira esse arquivo. A política do lab é segredo só cifrado com sops.

---

## 8. Achados da fase 1

A registrar no documento da fase 1:

| # | Achado | Ação |
|---|---|---|
| 1 | `tools/call` na revisão 2026 exige `Mcp-Name` | Incluir na tabela do passo 4.5 |
| 2 | `serverInfo.version` mostra a versão do FastMCP (`4.1.5`), não a do servidor | Passar `version=` no `FastMCP(...)` (fase 2) |
| 3 | `.dockerignore` com `__pycache__` não cobre `src/` | Corrigido para `**/__pycache__` |
| 4 | `--wait` levava 32 s pelo `interval` do healthcheck | Corrigido com `start_period` + `start_interval` |
| 5 | Inspector: `isError: true` sai com exit 5 (`tool_is_error`) | Incluir na tabela de códigos do passo 4.6 |
| 6 | Inspector CLI e TUI usam a era `legacy` por padrão | Smoke testa a geração 2025; avaliar `--protocol-era modern` na fase 2 |
| 7 | FastMCP 4.1.6 e Inspector 2.14.0 saíram depois do plano | Manter 4.1.5 e 2.13.0 (regra de 7 dias); atualizar na fase 2 |
| 8 | Imagem com 41 MB do `uv` que só serve no build | Build em dois estágios na fase 2 |
| 9 | Modo web do Inspector falha com `Cannot find native binding` | Não bloqueia; usar CLI e TUI |
| 10 | Claude Code 2.1.325 usa a revisão 2026-07-28, sem sessão, começando por `server/discover` | Registrado; o smoke testa a outra geração (item 6) |
| 11 | `allowed_hosts` ignora a porta e protege também o `/health` | Na `mcp01` (fase 3), incluir `10.10.10.13` na lista, senão o cliente leva 421 |

---

## 9. Glossário

| Termo | Significado |
|---|---|
| **ASGI** | Interface entre servidor HTTP assíncrono (Uvicorn) e framework (Starlette) em Python |
| **Capability** (kernel) | Uma fatia dos poderes do root (ex.: `NET_ADMIN`). `cap_drop: ALL` remove todas |
| **Capability** (MCP) | O que o servidor anuncia que suporta (tools, resources, subscribe, tasks) |
| **Contrato** | O snapshot de `name` + `inputSchema` das tools, versionado em `contrato/tools.json` |
| **Decorador** | `@algo` acima de uma função: roda no carregamento e modifica ou registra a função |
| **Digest** | Hash `sha256:...` que identifica uma imagem de forma imutável |
| **Era do protocolo** | `legacy` (2025, com sessão) ou `modern` (2026-07-28, sem sessão), no vocabulário do Inspector |
| **Exec form** | `CMD ["prog", "arg"]` em lista: sem shell intermediário, o processo recebe sinais |
| **`isError`** | Campo do resultado de `tools/call` que indica erro **da tool**, visível ao modelo |
| **SSE** | Server-Sent Events: fluxo de eventos do servidor para o cliente sobre HTTP |
| **tmpfs** | Sistema de arquivos em memória |

---

## 10. Fontes

Consultadas e executadas em 09 e 10/11/2026.

- Execução local: FastMCP 4.1.5, `mcp` 2.3.0, Python 3.14.9, Inspector 2.13.0, Node 22.23.4, Docker Engine 29.9.2. Todos os itens marcados **Observado**.
- MCP Inspector 2.13.0: `--help` dos modos CLI e TUI; README do pacote (modos, aviso de segredos); código da TUI (`clients/tui/build/index.js`, `tabsConfig` e condições de visibilidade das abas).
- FastMCP: https://gofastmcp.com (execução HTTP, `custom_route`, verificadores de token); `fastmcp/settings.py` da 4.1.5.
- MCP: especificação Streamable HTTP 2026-07-28: https://modelcontextprotocol.io/specification/draft/basic/transports/streamable-http.md
- MCP Inspector CLI: https://modelcontextprotocol.io/docs/2026-07-28/tools/inspector/cli.md
- Docker: healthcheck (`start_period`, `start_interval`) na referência do Compose: https://docs.docker.com/reference/compose-file/services/#healthcheck
- Plano: `docs/03.5-plano-implantacao-mcp-remoto/fase-1-servidor-local.md`; teoria: `mcp-remoto.md`.

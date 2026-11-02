# MCP remoto: conceitos

> Como um servidor MCP roda fora da máquina do cliente (em container ou VM do lab), como o Claude Code conversa com ele, como testar e como separar o código dos servidores da infraestrutura que os executa. Tópico 12 do mapa (IA aplicada à operação), com ligações aos tópicos 2, 3, 4, 7 e 8. Estado em 02/11/2026.

Plano de implantação correspondente: `docs/03.5-plano-implantacao-mcp-remoto/`.

---

## 1. O que é MCP

**MCP (Model Context Protocol)** é um protocolo aberto que define como uma aplicação de IA descobre e usa capacidades externas. Ele tem três papéis:

| Papel | O que é | No lab |
|---|---|---|
| **Host** | A aplicação que o usuário opera e que contém o modelo | Claude Code no terminal |
| **Cliente MCP** | O componente dentro do host que mantém a conexão com um servidor | Um por servidor configurado no `.mcp.json` |
| **Servidor MCP** | O processo que expõe capacidades | `lab-hello` (fase 1), `netbox-mcp` (fase 4) |

Um servidor expõe três tipos de primitiva:

| Primitiva | Quem decide usar | Exemplo no lab |
|---|---|---|
| **Tool** (ferramenta) | O modelo, durante a conversa | `eco(texto)`, `hora_do_servidor()`; consultar VMs no NetBox |
| **Resource** (recurso) | A aplicação, para dar contexto | Um arquivo ou registro lido por URI |
| **Prompt** | O usuário, como modelo de mensagem | Um roteiro de diagnóstico pronto |

As mensagens são **JSON-RPC 2.0**: objetos JSON com `jsonrpc`, `id`, `method` e `params` na requisição, e `result` ou `error` na resposta. Os métodos principais para tools são `tools/list` (descobrir) e `tools/call` (executar).

O ponto que liga MCP ao resto do lab: o **schema de entrada** de cada tool (um JSON Schema) é o contrato entre o modelo e o servidor. O modelo só sabe chamar o que está descrito ali. Por isso o plano trata `tools/list` como contrato versionado e testado no CI (seção 7).

---

## 2. Transportes: local × remoto

"Remoto" não é um tipo de servidor; é o **transporte** usado entre cliente e servidor.

| Transporte | Mecanismo | Quem inicia o processo do servidor | Uso |
|---|---|---|---|
| **stdio** | O cliente executa o servidor como subprocesso e troca JSON-RPC pela entrada e saída padrão, uma mensagem por linha | O cliente | Ferramenta local de um usuário só |
| **Streamable HTTP** | O servidor é um processo independente com um endpoint HTTP único (ex.: `/mcp`); cada mensagem do cliente é um POST | Quem opera o servidor (Docker, systemd, Ansible) | Container, VM, rede, vários clientes |
| **HTTP+SSE** (legado) | Transporte da revisão 2024-11-05 | — | Obsoleto desde 2025-03-26. Não usar em projeto novo. |

Consequência prática: com stdio, o ciclo de vida do servidor pertence ao cliente. Com Streamable HTTP, o servidor é um serviço como o NetBox ou o MySQL do lab: tem porta, health check, logs, versão implantada e alguém responsável por mantê-lo no ar. É isso que torna o tema um assunto de infraestrutura.

---

## 3. Streamable HTTP por dentro

### 3.1 Fluxo de uma chamada

```
Claude Code                                         Servidor MCP
    │ POST /mcp                                          │
    │ Content-Type: application/json                     │
    │ Accept: application/json, text/event-stream        │
    │ MCP-Protocol-Version: 2026-07-28                   │
    │ Mcp-Method: tools/call                             │
    │ Mcp-Name: eco                                      │
    │ Authorization: Bearer <token>                      │
    │ {"jsonrpc":"2.0","id":7,"method":"tools/call",     │
    │  "params":{"name":"eco","arguments":{...},         │
    │            "_meta":{...versão, cliente...}}}       │
    │───────────────────────────────────────────────────▶│
    │                                                    │ valida Origin/Host
    │                                                    │ valida token
    │                                                    │ valida cabeçalhos × corpo
    │                                                    │ executa a função Python
    │◀───────────────────────────────────────────────────│
    │ 200 application/json → resposta única              │
    │   ou                                               │
    │ 200 text/event-stream → progresso..., resposta     │
```

Regras da revisão **2026-07-28** (a atual da especificação):

- Todo POST leva `MCP-Protocol-Version`, e o valor precisa bater com a versão declarada no `_meta` do corpo. Divergência gera 400.
- `Mcp-Method` e `Mcp-Name` repetem campos do corpo em cabeçalhos para que proxies e gateways roteiem sem abrir o JSON. O servidor confere se cabeçalho e corpo batem (erro `HeaderMismatch`, código -32020).
- O servidor responde cada requisição com JSON único ou com um stream **SSE** (*Server-Sent Events*: resposta HTTP que fica aberta e entrega eventos em sequência) restrito àquela requisição.
- Fechar o stream de resposta é o sinal de cancelamento da requisição.

### 3.2 O que mudou de 2025 para 2026

| Aspecto | Revisões 2025-03-26 a 2025-11-25 | Revisão 2026-07-28 |
|---|---|---|
| Início da conversa | Handshake `initialize` | Não há handshake; cada requisição declara a versão no `_meta` |
| Sessão | Cabeçalho `Mcp-Session-Id`, estado no servidor | Sem sessão no protocolo |
| Stream do servidor para o cliente | GET no endpoint abria um stream contínuo | Removido; mudanças chegam por `subscriptions/listen` |
| Servidor pedindo algo ao cliente (elicitação, sampling) | Requisição do servidor dentro do stream | O servidor devolve um resultado "falta informação" (`InputRequiredResult`) e o cliente reenvia a requisição com a resposta (MRTR) |
| Retomada de stream | `Last-Event-ID` | Não suportada |

Por que importa no lab:

- **Servidor sem sessão** pode rodar em várias réplicas atrás de um balanceador sem afinidade. Isso conecta com Kubernetes (tópico 10).
- As bibliotecas atuais atendem **as duas gerações**. O SDK oficial Python 2.x e o FastMCP 4.x servem clientes de 2025 e de 2026 no mesmo endpoint. Você não precisa saber de antemão qual revisão o Claude Code negocia. Para descobrir, a fase 1 tem um passo de captura de tráfego.

### 3.3 Cabeçalhos e corpo: por que a duplicação

Um gateway que roteia por `Mcp-Name` (ex.: mandar `tools/call` de uma tool para um backend específico) não quer interpretar o JSON. Mas se o gateway decidir pelo cabeçalho e o servidor executar pelo corpo, um cliente malicioso poderia mandar valores diferentes nos dois. A regra de rejeitar divergência fecha essa brecha. É o mesmo princípio de qualquer sistema com duas fontes de verdade: uma delas precisa ser validada contra a outra.

---

## 4. Segurança de um servidor MCP remoto

Um servidor MCP executa código a pedido de um modelo. A superfície de ataque tem quatro camadas:

| Camada | Ameaça | Controle | No lab |
|---|---|---|---|
| **Rede** | Qualquer processo alcança a porta | Publicar só onde precisa | Fase 1: `127.0.0.1:8100`. Fase 3: só no IP da `mcp01`. |
| **Origem da requisição** | *DNS rebinding*: uma página web faz o navegador falar com um serviço local usando um nome de domínio que aponta para 127.0.0.1 | Validar `Host` e `Origin` (a especificação exige validar `Origin`) | FastMCP: `host_origin_protection`, desligado por padrão; o plano liga |
| **Identidade** | Cliente não autorizado chama tools | Token no cabeçalho `Authorization: Bearer` | Fase 3: token estático vindo de `secrets/mcp.env` |
| **Permissão das tools** | Tool faz mais do que deveria | Menor privilégio na credencial que a tool usa | Fase 4: token do NetBox **sem escrita** |

### 4.1 Opções de autenticação

| Opção | Mecanismo | Quando |
|---|---|---|
| **Sem autenticação** | Só a restrição de rede | Servidor em `127.0.0.1` de uso pessoal (fase 1) |
| **Token estático** | O servidor compara o token recebido com uma lista fixa (no FastMCP: `StaticTokenVerifier`) | Lab e testes. A própria documentação do FastMCP desaconselha em produção. |
| **JWT verificado** | O token é assinado por um emissor; o servidor confere assinatura, emissor (`iss`), público (`aud`) e validade | Empresa com provedor de identidade |
| **OAuth 2.1** | O cliente obtém o token num servidor de autorização (com descoberta automática por URLs `.well-known`) | Servidores públicos e multiusuário. O Claude Code tem suporte a OAuth em servidores HTTP. |

Dois detalhes do FastMCP que afetam o desenho:

- **Rotas próprias não passam pela autenticação.** O `/health` criado com `@custom_route` fica público por desenho. Não exponha nada sensível em rotas próprias.
- **A credencial que a tool usa é a fronteira real.** Um servidor que consulta o NetBox com um token sem escrita não consegue escrever, mesmo que alguém adicione uma tool de escrita por engano. A fase 4 testa isso de propósito.

### 4.2 Onde o token mora

| Lugar | Lab | Empresa |
|---|---|---|
| Repositório | `secrets/mcp.env` cifrado com sops + age | Cofre de segredos (Vault, Key Vault, Secrets Manager) |
| VM | Arquivo `.env` com permissão 0600, gerado pelo Ansible | Injetado em tempo de execução pelo orquestrador |
| Cliente | Variável de ambiente do processo do Claude Code (via `sops exec-env`) | `headersHelper` ou OAuth, sem segredo fixo |

Ressalva sobre o cliente: uma variável no ambiente do Claude Code é visível para os comandos que ele executa. No lab o token só dá acesso a um servidor de estudo, então o risco é aceito e documentado.

---

## 5. Bibliotecas e ferramentas

### 5.1 Para escrever o servidor

| Biblioteca | O que é | Versão em 02/11/2026 |
|---|---|---|
| **FastMCP** (`fastmcp`, PrefectHQ) | Framework Python de alto nível para servidor e cliente | 4.1.5 (estável; a 4.1.4 é de 26/10/2026); linha 3.4.x em manutenção; 4.2.0a1 em pré-release |
| **SDK oficial Python** (`mcp`) | Implementação de referência | 2.x (2.0.0 em 28/07/2026; 2.3.0 vem como dependência do FastMCP 4.1.5); a classe se chama `MCPServer` |

O nome confunde porque o FastMCP 1.0 foi incorporado ao SDK oficial em 2024 como `mcp.server.fastmcp`. No SDK 2.0 esse módulo deixou de existir. Regra para ler tutoriais:

- `from fastmcp import FastMCP` → pacote independente (o que o lab usa).
- `from mcp.server.fastmcp import FastMCP` → SDK oficial 1.x, que quebra no 2.x.

Por que o lab usa FastMCP 4.1.x:

- Cliente embutido que conversa com o servidor **em memória** (sem rede), ideal para pytest.
- Proteção de `Host`/`Origin` configurável por variável de ambiente.
- Verificadores de token prontos.
- Combina com Python e `uv`, que o lab já usa.

### 5.2 Para testar

| Ferramenta | Tipo | Uso no plano |
|---|---|---|
| Cliente do FastMCP (`Client(mcp)`) | Biblioteca | Testes unitários em memória (fase 2) |
| **MCP Inspector** (oficial) | Três clientes num pacote: web, CLI e TUI | A CLI é o teste de fumaça e de contrato, no terminal e no CI |
| `curl` | HTTP cru | Ver o protocolo por dentro (fase 1) |
| Claude Code | Cliente real | Teste ponta a ponta |

Características da CLI do Inspector que o plano usa:

- `--format json` gera um único objeto JSON, bom para `jq`.
- Os códigos de saída têm significado fixo: 3 é falha de autenticação, 4 é servidor inalcançável, 5 é erro da tool (`isError: true`).
- `--tool-args-json` passa os argumentos sem conversão de tipo.

### 5.3 Para operar vários servidores

| Ferramenta | O que faz | Quando entra |
|---|---|---|
| **ToolHive** (`thv`, Stacklok) | Roda servidores MCP em containers com proxy HTTP na frente, perfis de permissão de rede e segredos; tem operador Kubernetes | Fase 5 (exploratória) |
| **Docker MCP Gateway** (`docker mcp`) | Gateway do catálogo Docker; vem com o Docker Desktop | Não planejado: o lab usa Docker Engine sem Desktop |
| **Proxy reverso** (Caddy, nginx) | TLS e roteamento HTTP | Fase 5. Requisito para MCP: não bufferizar respostas SSE. |

---

## 6. Onde o servidor roda no lab

```
                    ┌──────────────── notebook (Linux Mint) ────────────────┐
                    │                                                       │
 Fase 1             │  Claude Code ──▶ 127.0.0.1:8100 ──▶ [lab-hello]      │
                    │                                                       │
 Fase 4             │  Claude Code ──▶ 127.0.0.1:8101 ──▶ [netbox-mcp] ──┐ │
                    │                                    rede do NetBox  │ │
                    │                                    [netbox:8080] ◀─┘ │
                    │                                                       │
                    │  virbr (10.10.10.1)                                   │
                    └──────────┬────────────────────────────────────────────┘
                               │ rede lab-dev 10.10.10.0/24
            ┌──────────────────┼──────────────────────┐
            ▼                  ▼                      ▼
     app01 .11           db01 .12              mcp01 .13   (fase 3)
                                               Docker
                                               [lab-hello] 10.10.10.13:8100
                                               Bearer token
```

| Cenário | O que exercita | Custo de RAM |
|---|---|---|
| Container no notebook (fase 1) | Protocolo, imagem, conexão do cliente | Só o container; medir com `docker stats` |
| Container numa VM própria (fase 3) | Ciclo inteiro: OpenTofu → NetBox → Ansible; autenticação; deploy por digest | +1 GiB da VM |
| Servidor de terceiro junto ao NetBox (fase 4) | Consumir imagem que você não constrói; menor privilégio | Só o container |

O notebook alcança as VMs diretamente porque é o gateway (`10.10.10.1`) da rede NAT do libvirt. As VMs **não** alcançam serviços publicados em `127.0.0.1` do notebook. Por isso o servidor de NetBox (fase 4) roda no notebook, na mesma rede Docker do NetBox, e não na `mcp01`.

---

## 7. Testes em camadas

```
             ┌──────────────────────┐   poucos, lentos, manuais
             │ ponta a ponta        │   Claude Code chama a tool
             ├──────────────────────┤
             │ fumaça no container  │   imagem real + HTTP real (Inspector CLI)
             ├──────────────────────┤
             │ contrato             │   tools/list == contrato/tools.json
             ├──────────────────────┤
             │ unitário em memória  │   Client(mcp), sem rede, milissegundos
             └──────────────────────┘   muitos, rápidos, no CI a cada PR
```

| Camada | Pergunta que responde | Ferramenta | Onde roda |
|---|---|---|---|
| Unitário | A lógica de cada tool está certa? | pytest + `Client(mcp)` | pre-commit opcional, CI |
| Contrato | A interface que o modelo vê mudou? | Inspector CLI + `jq` + `diff` | CI |
| Fumaça | A imagem construída sobe e responde por HTTP? | `docker run` + Inspector CLI | CI e após cada deploy |
| Ponta a ponta | O cliente real usa a tool como esperado? | Claude Code | Manual, ao fim de cada fase |

**Teste de contrato.** O arquivo `contrato/tools.json` guarda o nome e o schema de entrada de cada tool. Se alguém renomear um parâmetro, o modelo passa a chamar a tool errado sem nenhum erro de compilação. O diff no CI transforma essa mudança silenciosa em falha explícita. Mudança intencional atualiza o arquivo no mesmo PR, e a revisão do PR mostra exatamente o que mudou para o modelo.

---

## 8. CI/CD: separar código e infraestrutura

### 8.1 O contrato entre os dois lados é o digest da imagem

Uma **imagem de container** é identificada por *tag* (nome mutável, ex.: `sha-3f2a…`) e por **digest** (hash `sha256:` do conteúdo, imutável). Referenciar por digest garante que o que roda é exatamente o que foi testado.

```
  CÓDIGO  apps/mcp-servers/lab-hello/            INFRA  iac/ e platform/
 ┌──────────────────────────────────────┐      ┌──────────────────────────────────────┐
 │ PR:    ruff → pytest → build →       │      │ group_vars do grupo mcp:             │
 │        Trivy → fumaça → contrato     │      │   imagem: ghcr.io/…@sha256:abc…      │◀─ estado desejado
 │ merge: push no GHCR (a MESMA imagem) │─────▶│ PR de infra → CI de infra → merge    │
 │        digest no resumo do job       │digest│ mise run mcp:deploy (Ansible)        │
 └──────────────────────────────────────┘      │ container na mcp01                   │◀─ estado real
                                               └──────────────────────────────────────┘
```

| Lado | Pergunta | Produz | Nunca faz |
|---|---|---|---|
| Código | "Este servidor funciona e é seguro?" | Imagem imutável no registry | Decidir onde e quando roda |
| Infra | "Qual versão roda onde?" | Mudança de uma linha (o digest) no git | Construir imagem |

Consequências:

- **Deploy** é mudar o digest no git. **Rollback** é reverter essa linha.
- O mesmo artefato passa por todos os ambientes. Nada é reconstruído no caminho.
- É exatamente o modelo que o GitOps (tópico 11) automatiza: o ArgoCD lê o digest no git e aplica sozinho.

### 8.2 Monorepo ou repositórios separados

| | Monorepo com pastas e workflows separados | Repositório próprio para os servidores |
|---|---|---|
| Separação | Pasta + filtro `paths` no workflow | Total: permissões, histórico, releases |
| Manutenção | Um repo, um pre-commit, um mise | Dois de cada |
| Bump de versão | PR no mesmo repo | PR entre repos, com token de permissão cruzada |
| Típico em | Time pequeno, lab | Time de aplicação × time de plataforma |

**Decisão do lab: monorepo.** A separação que importa (artefato × referência por digest) existe igual, com metade do custo. Extrair `apps/mcp-servers/` para outro repo depois é mecânico.

### 8.3 Por que o CD do lab é manual

O runner do GitHub Actions não alcança o notebook: ele está atrás de NAT e desligado quando o lab não está em uso. Um runner instalado no notebook (*self-hosted*) teria acesso à máquina e possivelmente à chave age.

| | Lab | Empresa |
|---|---|---|
| CI | GitHub Actions | Igual |
| Quem aplica | Você, com `mise run mcp:deploy` após o merge | Pipeline com aprovação, ou GitOps (modelo *pull*: o cluster puxa do git) |
| Quem atualiza o digest | Você, ou um job que abre o PR | Bot (Renovate) ou o próprio pipeline |

### 8.4 Imagem própria × imagem de terceiro

| | Própria (`lab-hello`) | Terceiro (`netbox-mcp-server`) |
|---|---|---|
| Quem constrói | Seu CI | O fornecedor |
| O que você controla | Código, dependências, imagem base | Só a escolha da versão e a configuração |
| Testes | Unitário, contrato, fumaça | Fumaça e varredura (Trivy) da imagem do fornecedor |
| Atualização | Seu PR de código | Seu PR trocando o digest, após ler o changelog |
| Vulnerabilidade encontrada | Você corrige | Você espera a correção, aceita o risco com justificativa ou troca de fornecedor |

---

## 9. Estado desejado × estado real

| Item | Estado desejado | Estado real | Quem compara e corrige |
|---|---|---|---|
| Interface do servidor | `contrato/tools.json` | `tools/list` do servidor | Teste de contrato no CI (bloqueia) |
| Versão implantada | Digest no `group_vars` | Imagem do container na `mcp01` | Ansible (`changed` quando difere), sob comando |
| VM do servidor | `mcp01` no código OpenTofu | Domínio no libvirt + registro no NetBox | `tofu plan` / `apply` |
| Permissão do agente | Token do NetBox sem escrita | O que o agente consegue fazer | NetBox, a cada chamada da API |
| Futuro (tópico 11) | Digest no git | Pod no cluster | ArgoCD, sozinho, em loop |

---

## 10. Lab × empresa

| Tema | Lab | Empresa |
|---|---|---|
| Autenticação | Token estático | JWT/OAuth com provedor de identidade |
| TLS | Sem TLS até a fase 5; depois CA interna do Caddy | Certificado de CA corporativa ou pública |
| Exposição | IP da rede `lab-dev` | Gateway MCP com autenticação centralizada, logs e política por tool |
| Segredo no cliente | Variável de ambiente | `headersHelper` ou OAuth |
| Deploy | Ansible sob comando | GitOps ou pipeline com aprovação |
| Observabilidade | Logs do container | Métricas e traces por chamada de tool (tópico 9) |
| Ações com efeito | Só leitura | Escrita com aprovação humana, branches no NetBox, trilha de auditoria |

---

## 11. Glossário

| Termo | Definição |
|---|---|
| **Digest** | Hash `sha256` do manifesto de uma imagem; identifica o conteúdo de forma imutável |
| **DNS rebinding** | Ataque em que um domínio controlado pelo atacante passa a resolver para 127.0.0.1, fazendo o navegador da vítima falar com serviços locais |
| **GHCR** | GitHub Container Registry (`ghcr.io`), o registry de imagens do GitHub |
| **JSON-RPC** | Formato de chamada remota em JSON com `method`, `params`, `id` e `result`/`error` |
| **MRTR** | *Multi Round-Trip Requests*: na revisão 2026-07-28, o servidor pede dados ao cliente devolvendo um resultado intermediário em vez de abrir uma requisição própria |
| **SSE** | *Server-Sent Events*: resposta HTTP de tipo `text/event-stream` que entrega eventos em sequência na mesma conexão |
| **Stateless** | Servidor que não guarda estado entre requisições; qualquer réplica atende qualquer requisição |
| **Teste de contrato** | Teste que compara a interface publicada com uma versão esperada guardada no repositório |
| **Tool** | Função exposta pelo servidor MCP, descrita por nome, descrição e JSON Schema de entrada |

---

## 12. Fontes

Consultadas em 01 e 02/11/2026.

- MCP — Streamable HTTP, revisão 2026-07-28 (oficial): https://modelcontextprotocol.io/specification/draft/basic/transports/streamable-http.md
- MCP — transportes da revisão 2025-06-18 (oficial, para comparação): https://modelcontextprotocol.io/specification/2025-06-18/basic/transports.md
- MCP Inspector — visão geral e CLI (oficial): https://modelcontextprotocol.io/docs/draft/tools/inspector · https://modelcontextprotocol.io/docs/2026-07-28/tools/inspector/cli.md
- FastMCP — releases (4.1.4 de 26/10/2026): https://github.com/PrefectHQ/fastmcp/releases
- FastMCP — executar servidor (transportes, `/mcp`, `custom_route`): https://gofastmcp.com/v3/deployment/running-server
- FastMCP — deploy HTTP (Host/Origin, autenticação, sem estado, proxy reverso): https://gofastmcp.com/deployment/http.md
- FastMCP — verificadores de token (`StaticTokenVerifier`): https://gofastmcp.com/servers/auth/verifiers
- FastMCP — testes com cliente em memória: https://gofastmcp.com/deployment/testing
- MCP Python SDK v2.0.0 (28/07/2026): https://github.com/modelcontextprotocol/python-sdk/releases/tag/v2.0.0
- Claude Code — MCP (página oficial; consultada via espelho comunitário): https://code.claude.com/docs/en/mcp · espelho: https://glama.ai/mcp/servers/@marc-shade/universal-ai-chat/blob/3d65574a888705c4f462b8331a186f0721e0e115/docs/claude-code-mcp-docs.md
- ToolHive — documentação (Stacklok): https://docs.stacklok.com/toolhive/guides-cli/run-mcp-servers
- Docker — `docker mcp gateway run`: https://docs.docker.com/reference/cli/docker/mcp/gateway/run.md
- GitHub — publicar imagens no GHCR com Actions: https://docs.github.com/actions/use-cases-and-examples/publishing-packages/publishing-docker-images
- NetBox 4.5 — tokens v2 e fim dos v1 previsto para a 4.7 (release notes oficiais): https://netboxlabs.com/docs/netbox/release-notes/version-4.5

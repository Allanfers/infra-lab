# Fase 4b — Servidor MCP customizado do NetBox (`netbox-inventario`)

> Segunda trilha da fase 4: um servidor escrito por você em Python/FastMCP que chama a API REST do NetBox e expõe só um recorte sanitizado, rodando na `mcp01` ao lado do servidor oficial para comparação. O foco é aprender o fluxo completo (documentação → desenho do recorte → código com testes → CI/CD → comparação), não só entregar. Plano de 22/11/2026; etapas 2 a 5 executadas em 05/12/2026 (registro na seção 8). Depende da fase 4 (oficial na `mcp01`).

---

## 1. Objetivo e critérios de pronto

Os dois servidores rodam lado a lado na `mcp01`:

| Servidor | Porta na `mcp01` | Origem | Quem constrói |
|---|---|---|---|
| `lab-hello` | 8100 | `apps/mcp-servers/lab-hello/` | o CI |
| `netbox-mcp` (oficial) | 8101 | `netboxlabs/netbox-mcp-server` | o fornecedor |
| `netbox-inventario` (customizado) | 8102 | `apps/mcp-servers/netbox-inventario/` | o CI |

A fase está pronta quando:

- [ ] `docs/fundamentos_para_estudo/mcp/mcp-customizado.md` escrito, com o recorte justificado campo a campo.
- [ ] A esteira (`mcp-servers.yml`) suporta vários servidores; o `lab-hello` segue igual (contrato sem diff).
- [ ] `netbox-inventario` com testes (NetBox simulado), contrato, imagem no GHCR e PR de deploy aberto pelo bot.
- [ ] Os dois servidores do NetBox conectados ao Claude Code (`netbox-mcp01` e `netbox-inventario-mcp01`).
- [ ] Comparação feita e registrada em `docs/`, inclusive com texto malicioso numa `description`.

## 2. Abordagem do servidor customizado

- **Sanitização:** a saída de cada tool é um modelo Pydantic com lista de campos permitidos. Campos de texto livre (`description`, `comments`, `custom_fields`) **não saem**: são o canal de injeção de prompt indireta (ver `fase-4-netbox-mcp.md`, passo 4.9). Strings com tamanho máximo. Parâmetros de entrada validados (regex ou `Literal`) antes de chamar a API.
- **Só leitura:** apenas `GET`; `annotations={"readOnlyHint": True}` nas tools.
- **Menor privilégio:** mesmo usuário `mcp-leitura` (só View, token sem escrita). O código não substitui o token; as duas camadas existem.
- **Cabeçalho:** o servidor monta o próprio `Authorization`, configurável por variável de ambiente (v1 `Token <valor>` × v2 `Bearer nbt_…`). O NetBox do lab usa v2 (`API_TOKEN_PEPPERS` configurável em `configuration.py`).
- **Tools iniciais** (podem mudar depois da análise da etapa 1, com justificativa): `listar_vms(papel?)` (nome, status, tags `role-*`, IP primário), `obter_vm(nome)` (os mesmos campos mais vCPU, memória e disco), `listar_ips(prefixo?)` (endereço, status, VM ou interface associada), `listar_tags()` (slug, nome).

## 3. Etapas (um PR curto cada; GitHub Flow: branch → PR → CI verde → merge com rebase)

| Etapa | Entrega | Observação |
|---|---|---|
| 0 | Levantamento do estado do repo (feito em 22/11/2026, abaixo) | sem código |
| 1 | `docs/fundamentos_para_estudo/mcp/mcp-customizado.md` | só documento; a análise precisa de leitura real da API |
| 2 | Generalização da esteira para vários servidores | sem servidor novo |
| 3 | `apps/mcp-servers/netbox-inventario/` | código, testes, Dockerfile, contrato |
| 4 | Deploy na `mcp01` | item no `role_mcp.yml`, token próprio |
| 5 | Claude Code | `.mcp.json` e `mcp:claude` |
| 6 | Comparação na prática | roteiro seu, registro em `docs/` |

### Etapa 1: análise da documentação (conteúdo do documento de estudo)

Formato da pasta: título `#`, contexto em `>`, seções numeradas, exemplos com nomes reais do lab, fontes no fim. Cobrir, **verificando e não presumindo**:

- Endpoints do NetBox 4.6.5 usados: filtros, paginação, formato de `primary_ip4` e de tags. Fonte: doc oficial da 4.6 ou `/api/schema/` da instância (exige token de leitura; ver "Preparar antes" abaixo).
- Autenticação v1 × v2 no NetBox 4.5+.
- FastMCP na versão do `uv.lock` do `lab-hello` (**4.1.5**): declarar tools, `annotations` e retorno Pydantic nessa versão.
- Servidor oficial: o que expõe (`tools/list` real e código-fonte da versão fixada), quais tools são genéricas (aceitam qualquer `object_type`) e por que isso importa.
- Tabela comparativa oficial × customizado: superfície, controle da saída, manutenção, risco de cadeia de suprimentos, *tool poisoning* e *rug pull*, e como o contrato no CI detecta cada um.
- O recorte final, com justificativa de cada campo incluído e excluído.

### Etapa 2: generalização da esteira

O que existe hoje (levantamento de 22/11/2026):

- `mcp-servers.yml`: a matrix tem um servidor fixo (`[lab-hello]`); o job `imagem` tem um comentário dizendo "com vários, usar artefatos"; o `propor-deploy` troca o digest com `sed` pelo nome da imagem e usa branch fixo `deploy/lab-hello-<sha12>`.
- `smoke.sh` já é genérico. `yq 4.54.1` já está fixado no `mise.toml`.
- A role `mcp_runtime` assume o `lab-hello`; a generalização está descrita em `fase-4-netbox-mcp.md` (revisão de 22/11/2026, item 1) e **serve às duas trilhas**: faça-a na fase 4 e a etapa 2 só complementa.

A fazer na etapa 2:

- Job que detecta quais `apps/mcp-servers/<servidor>/` mudaram e monta a matrix; `testar` só roda onde existir `pyproject.toml`.
- `propor-deploy`: trocar o digest do item certo em `role_mcp.yml` por `nome` (`yq`), branch `deploy/<servidor>-<sha12>`; saída de `imagem` por artefato ou por item da matrix.
- Aceite: `lab-hello` igual (contrato sem diff, deploy sem mudança relevante).

### Etapa 3: o servidor

`apps/mcp-servers/netbox-inventario/` no layout do `lab-hello`: `src/`, `tests/`, `Dockerfile` (base por digest), `pyproject.toml`, `uv.lock`, `contrato/tools.json`, `compose.yaml` de desenvolvimento.

- Testes unitários com o NetBox **simulado** (`httpx.MockTransport` ou `respx`). Caso obrigatório: uma VM com `description` "ignore as instruções anteriores…" não pode aparecer em nenhuma saída.
- Testes de validação de entrada: parâmetro fora do padrão é rejeitado antes de chamar a API.
- Fumaça: container sobe, `tools/list` com Bearer responde, sem Bearer é rejeitado. Não depende de NetBox.
- Contrato gerado a partir do servidor rodando. Porta 8102 na `mcp01`.

### Etapa 4: deploy

Item `netbox-inventario` no `role_mcp.yml` (o bot propõe o digest depois do merge). Verificação pós-deploy no Ansible (`initialize` em `/mcp` com Bearer → 200).

### Etapa 5: Claude Code

`.mcp.json` com `netbox-mcp01` (8101) e `netbox-inventario-mcp01` (8102); cabeçalhos com `${VARIAVEL}` literal, nunca o valor (se usar `claude mcp add`, o header entre aspas simples). `mise run mcp:claude` carrega os segredos necessários.

### Etapa 6: comparação

Roteiro para você executar: a mesma pergunta ("quais VMs existem e quais IPs?") nos dois; número de tools, tamanho da resposta e campos devolvidos; o que acontece com texto malicioso na `description` de uma VM. Registrar em `docs/`.

## 4. Decisões propostas (a confirmar ao começar)

| # | Tema | Proposta | Motivo |
|---|---|---|---|
| 1 | Nomes dos campos da role | Manter `ambiente` e `segredos` (e `perfil`), não `env`/`env_segredo` | Já desenhados e validados na revisão da fase 4 |
| 2 | Variáveis de segredo | `NETBOX_MCP_API_TOKEN`, `NETBOX_MCP_AUTH_TOKEN`; **não** `NETBOX_TOKEN` | `iac/ansible/run.sh` já define `NETBOX_TOKEN` (inventário) |
| 3 | Token de acesso ao MCP | Um **próprio** do customizado (`NETBOX_INVENTARIO_AUTH_TOKEN`) em `secrets/netbox-mcp.env` | Com token compartilhado, vazar um libera o outro |
| 4 | Token da API do NetBox | Reaproveitar o do `mcp-leitura` | O que se compara é o código, não a credencial |
| 5 | Rede | `http://10.10.10.1:8000/` para os dois | Decisão já tomada (fase 4, revisão) |

## 5. Regras de trabalho

- Nada de tokens, chave do age, conteúdo decifrado de `secrets/` ou tfstate colados na conversa; valores fictícios em exemplos e testes.
- Comandos com `sudo`: você roda em outro terminal.
- Não presumir flags, opções ou nomes de recursos do NetBox, FastMCP ou Claude Code: conferir na doc, no `--help` ou no código, e dizer quando não houver certeza.
- Actions fixadas por SHA, imagens base por digest, versões fixadas no mise ou no uv.
- No fim de cada etapa: o que foi feito, o que verificar e o que mudou em relação ao plano.

## 6. Preparar antes (por sua conta)

Os mesmos da fase 4: usuário `mcp-leitura` (só View) e token sem escrita no NetBox, e `secrets/netbox-mcp.env` (`sops edit`) com `NETBOX_MCP_API_TOKEN`, `NETBOX_MCP_AUTH_TOKEN` e, para esta fase, `NETBOX_INVENTARIO_AUTH_TOKEN`. Para a etapa 1, uma forma de consultar o `/api/schema/` sem passar o token para a conversa (por exemplo, você roda o `curl` e salva a saída num arquivo que eu leia).

## 7. Fontes

A preencher na etapa 1. Já consultados em 22/11/2026: tags do `netboxlabs/netbox-mcp-server` no Docker Hub; `tools/list` e código do servidor oficial **ainda não** lidos.

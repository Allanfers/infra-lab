# Plano de implantação: MCP remoto no lab

> Visão geral das cinco fases para rodar servidores MCP remotos no lab, testá-los e entregá-los por CI/CD com código e infraestrutura separados. Conceitos em `docs/fundamentos_para_estudo/mcp/mcp-remoto.md`. Estado em 02/11/2026.

---

## 1. Objetivo

Ao final do plano, o lab terá:

- Um servidor MCP próprio (`lab-hello`) com testes, contrato e imagem publicada no GHCR por CI.
- Esse servidor rodando na VM `mcp01`, implantado pelo Ansible a partir de um digest versionado no git, com token.
- Um servidor de terceiro (`netbox-mcp-server`) consultando o NetBox com credencial somente leitura.
- Um experimento com TLS e um gateway (ToolHive), para comparar com o acesso direto.

---

## 2. Fases

| Fase | Documento | Entrega | Tópicos | Depende de |
|---|---|---|---|---|
| 1 | `fase-1-servidor-local.md` | `lab-hello` em container no notebook; Claude Code usando as tools | 12, 2 | — |
| 2 | `fase-2-testes-e-ci.md` | pytest, contrato, fumaça, Trivy e publicação no GHCR | 8, 12 | 1 |
| 3 | `fase-3-vm-e-deploy.md` | VM `mcp01`, role Ansible, deploy por digest, token | 3, 4, 5, 7 | 2 |
| 4 | `fase-4-netbox-mcp.md` | Servidor de terceiro somente leitura sobre o NetBox, **na `mcp01`** (revisão de 22/11/2026) | 5, 7, 12 | 3 |
| 4b | `fase-4b-netbox-customizado.md` | Servidor próprio sanitizado (`netbox-inventario`) ao lado do oficial, para comparação | 5, 7, 8, 12 | 4 |
| 5 | `fase-5-tls-e-gateway.md` | TLS com Caddy na `mcp01`; ToolHive no notebook | plataforma | 3 |

```
fase 1 ──▶ fase 2 ──▶ fase 3 ──▶ fase 4 ──▶ fase 4b
                          │
                          └──────▶ fase 5
```

---

## 3. Como usar os documentos de fase

Cada documento de fase tem a mesma estrutura:

| Seção | Para quê |
|---|---|
| Objetivo e critérios de pronto | Saber quando a fase acabou |
| **Caminho A — passo a passo explicado** | Executar você mesmo, entendendo cada comando e a saída esperada |
| **Caminho B — empacotado** | Subir rápido: um pedido pronto para o Claude Code e as tasks do mise que ele cria |
| Verificação | Os mesmos testes, valem para A e B |
| Problemas comuns e como reverter | Diagnóstico e rollback |
| Fontes | De onde vêm as afirmações |

**Recomendação:** faça a fase 1 pelo caminho A. As fases seguintes reaproveitam os conceitos da fase 1, então nelas o caminho B economiza tempo sem perder entendimento, desde que você leia o caminho A antes.

Convenção de incerteza: trechos marcados com **⚠ Verificar** são pontos que não foram confirmados na documentação para a versão exata do lab. Cada um diz como verificar.

O que já foi executado de verdade no levantamento (02/11/2026, fora do lab): o servidor `lab-hello` com FastMCP 4.1.4 e 4.1.5, os testes unitários da fase 2, o lint com ruff 0.17.3, o script de fumaça com Inspector 2.13.0 e Node 22.23.4, os experimentos de protocolo, de proteção de Host/Origin e de token. Esses resultados aparecem nos documentos como "Observado". Não foram executados: Docker (build e Compose), OpenTofu, Ansible, NetBox, Caddy e ToolHive.

Execução no lab: a fase 1 foi executada em 09–15/11/2026, incluindo Docker build e Compose, a fase 2 em 17/11/2026, incluindo o CI no GitHub e a publicação no GHCR, e a fase 3 em 20/11/2026, com a VM `mcp01`, o deploy por Ansible e o PR de deploy aberto pelo CI (registro na seção 9 de cada documento de fase; decisões em `docs/adr/0001-mcp-remoto.md`).

---

## 4. Convenções do plano

### 4.1 Nomes

| Item | Valor |
|---|---|
| Servidor próprio | `lab-hello` |
| Imagem própria | `ghcr.io/allanfers/mcp-lab-hello` (nome no GHCR sempre em minúsculas) |
| VM | `mcp01`, `10.10.10.13`, MAC `52:54:00:0a:0a:0d`, tag `role-mcp` |
| Servidor de terceiro | `netbox-mcp` (imagem `netboxlabs/netbox-mcp-server`) |
| Usuário do NetBox para o agente | `mcp-full` (escopo amplo, decisão de 29/11/2026; ADR 0001) |
| Segredos | `secrets/mcp.env` (token do `lab-hello` e credencial de pull do GHCR) · `secrets/netbox-mcp.env` (token do `mcp-full` e token de acesso ao `netbox-mcp`) |

### 4.2 Portas

| Porta | Onde | Serviço | Fase |
|---|---|---|---|
| `127.0.0.1:8100` | notebook | `lab-hello` local | 1 |
| `10.10.10.13:8100` | `mcp01` | `lab-hello` implantado | 3 |
| `10.10.10.13:8101` | `mcp01` | `netbox-mcp` | 4 |
| `10.10.10.13:8102` | `mcp01` | `netbox-inventario` (customizado) | 4b |
| `10.10.10.1:8000` | notebook (virbr1) | NetBox para a `mcp01` | 4 |
| `127.0.0.1:8110` | notebook | proxy do ToolHive | 5 |
| `10.10.10.13:443` | `mcp01` | Caddy (TLS) | 5 |

A porta 8000 do notebook já é do NetBox. Dentro dos containers os servidores MCP escutam na 8000; isso não conflita porque cada container tem sua própria rede.

### 4.3 Estrutura final no repositório

```
infra-lab/
├── apps/mcp-servers/                     ← CÓDIGO (fases 1 e 2)
│   ├── README.md
│   ├── scripts/smoke.sh                  # fumaça + contrato (Inspector CLI)
│   ├── netbox-inventario/                # servidor customizado do NetBox (fase 4b)
│   └── lab-hello/
│       ├── pyproject.toml, uv.lock
│       ├── src/server.py
│       ├── tests/test_tools.py
│       ├── contrato/tools.json
│       ├── Dockerfile
│       └── compose.yaml                  # só desenvolvimento local
├── platform/mcp/netbox-mcp/contrato/tools.json   ← contrato do servidor de terceiro (fase 4)
├── iac/
│   ├── tofu/envs/dev/                    # + mcp01 (fase 3)
│   └── ansible/
│       ├── requirements.yml              # + community.docker (fase 3)
│       ├── run-mcp.sh                    # wrapper com secrets/mcp.env (fase 3)
│       ├── roles/mcp_runtime/            # Docker + servidores na mcp01 (fase 3)
│       ├── roles/mcp_tls/                # Caddy (fase 5)
│       └── inventories/group_vars/<grupo-mcp>.yml   # ← digests: estado desejado
├── scripts/varrer-imagens-mcp.sh         # Trivy em todas as imagens do role_mcp.yml (fase 4)
├── secrets/{mcp.env,netbox-mcp.env}      # cifrados
├── .github/workflows/
│   ├── mcp-servers.yml                   # CI do código (fase 2; PR de deploy na fase 3)
│   └── mcp-imagens.yml                   # varredura agendada das imagens implantadas (fase 4)
├── docs/adr/                             # ADRs das fases 3 e 5
├── .mcp.json                             # servidores para o Claude Code
└── mise.toml                             # + node, tasks mcp:* e claude
```

---

## 5. Decisões do plano

| # | Decisão | Escolha | Motivo | Alternativa descartada |
|---|---|---|---|---|
| M1 | Biblioteca do servidor | FastMCP 4.1.x (4.1.5 testada em 02/11/2026) | Cliente em memória para testes; proteção Host/Origin; verificadores de token | SDK oficial `mcp` 2.x: menos utilitários |
| M2 | Onde roda o servidor implantado | VM nova `mcp01` | Exercita o ciclo OpenTofu → NetBox → Ansible e mantém `app01` limpa | `app01`: economiza 1 GiB, mistura funções |
| M3 | Registry | GHCR privado | Padrão de mercado; exige credencial de pull (exercita segredos) | Registry local: a VM não alcança `127.0.0.1` do notebook |
| M4 | Organização do repositório | Monorepo, pastas e workflows separados | Mesma separação lógica com menos manutenção | Repo separado: dobra CI e segredos |
| M5 | Autenticação | Nenhuma em `127.0.0.1`; token estático na `mcp01` | Suficiente para lab | OAuth: estudo à parte |
| M6 | CD | Manual (`mise run mcp:deploy`) | Runner do GitHub não alcança o notebook | Runner no notebook: risco para a chave age |
| M7 | Servidor de NetBox | `netbox-mcp-server` oficial da NetBox Labs | Mantido pelo fabricante; somente leitura por desenho | Projeto comunitário `netbox-mcp`: mais tools, inclusive de escrita |

Registre M2, M3 e M6 como ADR em `docs/adr/` ao fim da fase 3.

---

## 6. Orçamento de RAM

A RAM é a restrição do lab. Valores de container **não foram medidos**; meça em cada fase com `docker stats --no-stream` (notebook) e `free -h` (VM) e anote neste documento.

| Item | Estimativa | Medido |
|---|---|---|
| `lab-hello` (container Python) | limite configurado em 256 MiB | ~79 MiB ocioso (10/11/2026, `docker stats`); ~85 MiB na `mcp01` (20/11/2026), com a VM em ~480 MiB livres de 961 MiB |
| VM `mcp01` | 1 GiB alocado | — |
| `netbox-mcp` | limite configurado em 256 MiB | ~81 MiB na `mcp01` (29/11/2026, 1.3.0); ~94 MiB no teste local da 1.5.0 (05/12/2026) |
| `netbox-inventario` | limite configurado em 256 MiB | ~96 MiB no teste local (05/12/2026) |
| ToolHive (`thv` + proxy) | desconhecido | — |
| Caddy na `mcp01` | desconhecido | — |

Regra para as sessões de estudo: subir só o que a fase usa. Fases 1, 2 e 4 não precisam das VMs ligadas.

---

## 7. Checklist de segurança (vale para todas as fases)

- [ ] Nenhuma porta publicada em `0.0.0.0` no notebook.
- [ ] Imagens referenciadas por digest; actions por SHA; versões no `mise.toml`, `pyproject.toml` e `uv.lock`.
- [ ] Tokens só em `secrets/*.env` cifrados; nunca em `.mcp.json`, `compose.yaml` ou log.
- [ ] Tarefas do Ansible que manipulam segredo com `no_log: true`.
- [ ] Token do NetBox usado pelo agente com escrita desabilitada.
- [ ] Ao editar o `.mcp.json`, fazer à mão: `claude mcp add` pode reescrever placeholders `${VAR}` com o valor real (relato comunitário, issue #18692 do Claude Code). O gitleaks é a segunda barreira.

---

## 8. Atualizações de contexto ao fim de cada fase

No mesmo PR que fecha a fase, atualizar:

- `claude_web_project_brain/estado-atual.md` (o que foi concluído)
- `claude_web_project_brain/contexto-do-lab.md` (portas, VM, versões novas)
- `claude_web_project_brain/indice-de-documentos.md` (documentos novos)
- `PROXIMOS-PASSOS.md`

---

## 9. Fontes

As fontes de cada passo estão no documento da fase. Fontes gerais: ver seção 12 de `docs/fundamentos_para_estudo/mcp/mcp-remoto.md`.

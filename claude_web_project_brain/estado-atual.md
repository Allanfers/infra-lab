# Estado atual

> Onde estou no lab. Atualizado ao fim de cada sessão de trabalho no Claude Code.
> Última atualização: 05/12/2026. Fonte completa: `PROXIMOS-PASSOS.md` no repositório.

## Concluído

- Setup inicial (fases 0 a 3): VMs, NetBox, MySQL, OpenTofu registrando no NetBox, Ansible com inventário dinâmico, pre-commit e CI.
- Estudo de segredos e chaves (sops + age) e de mise e wrappers.
- Clientes SQL (DBeaver e SQLTools) conectados aos dois bancos; manual de acesso.
- Análise do modelo de dados do NetBox (198 tabelas).
- Mapa de aprendizado e este projeto web (contexto sincronizado).
- Tasks `lab:up` / `lab:down` / `lab:status` para subir e parar o lab inteiro.

## Em andamento

**Rede Arista** (plano `docs/07-plano-implementacao-rede-arista.md`, fases em `docs/07-rede-arista/`, conceitos em `docs/fundamentos_para_estudo/equipamentos-de-rede.md`)
- Plano e documentos de fase escritos; próximo: **Fase 0**.
- Decisão aberta: **DR6** (conexões: onde os cabos são declarados e quem cria as bridges), bloqueia a Fase 3.

**MCP remoto** (plano `docs/03.5-plano-implantacao-mcp-remoto/`, conceitos em `docs/fundamentos_para_estudo/mcp/mcp-remoto.md`; tópico 12)
- Fase 1: servidor `lab-hello` em container no notebook — **concluída** em 15/11/2026: FastMCP 4.1.5, tools `eco` e `hora_do_servidor`, container endurecido em `127.0.0.1:8100` (~79 MiB), proteção Host/Origin, smoke e contrato com o Inspector CLI 2.13.0, tasks `mcp:hello:*`, Claude Code conectado e chamando a `eco`. O Claude Code 2.1.325 usa a revisão 2026-07-28, sem sessão.
- Fase 2: testes, contrato, Trivy e publicação no GHCR — **concluída** em 17/11/2026 (PR #25): testes unitários em memória, workflow `mcp-servers` (testes → build → Trivy → fumaça/contrato → publicação na `main` da mesma imagem testada), imagem em dois estágios com 0 achados HIGH/CRITICAL (265 MB), Python 3.14.10, `act` configurado, tasks `mcp:hello:test` e `mcp:hello:ci`.
- Fase 3: VM `mcp01` e deploy por digest — **concluída** em 20/11/2026 (PRs #27 e #28): `mcp01` (`10.10.10.13`, grupo `role_mcp`), role `mcp_runtime` (Docker + `lab-hello` por digest, token em `secrets/mcp.env`), tasks `mcp:deploy`, `mcp:deploy:check`, `mcp:mcp01:smoke`, `mcp:claude`; idempotência, testes com/sem token, drift e Claude Code conferidos. **Entrega contínua**: após publicar na `main`, o CI abre o PR que troca o digest; o merge e o `mise run mcp:deploy` são humanos (ADR 0001). Corrigido junto: reboot do notebook não recria mais as VMs (ISO do cloud-init em `/tmp`).
- Fase 4 concluída em 29/11/2026: `netbox-mcp-server` 1.3.0 roda na `mcp01` (`10.10.10.13:8101`), entregue pela role `mcp_runtime` (agora com perfis `fastmcp`/`generico`) e `mise run mcp:deploy`. O NetBox publica também em `10.10.10.1:8000`, sem filtro por IP. Usuário do NetBox: **`mcp-full`** (escopo amplo, decisão do usuário; o servidor só tem 4 tools de leitura). Varredura semanal de todas as imagens implantadas (`mcp-imagens.yml`). Registro em `fase-4-netbox-mcp.md`; decisões no ADR 0001 (itens 4–7). Pendente: perguntas no Claude Code interativo.
- Em 05/12/2026: PR de versão do `netbox-mcp` para a **1.5.0** (a 1.3.0 em produção e a 1.4.0 têm 7 HIGH na base Alpine; exceção de segurança à espera de 7 dias, ADR 0001 item 8). A versão traz a tool `netbox_get_available_prefixes` (leitura), que o smoke acusou contra o contrato; contrato regravado.
- Fase 4b em 05/12/2026: servidor customizado `netbox-inventario` 0.1.0 (FastMCP 4.1.5, 4 tools de leitura, saída sanitizada por modelos Pydantic, só `urllib`) na `mcp01:8102`, ao lado do oficial (8101, agora 1.5.0). A esteira `mcp-servers` passou a detectar os servidores alterados e abrir um PR de deploy por servidor. Faltam o documento de estudo (`mcp-customizado.md`) e a comparação dos dois no Claude Code.
- Fase 5: TLS com Caddy e gateway ToolHive (exploratória) — não iniciada.
- Primeiro ciclo da esteira feito em 20/11/2026: o CI publicou a imagem e abriu o PR de deploy #29; o usuário fez o merge e o `mise run mcp:deploy` (git = VM, smoke OK).
- Segundo ciclo, com mudança de código, em 25/11/2026: `lab-hello` 0.2.0 (`"versao"` no `/health`, PR #34) → bot #35 → deploy; a `mcp01` roda `sha256:e5314d53…`. O Dockerfile passou a fixar a `libzstd1` corrigida (CVE-2026-124851). Registro e lições (o `--check` não encadeia simulações) em `ci-cd/ci-cd-no-lab.md`.
- Próximo: comparar `netbox-mcp01` e `netbox-inventario-mcp01` no Claude Code interativo (fase 4b, etapa 6). O treino de rollback ficou opcional.
- Passos operacionais pendentes (manuais, em `PROXIMOS-PASSOS.md`): adicionar `docs/fundamentos_para_estudo/` a este projeto e atualizar as instruções; conferir o pacote no GHCR; observar a esteira com mudanças reais (quebra de contrato, FastMCP 4.1.6, Inspector 2.14.0); tcpdump e TUI opcionais.

**Banco de dados** (plano `docs/06-plano-implementacao-banco-de-dados.md`)
- Fase 0: 0.1 feito. Próximos: **0.2** estudar o modelo do NetBox no DBeaver; **0.3** listar as perguntas que o inventário precisa responder.
- Depois: Fase 1 (modelagem do schema), Fase 2 (migrations), Fase 3 (sincronização, inventário dinâmico próprio, ADR NetBox × próprio).

Decisões em aberto do plano:

| # | Decisão | Opções |
|---|---|---|
| D1 | Como guardar IP no MySQL | `VARCHAR` · `INT UNSIGNED` (só IPv4) · `VARBINARY(16)` com `INET6_ATON()` |
| D2 | Ambiente (dev/prod) | coluna · tabela própria |
| D3 | Funções do host | coluna · tabela de funções + ligação |
| D4 | Evolução do schema | arquivos numerados + tabela de controle · dbmate / Flyway / Alembic |
| D5 | Fonte da sincronização | `tofu output -json` · API do NetBox |
| D6 | VM destruída | apagar · marcar como inativa |
| D7 | Onde fica o script | `inventory/custom-db/` · `iac/ansible/inventories/` |
| D8 | Driver MySQL em Python | PyMySQL · mysql-connector-python |

## Estudos pendentes

- Práticas de modelagem de banco para infraestrutura (CMDB, fonte de verdade, como o NetBox modela).
- Confrontar mise e wrappers com pipelines (CI e talvez CD).
- Exercitar git (deixado para depois).
- Levar os tópicos Docker e VMs/cloud-init do `05-duvidas.md` para documentos de estudo.

## Fases seguintes

Observabilidade → IA → Kubernetes. Nenhuma tem plano escrito ainda.

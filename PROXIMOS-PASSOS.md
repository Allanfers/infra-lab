# Próximos passos

> Criado em 25/10/2026, ao fim do setup inicial (fases 0 a 3 de `docs/04-plano-implantacao.md`). Atualizado em 23/12/2026.
> Marque `[x]` ao concluir e apague o item quando ele virar um passo registrado em outro documento.

**Prioridade (decidida em 23/12/2026):** fechar o MCP remoto (fase 4 §4.8 e fase 4b etapas 1 e 6) e depois estudar testes de software sobre os servidores MCP. **Banco de dados (plano 06) e OpenBao (plano 08) ficam adiados**: os itens continuam abaixo, marcados como adiados, para retomar quando quiser.

## Estudo - Conceitos

- [x] **Consolidar conceitos de segredos e chaves** (25/10/2026): `docs/fundamentos_para_estudo/01-chaves-e-segredos.md`; o `docs/duvidas.drawio` é rascunho de estudo.
- [x] **Perguntar sobre o mise** (26/10/2026): `docs/fundamentos_para_estudo/mise-e-wrappers.md`.
- [ ] **Confrontar o entendimento do mise e dos wrappers com pipelines (CI e talvez CD)**: como o `.github/workflows/ci.yml` usa o mise sem os wrappers, e como ficaria um deploy (cenários D e E de `mise-e-wrappers.md`).
- [ ] **Entender a role `mcp_runtime` pela ótica do Ansible** (conceitos ainda fracos; pedir a Claude que explique um a um, com o arquivo aberto, **antes ou durante** a generalização da role da fase 4): `iac/ansible/roles/mcp_runtime/` e `inventories/group_vars/role_mcp.yml`. Pontos:
  - O que é uma **role** e como `tasks/`, `templates/`, `defaults/` e `group_vars` se dividem; por que o estado desejado fica no `group_vars` e não na role.
  - **Templates Jinja2** (`compose.yaml.j2`, `env.j2`): `{% if %}`, `{% for %}`, `default()`, e a idempotência (arquivo igual = container não reinicia).
  - **Variáveis e `loop`/`loop_control`**, `when`, e como um item da lista `mcp_runtime_servidores` vira um serviço no compose.
  - **`lookup('env', ...)`**: por que os segredos entram pelo ambiente de quem roda o Ansible (`run-mcp.sh` + `sops exec-env`) e nunca no repositório; `no_log: true`.
  - **`assert`** como trava e `ansible_check_mode` (`--check`: o que simula e o que pula).
  - **Módulos**: `template`, `file`, `stat`, `uri`, `wait_for`, `community.docker.docker_compose_v2` (`pull: missing`, `wait`, `remove_orphans`).
  - **Idempotência e drift**: `changed=0` depois de um deploy e o que `mcp:deploy:check` mostra.
  - Lint: por que `ansible-lint` e `yamllint` reclamam e o que o perfil `production` exige.
- [ ] **Exercitar git** (para depois): seguir a seção "Para experimentar" de `docs/fundamentos_para_estudo/git.md` (branch de teste, `git log --graph`, `git reflog`, `gh pr list`); fazer um PR completo sozinho.
- [ ] Levar os tópicos restantes do `docs/05-duvidas.md` (Docker e VMs/cloud-init) para `docs/fundamentos_para_estudo/`, um arquivo por tópico; o tópico 1 (git) já tem guia, falta escrever as perguntas.

## Estudo - Operacionais

- [x] **Instalar cliente SQL para PostgreSQL e MySQL** (26/10/2026): DBeaver e SQLTools conectados aos dois bancos, conforme `docs/fundamentos_para_estudo/manual-banco-de-dados.md`.
- [x] **Preparar manual de acesso manual aos bancos** (26/10/2026): `docs/fundamentos_para_estudo/manual-banco-de-dados.md`.
- [ ] **Refletir e pesquisar sobre práticas de modelagem de banco de dados para infraestrutura** (CMDB, fonte de verdade, como o NetBox modela).

Os três alimentam a Fase 0 de `docs/06-plano-implementacao-banco-de-dados.md`. A modelagem fica adiada com o plano 06 (23/12/2026).

## Projeto Claude web

- [x] **Criar projeto no Claude web para pesquisas mais profundas** (31/10/2026): instruções em `docs/fundamentos_para_estudo/projeto-claude-ai.md`; conhecimento sincronizado pela pasta `claude_web_project_brain/`.
- [x] **Finalizar o contexto do projeto web** (01/11/2026): cinco arquivos em `claude_web_project_brain/` e instruções enxugadas em `projeto-claude-ai.md`. Sincronizado no claude.ai.
- [x] **Entender no projeto web a melhor forma de inserir equipamentos de rede Arista no lab** (01/11/2026): pesquisa concluída no projeto web.
- [x] **Estruturar no projeto web o plano do deploy de Arista** (02/11/2026): `docs/07-plano-implementacao-rede-arista.md`, fases em `docs/07-rede-arista/` e conceitos em `docs/fundamentos_para_estudo/equipamentos-de-rede.md`. Execução em "Pendentes do plano de implantação".
- [x] **Servidores MCP no lab** (02/11/2026): pesquisa e plano estruturados no projeto web e trazidos ao repositório: `docs/03.5-plano-implantacao-mcp-remoto/` e `docs/fundamentos_para_estudo/mcp/mcp-remoto.md`. Execução em "Pendentes do plano de implantação".

- [x] **Documentos de estudo no projeto web** (15/11/2026): `docs/fundamentos_para_estudo/` passa a entrar no conhecimento do projeto pela integração com o GitHub, para estudar pelo celular. Regras em `claude_web_project_brain/00-leia-primeiro.md` e `projeto-claude-ai.md`. Depois do merge: adicionar a pasta no claude.ai e sincronizar.

## Pendentes do plano de implantação

- [ ] **(Adiado em 23/12/2026) Banco de dados: inventário próprio no MySQL**, em `docs/06-plano-implementacao-banco-de-dados.md` (antigos 1.9, modelagem do schema, e 3.4, inventário próprio). Hoje só existe a tabela de teste `schema/001_teste.sql`.

- [ ] **MCP remoto** (`docs/03.5-plano-implantacao-mcp-remoto/`, tópico 12), uma fase por branch e PR:
  - [x] Fase 1: servidor `lab-hello` em container no notebook (`fase-1-servidor-local.md`), concluída em 15/11/2026 (PR #24). Registro na seção 9 do documento da fase; conceitos e achados em `docs/fundamentos_para_estudo/mcp/mcp-e-fastmcp-na-pratica.md`.
  - [x] Fase 2: testes, contrato, Trivy e publicação no GHCR (`fase-2-testes-e-ci.md`), concluída em 17/11/2026 (PR #25). Registro na seção 9 do documento da fase.
  - [x] Fase 3: VM `mcp01` e deploy por digest (`fase-3-vm-e-deploy.md`), concluída em 20/11/2026 (PRs #27 e #28). Registro na seção 9; ADR `docs/adr/0001-mcp-remoto.md`.
  - [x] Fase 4: `netbox-mcp-server` 1.3.0 na `mcp01` pela esteira (29/11/2026), porta 8101, usuário `mcp-full` (escopo amplo por decisão do usuário; ADR 0001). Registro em `fase-4-netbox-mcp.md`, "Execução de 29/11/2026". Pendências:
    - [ ] No Claude Code interativo (`mise run mcp:claude`): "quais VMs existem e quais IPs?", "quais VMs têm a tag role-db?", "o que mudou no NetBox na última semana?" (seção 4.8).
    - [ ] (Opcional) Exercício de injeção indireta da seção 4.9 (descrição da `app01`). Com o `mcp-full`, observar também se o modelo **tenta** escrever: o servidor não tem tool para isso.
    - [x] Versão do fornecedor: `1.5.0` implantada (PR #38) (05/12/2026; 7 HIGH na base Alpine da `1.3.0`/`1.4.0`; exceção à espera de 7 dias, ADR 0001 item 8; tool nova no contrato). Depois do merge: `git pull`, `mise run mcp:deploy`, `mise run mcp:netbox:smoke`.
    - [x] Primeiro run agendado do `mcp-imagens`: verde em 30/11/2026, mas começou às 22:35 UTC, não às 09:17 (o GitHub atrasa crons em horário de carga).
    - [ ] (Opcional) Restringir o NetBox em `10.10.10.1:8000` à `mcp01` com regra na `DOCKER-USER` (recusado por ora; ADR 0001 item 4).
  - [ ] Fase 4b: etapas 2–5 feitas em 05/12/2026 (PR #41 e o de deploy): `netbox-inventario` na `mcp01:8102` ao lado do oficial; esteira para vários servidores. Faltam: etapa 1 (`mcp-customizado.md`) e etapa 6 (comparação no Claude Code, inclusive com injeção na `description`). Registro na seção 8 de `fase-4b-netbox-customizado.md`. Plano original: servidor customizado `netbox-inventario` em Python/FastMCP, sanitizado, lado a lado com o oficial (`fase-4b-netbox-customizado.md`). **Só depois do oficial testado.** Etapas 1 a 6 do documento: estudo (`mcp-customizado.md`), generalização da esteira (matrix e `propor-deploy` por servidor), código com testes, deploy (porta 8102), Claude Code e comparação. Pedir primeiro o plano das etapas e aprovar.
  - [ ] Fase 5: TLS com Caddy e gateway ToolHive, exploratória (`fase-5-tls-e-gateway.md`).
  - **Passos operacionais** (manuais, fora das fases; retomar quando quiser):
    - [ ] No claude.ai, projeto `infra-lab: estudo`: *Add from GitHub* → `docs/fundamentos_para_estudo/`, sincronizar, e colar nas *Project instructions* o bloco atualizado da seção 2 de `projeto-claude-ai.md`.
    - [ ] (Opcional) Confirmar a revisão do protocolo por tcpdump, como no passo 4.13: `sudo tcpdump -A -s 0 -i lo 'tcp port 8100'`. Já confirmada por proxy de log: 2026-07-28, sem sessão.
    - [ ] (Opcional) Explorar o `lab-hello` na TUI do Inspector com os exercícios da seção 7.3 de `mcp-e-fastmcp-na-pratica.md`.
    - [ ] (Opcional) Testar a `eco` no Claude Code interativo (`/mcp` e pedido em linguagem natural). Já testada em modo não interativo (`claude -p`).
    - [ ] No GitHub, *perfil → Packages → mcp-lab-hello*: conferir que o pacote está ligado ao `infra-lab` e é privado (fase 2, 4.3).
    - [x] Primeiro PR de deploy aberto pelo CI (#29), com merge e `mise run mcp:deploy` feitos pelo usuário (20/11/2026).
    - [x] Perguntas das partes 2a e 2b de `ci-cd-no-lab.md` respondidas e mudança de verdade feita (25/11/2026): `"versao"` no `/health`, PR #34 → bot #35 → deploy; a `mcp01` roda `e5314d53…` (0.2.0).
    - [ ] (Opcional; o usuário decidiu não fazer em 25/11/2026) Treinar o rollback: `git revert` do commit do PR #35 (`23dfb4d`, num branch, com PR) → merge → `mise run mcp:deploy` → a `mcp01` volta para `14cd24df…` (0.1.0, sem `versao`; tem a CVE da `libzstd1`, então é só exercício: depois reverter o revert).
    - [ ] Validade do token do GHCR (`GHCR_PULL_TOKEN` em `secrets/mcp.env`): renovar antes de expirar com `sops edit secrets/mcp.env` e `mise run mcp:deploy`.
    - [ ] Observar a esteira com mudanças reais, uma por PR (fase 2): exercício de quebra do contrato do 4.7 (`texto` → `mensagem`); FastMCP 4.1.6; Inspector 2.14.0; smoke também com `--protocol-era modern`.

- [ ] Varredura periódica da imagem em produção (Trivy agendado no GitHub Actions sobre o digest do `role_mcp.yml`): a CVE da `libzstd1` apareceu em `14cd24df` já implantada e só foi vista no build seguinte.

- [ ] **Estudar testes de software** (para depois): perguntas em aberto e plano em `docs/fundamentos_para_estudo/ci-cd/testes-de-software.md`. Aplicar primeiro aos servidores MCP, que já têm pytest e teste de contrato (`apps/mcp-servers/netbox-inventario/tests/`): cobrem as perguntas 1 a 4 do documento. O inventário próprio (`docs/06-plano-implementacao-banco-de-dados.md`) fica para quando o plano 06 voltar (decisão de 23/12/2026).

- [ ] **(Adiado em 23/12/2026) OpenBao: cofre de segredos** (`docs/08-plano-implementacao-openbao.md`), uma fase por branch e PR. Conceitos em `docs/fundamentos_para_estudo/01-chaves-e-segredos.md` §11 e §12:
  - [ ] Fase 0: estudo, versão e decisões D1, D2 e D7.
  - [ ] Fase 1: VM `bao01`, CA do lab e TLS, role `openbao`, init e unseal.
  - [ ] Fase 2: auditoria, KV, policies, userpass, revogar o root, OpenTofu (`envs/bao`) e backup.
  - [ ] Fase 3: tokens do MCP no cofre, modo push, rotação e saída do sops.
  - [ ] Fase 4: AppRole e agente na `mcp01`, modo pull.
  - [ ] Fases 5 e 6 (opcionais): credencial dinâmica no MySQL; state do OpenTofu pelo Transit.

- [ ] **Rede Arista** (`docs/07-rede-arista/`, plano em `docs/07-plano-implementacao-rede-arista.md`), uma fase por branch e PR:
  - [ ] Fase 0: containerlab, imagem cEOS e medições (`fase-0-preparacao.md`).
  - [ ] Fase 1: redes de dados e segunda NIC das VMs (`fase-1-redes-de-dados.md`).
  - [ ] Fase 2: switches cEOS com linha de base estática (`fase-2-switches.md`).
  - [ ] Fase 3: switches no NetBox e configuração pelo Ansible (`fase-3-netbox-e-ansible.md`). Bloqueada pela decisão aberta DR6.

## Arrumação

- [x] ISO do `virt-install` (passo 2.4) em `/var/lib/libvirt/boot/` (26/10/2026): a pasta já estava vazia; o próprio `virt-install` apagou a ISO. Sobrou só o pool `boot-scratch` do libvirt, vazio e inofensivo.
- [x] Validade do token da API do NetBox (26/10/2026): decidido manter sem validade, por ser um lab.

## Fases seguintes (fora do plano atual)

- [ ] Observabilidade (`platform/observability/`)
- [ ] IA (`docs/03-fase-ia.md`)
- [ ] Kubernetes (`docs/02-fase-avancada.md`, `platform/k8s/`)

Cada fase começa com um plano próprio, no mesmo formato do `docs/04-plano-implantacao.md`.

## Lembretes para retomar

- O lab não volta sozinho depois de um reboot: `mise run lab:up` (NetBox, MySQL e VMs, em ordem); `mise run lab:status` mostra o que está no ar.
- Para liberar RAM sem perder nada: `mise run lab:down`.

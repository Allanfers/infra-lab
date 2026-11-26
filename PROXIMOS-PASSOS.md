# Próximos passos

> Criado em 25/10/2026, ao fim do setup inicial (fases 0 a 3 de `docs/04-plano-implantacao.md`). Atualizado em 02/11/2026.
> Marque `[x]` ao concluir e apague o item quando ele virar um passo registrado em outro documento.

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

Os três alimentam a Fase 0 de `docs/06-plano-implementacao-banco-de-dados.md`.

## Projeto Claude web

- [x] **Criar projeto no Claude web para pesquisas mais profundas** (31/10/2026): instruções em `docs/fundamentos_para_estudo/projeto-claude-ai.md`; conhecimento sincronizado pela pasta `claude_web_project_brain/`.
- [x] **Finalizar o contexto do projeto web** (01/11/2026): cinco arquivos em `claude_web_project_brain/` e instruções enxugadas em `projeto-claude-ai.md`. Sincronizado no claude.ai.
- [x] **Entender no projeto web a melhor forma de inserir equipamentos de rede Arista no lab** (01/11/2026): pesquisa concluída no projeto web.
- [x] **Estruturar no projeto web o plano do deploy de Arista** (02/11/2026): `docs/07-plano-implementacao-rede-arista.md`, fases em `docs/07-rede-arista/` e conceitos em `docs/fundamentos_para_estudo/equipamentos-de-rede.md`. Execução em "Pendentes do plano de implantação".
- [x] **Servidores MCP no lab** (02/11/2026): pesquisa e plano estruturados no projeto web e trazidos ao repositório: `docs/03.5-plano-implantacao-mcp-remoto/` e `docs/fundamentos_para_estudo/mcp/mcp-remoto.md`. Execução em "Pendentes do plano de implantação".

- [x] **Documentos de estudo no projeto web** (15/11/2026): `docs/fundamentos_para_estudo/` passa a entrar no conhecimento do projeto pela integração com o GitHub, para estudar pelo celular. Regras em `claude_web_project_brain/00-leia-primeiro.md` e `projeto-claude-ai.md`. Depois do merge: adicionar a pasta no claude.ai e sincronizar.

## Pendentes do plano de implantação

- [ ] **Banco de dados: inventário próprio no MySQL**, em `docs/06-plano-implementacao-banco-de-dados.md` (antigos 1.9, modelagem do schema, e 3.4, inventário próprio). Hoje só existe a tabela de teste `schema/001_teste.sql`.

- [ ] **MCP remoto** (`docs/03.5-plano-implantacao-mcp-remoto/`, tópico 12), uma fase por branch e PR:
  - [x] Fase 1: servidor `lab-hello` em container no notebook (`fase-1-servidor-local.md`), concluída em 15/11/2026 (PR #24). Registro na seção 9 do documento da fase; conceitos e achados em `docs/fundamentos_para_estudo/mcp/mcp-e-fastmcp-na-pratica.md`.
  - [x] Fase 2: testes, contrato, Trivy e publicação no GHCR (`fase-2-testes-e-ci.md`), concluída em 17/11/2026 (PR #25). Registro na seção 9 do documento da fase.
  - [x] Fase 3: VM `mcp01` e deploy por digest (`fase-3-vm-e-deploy.md`), concluída em 20/11/2026 (PRs #27 e #28). Registro na seção 9; ADR `docs/adr/0001-mcp-remoto.md`.
  - [ ] Fase 4: `netbox-mcp-server` oficial, somente leitura, **na `mcp01` pela esteira** (`fase-4-netbox-mcp.md`, seção "Revisão de 22/11/2026"). **Primeira coisa da próxima sessão.** Nada implementado (um protótipo foi feito e desfeito em 22/11; o desenho validado está no documento). Ordem:
    - [ ] 1. **Você:** usuário `mcp-leitura` (só View) e token sem escrita no NetBox; `secrets/netbox-mcp.env` com `NETBOX_MCP_API_TOKEN` e `NETBOX_MCP_AUTH_TOKEN` (adicionar já `NETBOX_INVENTARIO_AUTH_TOKEN`, que a 4b usa). Sem colar valores na conversa.
    - [ ] 2. **Você (sudo/reinicia o NetBox):** publicar o NetBox também em `10.10.10.1:8000`, `ALLOWED_HOSTS` com `10.10.10.1`, firewall só para `10.10.10.13`.
    - [ ] 3. **Claude Code:** generalizar a role `mcp_runtime` (`perfil`, `ambiente`, `segredos`; o `lab-hello` tem de renderizar idêntico), item `netbox-mcp` no `role_mcp.yml` (ler o changelog antes de fixar tag e digest), `run-mcp.sh` com o segundo segredo. Um PR.
    - [ ] 4. `mise run mcp:deploy:check` e `mise run mcp:deploy`; conferir `lab-hello` com `changed=0`.
    - [ ] 5. **Testar o oficial:** `403` na escrita com o token do `mcp-leitura`; smoke com e sem token; gravar o contrato; `.mcp.json` (`netbox-mcp01`) e `mcp:claude` com os dois segredos; perguntas "quais VMs existem e quais IPs?" e "quais VMs têm a tag role-db?" no Claude Code; anotar a lista real de tools (o README do projeto é inconsistente).
    - [ ] 6. `scan.sh` e `mcp-terceiros.yml` (Trivy semanal); registro da fase 4 (seção 9 do documento) e atualização do project brain.
  - [ ] Fase 4b: servidor customizado `netbox-inventario` em Python/FastMCP, sanitizado, lado a lado com o oficial (`fase-4b-netbox-customizado.md`). **Só depois do oficial testado.** Etapas 1 a 6 do documento: estudo (`mcp-customizado.md`), generalização da esteira (matrix e `propor-deploy` por servidor), código com testes, deploy (porta 8102), Claude Code e comparação. Pedir primeiro o plano das etapas e aprovar.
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

- [ ] **Estudar testes de software** (para depois): perguntas em aberto e plano em `docs/fundamentos_para_estudo/ci-cd/testes-de-software.md`; aplicar primeiro ao inventário próprio (`docs/06-plano-implementacao-banco-de-dados.md`).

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

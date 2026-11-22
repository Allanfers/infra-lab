# Mapa de aprendizado do lab

> O que se aprende e se exercita neste laboratório, dividido em tópicos conceituais.
> Cada tópico aponta para o código do repositório e para os documentos que o explicam.
> Situação em 02/11/2026: ✅ exercitado · 🔄 em andamento · ⏸ fase futura.

| # | Tópico | Situação |
|---|---|---|
| 1 | [Virtualização e sistema operacional](#1-virtualização-e-sistema-operacional) | ✅ |
| 2 | [Containers](#2-containers) | ✅ |
| 3 | [Infraestrutura como código: provisionamento](#3-infraestrutura-como-código-provisionamento) | ✅ |
| 4 | [Gerência de configuração](#4-gerência-de-configuração) | ✅ |
| 5 | [Inventário e fonte de verdade (CMDB)](#5-inventário-e-fonte-de-verdade-cmdb) | ✅ |
| 6 | [Banco de dados](#6-banco-de-dados) | 🔄 |
| 7 | [Segredos e criptografia](#7-segredos-e-criptografia) | ✅ |
| 8 | [Engenharia de plataforma e fluxo de trabalho](#8-engenharia-de-plataforma-e-fluxo-de-trabalho) | ✅ |
| 9 | [Observabilidade](#9-observabilidade) | ⏸ |
| 10 | [Orquestração (Kubernetes)](#10-orquestração-kubernetes) | ⏸ |
| 11 | [GitOps](#11-gitops) | ⏸ |
| 12 | [IA aplicada à operação](#12-ia-aplicada-à-operação) | 🔄 |

O fio que liga todos está no fim: [Estado desejado × estado real](#o-conceito-que-atravessa-tudo-estado-desejado--estado-real).

---

## 1. Virtualização e sistema operacional

**O que se aprende**
- A pilha KVM (módulo do kernel) → QEMU (emula o hardware da VM) → libvirt (API e ferramentas: `virsh`, virt-manager).
- Redes virtuais: bridge, NAT e o DHCP do libvirt (rede `10.10.10.0/24`).
- Armazenamento: pools, volumes e imagens qcow2 (imagem base + disco da VM).
- Primeiro boot com cloud-init: usuário, chave SSH, rede.
- Diagnóstico por camada: o problema está no hipervisor, na VM ou na rede?

**Onde está no lab**: `iac/tofu/modules/`, as VMs `app01` e `db01`.
**Para estudar**: `docs/01-fundamentos.md` §4 · `docs/05-duvidas.md` (VMs e cloud-init).

## 2. Containers

**O que se aprende**
- Imagem, container, volume e rede no Docker.
- Compose com vários serviços: NetBox, worker, Postgres, Redis/Valkey.
- O que persiste e onde: volumes nomeados e as variáveis de ambiente gravadas no config do container (`docker inspect`).
- Publicar portas só em `127.0.0.1`.
- Inicialização de banco em container: a senha e o schema só são lidos com o volume vazio.

**Onde está no lab**: `inventory/netbox/`, `inventory/custom-db/`.
**Para estudar**: `docs/01-fundamentos.md` §3 · `docs/05-duvidas.md` (Docker e `mise run`).

## 3. Infraestrutura como código: provisionamento

**O que se aprende**
- Modelo declarativo: o código descreve o estado desejado; `plan` mostra a diferença para o estado real; `apply` aplica.
- O state: o que ele guarda, por que é sensível e por que aqui é criptografado.
- Vários providers no mesmo código: libvirt cria a VM, NetBox registra a VM.
- Módulos, ambientes (`envs/dev`), variáveis e outputs (`tofu output -json`).

**Onde está no lab**: `iac/tofu/` e o wrapper `iac/tofu/tofu.sh`.
**Para estudar**: `docs/01-fundamentos.md` §8 · `docs/manuais/mudancas-de-infra.md`.

## 4. Gerência de configuração

**O que se aprende**
- Ansible sem agente, por SSH: playbooks, roles, variáveis.
- Idempotência: a segunda execução termina com `changed=0`.
- Inventário dinâmico: o Ansible pergunta ao NetBox quais hosts existem e em que grupos estão (tags `role-*`).
- Ambiente Python isolado com `uv` e dependências travadas no `uv.lock`.

**Onde está no lab**: `iac/ansible/` e o wrapper `iac/ansible/run.sh`.
**Para estudar**: `docs/01-fundamentos.md` §8.

## 5. Inventário e fonte de verdade (CMDB)

**O que se aprende**
- O conceito de fonte de verdade: quem escreve, quem lê e o que acontece quando ela diverge da realidade.
- O NetBox como produto pronto e o modelo dele: DCIM, IPAM, virtualização, tags, campos personalizados.
- O ciclo OpenTofu → NetBox → Ansible: a automação alimenta o inventário e o inventário alimenta a automação.
- Token de API e permissões.

**Onde está no lab**: `inventory/netbox/`.
**Para estudar**: `docs/01-fundamentos.md` §2 · `netbox-capacidades-e-modelagem.md`.

## 6. Banco de dados

**O que se aprende**
- Explorar um schema real (o do NetBox) com clientes SQL.
- Modelagem: entidades, chaves primárias e estrangeiras, `UNIQUE`, `CHECK`, normalização e onde repetir de propósito.
- Tipos para IP e rede: os nativos do Postgres (`inet`, `cidr`) e as alternativas no MySQL.
- Migrations: mudar o schema sem apagar os dados.
- Sincronização idempotente e o tratamento do que sumiu (apagar × marcar como inativo).
- Produto pronto × solução própria, registrado num ADR.

**Onde está no lab**: `inventory/custom-db/` (MySQL), Postgres do NetBox em `127.0.0.1:5432`.
**Para estudar**: `docs/06-plano-implementacao-banco-de-dados.md` · `manual-banco-de-dados.md` · `netbox-capacidades-e-modelagem.md`.

## 7. Segredos e criptografia

**O que se aprende**
- Criptografia simétrica e assimétrica, e o envelope do sops + age (chave de dados cifrada pela chave pública).
- Segredo versionado no git sem estar em texto puro.
- Como cada consumidor recebe o segredo: `sops exec-env`, wrappers, Ansible, CI.
- Onde o texto puro ainda existe (memória, temporários, config do container) e o que isso significa.
- Backup cifrado só com age.

**Onde está no lab**: `secrets/`, `.sops.yaml`, `iac/tofu/chaves/`, `scripts/backup.sh`.
**Para estudar**: `01-chaves-e-segredos.md` · `docs/manuais/segredos.md`.

## 8. Engenharia de plataforma e fluxo de trabalho

**O que se aprende**
- Ambiente reproduzível: versões fixadas de ferramentas (mise, `uv.lock`), imagens e actions (por SHA).
- Interface única de comandos: wrappers e tasks (`mise run ...`).
- Git: branches curtas, PR, CI verde, merge com rebase.
- Qualidade antes do merge: pre-commit e CI com lint (tflint, ansible-lint, yamllint), detecção de segredos (gitleaks) e a checagem de `secrets/` cifrado.
- Operação: backup testado com restauração, não só gerado.
- Documentação: planos passo a passo, registro de execução, manuais e ADRs.

**Onde está no lab**: `mise.toml`, `.pre-commit-config.yaml`, `.github/workflows/ci.yml`, `scripts/`, `docs/`.
**Para estudar**: `mise-e-wrappers.md` · `git.md` · `ci-cd/ci-pre-commit-e-pipeline.md` · `ci-cd/cd-imagens-e-entrega.md` · `ci-cd/testes-de-software.md` · `docs/01-fundamentos.md` §7 e §9 · `docs/manuais/`.

## 9. Observabilidade

**O que se aprende**
- Métricas, logs e traces: o que cada um responde.
- Coleta (Alloy), armazenamento (Prometheus, Loki, Tempo) e visualização (Grafana).
- Alertas por sintoma, não só por causa.
- Retenção e custo (RAM e disco).

**Onde vai ficar**: `platform/observability/`.
**Para estudar**: `~/workspace/SETUP.md` §8 (ainda sem documento de conceitos).

## 10. Orquestração (Kubernetes)

**O que se aprende**
- O loop de reconciliação: controladores que levam o estado real ao estado desejado, continuamente.
- Objetos declarativos (Deployment, Service, ConfigMap, Secret) e o equivalente no Compose.
- Distribuições locais (kind, k3s, k3d) e o custo de RAM.

**Onde vai ficar**: `platform/k8s/`.
**Para estudar**: `docs/02-fase-avancada.md`.

## 11. GitOps

**O que se aprende**
- O git como estado desejado do cluster.
- Modelo pull (um agente no cluster puxa as mudanças, como o ArgoCD) × push (o CI empurra).
- Drift: detectar e corrigir a diferença entre o git e o cluster.

**Para estudar**: `docs/02-fase-avancada.md` §6.

## 12. IA aplicada à operação

**O que se aprende**
- LLM local (Ollama) × API (Claude): custo, qualidade, privacidade.
- Tool use e MCP: dar à IA acesso controlado ao inventário e à telemetria.
- Agente que diagnostica e propõe um PR, com aprovação humana no `apply`.
- Evals: injetar falhas controladas e medir a qualidade do diagnóstico.

**Onde está no lab**: primeiro passo em andamento, o MCP remoto (`docs/03.5-plano-implantacao-mcp-remoto/`): servidores MCP em container e na VM `mcp01`, com testes, CI/CD e acesso somente leitura ao NetBox.
**Para estudar**: `docs/03-fase-ia.md` · `mcp/mcp-remoto.md` · `mcp/mcp-e-fastmcp-na-pratica.md` · `ci-cd/ci-cd-no-lab.md`.

---

## O conceito que atravessa tudo: estado desejado × estado real

O mesmo padrão aparece em quase todos os tópicos: alguém declara o estado desejado, algo observa o estado real e uma ação reduz a diferença.

| Tópico | Estado desejado | Estado real | Quem compara e corrige |
|---|---|---|---|
| 3. Provisionamento | código `.tf` | recursos + state | `tofu plan` / `apply` (sob comando) |
| 4. Configuração | playbook | pacotes e arquivos na VM | Ansible (`changed` só quando difere) |
| 6. Banco de dados | `tofu output` / NetBox | tabelas do MySQL | script de sincronização |
| 6. Migrations | arquivos de schema | schema no banco | tabela de controle + migração |
| 8. CI | regras de lint e segurança | o código do PR | pre-commit e CI (bloqueiam) |
| 9. Observabilidade | regras de alerta (limites) | métricas e logs | Prometheus / Alertmanager (avisam) |
| 10. Kubernetes | manifestos | pods em execução | controladores (sozinhos, em loop) |
| 11. GitOps | git | cluster | ArgoCD (sozinho, em loop) |
| 12. IA | inventário + intenção | telemetria | agente (propõe; o humano aprova) |

A evolução do lab é a evolução de **quem** corrige: primeiro você, por comando (`apply`, `ansible`); depois um controlador, sozinho (Kubernetes, ArgoCD); por fim um agente que propõe a correção para você aprovar.

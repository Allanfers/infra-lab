# Fundamentos: fase inicial (provisionamento)

> Documento de conceitos da fase inicial do lab. Responde às dúvidas escritas no `SETUP.md` e explica o *porquê* de cada escolha.
> Fases em pausa (observabilidade e IA) têm seus próprios documentos ou serão tratadas depois.
>
> Como usar: cada seção termina com **❓ Dúvidas**. Escreva ali, salve (Ctrl+S) e peça a próxima interação.

---

## Índice

1. [Plano de controle × alvos (o conceito central do lab)](#1-plano-de-controle--alvos)
2. [Inventário: o que é provisionado e onde](#2-inventário-o-que-é-provisionado-e-onde)
3. [Containers, VMs e Kubernetes: por que essa evolução](#3-containers-vms-e-kubernetes-por-que-essa-evolução)
4. [Virtualização: KVM, QEMU, libvirt, virt-manager, Multipass, Vagrant](#4-virtualização)
5. [Estrutura de pastas explicada](#5-estrutura-de-pastas-explicada)
6. [Ferramentas de terminal: ripgrep, fzf, tmux](#6-ferramentas-de-terminal)
7. [Ambiente de desenvolvimento: mise e Dev Containers](#7-ambiente-de-desenvolvimento)
8. [IaC: conceitos, OpenTofu, Ansible e Terragrunt](#8-iac-conceitos-opentofu-ansible-e-terragrunt)
9. [Qualidade e segurança no fluxo (CI/CD)](#9-qualidade-e-segurança-no-fluxo-cicd)

---

## 1. Plano de controle × alvos

Todo ambiente automatizado tem duas partes, e a confusão sobre "alvos" vem de misturá-las:

| | **Plano de controle** (as ferramentas) | **Alvos** (o que é gerenciado) |
|---|---|---|
| O que é | Quem *decide e executa* a automação | Quem *recebe* a automação |
| No lab | OpenTofu, Ansible, NetBox, MySQL, (depois) Grafana, IA | Containers e VMs "de mentira" que simulam servidores de uma empresa |
| Analogia | A equipe de infraestrutura e suas planilhas | Os servidores do datacenter |
| Se quebrar | Você conserta à mão (ou reinstala) | A automação recria; é para quebrar mesmo |

Em uma empresa, os alvos seriam servidores físicos, VMs na nuvem etc. No lab, **tudo roda neste notebook**:

```
┌──────────────────────── seu notebook (Linux Mint) ────────────────────────┐
│                                                                           │
│  PLANO DE CONTROLE (Docker Compose, sempre ligado enquanto estuda)        │
│  ┌───────────┐  ┌────────────────────────────┐  ┌───────────────┐         │
│  │ OpenTofu  │  │ NetBox + PostgreSQL+Valkey │  │ MySQL (schema │         │
│  │ Ansible   │  │ (inventário "produto")     │  │  próprio)     │         │
│  └─────┬─────┘  └────────────────────────────┘  └───────────────┘         │
│        │ cria / configura / registra                                      │
│        ▼                                                                  │
│  ALVOS (criados e destruídos pela automação)                              │
│  ┌──────────────┐ ┌──────────────┐ ┌──────────────┐                       │
│  │ container web│ │ VM "db01"    │ │ VM "app01"   │  ...                  │
│  │ (Docker)     │ │ (libvirt/KVM)│ │ (libvirt/KVM)│                       │
│  └──────────────┘ └──────────────┘ └──────────────┘                       │
└───────────────────────────────────────────────────────────────────────────┘
```

A pasta `targets/` guarda **as definições dos alvos**: as aplicações de exemplo e as imagens/configurações de VM que a automação vai criar. Não é onde o NetBox fica.

Regra de ouro: **o plano de controle não é alvo dele mesmo** no começo. Você sobe o NetBox com um `docker compose up` simples. O OpenTofu cuida só dos alvos. (Automatizar o próprio plano de controle é um exercício ótimo, mas para depois.)

### ❓ Dúvidas
<!-- escreva aqui -->

---

## 2. Inventário: o que é provisionado e onde

### O que é um inventário (fonte de verdade)
É o banco de dados que responde: *quais máquinas existem, com que IP, em que rede, rodando o quê, de quem é, em que estado deveria estar*. Em automação ele vira a **fonte de verdade** (*source of truth*): a automação lê o inventário para saber o que fazer, em vez de você listar máquinas à mão em arquivos.

Fluxo no lab:
1. O OpenTofu cria a VM `app01` e **registra** no inventário (nome, IP, função "app").
2. O Ansible **lê** o inventário ("me dê todas as máquinas com função app") e as configura.
3. Depois, a IA e a observabilidade também consultarão o inventário para dar contexto.

### O que será provisionado exatamente

Tudo via Docker Compose, na pasta `inventory/`, rodando neste notebook:

| Container | Função | Por que existe |
|---|---|---|
| `netbox` | Aplicação web + API (Python/Django) | A interface e a API REST/GraphQL do inventário |
| `netbox-worker` | Executa tarefas em segundo plano | Webhooks, scripts, jobs agendados |
| `postgres` | Banco do NetBox | **O NetBox só suporta PostgreSQL** |
| `valkey` (×2) | Fila de tarefas + cache | Exigido pelo NetBox (ver Redis/Valkey abaixo) |
| `mysql` | Banco do **schema próprio** | Seu inventário "feito à mão", para comparar |

Consumo estimado: NetBox completo ~1–1,5 GB de RAM; MySQL ~0,4 GB. Cabe bem nos 15 GB.

O "provisionamento" do inventário em si é simples (subir containers). O aprendizado está em **alimentar e consumir** o inventário pela automação.

### Os dois mundos: NetBox × schema próprio (MySQL)

| | NetBox (produto pronto) | Schema próprio (MySQL) |
|---|---|---|
| Modelo de dados | Pronto e maduro: sites, racks, dispositivos, VMs, IPs, VLANs | Você desenha: tabelas `hosts`, `ips`, `servicos`... |
| API | REST + GraphQL prontas, com autenticação | Você escreve (ex.: script Python ou FastAPI) |
| Integração | Coleção Ansible `netbox.netbox`, provider OpenTofu `e-breuninger/netbox` | Você escreve o inventário dinâmico do Ansible |
| Interface web | Pronta | Nenhuma (ou um cliente SQL) |
| Aprende-se | Como o mercado modela infraestrutura | SQL, modelagem, migrations, como um CMDB funciona por dentro |
| Custo | Mais RAM, mais containers, curva do modelo de dados | Leve, mas tudo por sua conta |

Comparar os dois é ótimo: você entende *por que* o NetBox modela as coisas do jeito que modela quando tenta fazer sozinho.

### Por que NetBox e não as alternativas

| Ferramenta | O que é | Por que não (agora) |
|---|---|---|
| **NetBox** ✅ | Fonte de verdade de infra/rede, open source, desde 2016 | — Maior comunidade, mais documentação e integrações (Ansible, OpenTofu). Padrão de mercado. |
| Nautobot | Fork do NetBox (2021) virado plataforma de automação (Jobs, GraphQL, Golden Config) | Mais pesado e com mais conceitos; melhor depois de dominar o NetBox |
| Infrahub | Fonte de verdade com schema flexível e versionamento tipo git | Mais novo, comunidade menor, stack mais pesada (usa banco de grafos) |
| i-doit | CMDB no estilo ITIL (gestão de TI) | Foco em processos de TI, menos em automação |
| Snipe-IT | Gestão de ativos (notebooks, licenças) | Não é inventário de infraestrutura para automação |

### PostgreSQL × MySQL
Ambos são bancos relacionais (tabelas, SQL, transações). Diferenças práticas:
- **PostgreSQL**: mais rico em tipos (JSONB, arrays, tipos de rede `inet`/`cidr`, ótimos para IPs), mais rigoroso. Por isso o NetBox o exige.
- **MySQL**: muito difundido em aplicações web, simples de operar. Para o schema próprio, ele mostra que nem todo banco tem tipos de rede nativos: você vai guardar IP como texto ou número e validar na aplicação.
- Alternativas: **MariaDB** (fork do MySQL, compatível), **SQLite** (arquivo único, sem servidor).

### Redis / Valkey
- **O que é**: banco **em memória** chave-valor, extremamente rápido. Não substitui o Postgres; é um apoio.
- **No NetBox**, ele faz duas coisas:
  1. **Fila de tarefas**: a aplicação web coloca um trabalho na fila ("dispare este webhook") e o `netbox-worker` executa.
  2. **Cache**: guarda resultados de consultas frequentes para responder mais rápido.
- **Redis × Valkey**: em 2024 o Redis mudou para uma licença não open source. A comunidade criou o **Valkey** (Linux Foundation), compatível com o Redis. O projeto oficial `netbox-docker` já usa Valkey.
- Alternativas: KeyDB, Dragonfly (compatíveis com Redis); Memcached (só cache, sem fila).

### ❓ Dúvidas
<!-- escreva aqui -->

---

## 3. Containers, VMs e Kubernetes: por que essa evolução

Você está certo: **o lab começa só com Docker e Compose**. O k3s estava no plano como **fase avançada**, não como ponto de partida.

| Fase | Alvos | O que você aprende | Por que não pular para a próxima |
|---|---|---|---|
| 1 | Containers com Dockerfile + Compose | Imagens, redes, volumes, OpenTofu com provider Docker | Base de tudo |
| 2 | VMs (libvirt/KVM) | Ansible "de verdade": SSH, systemd, pacotes, usuários, firewall | Containers não simulam bem um servidor (não têm systemd, SSH etc.) |
| 3 | Kubernetes (k3s/kind) | Orquestração, GitOps, autorrecuperação | Só faz sentido quando você *sentir* os limites do Compose |

**Container × VM**:
- **Container**: um processo isolado que **compartilha o kernel** do host. Leve (MB, sobe em segundos). Ideal para aplicações.
- **VM**: um computador virtual completo, com **kernel próprio**. Mais pesada (GB, sobe em ~30 s). Ideal para simular servidores.

**Por que eventualmente Kubernetes (k3s)?** O Compose roda containers em **uma** máquina e não "cuida" deles: se a máquina cai, tudo cai; para escalar, atualizar sem parar ou distribuir em várias máquinas, você faz à mão. O Kubernetes resolve isso (é um *orquestrador*). Escolha do **k3s**: é Kubernetes certificado numa distribuição mínima (~500 MB de RAM), próxima de produção. Detalhes no documento da fase avançada (`02-fase-avancada.md`).

### ❓ Dúvidas
<!-- escreva aqui -->

---

## 4. Virtualização

### As camadas (de baixo para cima)

```
 Você / OpenTofu / Ansible
          │
 ┌────────┴────────────────────────────────────────────┐
 │ virt-manager (GUI)   virsh (CLI)   provider OpenTofu │  ← clientes
 └────────┬────────────────────────────────────────────┘
          │ API
 ┌────────┴────────┐
 │    libvirt      │  ← gerenciador: guarda definições (XML) de VMs, redes, discos
 └────────┬────────┘
 ┌────────┴────────┐
 │      QEMU       │  ← emulador: cria o "hardware virtual" (disco, placa de rede, BIOS)
 └────────┬────────┘
 ┌────────┴────────┐
 │  KVM (kernel)   │  ← hipervisor: usa VT-x/AMD-V da CPU para rodar a VM em velocidade nativa
 └────────┬────────┘
       CPU Intel (VT-x) — confirmado na sua máquina (/dev/kvm existe)
```

| Peça | O que é | Analogia |
|---|---|---|
| **KVM** | Módulo do kernel Linux que transforma o Linux em hipervisor | O motor |
| **QEMU** | Programa que monta o computador virtual (dispositivos) e usa o KVM para velocidade | A carroceria e o painel |
| **libvirt** | Serviço (`libvirtd`) + API padrão para gerenciar VMs, redes virtuais e armazenamento | O sistema de gestão da frota |
| **virsh** | Linha de comando do libvirt (`virsh list`, `virsh start db01`) | Controle por comandos |
| **virt-manager** | Interface gráfica do libvirt | Painel visual |
| **cloud-init** | Configura a VM no primeiro boot (usuário, chave SSH, hostname) | O "manual de boas-vindas" da VM |

Termos úteis: **hipervisor** (quem executa VMs), **guest** (a VM), **host** (seu notebook), **imagem cloud** (disco pronto de Ubuntu/Debian feito para cloud-init), **rede NAT `default`** (o libvirt cria a `virbr0`, 192.168.122.0/24, para as VMs).

### Multipass e Vagrant: qual a diferença para o item anterior?
Eles **não são outra virtualização**: são **atalhos por cima** das mesmas camadas.

| | libvirt (direto) | Multipass | Vagrant |
|---|---|---|---|
| Nível | Base (padrão da indústria) | Atalho da Canonical | Atalho da HashiCorp |
| Por baixo | QEMU/KVM | QEMU/KVM | VirtualBox, libvirt (plugin) etc. |
| Imagens | Qualquer SO | Basicamente Ubuntu | "Boxes" da comunidade |
| Integração OpenTofu | ✅ provider `dmacvicar/libvirt` | ❌ | ❌ (Vagrantfile próprio) |
| Problema no Mint | Nenhum | Instala via **snap**, que o Mint bloqueia por padrão | Licença BSL desde 2023; VirtualBox historicamente conflita com KVM |

**Escolha:** libvirt/KVM como base. É o que está por trás do OpenStack e de muitas nuvens privadas, e o OpenTofu fala diretamente com ele. Multipass e Vagrant ficam **fora do setup**; eles esconderiam justamente o que você quer aprender.

Alternativas à base: **Incus** (containers de sistema + VMs, fork comunitário do LXD), **Proxmox** (hipervisor completo, mas exige máquina dedicada), **VirtualBox** (mais simples, mas sem integração boa com IaC).

### ❓ Dúvidas
<!-- escreva aqui -->

---

## 5. Estrutura de pastas explicada

Versão revisada (inclui as fases em pausa, só como estrutura):

```
~/workspace/
├── infra-lab/                      # repositório git principal (monorepo)
│   ├── .github/workflows/          # pipelines de CI (precisa ficar na raiz do repo)
│   ├── .pre-commit-config.yaml     # validações antes de cada commit
│   ├── .sops.yaml                  # regras de criptografia de segredos
│   ├── mise.toml                   # versões das ferramentas + tarefas
│   ├── inventory/
│   │   ├── netbox/                 # compose do NetBox + Postgres + Valkey
│   │   └── custom-db/              # compose do MySQL + schema.sql + migrations + scripts
│   ├── iac/
│   │   ├── tofu/
│   │   │   ├── modules/            # blocos reutilizáveis (ex.: "vm", "container-web")
│   │   │   └── envs/{dev,lab}/     # cada ambiente usa os módulos com valores próprios
│   │   └── ansible/
│   │       ├── inventories/        # inventário dinâmico (NetBox e MySQL)
│   │       ├── roles/              # configurações reutilizáveis (ex.: "base", "nginx")
│   │       └── playbooks/          # o que aplicar em quem
│   ├── targets/
│   │   ├── apps/                   # Dockerfiles das aplicações de exemplo
│   │   └── vm-images/              # cloud-init e definições de imagens de VM
│   ├── secrets/                    # segredos CRIPTOGRAFADOS com sops (podem ir pro git)
│   ├── platform/
│   │   ├── observability/          # ⏸ pausado: Grafana, Prometheus, Loki...
│   │   └── k8s/                    # ⏸ fase avançada: manifests e charts
│   └── docs/                       # documentação, manuais e ADRs (registros de decisão)
├── ai-lab/                         # ⏸ pausado: agentes, servidores MCP, notebooks
└── sandbox/                        # experimentos descartáveis, fora do git
```

| Pasta | Ferramenta principal | Por quê |
|---|---|---|
| `.github/workflows/` | GitHub Actions, `act` | O GitHub só lê pipelines dessa pasta, na raiz do repo |
| `mise.toml` | mise | Todo mundo (você, o CI, a IA) usa as mesmas versões |
| `inventory/netbox/` | Docker Compose | O NetBox é uma aplicação; basta subir, não precisa de IaC |
| `inventory/custom-db/` | Docker Compose + MySQL + SQL | Seu schema versionado no git (`schema.sql`, migrations) |
| `iac/tofu/` | OpenTofu | **Cria** alvos (containers, VMs, redes) |
| `iac/ansible/` | Ansible | **Configura** o que está dentro dos alvos |
| `targets/` | Docker, cloud-init | Define *o que* é um alvo; o IaC define *quantos* e *onde* |
| `secrets/` | sops + age | Segredos versionados, mas ilegíveis sem a chave |
| `platform/` | (fases futuras) | Serviços de plataforma que atendem os alvos |
| `docs/` | Markdown | Memória do projeto: por que cada decisão foi tomada |
| `sandbox/` | — | Testar sem medo, sem poluir o repositório |

**Mudança em relação ao plano anterior:** a pasta `.secrets/` fora do git foi substituída por `secrets/` **dentro** do git, porém criptografada. A única coisa fora do git é a **chave privada** do age (`~/.config/sops/age/keys.txt`). Ver manual de segredos.

**Por que monorepo?** Um só lugar para tudo: um commit pode mudar o OpenTofu e o Ansible juntos de forma coerente. Separar em vários repositórios só compensa com várias equipes.

### ❓ Dúvidas
<!-- escreva aqui -->

---

## 6. Ferramentas de terminal

### ripgrep (`rg`): busca em texto
- **Conceito**: buscar um padrão (texto ou **expressão regular**, uma linguagem de padrões, ex.: `ip_[0-9]+`) dentro de muitos arquivos.
- `grep` é o clássico, presente em qualquer Linux. O **ripgrep** faz o mesmo com três vantagens: busca recursiva por padrão, **ignora o que está no `.gitignore`** (não perde tempo em `.terraform/`, `node_modules/`) e é muito mais rápido.
- Exemplo: `rg "netbox_url"` procura em todo o projeto.
- **Por que ele**: `ag` (The Silver Searcher) é mais antigo e mais lento; `ugrep` é bom, mas tem comunidade menor. **Aprenda também o `grep`**: é o que você terá em servidores.

### fzf: busca "aproximada" interativa
- **Conceito**: *fuzzy finder*. Recebe qualquer lista (arquivos, histórico, containers) e filtra enquanto você digita, mesmo com letras fora de ordem.
- Atalhos após instalar: `Ctrl+R` (histórico de comandos), `Ctrl+T` (arquivos), `Alt+C` (pastas). Combina com tudo: `docker ps | fzf`.
- **Por que ele**: `skim` é um clone com menos integrações; o fzf é o padrão.

### tmux: multiplexador de terminal
- **Conceito**: vários terminais (janelas e painéis divididos) dentro de um só, em **sessões que sobrevivem** se o terminal fechar ou a conexão SSH cair. Você "desconecta" (`detach`) e "reconecta" (`attach`) depois.
- No lab: um painel com `docker compose logs -f`, outro com `tofu apply`, outro com SSH numa VM.
- **Por que ele**: `screen` é mais antigo e limitado; `zellij` é mais amigável, mas o **tmux está em praticamente todo servidor**, então o conhecimento vale em qualquer lugar.

### ❓ Dúvidas
<!-- escreva aqui -->

---

## 7. Ambiente de desenvolvimento

### mise: gerenciador de versões
- **Problema**: o projeto precisa de OpenTofu 1.12, Python 3.13, kubectl 1.35... O `apt` do Mint traz versões antigas ou nenhuma, e cada projeto pode exigir versões diferentes.
- **Solução**: um arquivo `mise.toml` na raiz do projeto declara as versões. Ao entrar na pasta, o mise coloca essas versões no `PATH`. Ao sair, elas somem.

```toml
# mise.toml (exemplo)
[tools]
opentofu = "1.12"
python   = "3.13"
"pipx:ansible" = "latest"   # na prática, fixe a versão

[env]
NETBOX_URL = "http://localhost:8000"

[tasks.lint]
run = "tofu fmt -check -recursive && ansible-lint"
```

Conceitos:
- **Shims × PATH**: o asdf usa *shims* (pequenos scripts intermediários que decidem qual versão chamar, o que adiciona atraso). O mise altera o `PATH` diretamente, sem intermediário.
- **Versão fixada** (*pinning*): garante que o lab funcione igual daqui a 6 meses.
- **Tasks**: substitui o Makefile para tarefas simples (`mise run lint`).
- **Alternativas**: asdf (mais lento, só versões), Nix/devbox (reprodutibilidade total, curva alta), um gerenciador por linguagem (pyenv, nvm, tfenv: muitas ferramentas para manter).

### Dev Containers
- **Conceito**: o ambiente de desenvolvimento inteiro (ferramentas, extensões do VS Code, configurações) **dentro de um container**, descrito em `.devcontainer/devcontainer.json`. O VS Code "entra" no container (*Reopen in Container*) e você trabalha como se fosse local.
- **Vantagem**: qualquer máquina tem o ambiente idêntico em minutos; seu sistema fica limpo.
- **Desvantagem no lab**: controlar Docker e libvirt **de dentro** de um container exige configurações extras (montar `/var/run/docker.sock`, acesso ao `/dev/kvm`). Isso complica justamente o que você quer aprender.
- **Decisão**: usar **mise no host** agora. Dev Containers ficam como exercício opcional (ex.: para o `ai-lab/`).
- **Alternativas**: devbox, Nix flakes, GitHub Codespaces (dev container na nuvem).

### ❓ Dúvidas
<!-- escreva aqui -->

---

## 8. IaC: conceitos, OpenTofu, Ansible e Terragrunt

### Vocabulário
| Termo | Significado |
|---|---|
| **Declarativo** | Você descreve o *estado final* ("quero 2 VMs"); a ferramenta descobre os passos |
| **Imperativo** | Você descreve os *passos* ("crie VM, depois outra") |
| **Idempotência** | Rodar 1 ou 10 vezes dá o mesmo resultado; não cria duplicatas |
| **Provider** | Plugin que ensina o OpenTofu a falar com uma plataforma (Docker, libvirt, NetBox) |
| **Resource** | Algo que o OpenTofu cria e gerencia (`libvirt_domain`, `docker_container`) |
| **Data source** | Algo que o OpenTofu só *lê* (ex.: um IP existente no NetBox) |
| **Module** | Conjunto reutilizável de resources (uma "função" de infraestrutura) |
| **State** | Arquivo onde o OpenTofu anota o que criou; é o vínculo entre o código e o mundo real |
| **Backend** | Onde o state é guardado (arquivo local, S3, Postgres...) |
| **Plan / Apply** | `plan` mostra o que vai mudar; `apply` executa. **Sempre leia o plan.** |
| **Drift** | Quando o mundo real diverge do código (alguém mudou algo à mão) |

### OpenTofu × Ansible: quem faz o quê
- **OpenTofu** = **provisionamento**: faz a VM *existir* (CPU, disco, rede). Declarativo, com state.
- **Ansible** = **configuração**: deixa o *interior* da VM como deve ser (pacotes, arquivos, serviços). Executa tarefas via SSH, sem state; a idempotência vem de cada módulo.
- Fronteira prática: tudo que se faz *de fora* da máquina → OpenTofu; tudo que se faz *dentro* → Ansible.

### Terragrunt
- **Problema que resolve**: com vários ambientes (`dev`, `lab`, `prod`), o código OpenTofu se repete: mesma configuração de backend, mesmas variáveis, ambientes que dependem uns dos outros (rede antes da VM).
- **O que faz**: é um *wrapper* (envoltório) que gera essa repetição automaticamente (princípio **DRY**: *Don't Repeat Yourself*), declara dependências entre partes (`dependency`) e roda tudo em ordem (`run --all`).
- **Por que fica para depois**: o OpenTofu 1.8+ já permite variáveis no backend (*early evaluation*), o que resolve boa parte do problema. Com 2 ambientes, o Terragrunt é mais uma camada sem ganho real. Volte a ele quando sentir a dor da repetição.
- **Alternativas**: workspaces nativos do OpenTofu, `-var-file` por ambiente, Terramate, Atmos.

### ❓ Dúvidas
<!-- escreva aqui -->

---

## 9. Qualidade e segurança no fluxo (CI/CD)

### Conceitos
- **CI (Integração Contínua)**: a cada mudança, verificações automáticas (formatação, lint, testes, segurança). Responde: *"este código está bom?"*
- **CD (Entrega/Implantação Contínua)**: levar a mudança aprovada ao ambiente automaticamente. Responde: *"vamos aplicar?"*
- **Shift-left**: pegar problemas **o mais cedo possível**, porque quanto mais tarde, mais caro:

```
editor → pre-commit (seu PC, segundos) → CI (servidor, minutos) → apply (ambiente real) → produção
  ↑ mais barato de corrigir                                             mais caro de corrigir ↑
```

A mesma verificação roda em dois lugares: no **pre-commit** (rápido, no seu PC) e no **CI** (garantia, porque o pre-commit pode ser pulado).

### pre-commit
- **O que é**: um *framework* que gerencia os **git hooks** (scripts que o git executa automaticamente; aqui, antes de cada commit). Você declara em `.pre-commit-config.yaml` quais verificações rodar, e ele instala cada ferramenta isolada, na versão fixada.
- **Como funciona**: `git commit` → o pre-commit roda as verificações **só nos arquivos alterados** → se algo falhar, o commit é bloqueado (alguns hooks já corrigem sozinhos, como o `tofu fmt`).
- **Hooks úteis no lab**: `tofu fmt`, `tflint`, `ansible-lint`, `yamllint`, **`gitleaks`** (bloqueia segredos vazados; adicionado à lista), checagem de arquivos grandes.
- **Alternativas**:
  | Ferramenta | Diferença |
  |---|---|
  | **lefthook** | Binário único em Go, roda hooks em paralelo, não depende de Python. Ótima opção. |
  | **prek** | Reimplementação em Rust do pre-commit; usa o mesmo arquivo de configuração, mais rápido. Mais nova. |
  | **husky** | Popular no mundo JavaScript; exige Node. |
  | Hooks manuais | Scripts em `.git/hooks/`; não são versionados nem compartilhados. |
- **Por que pre-commit**: maior catálogo de hooks prontos (inclusive para OpenTofu e Ansible) e é o padrão de mercado. Se for migrar, o `prek` usa o mesmo arquivo de configuração.

### act: GitHub Actions local
- **O que é**: executa seus workflows do GitHub Actions (`.github/workflows/*.yml`) **no seu PC**, dentro de containers Docker que imitam os servidores do GitHub.
- **Para que serve**: testar o pipeline sem fazer 15 commits de "fix ci" e esperar o GitHub.
- **Limitações**: não é 100% idêntico (imagens diferentes, alguns recursos do GitHub não existem localmente); segredos vão num arquivo local `.secrets` (que precisa estar no `.gitignore`!); imagens grandes ocupam disco.
- **Alternativas**:
  | Ferramenta | Diferença |
  |---|---|
  | **Forgejo/Gitea Actions** | Um "GitHub" self-hosted com sintaxe compatível com Actions (o runner deles é baseado no próprio act). Ótimo exercício de infra futuro. |
  | **GitLab CI** | Outra plataforma completa, sintaxe própria, pode ser self-hosted (pesada: vários GB de RAM). |
  | **Woodpecker CI** | CI leve e self-hosted, simples. |
  | **Dagger** | Pipelines escritos em código (Python/Go/TS) que rodam igual local e no CI. Conceito diferente, interessante. |
  | **Jenkins** | O veterano; muito flexível, muito trabalhoso de manter. |
- **Decisão**: GitHub + Actions (padrão de mercado, gratuito para repositórios) + `act` para testes locais.

### Linters: tflint e ansible-lint
- **Conceito**: *análise estática*, que examina o código **sem executar**, procurando erros e más práticas.
- Três níveis no OpenTofu:
  1. `tofu fmt`: só formatação (espaços, alinhamento).
  2. `tofu validate`: sintaxe e consistência interna (variável inexistente, tipo errado).
  3. **`tflint`**: regras por provider e boas práticas (variáveis declaradas e não usadas, convenções de nome, valores inválidos para a plataforma).
- **ansible-lint**: boas práticas do Ansible (nomes completos de módulos (FQCN), tarefas sem nome, uso de `shell` quando existe módulo próprio, o que quebra a idempotência).
- **yamllint**: sintaxe e estilo de YAML puro (indentação, linhas duplicadas).
- **Alternativas**: só `tofu validate` (pouco); para segurança, ver abaixo.

### Scanners de segurança: Trivy e Checkov
- **Conceitos**:
  - **Má configuração de IaC**: código que funciona, mas é inseguro (porta aberta para o mundo, disco sem criptografia, container rodando como root).
  - **Vulnerabilidades (CVEs)**: falhas conhecidas em pacotes e imagens (ex.: biblioteca antiga dentro da imagem Docker).
  - **SBOM**: *Software Bill of Materials*, a "lista de ingredientes" de uma imagem ou projeto.
  - **Segredos no código**: senhas e tokens esquecidos em arquivos.
- **Trivy**: tudo-em-um (imagens, sistema de arquivos, IaC, segredos, SBOM). Absorveu o antigo tfsec.
- **Checkov**: especializado em IaC, com milhares de políticas, ótimo para OpenTofu, Kubernetes e Dockerfile.
- ⚠️ **Lição real (março/2026)**: o Trivy sofreu um **ataque de cadeia de suprimentos**. Credenciais roubadas foram usadas para publicar versões maliciosas e reescrever quase todas as tags da `trivy-action` do GitHub, roubando segredos dos pipelines de quem usava tags (`@v0.x`). Consequências práticas para o lab:
  - Em workflows, **fixe actions pelo SHA do commit** (`uses: org/action@<sha-completo>`), não por tag.
  - Fixe versões de ferramentas (mise) e de imagens.
  - Até ferramentas de segurança são dependências e precisam do mesmo cuidado.
- **Alternativas**:
  | Ferramenta | Foco |
  |---|---|
  | **Grype + Syft** (Anchore) | Syft gera o SBOM, Grype procura CVEs nele |
  | **KICS** (Checkmarx) | Más configurações de IaC, similar ao Checkov |
  | **gitleaks** | Segredos no código e no histórico do git (vai no pre-commit) |
  | **Semgrep** | Análise de código de aplicação (SAST) |
  | **Snyk** | Comercial, com plano gratuito limitado |
- **Decisão**: **Trivy** (imagens e IaC) + **gitleaks** (segredos). O Checkov fica como comparação opcional.

### sops + age: segredos no git
- **Problema**: a automação precisa de senhas (banco do NetBox, token da API). Em texto puro no git, vazam. Fora do git, não ficam versionadas e se perdem.
- **age**: ferramenta moderna e simples de criptografia. Gera um **par de chaves**: a **pública** (pode ser compartilhada, serve para criptografar) e a **privada** (secreta, serve para descriptografar).
- **sops**: criptografa **só os valores** de arquivos YAML/JSON/ENV, mantendo as chaves legíveis:
  ```yaml
  netbox_db_password: ENC[AES256_GCM,data:x8f...,type:str]
  netbox_api_token: ENC[AES256_GCM,data:9ka...,type:str]
  ```
  Assim o `git diff` mostra *qual* segredo mudou, sem revelar o valor. O `.sops.yaml` define quais arquivos criptografar e com quais chaves.
- **Integrações**: Ansible (coleção `community.sops`), OpenTofu (provider `carlpett/sops`), direnv/mise (carregar como variáveis de ambiente).
- **Alternativas**:
  | Ferramenta | Diferença |
  |---|---|
  | **ansible-vault** | Embutido no Ansible, baseado em senha; só serve ao Ansible e criptografa o arquivo todo (diff ilegível) |
  | **git-crypt** | Criptografa arquivos inteiros de forma transparente no git; difícil revogar acesso |
  | **Vault / OpenBao** | *Servidor* de segredos: segredos dinâmicos (senha temporária gerada na hora), auditoria, rotação. Poderoso, mas é mais um serviço para operar. OpenBao é o fork aberto do Vault (que virou BSL). |
  | **Infisical** | Plataforma de segredos open source com interface web |
  | Gerenciadores de senha (Bitwarden, 1Password CLI) | Bons para uso pessoal, menos para automação |
- **Decisão**: sops + age agora; **OpenBao** é um ótimo exercício de infra numa fase futura.
- Operação do dia a dia: ver `manuais/segredos.md`.

### ❓ Dúvidas
<!-- escreva aqui -->

---

## Fontes

- [Thoughtworks Radar: mise](https://www.thoughtworks.com/radar/tools/mise)
- [NetPilot: Nautobot vs NetBox](https://www.netpilot.io/blog/nautobot-vs-netbox)
- [netbox-docker: documentação (Postgres 18, Valkey)](https://docsearch.algolia.com/mcp/docs/repo/netbox-community/netbox-docker)
- [Wiz: Trivy compromised (TeamPCP)](https://wiz.io/blog/trivy-compromised-teampcp-supply-chain-attack)
- [Stack Watch: CVE-2026-33634](https://stack.watch/vuln/CVE-2026-33634/)
- [Barracuda: Trivy supply chain compromise](https://trust.barracuda.com/security/information/trivy-supply-chain-compromise)
- [Encore: OpenTofu vs Terraform 2026](https://encore.dev/articles/opentofu-vs-terraform-2026)

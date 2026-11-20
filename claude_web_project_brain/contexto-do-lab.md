# Contexto do lab

> Estado em 15/11/2026. Atualizado quando muda versão ou arquitetura.

## Máquina

- Notebook Linux Mint 22.3 (base Ubuntu 24.04), 8 vCPUs, 15 GB de RAM, ~76 GB livres, sem GPU dedicada.
- **A RAM é a principal restrição.** Toda escolha nova precisa caber junto com o que já roda (NetBox, MySQL e três VMs).
- O lab não sobe sozinho depois de um reboot; tudo fica desligado quando não estou estudando.

## Pilha e versões

| Camada | Ferramenta | Versão |
|---|---|---|
| Virtualização | KVM + QEMU + libvirt (`qemu:///system`) | do Ubuntu 24.04 |
| VMs | Ubuntu 24.04 cloud image + cloud-init | imagem de 17/10/2026 |
| Provisionamento | OpenTofu | 1.13.2 |
| Providers | `dmacvicar/libvirt` · `e-breuninger/netbox` | 0.9.9 · 5.8.0 |
| Configuração | Ansible (`ansible-core`) em projeto `uv` | 2.21.5 |
| Inventário | NetBox em Docker Compose (imagem `netboxcommunity/netbox`) | 4.6.5 (imagem v4.6.5-5.0.2) |
| Banco do NetBox | PostgreSQL | 18.6 |
| Cache/fila do NetBox | Valkey | 9.1.2 |
| Banco próprio | MySQL em Docker Compose | 8.4.13 |
| Segredos | sops + age | 3.13.3 · 1.3.2 |
| Ferramentas e tasks | mise | 2026.10.19 |
| Python | Python · uv | 3.14.10 · 0.13.5 |
| Qualidade | pre-commit · tflint · gitleaks · Trivy · act | 4.7.0 · 0.65.0 · 8.30.1 · 0.76.1 · 0.2.89 |
| Containers | Docker Engine · Compose | 29.9.2 · v5.6.1 |
| Node (só para o MCP Inspector via `npx`) | Node | 22.23.4 |
| Servidores MCP | FastMCP (SDK `mcp`) · MCP Inspector | 4.1.5 (2.3.0) · 2.13.0 |
| Repositório | git + GitHub (privado) · gh | gh 2.103.2 |
| Clientes SQL | DBeaver CE (Flatpak) · SQLTools (VS Code) | — |

Imagens de container fixadas por tag e digest; actions do CI fixadas por SHA; nada de `latest`.

## Topologia

| Item | Valor |
|---|---|
| Rede libvirt `lab-dev` | `10.10.10.0/24`, NAT, gateway `10.10.10.1`, DHCP dinâmico `.100–.199` |
| `app01` | `10.10.10.11`, 1 vCPU, 1 GiB, 10 GiB de disco, função `app` |
| `db01` | `10.10.10.12`, 1 vCPU, 1 GiB, 10 GiB de disco, função `db` |
| `mcp01` | `10.10.10.13`, 1 vCPU, 1 GiB, 10 GiB de disco, função `mcp` (grupo `role_mcp`); Docker + `lab-hello` em `10.10.10.13:8100` com token |
| MAC das VMs | derivado do IP (`10.10.10.11` → `52:54:00:0a:0a:0b`), com reserva de DHCP |
| NetBox | `http://127.0.0.1:8000` |
| Postgres do NetBox | `127.0.0.1:5432`, banco `netbox` |
| MySQL | `127.0.0.1:3306`, banco `inventario` |
| `lab-hello` (servidor MCP, fase 1) | `http://127.0.0.1:8100/mcp`, container com `read_only`, `cap_drop: ALL`, usuário `nobody`, limite 256 MiB, proteção Host/Origin; Claude Code 2.1.325 fala a revisão 2026-07-28 |

Portas publicadas só em `127.0.0.1`.

## Fluxo da automação

```
OpenTofu ──cria──▶ VMs no libvirt (cloud-init: usuário + chave SSH)
    └──registra──▶ NetBox (cluster, VM, interface enp1s0, MAC, IP, tags opentofu e role-*)
                      │
Ansible ◀──inventário dinâmico (grupos pelas tags role-*)
    └──configura──▶ VMs (role base: pacotes, fuso, atualizações de segurança, SSH endurecido)

Planejado: tofu output -json ──▶ script Python ──▶ MySQL (schema próprio) ──▶ inventário para o Ansible
```

## Comandos (tasks do mise)

Toda ferramenta que precisa de segredo roda por um wrapper `.sh` chamado por uma task do mise; o wrapper decifra com `sops exec-env` só para aquele processo.

| Task | O que faz |
|---|---|
| `mise run lab:up` / `lab:down` / `lab:status` | Sobe / para / mostra o lab inteiro: NetBox, MySQL e VMs (`scripts/lab.sh`) |
| `mise run netbox:up` / `netbox:down` | Sobe / para o NetBox (`inventory/netbox/compose.sh`) |
| `mise run mysql:up` / `mysql:down` | Sobe / para o MySQL (`inventory/custom-db/compose.sh`) |
| `mise run tofu dev plan` / `apply` | OpenTofu no ambiente dev (`iac/tofu/tofu.sh`) |
| `mise run ansible:site` | Playbook `site.yml` com o inventário do NetBox (`iac/ansible/run.sh`) |
| `mise run backup` / `backup:testar` | Backup cifrado com age / teste de restauração |
| `mise run vm:imagem` | Baixa e verifica a imagem cloud do Ubuntu |
| `mise run mcp:hello:up` / `down` / `logs` | Sobe / para / segue o log do servidor MCP `lab-hello` |
| `mise run mcp:hello:smoke` / `contrato` | Fumaça e contrato do `lab-hello` (Inspector CLI) / regrava o contrato |
| `mise run mcp:deploy:check` / `mcp:deploy` | Compara o `group_vars` (digest) com a `mcp01` / implanta |
| `mise run mcp:mcp01:smoke` / `mcp:claude` | Fumaça e contrato na `mcp01` com token / Claude Code com o token do `lab-hello-mcp01` |
| `mise run mcp:hello:test` / `ci` | Lint e testes unitários / reproduz o workflow `mcp-servers` inteiro (build, Trivy, fumaça, contrato) |

## Estrutura do repositório

```
infra-lab/
├── mise.toml                 # versões + tasks
├── .sops.yaml                # regras de criptografia (chaves públicas age)
├── .pre-commit-config.yaml   # hooks: lint, gitleaks, secrets cifrados
├── .github/workflows/ci.yml  # CI: mesmos controles do pre-commit
├── .github/workflows/mcp-servers.yml  # CI dos servidores MCP; na main publica a imagem no GHCR (ghcr.io/allanfers/mcp-*)
├── .actrc                    # imagem do runner do act (testar workflows localmente)
├── .mcp.json                 # servidores MCP do Claude Code (lab-hello local e lab-hello-mcp01)
├── apps/mcp-servers/         # código dos servidores MCP próprios (lab-hello: server.py, Dockerfile, compose, contrato) e scripts smoke.sh/mcp-curl.sh
├── secrets/                  # .env/.yaml cifrados com sops
├── iac/
│   ├── tofu/                 # modules/vm, envs/dev (envs/lab vazio), tofu.sh
│   └── ansible/              # projeto uv, roles/base, playbooks/site.yml, inventories/netbox.yml, run.sh
├── inventory/
│   ├── netbox/               # netbox-docker + override local, compose.sh
│   └── custom-db/            # MySQL: compose.yaml, schema/, compose.sh
├── targets/vm-images/        # script da imagem cloud
├── scripts/                  # backup.sh, backup-testar.sh
├── platform/                 # observability/ e k8s/ (vazios, fases futuras)
├── claude_web_project_brain/ # esta pasta
└── docs/                     # fundamentos, planos, manuais, fundamentos_para_estudo/, adr/
```

## Decisões já tomadas

- **libvirt/KVM direto**, sem Multipass nem Vagrant.
- **NetBox como inventário de mercado** e **MySQL com schema próprio** ao lado, para comparar os dois (o NetBox só suporta PostgreSQL).
- **Segredos no git, cifrados com sops + age**; consumidos por `sops exec-env` em wrappers. Backup cifrado só com age.
- **State do OpenTofu local e cifrado** pela criptografia nativa do OpenTofu.
- **Ansible em ambiente `uv` próprio**, não instalado pelo mise.
- **Terragrunt adiado**: variáveis e o wrapper cobrem a necessidade.
- **Fluxo de git**: GitHub Flow, branch curta `tipo/assunto`, PR com CI verde, merge com rebase; commit direto na `main` bloqueado por hook.
- **Versões fixadas em tudo** (ferramentas, imagens por digest, actions por SHA), depois do incidente do Trivy em 03/2026.
- **Token da API do NetBox sem validade**, por ser lab.
- **Observabilidade, Kubernetes e IA** ficam para fases seguintes, cada uma com plano próprio.
- **MCP remoto** com FastMCP, imagem por digest e contrato de tools testado; decisões M1–M7 em `docs/03.5-plano-implantacao-mcp-remoto/00-visao-geral.md`. CD por **entrega contínua** (o CI abre o PR de digest; merge e `mise run mcp:deploy` humanos): `docs/adr/0001-mcp-remoto.md`.

# Manual: subir e descer o lab

> Comandos para ligar e desligar o lab, inteiro ou por partes. Todos rodam da raiz do repositório,
> via `mise run` (as tasks estão em `mise.toml`). Os segredos vêm do sops e são decifrados só em memória.

## Visão geral
| Peça | O que é | Onde escuta | Depende de |
|---|---|---|---|
| NetBox | Inventário (fonte da verdade do tofu e do Ansible) | `127.0.0.1:8000` (web/API), `127.0.0.1:5432` (Postgres) | Docker |
| MySQL | Banco do schema próprio (`inventario`) | `127.0.0.1:3306` | Docker |
| VMs `app01`, `db01` | Alvos no libvirt, rede `lab-dev` (`10.10.10.0/24`) | `10.10.10.11`, `10.10.10.12` (SSH, usuário `ubuntu`) | libvirt; NetBox para tofu/Ansible |
| MCP `lab-hello` | Servidor MCP de estudo | `127.0.0.1:8100/mcp` | Docker |

**Ordem de subida:** NetBox → MySQL → VMs (→ MCP, se for usar). **Descida:** o inverso.

**Ligar/desligar não é criar/destruir.** `up`/`down` só ligam e desligam o que já existe: volumes e discos
ficam. Criar ou recriar a infraestrutura é `tofu apply` + Ansible (ver [`mudancas-de-infra.md`](mudancas-de-infra.md)).

## Lab inteiro
```bash
mise run lab:up        # NetBox, MySQL e liga as VMs (não roda tofu nem Ansible)
mise run lab:status    # containers do lab e estado das VMs
mise run lab:down      # desliga as VMs (ACPI, espera até 60 s cada), depois MySQL e NetBox
```
- Script: `scripts/lab.sh`. Para agir só em algumas VMs: `LAB_VMS="app01" mise run lab:up`.
- **O `lab:up`/`lab:down` não inclui o MCP `lab-hello`**: suba e desça à parte (ver abaixo).
- Aviso "VM não existe no libvirt": ela ainda não foi criada; rode o [primeiro provisionamento](#primeira-vez-ou-depois-de-destruir).
- Aviso "VM ainda ligada" no `down`: a VM recém-ligada ignora o ACPI durante o boot. Rode `lab:down` de novo
  (ou, último recurso, `virsh destroy <vm>`, que equivale a tirar da tomada).

Conferindo depois de subir:
```bash
mise run lab:status
curl -sI http://127.0.0.1:8000/login/ | head -1     # NetBox responde (pode levar ~1 min na primeira subida)
ssh -i ~/.ssh/lab_ed25519 ubuntu@10.10.10.11 true   # VM acessível
```

## Por ferramenta

### NetBox
```bash
mise run netbox:up              # docker compose up -d
mise run netbox:down            # docker compose down (mantém os dados)
mise run netbox ps              # qualquer subcomando do compose, com os segredos no ambiente
mise run netbox logs -f netbox  # logs
```
Containers: `netbox`, `netbox-worker`, `postgres`, `redis`, `redis-cache` (projeto `netbox`).
Suba o NetBox **antes** de `mise run tofu ...` e `mise run ansible ...`: o provider do tofu e o inventário
dinâmico do Ansible leem dele.

### MySQL (schema próprio)
```bash
mise run mysql:up               # docker compose up -d --wait (espera o healthcheck)
mise run mysql:down             # docker compose down (mantém os dados)
mise run mysql ps               # qualquer subcomando do compose
```
O `schema/*.sql` só roda na primeira subida (volume vazio). Para reaplicar do zero, **apagando os dados**:
`mise run mysql down -v && mise run mysql:up` (faça `mise run backup` antes).

### VMs (libvirt)
Ligar e desligar o que já existe:
```bash
virsh list --all                # estado de todas as VMs
virsh start app01               # liga
virsh shutdown app01            # desligamento limpo (ACPI)
virsh destroy app01             # força (só se o shutdown não funcionar)
```
A rede `lab-dev` tem `autostart`: sobe sozinha com o libvirt. Se estiver parada: `virsh net-start lab-dev`.

#### Primeira vez (ou depois de destruir)
```bash
mise run netbox:up                      # o tofu registra as VMs no NetBox
mise run vm:imagem                      # baixa e verifica a imagem base (uma vez)
mise run tofu dev plan -out=plan.tfplan # revise o plan!
mise run tofu dev apply plan.tfplan     # cria rede, discos e VMs (+ registro no NetBox)
mise run ansible ansible-inventory --graph   # confere o inventário dinâmico
mise run ansible:site                   # configura as VMs (playbooks/site.yml)
```

#### Destruir (só `dev`/`lab`)
```bash
mise run tofu dev plan -destroy         # veja o que vai sumir
mise run tofu dev destroy               # remove VMs, discos, rede e o registro no NetBox
```
Destruir apaga os discos das VMs. Elas não têm backup de propósito: a automação recria (ver
[`backup-e-recuperacao.md`](backup-e-recuperacao.md)).

### Ansible
Não tem "subir/descer": aplica configuração nas VMs **ligadas**, com o NetBox no ar.
```bash
mise run ansible ansible-playbook playbooks/site.yml --check --diff   # simula
mise run ansible:site                                                  # aplica em todas
```

### MCP `lab-hello`
```bash
mise run mcp:hello:up           # build + up, espera o healthcheck (127.0.0.1:8100)
mise run mcp:hello:smoke        # fumaça e contrato
mise run mcp:hello:logs         # logs
mise run mcp:hello:down         # para
```
O Claude Code acha o servidor pelo `.mcp.json` (`http://127.0.0.1:8100/mcp`, ou `MCP_LAB_HELLO_URL`).
Com ele parado, as tools `mcp__lab-hello__*` falham na conexão.

## Antes de desligar o notebook por muito tempo
```bash
mise run backup         # dump cifrado do NetBox e do MySQL + state do tofu em ~/backups
mise run mcp:hello:down
mise run lab:down
mise run lab:status     # tudo parado / "shut off"
```

## Problemas comuns
| Sintoma | Causa provável | O que fazer |
|---|---|---|
| `failed to get the data key` / erro do sops | Chave do age ausente | Ver [`segredos.md`](segredos.md) |
| `port is already allocated` | Outro processo na porta (8000, 3306, 5432, 8100) | `ss -ltnp \| grep <porta>` |
| tofu/Ansible falham ao falar com o NetBox | NetBox parado ou ainda iniciando | `mise run netbox:up`, espere a página de login responder |
| `virsh` não lista as VMs | URI errada (sessão de usuário) | Rode via `mise` (define `LIBVIRT_DEFAULT_URI=qemu:///system`) ou `virsh -c qemu:///system` |
| SSH recusado logo após ligar | VM ainda no boot / cloud-init | Espere ~30 s e tente de novo |

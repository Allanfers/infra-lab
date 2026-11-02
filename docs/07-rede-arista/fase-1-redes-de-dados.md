# Fase 1: redes de dados e segunda NIC das VMs

> Segunda fase da entrada dos switches Arista no lab: criar as redes isoladas rede-app e rede-db, dar a app01 e db01 uma NIC de dados em cada uma, registrar tudo no NetBox e configurar os endereços pelo Ansible. Destino: `docs/07-rede-arista/fase-1-redes-de-dados.md`. Conceitos em `docs/fundamentos_para_estudo/equipamentos-de-rede.md` (seções 5 e 9).

---

## 1. Resumo da fase

| Item | Valor |
|---|---|
| Objetivo | app01 com `10.20.1.11/24` em `br-sw1`, db01 com `10.20.2.12/24` em `br-sw2`, ambas com a rota `10.20.0.0/16` apontando para onde estará o switch. Tudo registrado no NetBox |
| O que ainda **não** funciona | app01 ↔ db01 pelo plano de dados: os switches só chegam na Fase 2 |
| Pré-requisitos | Fase 0 concluída; NetBox no ar |
| Decisões aplicadas | DR1 (2 NICs), DR2 (rotas), DR11 (Ansible configura a NIC), DR12 (IP vem do NetBox), DR13 (gateway = 1º host), DR14 (nome da interface), DR15 (prefixos no IPAM) |
| Branch | `feat/rede-fase-1` |
| Risco principal | O `tofu plan` pode propor **recriar** as VMs ao acrescentar uma NIC (passo 2.4) |

### 1.1 Estado ao fim da fase

```
 lab-dev 10.10.10.0/24 (inalterada)
   │enp1s0 .11            │enp1s0 .12
 ┌─┴─────┐              ┌─┴─────┐
 │ app01 │              │ db01  │
 └─┬─────┘              └─┬─────┘
   │NIC de dados .11      │NIC de dados .12
 br-sw1 (rede-app)      br-sw2 (rede-db)
 10.20.1.0/24           10.20.2.0/24
 sem IP no host         sem IP no host
 (ponta do ceos1 entra na Fase 2)   (ponta do ceos2 entra na Fase 2)
```

### 1.2 O que muda no repositório

```
iac/tofu/
├── modules/vm/            # + variável opcional nic_dados; + interface no domínio; + registro no NetBox
└── envs/dev/              # + redes rede-app e rede-db; + nic_dados em app01/db01; + prefixos no IPAM
iac/ansible/
├── inventories/netbox.yml # + interfaces: true
├── requirements.yml       # + ansible.utils (filtros de IP)
├── pyproject.toml         # + netaddr (dependência dos filtros de IP)
├── roles/rede_dados/      # nova role
└── playbooks/site.yml     # + role rede_dados nos grupos das VMs
```

### 1.3 Aviso sobre o provider do NetBox

Em 22/10/2026 saiu o **v6.0.0-rc.3** do provider `e-breuninger/netbox`, uma reescrita completa com mudanças incompatíveis (ex.: `netbox_interface` passa a se chamar `netbox_virtual_machine_interface`). O lab está fixado em **5.8.0**: mantenha assim durante todo este plano. Os nomes de recurso abaixo são os da série 5.x.

---

## 2. Seção A: passo a passo explicativo

### 2.1 Ver o que existe hoje

**Por quê:** para entender o que a fase acrescenta, primeiro é preciso ver as peças atuais.

```bash
virsh -c qemu:///system net-list --all
virsh -c qemu:///system net-dumpxml lab-dev
virsh -c qemu:///system domiflist app01
ip -br link show type bridge
ip -br addr show
```

| Comando | O que observar |
|---|---|
| `net-list --all` | Redes libvirt definidas e se estão ativas e com autostart |
| `net-dumpxml lab-dev` | O XML da rede atual: `<forward mode='nat'>`, `<bridge name='virbrN'>`, `<ip address='10.10.10.1'>` com `<dhcp>` |
| `domiflist app01` | Hoje uma única interface: tipo `network`, origem `lab-dev`, modelo `virtio`, MAC `52:54:00:0a:0a:0b` |
| `ip -br link show type bridge` | `virbrN` (libvirt), `docker0` e `br-<id>` (Docker) |
| `ip -br addr show` | Quais bridges têm IP no host (todas as atuais têm) |

### 2.2 (Exploratório) Criar uma rede isolada à mão e desfazer

**Por quê:** ver o objeto que o OpenTofu vai criar, antes de declará-lo em código. Este passo é **descartável**: no fim, a rede é apagada, para que o OpenTofu seja o único dono dela.

Crie `/tmp/rede-app.xml`:

```xml
<network>
  <name>rede-app</name>
  <bridge name='br-sw1' stp='off' delay='0'/>
</network>
```

O que **falta** de propósito, comparado com o XML da `lab-dev`:

| Elemento ausente | Efeito da ausência |
|---|---|
| `<forward>` | Rede **isolada**: o libvirt não cria NAT nem rota para fora |
| `<ip>` | A bridge não recebe IP no host e o libvirt não sobe o dnsmasq (sem DHCP, sem DNS) |

```bash
virsh -c qemu:///system net-define /tmp/rede-app.xml
virsh -c qemu:///system net-start rede-app
ip -br addr show br-sw1          # esperado: br-sw1 UP (ou UNKNOWN), sem endereço IPv4
virsh -c qemu:///system net-destroy rede-app
virsh -c qemu:///system net-undefine rede-app
```

`net-destroy` para a rede e `net-undefine` apaga a definição. Depois deles, `ip link show br-sw1` deve dizer que a interface não existe.

### 2.3 Declarar as redes no OpenTofu

**Por quê:** as redes passam a ser estado desejado em código, com `plan` antes de cada mudança.

Em `iac/tofu/envs/dev/` (onde a `lab-dev` estiver declarada, se estiver), acrescente as duas redes. Rascunho no formato da série 0.9 do provider `dmacvicar/libvirt`:

```hcl
# Redes de dados do lab de rede: isoladas, sem IP no host e sem DHCP.
# O único caminho L3 entre elas passa pelos switches (Fase 2).
resource "libvirt_network" "rede_app" {
  name      = "rede-app"
  autostart = true
  bridge = {
    name = "br-sw1"
    stp  = "off"
  }
}

resource "libvirt_network" "rede_db" {
  name      = "rede-db"
  autostart = true
  bridge = {
    name = "br-sw2"
    stp  = "off"
  }
}
```

**[verificar]** o schema exato na versão 0.9.9: a série 0.9 gera o schema a partir do XML do libvirt, e objetos aninhados usam a sintaxe de atributo (`bridge = { … }`). Confirme com:

```bash
cd iac/tofu/envs/dev
tofu providers schema -json | jq '.provider_schemas[].resource_schemas.libvirt_network.block.attributes | keys'
```

Se a `lab-dev` já estiver em código, copie o formato dela e só remova `forward` e `ips`.

```bash
mise run tofu dev plan
```

**Saída esperada:** `Plan: 2 to add, 0 to change, 0 to destroy`. Se aparecer qualquer `change` ou `destroy` em recursos existentes, pare e entenda o motivo antes de seguir.

```bash
mise run tofu dev apply
ip -br addr show br-sw1 br-sw2    # as duas, sem IPv4
virsh -c qemu:///system net-list --all
```

### 2.4 Acrescentar a NIC de dados às VMs

**Por quê:** cada VM ganha uma segunda placa, ligada à bridge do seu switch.

**MACs** (regra do lab: os três últimos octetos do MAC são os três últimos octetos do IP, em hexadecimal):

| VM | IP de dados | Octetos | MAC |
|---|---|---|---|
| app01 | `10.20.1.11` | 20, 1, 11 → `14`, `01`, `0b` | `52:54:00:14:01:0b` |
| db01 | `10.20.2.12` | 20, 2, 12 → `14`, `02`, `0c` | `52:54:00:14:02:0c` |

No módulo `iac/tofu/modules/vm/`, acrescente uma variável opcional (VMs que não a declararem continuam como estão):

```hcl
variable "nic_dados" {
  description = "NIC de dados opcional: rede libvirt, IP com prefixo e nome da interface no NetBox."
  type = object({
    rede     = string   # ex.: "rede-app"
    ip       = string   # ex.: "10.20.1.11"
    prefixo  = number   # ex.: 24
    nome     = string   # nome da interface dentro da VM (DR14), ex.: "enp2s0"
  })
  default = null
}

locals {
  # Mesma regra de MAC da NIC de gerência: 52:54:00 + 3 últimos octetos do IP em hexadecimal.
  nic_dados_mac = var.nic_dados == null ? null : format(
    "52:54:00:%02x:%02x:%02x",
    tonumber(split(".", var.nic_dados.ip)[1]),
    tonumber(split(".", var.nic_dados.ip)[2]),
    tonumber(split(".", var.nic_dados.ip)[3]),
  )
}
```

No `libvirt_domain` do módulo, a lista de interfaces passa a incluir a NIC de dados quando ela existir. Rascunho (formato 0.9; **[verificar]** os nomes `mac` e `model` contra a forma como o módulo já declara a `enp1s0`):

```hcl
interfaces = concat(
  [
    # interface de gerência existente (enp1s0): manter como está hoje
  ],
  var.nic_dados == null ? [] : [{
    type   = "network"
    source = { network = var.nic_dados.rede }
    mac    = { address = local.nic_dados_mac }
    model  = { type = "virtio" }
  }]
)
```

Em `envs/dev/`, passe a variável para as duas VMs:

```hcl
nic_dados = { rede = "rede-app", ip = "10.20.1.11", prefixo = 24, nome = "enp2s0" }   # app01
nic_dados = { rede = "rede-db",  ip = "10.20.2.12", prefixo = 24, nome = "enp2s0" }   # db01
```

O nome `enp2s0` é um palpite até o passo 2.5 (DR14). Ele só é usado no NetBox, e corrigir depois é uma mudança simples.

```bash
mise run tofu dev plan
```

**Leia o plano com atenção.** Há duas possibilidades:

| O plano mostra | Significado | O que fazer |
|---|---|---|
| `~ update in-place` no `libvirt_domain` | A NIC é acrescentada à VM existente | Seguir com o `apply` |
| `-/+ destroy and then create replacement` | A VM será **recriada** | Ver as consequências abaixo antes do `apply` |

Consequências de recriar as VMs no lab:

- cloud-init roda de novo (usuário, chave SSH, pacotes);
- a chave de host SSH muda: remova as linhas antigas com `ssh-keygen -R 10.10.10.11` e `ssh-keygen -R 10.10.10.12`;
- os objetos das VMs no NetBox são recriados (IDs novos);
- o `mise run ansible:site` precisa rodar de novo (role `base`).

Como as VMs do lab são descartáveis, recriar é aceitável; só não deve ser uma surpresa.

```bash
mise run tofu dev apply
virsh -c qemu:///system domiflist app01
ip -br link show master br-sw1
```

**Saída esperada:** `domiflist` mostra duas interfaces (origens `lab-dev` e `rede-app`), e `br-sw1` tem uma porta `vnetN`, que é a tap da NIC de dados de app01.

### 2.5 Descobrir o nome real da NIC de dados (DR14)

```bash
ssh <usuario>@10.10.10.11 'ip -br link'
```

**Saída esperada:** `enp1s0` (gerência, UP, com IP) e uma segunda interface **DOWN** e sem IP, com MAC `52:54:00:14:01:0b`. O nome dela é o que vale.

Se o nome for diferente de `enp2s0`, corrija `nome` nos dois `nic_dados` e rode `plan`/`apply` de novo (só o objeto do NetBox muda).

Por que a interface está DOWN e sem IP: a configuração de rede do cloud-init só foi gerada para a `enp1s0` no primeiro boot. Quem configura a NIC de dados é o Ansible (DR11, passo 2.8).

### 2.6 Registrar no NetBox (OpenTofu)

**Por quê:** o NetBox é a fonte de onde o Ansible vai tirar o IP (DR12). Siga o mesmo padrão que o módulo já usa para a `enp1s0`.

Rascunho (provider `e-breuninger/netbox` 5.8.0; o nome do recurso da VM no módulo pode ser outro):

```hcl
resource "netbox_interface" "dados" {
  count              = var.nic_dados == null ? 0 : 1
  name               = var.nic_dados.nome
  virtual_machine_id = netbox_virtual_machine.this.id
  description        = "NIC de dados (${var.nic_dados.rede})"
}

resource "netbox_mac_address" "dados" {
  count                        = var.nic_dados == null ? 0 : 1
  mac_address                  = local.nic_dados_mac
  virtual_machine_interface_id = netbox_interface.dados[0].id
}

resource "netbox_ip_address" "dados" {
  count                        = var.nic_dados == null ? 0 : 1
  ip_address                   = "${var.nic_dados.ip}/${var.nic_dados.prefixo}"
  status                       = "active"
  virtual_machine_interface_id = netbox_interface.dados[0].id
}
```

**Não** use esse IP como IP primário: o primário continua sendo o de gerência (`10.10.10.x`), porque é por ele que o Ansible conecta.

Prefixos do IPAM (DR15), em `envs/dev/`:

```hcl
locals {
  prefixos_rede = {
    "10.10.20.0/24"  = "Gerência dos switches (containerlab)"
    "10.20.1.0/24"   = "rede-app: app01 atrás do ceos1"
    "10.20.2.0/24"   = "rede-db: db01 atrás do ceos2"
    "10.20.254.0/24" = "Loopbacks dos switches"
    "10.20.255.0/31" = "Enlace ceos1 Ethernet1 - ceos2 Ethernet1"
  }
}

resource "netbox_prefix" "rede" {
  for_each    = local.prefixos_rede
  prefix      = each.key
  status      = "active"
  description = each.value
}
```

**[verificar]** os atributos de `netbox_interface`, `netbox_mac_address`, `netbox_ip_address` e `netbox_prefix` na doc da 5.8.0 no registry. Se o módulo atual registra o MAC de outro jeito (atributo da interface em vez de `netbox_mac_address`), siga o jeito atual.

```bash
mise run tofu dev plan      # esperado: só criações no NetBox (interfaces, MACs, IPs, prefixos)
mise run tofu dev apply
```

No NetBox (`http://127.0.0.1:8000`): **Virtualization → Virtual Machines → app01 → Interfaces** mostra `enp1s0` e a NIC de dados com `10.20.1.11/24`; **IPAM → Prefixes** mostra os cinco prefixos.

### 2.7 Expor as interfaces no inventário do Ansible

**Por quê:** por padrão, o plugin de inventário do NetBox não traz as interfaces. A opção `interfaces: true` acrescenta a informação de interfaces (e os IPs delas) às variáveis de cada host.

Em `iac/ansible/inventories/netbox.yml`, acrescente:

```yaml
interfaces: true
```

Confira o que chega para app01 (pelo mesmo wrapper que já injeta o token do NetBox; se o `run.sh` só aceitar playbook, acrescente a ele um subcomando para `ansible-inventory`):

```bash
ansible-inventory -i inventories/netbox.yml --host app01 | jq '.interfaces'
```

**Saída esperada:** uma lista com as duas interfaces; a de dados com um item em `ip_addresses` cujo `address` é `10.20.1.11/24`. **[verificar]** os nomes exatos das chaves (`interfaces`, `ip_addresses`, `address`) nessa saída: a role do passo 2.8 depende deles.

### 2.8 Role `rede_dados`

**Por quê:** a role transforma o dado do NetBox (IP da interface de dados) em configuração na VM (arquivo do netplan), de forma idempotente.

**Dependências:** os filtros `ansible.utils.ipaddr` e `ansible.utils.nthhost` precisam da coleção `ansible.utils` e da biblioteca Python `netaddr` no ambiente uv do Ansible:

```yaml
# iac/ansible/requirements.yml (acrescentar; fixar a versão instalada)
collections:
  - name: ansible.utils
    version: "<versão>"
```

```bash
cd iac/ansible
uv add netaddr
ansible-galaxy collection install -r requirements.yml
```

Estrutura:

```
roles/rede_dados/
├── defaults/main.yml
├── tasks/main.yml
├── templates/60-dados.yaml.j2
└── handlers/main.yml
```

`defaults/main.yml`:

```yaml
# Nome da interface de dados na VM e no NetBox (DR14).
rede_dados_interface: "enp2s0"
# Bloco do plano de dados inteiro: uma única rota cobre tudo atrás dos switches (DR2).
rede_dados_bloco: "10.20.0.0/16"
rede_dados_arquivo: "/etc/netplan/60-dados.yaml"
```

`tasks/main.yml`:

```yaml
- name: Localizar a interface de dados nos dados vindos do NetBox
  ansible.builtin.set_fact:
    rede_dados_if: >-
      {{ interfaces | default([])
         | selectattr('name', 'equalto', rede_dados_interface)
         | list | first | default(None) }}

- name: Configurar a NIC de dados (só em hosts que têm IP de dados no NetBox)
  when:
    - rede_dados_if is not none
    - rede_dados_if.ip_addresses | default([]) | length > 0
  block:
    - name: Ler o endereço (CIDR) e calcular o gateway (1º host do prefixo, DR13)
      ansible.builtin.set_fact:
        rede_dados_cidr: "{{ rede_dados_if.ip_addresses[0].address }}"
        rede_dados_gw: >-
          {{ rede_dados_if.ip_addresses[0].address
             | ansible.utils.ipaddr('network/prefix')
             | ansible.utils.nthhost(1) }}

    - name: Calcular o MAC pela regra do lab (52:54:00 + 3 últimos octetos do IP)
      ansible.builtin.set_fact:
        rede_dados_mac: >-
          {{ '52:54:00:%02x:%02x:%02x' | format(
               (rede_dados_cidr | ansible.utils.ipaddr('address')).split('.')[1] | int,
               (rede_dados_cidr | ansible.utils.ipaddr('address')).split('.')[2] | int,
               (rede_dados_cidr | ansible.utils.ipaddr('address')).split('.')[3] | int) }}

    - name: Conferir que o MAC calculado existe na VM
      ansible.builtin.assert:
        that:
          # cada interface aparece em ansible_facts como um dicionário com a chave macaddress
          - rede_dados_mac in (ansible_facts | dict2items | map(attribute='value')
                               | selectattr('macaddress', 'defined')
                               | map(attribute='macaddress') | list)
        fail_msg: "Nenhuma interface com MAC {{ rede_dados_mac }}: a NIC de dados existe na VM?"

    - name: Escrever a configuração do netplan da NIC de dados
      ansible.builtin.template:
        src: 60-dados.yaml.j2
        dest: "{{ rede_dados_arquivo }}"
        owner: root
        group: root
        mode: "0600"
      become: true
      notify: Aplicar netplan
```

`templates/60-dados.yaml.j2`:

```yaml
# {{ ansible_managed }}
# NIC de dados: casada por MAC, sem rota default; só o bloco 10.20.0.0/16 vai pelo switch.
network:
  version: 2
  ethernets:
    dados:
      match:
        macaddress: "{{ rede_dados_mac }}"
      addresses:
        - "{{ rede_dados_cidr }}"
      routes:
        - to: "{{ rede_dados_bloco }}"
          via: "{{ rede_dados_gw }}"
```

`handlers/main.yml`:

```yaml
- name: Aplicar netplan
  ansible.builtin.command: netplan apply
  become: true
  changed_when: true
```

Decisões embutidas na role:

| Escolha | Motivo |
|---|---|
| Casar a interface **por MAC** | O MAC é determinístico (regra do lab); o nome da interface depende do hardware virtual |
| Sem `set-name` | A interface mantém o nome do kernel, o mesmo registrado no NetBox |
| Sem rota default na NIC de dados | A default continua pela gerência (apt, internet); só `10.20.0.0/16` vai para o switch (DR2) |
| Arquivo `0600` | O netplan avisa quando o arquivo de configuração é legível por todos |
| `assert` do MAC | Falha cedo e com mensagem clara se a NIC não existir |

Em `playbooks/site.yml`, inclua a role nos grupos das VMs (os grupos que já vêm das tags `role-*`):

```yaml
- name: VMs do lab
  hosts: <grupo das VMs que já existe no site.yml>
  roles:
    - base
    - rede_dados
```

### 2.9 Executar e conferir idempotência

```bash
mise run ansible:site
mise run ansible:site     # segunda vez
```

**Saída esperada:** na primeira execução, `changed` na task do template e no handler para app01 e db01. Na segunda, **`changed=0`** na role `rede_dados`. Se a segunda execução mostrar `changed`, a role não é idempotente: compare o arquivo gerado nas duas rodadas.

### 2.10 Verificar nas VMs

```bash
ssh <usuario>@10.10.10.11 'ip -br addr; ip route; ip route get 10.20.2.12'
```

**Saída esperada em app01:**

```
enp1s0   UP   10.10.10.11/24 ...
enp2s0   UP   10.20.1.11/24 ...
default via 10.10.10.1 dev enp1s0 ...
10.20.0.0/16 via 10.20.1.1 dev enp2s0 ...
10.20.1.0/24 dev enp2s0 proto kernel scope link src 10.20.1.11
10.20.2.12 via 10.20.1.1 dev enp2s0 src 10.20.1.11 ...
```

A última linha mostra a decisão da tabela de rotas: o destino db01 sai pela NIC de dados rumo a `10.20.1.1`, que ainda não existe. Um `ping 10.20.2.12` **deve falhar** nesta fase. É o comportamento correto: o switch chega na Fase 2.

---

## 3. Seção B: caminho automatizado

Com o código dos passos 2.3 a 2.8 já no repositório, a fase inteira vira uma task.

### 3.1 Script de verificação `targets/network/verificar-fase1.sh`

```bash
#!/usr/bin/env bash
# Verificação da Fase 1: bridges sem IP, taps das VMs nas bridges certas.
set -euo pipefail
falha(){ printf '  [FALHA] %s\n' "$*" >&2; exit 1; }
ok(){ printf '  [ok] %s\n' "$*"; }

for par in "br-sw1:app01" "br-sw2:db01"; do
  br="${par%%:*}"; vm="${par##*:}"
  ip link show "$br" >/dev/null 2>&1 || falha "$br não existe"
  [[ -z "$(ip -4 -br addr show "$br" | awk '{print $3}')" ]] && ok "$br sem IPv4 no host" || falha "$br tem IPv4 no host"
  # domiflist: colunas Interface, Type, Source, Model, MAC; a NIC de dados tem origem rede-app ou rede-db
  tap="$(virsh -c qemu:///system domiflist "$vm" | awk '$3 ~ /^rede-/ {print $1}')"
  [[ -n "$tap" ]] || falha "$vm sem interface em rede de dados"
  ip -br link show master "$br" | grep -q "^${tap}" && ok "$vm ($tap) plugada em $br" || falha "$tap fora de $br"
done
```

A verificação dentro das VMs fica num playbook (seção 3.2), porque o acesso a elas já passa pelo Ansible.

### 3.2 Playbook `iac/ansible/playbooks/verificar-rede.yml` (parte da Fase 1)

```yaml
# Verificação do plano de dados nas VMs. A Fase 2 acrescenta os testes através dos switches.
- name: Verificar NIC de dados e rotas
  hosts: <grupo das VMs>
  gather_facts: true
  vars:
    esperado:
      app01: { ip: "10.20.1.11", gw: "10.20.1.1" }
      db01:  { ip: "10.20.2.12", gw: "10.20.2.1" }
  tasks:
    - name: Rota para o bloco de dados
      ansible.builtin.command: ip route show 10.20.0.0/16
      register: rota
      changed_when: false

    - name: Conferir IP de dados e gateway
      ansible.builtin.assert:
        that:
          - esperado[inventory_hostname].ip in (ansible_facts.all_ipv4_addresses)
          - ("via " ~ esperado[inventory_hostname].gw) in rota.stdout
        success_msg: "{{ inventory_hostname }}: IP e rota corretos"
```

### 3.3 Tasks do mise

```toml
[tasks."rede:fase1"]
description = "Fase 1: redes de dados, NIC das VMs, registro no NetBox e configuração pelo Ansible"
run = [
  "mise run tofu dev apply",          # interativo: mostra o plano e pede confirmação
  "mise run ansible:site",
  "targets/network/verificar-fase1.sh",
  "mise run ansible:verificar-rede",
]

[tasks."ansible:verificar-rede"]
description = "Roda o playbook de verificação do plano de dados"
run = "iac/ansible/run.sh playbooks/verificar-rede.yml"
```

**[verificar]** como o `run.sh` recebe o playbook (argumento posicional, variável): ajuste a task ao formato atual dele.

O `apply` continua **interativo** de propósito: o manual `mudancas-de-infra.md` exige ler o plano, e nesta fase o plano pode propor recriar VMs.

### 3.4 Uso

```bash
mise run rede:fase1
```

**Saída esperada:** o plano do OpenTofu (confirmar com `yes`), o resumo do Ansible, quatro linhas `[ok]` do script e duas mensagens de sucesso do playbook.

---

## 4. Critério de aceite

- [ ] `br-sw1` e `br-sw2` existem, sem IPv4 no host, com autostart
- [ ] `virsh domiflist` mostra duas interfaces em app01 e em db01
- [ ] NetBox: interface de dados com IP em app01 e db01; cinco prefixos no IPAM
- [ ] Nas VMs: IP de dados, rota `10.20.0.0/16 via 10.20.x.1`, default ainda pela `enp1s0`
- [ ] Segunda execução do Ansible com `changed=0` na role `rede_dados`
- [ ] `mise run rede:fase1` passa do começo ao fim; CI verde

---

## 5. Como desfazer

Em ordem inversa à criação:

1. Remover a configuração das VMs: acrescente à role uma variável `rede_dados_estado: absent` que apaga `{{ rede_dados_arquivo }}` e aplica o netplan; rode o Ansible.
2. Retirar `nic_dados` de app01 e db01 em `envs/dev/`: `plan` deve mostrar a remoção da interface (ou a recriação da VM) e dos objetos do NetBox.
3. Remover as redes `rede_app`, `rede_db` e os prefixos: `plan` mostra `2 to destroy` + prefixos.
4. Conferir: `ip link show br-sw1` → "does not exist".

---

## 6. Problemas comuns

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| `apply` falha ao criar a rede: bridge já existe | Restou a rede do passo 2.2 | `virsh net-destroy rede-app; virsh net-undefine rede-app` |
| Plano quer recriar VMs | Mudança na lista de interfaces força substituição no provider | Aceitar (VMs descartáveis) ou investigar no changelog do provider |
| `ip_addresses` vazio no inventário | Falta `interfaces: true` ou o IP não está atribuído à interface | Conferir no NetBox se o IP aparece **na interface**, não solto |
| Erro `netaddr` no filtro `ipaddr` | Biblioteca ausente no ambiente uv | `uv add netaddr` |
| `assert` do MAC falha | NIC de dados não existe na VM ou MAC diferente | `virsh domiflist <vm>` e comparar com a tabela do passo 2.4 |
| NIC de dados sobe mas sem IP | Arquivo do netplan não casou com o MAC | `sudo netplan get` na VM; conferir o MAC no arquivo |
| Perda de acesso SSH após `netplan apply` | O arquivo novo afetou a `enp1s0` | Não deve acontecer (casamento por MAC); acessar pelo console: `virsh console app01` |

---

## 7. Registro de execução

| Data | Passo | Resultado | Observações |
|---|---|---|---|
| | 2.3 | | |
| | 2.4 | | in-place ou recriação? |
| | 2.5 | | nome real da NIC de dados = … |
| | 2.9 | | |

---

## 8. Fontes

- Provider `dmacvicar/libvirt`, repositório e notas da série 0.9 (schema gerado a partir do XML do libvirt): https://github.com/dmacvicar/terraform-provider-libvirt
- Provider libvirt 0.9.8, recurso Network (espelho no Pulumi Registry, 31/05/2026): https://www.pulumi.com/registry/packages/libvirt/api-docs/network/
- Provider netbox 5.7.0, recurso Interface de VM (espelho no Pulumi Registry, 15/07/2026): https://www.pulumi.com/registry/packages/netbox/api-docs/interface/
- Provider netbox, IpAddress (atribuição a interface de VM): https://www.pulumi.com/registry/packages/netbox/api-docs/ipaddress/
- Provider netbox, MacAddress: https://www.pulumi.com/registry/packages/netbox/api-docs/macaddress/
- Provider netbox v6.0.0-rc.3 (reescrita, mudanças incompatíveis, 22/10/2026): https://newreleases.io/project/github/e-breuninger/terraform-provider-netbox/release/v6.0.0-rc.3
- Plugin de inventário `netbox.netbox.nb_inventory` (opção `interfaces`): https://docs.ansible.com/ansible/latest/collections/netbox/netbox/nb_inventory_inventory.html
- libvirt, formato XML de redes: https://libvirt.org/formatnetwork.html

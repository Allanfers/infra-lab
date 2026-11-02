# Fase 3: switches no NetBox e configuração pelo Ansible

> Quarta fase da entrada dos switches Arista no lab: modelar ceos1 e ceos2 no NetBox (DCIM) pelo OpenTofu e passar a configuração Day 1 dos switches para o Ansible, lendo o NetBox. A startup-config fica só com o Day 0. Destino: `docs/07-rede-arista/fase-3-netbox-e-ansible.md`. Conceitos em `docs/fundamentos_para_estudo/equipamentos-de-rede.md` (seções 7, 8 e 10).

---

## 1. Resumo da fase

| Item | Valor |
|---|---|
| Objetivo | O NetBox passa a ser a **intenção** da rede: mudar um endereço ou uma descrição no NetBox e rodar o Ansible muda o switch. A `startup-config` do repositório só torna o switch alcançável |
| Pré-requisitos | Fases 0, 1 e 2 concluídas |
| **Bloqueio** | **DR6 (conexões) precisa estar decidida** antes de começar (seção 1.2) |
| Decisões aplicadas | DR16 (OpenTofu registra os switches), DR17 (Day 0 na startup-config, Day 1 no Ansible) e as novas DR18 e DR19 (seção 1.3) |
| Branch | `feat/rede-fase-3` |
| Mudança de conceito | Nas VMs, **quem cria registra**. Nos switches, a partir daqui, **o NetBox manda** e o Ansible faz o equipamento obedecer |

### 1.1 Fluxo ao fim da fase

```
 OpenTofu (código .tf) ──registra──▶ NetBox
                                       │  devices, interfaces, IPs, VRF MGMT,
                                       │  IP primário, config context (rotas)
                                       │  [+ cabos, conforme DR6]
                                       ▼
 Ansible ◀──inventário dinâmico (devices de plataforma eos + VMs)
    │
    ├── eos_bootstrap.yml ──(admin/admin, Day 0)──▶ cria o usuário de automação
    └── site.yml / role eos_base ──eAPI (httpapi)──▶ ceos1, ceos2
                                                     hostname, interfaces L3,
                                                     loopback, rotas estáticas
 containerlab ──(startup-config Day 0: gerência + usuário de bootstrap)──▶ ceos1, ceos2
```

### 1.2 O que a DR6 muda nesta fase

DR6 ainda está **aberta** (decisão adiada). Ela precisa ser tomada no passo 2.1. Para orientar a escolha, o efeito de cada opção nesta fase:

| Opção da DR6 | Onde os cabos são declarados | O que esta fase faz com os cabos |
|---|---|---|
| **(a)** `lab.clab.yml` à mão + bridges pelo OpenTofu | `lab.clab.yml` | Opcional: registrar cabos no NetBox só como documentação e validar com LLDP (passo 2.10) |
| **(b)** cabos no NetBox, `lab.clab.yml` gerado | NetBox (via OpenTofu) | Registrar os cabos (passo 2.3) e criar um gerador NetBox → `lab.clab.yml` (passo 2.11) |
| **(c)** outra fonte única (arquivo de dados no repo) | Arquivo de dados | Gerar a partir dele o `lab.clab.yml` e o código/dados do OpenTofu; registrar cabos no NetBox |

Os passos marcados **[DR6]** dependem dessa resposta; os demais valem para qualquer opção.

### 1.3 Decisões novas desta fase

| # | Decisão | Opções | Recomendação e motivo | Status |
|---|---|---|---|---|
| DR18 | Onde ficam as rotas estáticas da linha de base | **Config context do NetBox** · plugin de roteamento do NetBox · variáveis do Ansible no repo | Config context: fica no NetBox (fonte única), sem instalar plugin. O NetBox não tem modelo nativo de rota estática | Recomendada |
| DR19 | Credenciais da automação | **Usuário `admin/admin` só como bootstrap (Day 0) + usuário `automacao` com senha no sops (Day 1)** · usuário de automação já na startup-config | Pôr o usuário de automação na startup-config colocaria o hash da senha dele no git. Com bootstrap, o git só tem o hash da senha padrão pública | Recomendada |

### 1.4 O que muda no repositório

```
iac/tofu/envs/dev/rede.tf                     # NetBox: fabricante, plataforma, tipo, função, VRF, devices,
                                              # interfaces, IPs, IP primário, config context [+ cabos: DR6]
secrets/network.env                           # cifrado: credenciais de bootstrap e de automação
iac/ansible/
├── requirements.yml                          # + arista.eos, ansible.netcommon (versões fixadas)
├── inventories/netbox.yml                    # + devices de plataforma eos, config_context
├── inventories/group_vars/platforms_eos.yml  # conexão httpapi (nome do grupo: verificar)
├── playbooks/eos_bootstrap.yml               # cria o usuário de automação com a credencial de bootstrap
├── playbooks/site.yml                        # + play dos switches
├── roles/eos_base/                           # Day 1 dos switches a partir do NetBox
└── run.sh                                    # + carregar secrets/network.env
targets/network/configs/ceos{1,2}.cfg         # reduzidas ao Day 0
```

### 1.5 Aviso sobre o provider do NetBox

O provider `e-breuninger/netbox` está fixado em **5.8.0**. A série 6.0 (release candidate desde 22/10/2026) é uma reescrita com mudanças incompatíveis: entre outras, `netbox_device_primary_ip` foi fundido em `netbox_primary_ip` e os atributos de `netbox_cable` mudaram. Não atualize durante este plano.

---

## 2. Seção A: passo a passo explicativo

### 2.1 Decidir DR6, DR18 e DR19

Registre as três decisões em `docs/07-plano-implementacao-rede-arista.md` (tabela de pontos de decisão) antes de escrever código. As seções seguintes assumem DR18 e DR19 conforme recomendado.

### 2.2 Modelar os switches no NetBox (OpenTofu)

**Por quê:** os switches passam a existir no NetBox com o modelo DCIM, e o código `.tf` é o estado desejado desse registro.

Crie `iac/tofu/envs/dev/rede.tf`. Rascunho para o provider 5.8.0; **[verificar]** cada atributo na doc da versão (registry), especialmente `netbox_device_interface` (`type`, `mgmt_only`) e `netbox_ip_address` (`device_interface_id`, `vrf_id`):

```hcl
# Switches do lab de rede no NetBox (DCIM). O NetBox é a intenção; o Ansible aplica (Fase 3).

locals {
  switches = {
    ceos1 = {
      mgmt     = "10.10.20.11/24"
      loopback = "10.20.254.1/32"
      et1      = { ip = "10.20.255.0/31", descricao = "p2p ceos2:Ethernet1" }
      et2      = { ip = "10.20.1.1/24",   descricao = "rede-app app01" }
      rotas    = [
        { destino = "10.20.2.0/24",   proximo = "10.20.255.1" },
        { destino = "10.20.254.2/32", proximo = "10.20.255.1" },
      ]
    }
    ceos2 = {
      mgmt     = "10.10.20.12/24"
      loopback = "10.20.254.2/32"
      et1      = { ip = "10.20.255.1/31", descricao = "p2p ceos1:Ethernet1" }
      et2      = { ip = "10.20.2.1/24",   descricao = "rede-db db01" }
      rotas    = [
        { destino = "10.20.1.0/24",   proximo = "10.20.255.0" },
        { destino = "10.20.254.1/32", proximo = "10.20.255.0" },
      ]
    }
  }
}

resource "netbox_manufacturer" "arista" {
  name = "Arista"
}

resource "netbox_platform" "eos" {
  name            = "eos"
  slug            = "eos"
  manufacturer_id = netbox_manufacturer.arista.id
}

resource "netbox_device_type" "ceos_lab" {
  model           = "cEOS-lab"
  manufacturer_id = netbox_manufacturer.arista.id
}

resource "netbox_device_role" "roteador_lab" {
  name      = "roteador-lab"
  color_hex = "2f6eb5"
}

resource "netbox_vrf" "mgmt" {
  name = "MGMT"
}

resource "netbox_device" "sw" {
  for_each       = local.switches
  name           = each.key
  device_type_id = netbox_device_type.ceos_lab.id
  role_id        = netbox_device_role.roteador_lab.id
  platform_id    = netbox_platform.eos.id
  site_id        = <site já usado pelo cluster das VMs>
  tags           = ["opentofu"]
}
```

Interfaces e IPs (um bloco por interface, para ficar legível):

```hcl
resource "netbox_device_interface" "mgmt" {
  for_each  = local.switches
  name      = "Management0"
  device_id = netbox_device.sw[each.key].id
  type      = "1000base-t"
  mgmt_only = true
}

resource "netbox_device_interface" "lo0" {
  for_each  = local.switches
  name      = "Loopback0"
  device_id = netbox_device.sw[each.key].id
  type      = "virtual"
  description = "router-id"
}

resource "netbox_device_interface" "et1" {
  for_each    = local.switches
  name        = "Ethernet1"
  device_id   = netbox_device.sw[each.key].id
  type        = "1000base-t"
  description = each.value.et1.descricao
}

resource "netbox_device_interface" "et2" {
  for_each    = local.switches
  name        = "Ethernet2"
  device_id   = netbox_device.sw[each.key].id
  type        = "1000base-t"
  description = each.value.et2.descricao
}

resource "netbox_ip_address" "mgmt" {
  for_each            = local.switches
  ip_address          = each.value.mgmt
  status              = "active"
  vrf_id              = netbox_vrf.mgmt.id
  device_interface_id = netbox_device_interface.mgmt[each.key].id
}

resource "netbox_ip_address" "lo0" {
  for_each            = local.switches
  ip_address          = each.value.loopback
  status              = "active"
  device_interface_id = netbox_device_interface.lo0[each.key].id
}

resource "netbox_ip_address" "et1" {
  for_each            = local.switches
  ip_address          = each.value.et1.ip
  status              = "active"
  device_interface_id = netbox_device_interface.et1[each.key].id
}

resource "netbox_ip_address" "et2" {
  for_each            = local.switches
  ip_address          = each.value.et2.ip
  status              = "active"
  device_interface_id = netbox_device_interface.et2[each.key].id
}

# IP primário = gerência: é por ele que o Ansible conecta (ansible_host).
resource "netbox_device_primary_ip" "sw" {
  for_each      = local.switches
  device_id     = netbox_device.sw[each.key].id
  ip_address_id = netbox_ip_address.mgmt[each.key].id
}
```

| Escolha | Motivo |
|---|---|
| `type = "1000base-t"` nas Ethernet | O NetBox exige um tipo físico; no cEOS a interface é um veth e o tipo é só documental |
| `mgmt_only = true` na `Management0` | Marca a interface como de gerência; a role do Ansible a ignora |
| IP de gerência na VRF `MGMT` do NetBox | Espelha a VRF do switch; o mesmo prefixo poderia existir em outra VRF sem conflito |
| IP primário = gerência | O plugin de inventário usa o IP primário como `ansible_host` |

**Rotas estáticas no config context (DR18).** O config context é um JSON associado ao device. **[verificar]** qual mecanismo o provider 5.8.0 oferece: um recurso `netbox_config_context` (com atribuição a devices) ou um atributo de contexto local no próprio `netbox_device`. Conteúdo esperado, por switch:

```json
{
  "rotas_estaticas": [
    { "destino": "10.20.2.0/24",   "proximo": "10.20.255.1" },
    { "destino": "10.20.254.2/32", "proximo": "10.20.255.1" }
  ]
}
```

Em HCL, gerado de `local.switches[each.key].rotas` com `jsonencode({ rotas_estaticas = [...] })`.

```bash
mise run tofu dev plan     # esperado: só criações (fabricante, plataforma, tipo, função, VRF, 2 devices, 8 interfaces, 8 IPs, 2 IPs primários, contexto)
mise run tofu dev apply
```

No NetBox: **Devices → Devices** mostra ceos1 e ceos2 com plataforma `eos` e IP primário `10.10.20.x`; cada um com quatro interfaces e IPs.

### 2.3 [DR6] Cabos no NetBox

Para as opções (b) e (c), ou para documentar na opção (a). O provider 5.x tem o recurso `netbox_cable`; **[verificar]** o formato das terminações (lado A e lado B) na doc da 5.8.0. Cabos a registrar:

| Lado A | Lado B | Observação |
|---|---|---|
| ceos1 `Ethernet1` | ceos2 `Ethernet1` | Enlace roteado |
| ceos1 `Ethernet2` | app01 NIC de dados | **Não modelável diretamente**: no NetBox, cabo liga interfaces de **device**, não de VM |
| ceos2 `Ethernet2` | db01 NIC de dados | Idem |

A ligação switch ↔ VM não cabe no modelo de cabos do NetBox. Ela fica implícita no prefixo (a interface do switch e a da VM têm IPs no mesmo `/24`) e na descrição da interface. Esse limite pesa na escolha da DR6: na opção (b), o gerador do `lab.clab.yml` precisa de uma regra para as pontas de bridge (ex.: "interface de device com IP num prefixo de rede de dados liga na bridge daquele prefixo").

### 2.4 Credenciais (DR19)

Crie o arquivo cifrado (você, no seu terminal; o conteúdo abaixo é **fictício**):

```bash
sops edit secrets/network.env
```

```
EOS_BOOTSTRAP_USUARIO=admin
EOS_BOOTSTRAP_SENHA=admin
EOS_USUARIO=automacao
EOS_SENHA=<gerada, por exemplo com: openssl rand -base64 24>
```

**[verificar]** `sops edit` na versão 3.13.3; nas versões antigas o equivalente é `sops secrets/network.env`. Confirme que a regra do `.sops.yaml` cobre o arquivo novo e que o hook de "secrets cifrados" do pre-commit o aceita.

| Variável | Papel |
|---|---|
| `EOS_BOOTSTRAP_*` | Credencial de **bootstrap**: a do Day 0 (padrão público do template). Só usada para criar o usuário de automação |
| `EOS_*` | Credencial de **automação**: usada em todas as execuções normais do Ansible |

O `iac/ansible/run.sh` passa a carregar também `secrets/network.env`, além do arquivo do NetBox que já carrega. **[verificar]** a forma atual do wrapper: duas chamadas `sops exec-env` aninhadas, ou um arquivo por vez, conforme o padrão do repositório.

### 2.5 Coleções e conexão

`iac/ansible/requirements.yml` (fixe as versões que forem instaladas):

```yaml
collections:
  - name: arista.eos
    version: "<versão>"
  - name: ansible.netcommon
    version: "<versão>"
  - name: ansible.utils
    version: "<versão já fixada na Fase 1>"
```

```bash
cd iac/ansible
ansible-galaxy collection install -r requirements.yml
ansible-galaxy collection list | grep -E 'arista.eos|ansible.netcommon'
```

A coleção `arista.eos` suporta as conexões `network_cli` e `httpapi` e foi testada com Ansible ≥ 2.16; o lab usa `ansible-core` 2.21.5.

### 2.6 Inventário: trazer os switches

Em `iac/ansible/inventories/netbox.yml`, acrescente os devices de plataforma `eos`, o agrupamento por plataforma e o config context. Exemplo (mantenha as opções que o arquivo já tem):

```yaml
device_query_filters:
  - platform: eos
group_by:
  - platforms          # acrescentar à lista existente
config_context: true
interfaces: true       # já ligado na Fase 1
```

Confira os grupos e o que chega para o ceos1:

```bash
ansible-inventory -i inventories/netbox.yml --graph
ansible-inventory -i inventories/netbox.yml --host ceos1 | jq '{ansible_host, platforms, config_context, interfaces: [.interfaces[] | {name, description, ip: [.ip_addresses[].address]}]}'
```

**Saída esperada:** um grupo com os dois switches (com `plurals` ligado, o padrão, o nome tende a ser `platforms_eos`); `ansible_host` = `10.10.20.11`; o config context com `rotas_estaticas`; as quatro interfaces com IPs. **[verificar]** o nome exato do grupo e das chaves: o `group_vars` e a role dependem deles.

`iac/ansible/inventories/group_vars/platforms_eos.yml` (use o nome real do grupo):

```yaml
# Conexão com os switches Arista: eAPI (JSON-RPC sobre HTTPS), módulos executados no notebook.
ansible_connection: ansible.netcommon.httpapi
ansible_network_os: arista.eos.eos
ansible_httpapi_use_ssl: true
# Certificado emitido pela CA local do containerlab; no lab a validação fica desligada.
ansible_httpapi_validate_certs: false
ansible_user: "{{ lookup('ansible.builtin.env', 'EOS_USUARIO') }}"
ansible_password: "{{ lookup('ansible.builtin.env', 'EOS_SENHA') }}"
```

**Por que esses quatro primeiros:** em equipamento de rede o módulo roda no notebook, não no switch. `ansible_connection` escolhe o transporte (aqui, a eAPI), e `ansible_network_os` escolhe o "dialeto" (como montar os comandos e ler as respostas do EOS).

### 2.7 Bootstrap: criar o usuário de automação

`iac/ansible/playbooks/eos_bootstrap.yml`:

```yaml
# Day 0 → Day 1: com a credencial de bootstrap, cria o usuário de automação.
# Se o bootstrap já foi removido (switch já configurado), o host é ignorado.
- name: Criar usuário de automação nos switches
  hosts: platforms_eos
  gather_facts: false
  ignore_unreachable: true
  vars:
    ansible_user: "{{ lookup('ansible.builtin.env', 'EOS_BOOTSTRAP_USUARIO') }}"
    ansible_password: "{{ lookup('ansible.builtin.env', 'EOS_BOOTSTRAP_SENHA') }}"
  tasks:
    - name: Criar ou manter o usuário de automação
      arista.eos.eos_user:
        name: "{{ lookup('ansible.builtin.env', 'EOS_USUARIO') }}"
        configured_password: "{{ lookup('ansible.builtin.env', 'EOS_SENHA') }}"
        update_password: on_create
        privilege: 15
        role: network-admin
        state: present
      no_log: true
```

**[verificar]** os parâmetros do `arista.eos.eos_user` na versão instalada da coleção, e se uma falha de autenticação na eAPI é tratada como `unreachable` (ignorado pelo `ignore_unreachable`) ou como `failed`.

```bash
iac/ansible/run.sh playbooks/eos_bootstrap.yml
```

Teste a credencial nova pelo Ansible:

```bash
ansible platforms_eos -i inventories/netbox.yml -m arista.eos.eos_facts -a 'gather_subset=min'
```

**Saída esperada:** `SUCCESS` nos dois switches, com `ansible_net_hostname` e `ansible_net_version`.

### 2.8 Role `eos_base` (Day 1 a partir do NetBox)

**Por quê:** a role transforma os dados do NetBox (interfaces, IPs, config context) nas estruturas que os módulos de recurso da `arista.eos` recebem e aplica no switch.

Estrutura:

```
roles/eos_base/
├── defaults/main.yml
├── filter_plugins/netbox_eos.py    # NetBox → estruturas da arista.eos
├── tasks/main.yml
└── tests/test_netbox_eos.py        # pytest do filtro (roda no CI, sem switch)
```

**Por que um filtro em Python:** montar listas de dicionários aninhados em Jinja fica ilegível rápido e costuma exigir filtros de coleções extras (`community.general`, `json_query`). Um filtro Python de poucas linhas é legível, testável com `pytest` e fica dentro da role: o Ansible carrega automaticamente o diretório `filter_plugins/` de cada role.

`defaults/main.yml`:

```yaml
# Interfaces que a role nunca toca (a gerência pertence ao Day 0).
eos_base_ignorar: ["Management0"]
```

`filter_plugins/netbox_eos.py`:

```python
"""Filtros que convertem dados do inventário do NetBox nas estruturas dos módulos arista.eos.

Contrato de entrada: `interfaces` como entregue pelo plugin netbox.netbox.nb_inventory com
`interfaces: true` (lista de dicionários com name, description, enabled, mgmt_only, ip_addresses)
e `config_context` com a chave `rotas_estaticas`.
"""


def _relevantes(interfaces, ignorar):
    for itf in interfaces or []:
        if itf.get("name", "") in ignorar or itf.get("mgmt_only"):
            continue
        yield itf


def eos_interfaces(interfaces, ignorar=("Management0",)):
    """Ethernet do NetBox -> config do arista.eos.eos_interfaces (descrição, ligada, modo L3)."""
    saida = []
    for itf in _relevantes(interfaces, ignorar):
        if not itf["name"].startswith("Ethernet"):
            continue
        cfg = {"name": itf["name"], "enabled": bool(itf.get("enabled", True)), "mode": "layer3"}
        if itf.get("description"):
            cfg["description"] = itf["description"]
        saida.append(cfg)
    return saida


def eos_l3_interfaces(interfaces, ignorar=("Management0",)):
    """Interfaces com IPv4 no NetBox -> config do arista.eos.eos_l3_interfaces."""
    saida = []
    for itf in _relevantes(interfaces, ignorar):
        ips = [ip["address"] for ip in itf.get("ip_addresses") or [] if ":" not in ip["address"]]
        if ips:
            saida.append({"name": itf["name"], "ipv4": [{"address": a} for a in ips]})
    return saida


def eos_static_routes(config_context):
    """config_context.rotas_estaticas -> config do arista.eos.eos_static_routes (tabela global)."""
    # O plugin pode entregar o contexto como lista com um dicionário ou como dicionário.
    if isinstance(config_context, list):
        config_context = config_context[0] if config_context else {}
    rotas = (config_context or {}).get("rotas_estaticas", [])
    if not rotas:
        return []
    return [{
        "address_families": [{
            "afi": "ipv4",
            "routes": [
                {"dest": r["destino"], "next_hops": [{"forward_router_address": r["proximo"]}]}
                for r in rotas
            ],
        }]
    }]


class FilterModule:
    def filters(self):
        return {
            "eos_interfaces": eos_interfaces,
            "eos_l3_interfaces": eos_l3_interfaces,
            "eos_static_routes": eos_static_routes,
        }
```

`tasks/main.yml`:

```yaml
- name: Hostname
  arista.eos.eos_hostname:
    config:
      hostname: "{{ inventory_hostname }}"
    state: merged

- name: Roteamento IP ligado
  arista.eos.eos_config:
    lines:
      - ip routing

- name: Interfaces Ethernet em L3, com descrição
  arista.eos.eos_interfaces:
    config: "{{ interfaces | default([]) | eos_interfaces(eos_base_ignorar) }}"
    state: merged

- name: Endereços L3 (substitui só nas interfaces declaradas)
  arista.eos.eos_l3_interfaces:
    config: "{{ interfaces | default([]) | eos_l3_interfaces(eos_base_ignorar) }}"
    state: replaced

- name: Rotas estáticas da tabela global
  arista.eos.eos_static_routes:
    config: "{{ config_context | default({}) | eos_static_routes }}"
    state: merged

- name: Gravar na flash se a running-config mudou
  arista.eos.eos_config:
    save_when: modified
```

A ordem importa: `eos_interfaces` com `mode: layer3` (o equivalente a `no switchport`) vem antes de `eos_l3_interfaces`, porque o EOS recusa IP numa porta L2.

**Contrato das estruturas** que o filtro produz para o ceos1 (é também o caso de teste do `pytest`, em `roles/eos_base/tests/test_netbox_eos.py`):

```yaml
# eos_interfaces
- { name: Ethernet1, enabled: true, mode: layer3, description: "p2p ceos2:Ethernet1" }
- { name: Ethernet2, enabled: true, mode: layer3, description: "rede-app app01" }

# eos_l3_interfaces
- { name: Loopback0, ipv4: [ { address: 10.20.254.1/32 } ] }
- { name: Ethernet1, ipv4: [ { address: 10.20.255.0/31 } ] }
- { name: Ethernet2, ipv4: [ { address: 10.20.1.1/24 } ] }

# eos_static_routes
- address_families:
    - afi: ipv4
      routes:
        - { dest: 10.20.2.0/24,   next_hops: [ { forward_router_address: 10.20.255.1 } ] }
        - { dest: 10.20.254.2/32, next_hops: [ { forward_router_address: 10.20.255.1 } ] }
```

`tests/test_netbox_eos.py` (rodar com `uv run pytest roles/eos_base/tests`; o `conftest.py` ou o `pythonpath` do pytest precisa incluir `roles/eos_base/filter_plugins`):

```python
from netbox_eos import FilterModule, eos_interfaces, eos_l3_interfaces, eos_static_routes

INTERFACES_CEOS1 = [
    {"name": "Management0", "mgmt_only": True, "enabled": True,
     "ip_addresses": [{"address": "10.10.20.11/24"}]},
    {"name": "Loopback0", "mgmt_only": False, "enabled": True, "description": "router-id",
     "ip_addresses": [{"address": "10.20.254.1/32"}]},
    {"name": "Ethernet1", "mgmt_only": False, "enabled": True, "description": "p2p ceos2:Ethernet1",
     "ip_addresses": [{"address": "10.20.255.0/31"}]},
    {"name": "Ethernet2", "mgmt_only": False, "enabled": True, "description": "rede-app app01",
     "ip_addresses": [{"address": "10.20.1.1/24"}]},
]
CONTEXTO = [{"rotas_estaticas": [
    {"destino": "10.20.2.0/24", "proximo": "10.20.255.1"},
    {"destino": "10.20.254.2/32", "proximo": "10.20.255.1"},
]}]


def test_interfaces_ignora_gerencia_e_loopback():
    assert eos_interfaces(INTERFACES_CEOS1) == [
        {"name": "Ethernet1", "enabled": True, "mode": "layer3", "description": "p2p ceos2:Ethernet1"},
        {"name": "Ethernet2", "enabled": True, "mode": "layer3", "description": "rede-app app01"},
    ]


def test_l3_inclui_loopback_e_ignora_gerencia():
    assert eos_l3_interfaces(INTERFACES_CEOS1) == [
        {"name": "Loopback0", "ipv4": [{"address": "10.20.254.1/32"}]},
        {"name": "Ethernet1", "ipv4": [{"address": "10.20.255.0/31"}]},
        {"name": "Ethernet2", "ipv4": [{"address": "10.20.1.1/24"}]},
    ]


def test_rotas_aceita_lista_ou_dicionario():
    esperado = [{"address_families": [{"afi": "ipv4", "routes": [
        {"dest": "10.20.2.0/24", "next_hops": [{"forward_router_address": "10.20.255.1"}]},
        {"dest": "10.20.254.2/32", "next_hops": [{"forward_router_address": "10.20.255.1"}]},
    ]}]}]
    assert eos_static_routes(CONTEXTO) == esperado
    assert eos_static_routes(CONTEXTO[0]) == esperado


def test_entradas_vazias():
    assert eos_interfaces(None) == [] and eos_l3_interfaces([]) == []
    assert eos_static_routes({}) == [] and eos_static_routes([]) == []


def test_filtros_registrados():
    assert set(FilterModule().filters()) == {"eos_interfaces", "eos_l3_interfaces", "eos_static_routes"}
```

**[verificar]** o schema de `eos_interfaces` (opção `mode`), `eos_l3_interfaces` e `eos_static_routes` na doc da versão instalada da coleção, e as chaves reais de `interfaces` e `config_context` na saída do `ansible-inventory --host ceos1` (passo 2.6). Se alguma chave diferir, o ajuste fica só no filtro.

**Escolha dos `state`** (ver conceitos, seção 7.2):

| Recurso | `state` | Por quê |
|---|---|---|
| Interfaces | `merged` | Acrescenta descrição e modo; não mexe em atributos não declarados |
| Endereços L3 | `replaced` | Cada interface declarada fica **só** com os IPs do NetBox; um IP removido do NetBox some do switch |
| Rotas estáticas | `merged` | **Não use `overridden`**: o módulo trata as rotas de todas as VRFs, e `overridden` apagaria a default da VRF `MGMT`, cortando a gerência do próprio Ansible |

O caso das rotas é um bom exemplo do risco de "estado desejado puro": declarar só a tabela global e pedir `overridden` faz o módulo concluir que a rota da `MGMT` não é desejada.

Em `playbooks/site.yml`:

```yaml
- name: Switches Arista
  hosts: platforms_eos
  gather_facts: false
  roles:
    - eos_base
```

### 2.9 Reduzir a startup-config ao Day 0 (DR17)

**Por quê:** enquanto a startup-config tiver interfaces e rotas, há dois donos da mesma configuração. Depois deste passo, o Ansible é o único.

Em `targets/network/configs/ceos1.cfg` e `ceos2.cfg`, **remova**:

- `ip routing`;
- os blocos `interface Loopback0`, `interface Ethernet1`, `interface Ethernet2` (IPs, descrições, `no switchport`);
- as linhas `ip route 10.20.…` da tabela global.

**Mantenha**: `hostname`, usuário `admin` (bootstrap), `vrf instance MGMT`, `interface Management0`, a rota default da VRF `MGMT`, os blocos `management api …` e `management ssh`.

Recrie os switches e prove que eles sobem "em branco":

```bash
mise run clab:reconfigurar
targets/network/testar-switches.sh      # esperado: FALHA (sem interfaces L3 nem rotas)
```

Aplique o Day 1:

```bash
iac/ansible/run.sh playbooks/eos_bootstrap.yml
mise run ansible:site
targets/network/testar-switches.sh      # esperado: tudo [ok]
mise run ansible:verificar-rede         # esperado: caminho pelos dois switches
```

Rode `mise run ansible:site` de novo: **`changed=0`** nos switches.

### 2.10 Drift: detectar e corrigir

**Mudança feita por fora (no switch):**

```bash
docker exec -it clab-infra-lab-rede-ceos1 Cli
```

```
enable
configure
interface Ethernet1
   description mudanca-manual
end
```

```bash
iac/ansible/run.sh playbooks/site.yml --check --diff --limit platforms_eos
```

**Saída esperada:** `changed` no ceos1, com a diferença na descrição. Sem `--check`, o Ansible devolve a descrição do NetBox.

**Mudança feita na intenção (no NetBox):** altere a descrição da `Ethernet2` do ceos2 no `rede.tf`, `tofu apply`, rode o Ansible: a descrição nova chega ao switch.

**[DR6, se cabos no NetBox]** Validação do cabeamento por LLDP: um playbook que roda `show lldp neighbors` (`arista.eos.eos_command`, saída em JSON) e compara com os cabos do NetBox. Divergência = cabo do lab diferente do documentado.

### 2.11 [DR6 = b ou c] Gerar o `lab.clab.yml`

Só se a DR6 escolher NetBox (b) ou outra fonte (c) como origem dos cabos. Esboço do gerador (script Python no ambiente uv do Ansible, ou do repositório):

1. Ler da API do NetBox os devices de plataforma `eos`, suas interfaces e os cabos.
2. Para cada cabo device ↔ device: um link `["<a>:eth<N>", "<b>:eth<N>"]` (mapear `EthernetN` → `ethN`).
3. Para cada interface de device sem cabo, com IP num prefixo de rede de dados: link para a bridge correspondente (regra de mapeamento prefixo → bridge, mantida no próprio script ou num campo customizado do prefixo).
4. Renderizar o YAML com Jinja e escrever `targets/network/lab.clab.yml`.
5. CI: rodar o gerador e falhar se o arquivo gerado for diferente do que está no commit (o YAML no repositório é sempre o resultado do gerador).

A ferramenta pronta para isso é o **nrx** (netreplica), testado até NetBox 4.0. Com o NetBox 4.6.5 do lab, a compatibilidade não está verificada, e as pontas de bridge (VMs) não fazem parte do modelo dele.

### 2.12 Remover o bootstrap do Day 1 (opcional)

Para que o `admin/admin` não fique ativo depois do Day 1, acrescente ao fim da role `eos_base`:

```yaml
- name: Remover o usuário de bootstrap
  arista.eos.eos_user:
    name: "{{ lookup('ansible.builtin.env', 'EOS_BOOTSTRAP_USUARIO') }}"
    state: absent
```

Consequência: depois de um `clab:reconfigurar`, o `admin` volta (vem da startup-config) e o `eos_bootstrap.yml` precisa rodar de novo. A seção B já faz isso na ordem certa.

---

## 3. Seção B: caminho automatizado

Parte do código das seções 2.2 a 2.9 já no repositório.

### 3.1 Tasks do mise

```toml
[tasks."ansible:eos-bootstrap"]
description = "Cria o usuário de automação nos switches com a credencial de bootstrap"
run = "iac/ansible/run.sh playbooks/eos_bootstrap.yml"

[tasks."rede:drift"]
description = "Mostra diferenças entre o NetBox e a configuração em execução dos switches (não altera nada)"
run = "iac/ansible/run.sh playbooks/site.yml --check --diff --limit platforms_eos"

[tasks."rede:fase3"]
description = "Fase 3: NetBox, bootstrap, Day 1 pelo Ansible e verificações"
run = [
  "mise run tofu dev apply",
  "mise run ansible:eos-bootstrap",
  "mise run ansible:site",
  "targets/network/testar-switches.sh",
  "mise run ansible:verificar-rede",
  "mise run rede:drift",
]

[tasks."rede:up"]
description = "Lab de rede completo, do zero: NetBox, VMs e redes, switches (Day 0), Day 1 e verificação"
run = [
  "mise run netbox:up",
  "mise run tofu dev apply",
  "targets/network/clab.sh up",
  "sleep 90",
  "mise run ansible:eos-bootstrap",
  "mise run ansible:site",
  "targets/network/testar-switches.sh",
  "mise run ansible:verificar-rede",
]
```

`rede:up` substitui a versão da Fase 2: os switches passam a subir só com o Day 0, e o Ansible aplica o resto. O `sleep 90` tem a mesma ressalva da Fase 2 (trocar por espera ativa se necessário).

### 3.2 Uso

```bash
mise run rede:up        # do zero até o caminho de dados verificado
mise run rede:drift     # a qualquer momento: o que divergiu do NetBox
```

---

## 4. Critério de aceite

- [ ] NetBox: ceos1 e ceos2 com plataforma `eos`, quatro interfaces, IPs, IP primário de gerência e config context com as rotas
- [ ] `ansible-inventory --graph` mostra os dois switches no grupo da plataforma
- [ ] Startup-configs só com Day 0; `clab:reconfigurar` → switches sem interfaces L3 → `ansible:site` → tudo `[ok]`
- [ ] Segunda execução: `changed=0` nos switches
- [ ] Drift: mudança manual aparece no `rede:drift` e é revertida pelo `ansible:site`
- [ ] Mudança no NetBox chega ao switch pelo Ansible
- [ ] DR6, DR18 e DR19 registradas no plano geral; CI verde

---

## 5. Como desfazer

| O que desfazer | Como |
|---|---|
| Voltar à Fase 2 (configuração completa na startup-config) | `git` restaura `configs/*.cfg` da Fase 2 → `mise run clab:reconfigurar` |
| Tirar os switches do NetBox | Remover `rede.tf` → `mise run tofu dev plan` (só destruições no NetBox) → `apply` |
| Tirar os switches do inventário | Remover `device_query_filters` e o `group_by` de plataforma do `netbox.yml` |
| Credenciais | Remover `secrets/network.env` e a linha que o carrega no `run.sh` |

---

## 6. Problemas comuns

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| `401 Unauthorized` na eAPI | Usuário de automação não existe (switch recriado) | `mise run ansible:eos-bootstrap` |
| Erro de certificado TLS | Validação ligada | `ansible_httpapi_validate_certs: false` no `group_vars` |
| `group_vars` não aplicado | Nome do grupo diferente de `platforms_eos` | `ansible-inventory --graph` e renomear o arquivo |
| Switches fora do inventário | Filtro de devices ausente ou plataforma com outro slug | Conferir `device_query_filters` e o slug `eos` no NetBox |
| `ip_addresses` vazio nas interfaces do switch | IP criado sem `device_interface_id` | No NetBox, o IP deve aparecer **na interface** |
| Erro ao pôr IP na Ethernet | Interface ainda L2 | A tarefa de `eos_interfaces` com `mode: layer3` precisa vir antes da de `eos_l3_interfaces` |
| Gerência caiu depois de rodar a role | `overridden` em rotas estáticas apagou a default da `MGMT` | Usar `merged`; recuperar pelo console: `docker exec -it clab-infra-lab-rede-ceos1 Cli` e recriar `ip route vrf MGMT 0.0.0.0/0 10.10.20.1` |
| `config_context` ausente nas variáveis | Opção desligada no plugin ou contexto não atribuído ao device | `config_context: true`; conferir no NetBox, na aba do device |
| Mudança não sobrevive ao `clab:down`/`up` | Sem gravação na flash | Tarefa final com `save_when: modified` |

---

## 7. Registro de execução

| Data | Passo | Resultado | Observações |
|---|---|---|---|
| | 2.1 | | DR6 = … · DR18 = … · DR19 = … |
| | 2.2 | | mecanismo de config context usado = … |
| | 2.6 | | nome real do grupo = … |
| | 2.9 | | |
| | 2.10 | | |

---

## 8. Fontes

- Coleção `arista.eos` (conexões `network_cli` e `httpapi`, versões de Ansible): https://catalog.redhat.com/software/collection/arista/eos
- `arista.eos.eos_config` (opções de `save_when`, `diff_against`): https://docs.ansible.com/ansible/4/collections/arista/eos/eos_config_module.html
- Plugin de inventário `netbox.netbox.nb_inventory` (`interfaces`, `group_by`, `device_query_filters`, `config_context`): https://docs.ansible.com/ansible/latest/collections/netbox/netbox/nb_inventory_inventory.html
- Provider netbox 5.7.0, espelho no Pulumi Registry (Device, DeviceType, DevicePrimaryIp, IpAddress): https://www.pulumi.com/registry/packages/netbox/api-docs/device/
- Provider netbox v6.0.0-rc.3 (mudanças incompatíveis, inclusive em `netbox_cable` e no IP primário): https://newreleases.io/project/github/e-breuninger/terraform-provider-netbox/release/v6.0.0-rc.3
- containerlab, kind Arista cEOS (TLS da CA local, template, startup-config): https://containerlab.dev/manual/kinds/ceos/
- nrx (netreplica), exportação NetBox → containerlab: https://pypi.org/project/nrx
- Arista EOS, manual do usuário 4.36.1F: https://www.arista.com/jp/um-eos

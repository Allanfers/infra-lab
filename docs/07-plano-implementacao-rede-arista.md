# Plano de implementação: switches Arista (cEOS) no lab

> Plano para colocar dois switches Arista cEOS-lab roteando entre si, com app01 e db01 cada uma atrás de um switch, em redes distintas. Escrito em 01/11/2026 no projeto web; para executar com o Claude Code, fase por fase, com branch, PR e CI verde.

---

## 0. Como usar este plano (instruções para o Claude Code)

1. Este documento vai para `docs/07-plano-implementacao-rede-arista.md`.
2. Execute **uma fase por branch** (`feat/rede-fase-0`, `feat/rede-fase-1`, …), cada uma com PR e CI verde, merge com rebase.
3. Antes de começar uma fase, leia a seção **Pontos de decisão** (seção 3). Decisão com status **Aberta** bloqueia a fase indicada na coluna "Bloqueia": pergunte ao Allan antes de seguir. Decisão **Recomendada** pode ser seguida; registre no PR que foi aplicada.
4. **Comandos com sudo**: não execute. Mostre o comando, explique o que faz e peça ao Allan para rodar num terminal separado.
5. **Segredos**: nada decifrado em arquivo, log ou saída. Credenciais novas entram em `secrets/` cifradas com sops e são consumidas por `sops exec-env` dentro de wrapper `.sh`, como os outros.
6. **Versões fixadas** em tudo (containerlab, imagem cEOS, coleções Ansible). Registrar em `docs/manuais/versoes-e-dependencias.md`.
7. **Não invente flags nem nomes de recursos.** Os itens marcados com **[verificar]** devem ser conferidos com `--help`, `tofu providers schema` ou a doc oficial da versão fixada antes de usar.
8. Ao fim de cada fase: preencher o **Registro de execução** (seção 14) e atualizar no mesmo PR `PROXIMOS-PASSOS.md`, `claude_web_project_brain/estado-atual.md` e, quando o documento entrar, `claude_web_project_brain/indice-de-documentos.md`.

---

## 1. Objetivo e escopo

**Objetivo:** ter elementos de rede reais (sistema EOS da Arista) no lab, operados pelas mesmas ferramentas que já gerenciam as VMs: OpenTofu, NetBox, Ansible, sops + age, mise.

**Dentro do escopo:**

- Dois switches cEOS-lab (`ceos1`, `ceos2`) ligados por um enlace roteado.
- app01 atrás do `ceos1` (rede-app) e db01 atrás do `ceos2` (rede-db).
- Tráfego entre app01 e db01 passando obrigatoriamente pelos dois switches.
- Linha de base com rotas estáticas, pronta para os experimentos de protocolos e VRFs.

**Fora do escopo (fases futuras):** OSPF, BGP, VRFs de dados, EVPN, telemetria por gNMI. Estão listados na Fase 4 como backlog de experimentos.

**Tópicos do mapa:** tópico fora do mapa (equipamentos de rede), apoiado nos tópicos 1 (redes do libvirt), 2 (containers e redes do Docker), 3 (OpenTofu), 4 (Ansible), 5 (NetBox) e 7 (segredos). Prepara o 9 (telemetria) e o 12 (agente propondo mudança de rede).

---

## 2. Conceitos usados no plano

| Termo | Definição | Onde aparece no lab |
|---|---|---|
| **EOS** | Sistema operacional dos switches Arista: Linux + processos de rede (agentes) que compartilham estado por um banco em memória (Sysdb) | Dentro de `ceos1` e `ceos2` |
| **cEOS-lab** | EOS empacotado como imagem de container, para laboratório. Usa o kernel do host | Imagem `ceos:<versão>` importada no Docker |
| **vEOS-lab** | EOS como VM (qcow2 + Aboot). Descartado neste plano por RAM | — |
| **containerlab** | Ferramenta que lê um YAML de topologia (nós + ligações), sobe os containers de rede e cria os "cabos" entre eles | `targets/network/lab.clab.yml` |
| **kind** | Perfil de inicialização de um sistema no containerlab (`arista_ceos`, `bridge`, …) | Campo `kind:` de cada nó |
| **eAPI** | API JSON-RPC sobre HTTP(S) do EOS. Por onde o Ansible configura o switch | Conexão `httpapi` do Ansible |
| **netns** | *Network namespace*: pilha de rede isolada (interfaces, rotas, ARP). Cada container tem a sua | Cada cEOS |
| **veth** | Par de interfaces ligadas como um cabo: o que entra numa ponta sai na outra | Enlace `ceos1:eth1` ↔ `ceos2:eth1` |
| **tap** | Interface no host que representa a NIC de uma VM; o QEMU lê e escreve quadros nela (`vnetN`) | NIC de dados de app01 e db01 |
| **bridge Linux** | Switch L2 em software no kernel do host | `br-sw1`, `br-sw2` |
| **br_netfilter** | Módulo do kernel que faz quadros comutados numa bridge passarem pelo iptables. O Docker o carrega e põe a chain `FORWARD` em `DROP` | Motivo das regras de aceite das bridges (seção 5.4) |
| **VRF** | *Virtual Routing and Forwarding*: tabela de rotas separada dentro do mesmo equipamento | VRF `MGMT` para a gerência dos switches |
| **/31** | Prefixo de 2 endereços para enlace ponto a ponto, sem endereço de rede nem de broadcast (RFC 3021) | `10.20.255.0/31` entre os switches |
| **Day 0 / Day 1 / Day 2** | Day 0: configuração mínima para o equipamento ser alcançável. Day 1: configuração de serviço. Day 2: operação e mudanças | Day 0 = startup-config; Day 1 = Ansible (Fase 3) |

---

## 3. Pontos de decisão

Status: **Aberta** = precisa de decisão do Allan antes da fase que bloqueia. **Recomendada** = há recomendação; pode seguir e marcar como aceita no PR.

| # | Decisão | Opções | Recomendação e motivo | Status | Bloqueia |
|---|---|---|---|---|---|
| DR1 | NICs das VMs | 1 NIC (só dados) · **2 NICs (gerência + dados)** | 2 NICs: Ansible e SSH continuam funcionando mesmo com switch desligado ou mal configurado (gerência fora de banda) | Recomendada | Fase 1 |
| DR2 | Rotas nas VMs | Default pelo switch · **default pela `10.10.10.1` + `10.20.0.0/16` pelo switch local** | A rota mais específica força o tráfego entre VMs pelos switches; apt e internet seguem pelo NAT do libvirt | Recomendada | Fase 1 |
| DR3 | Porta do switch para a VM | **Porta roteada** (`no switchport` + IP) · VLAN + SVI | Roteada: mínimo para rotear. VLAN/SVI quando houver estudo de L2 | Recomendada | Fase 2 |
| DR4 | Gerência do cEOS | Tabela global · **VRF `MGMT`** | A default de gerência não se mistura com a tabela que será usada nos experimentos de roteamento | Recomendada | Fase 2 |
| DR5 | Roteamento inicial | **Estático** · OSPF desde o início | Estático prova o plano de dados sem protocolo; o primeiro experimento é trocar por OSPF e comparar | Recomendada | Fase 2 |
| DR6 | **Conexões: onde os cabos são declarados e quem cria as bridges `br-sw1`/`br-sw2`** | (a) `lab.clab.yml` escrito à mão + bridges pelo OpenTofu (redes libvirt) · (b) cabos declarados no NetBox e `lab.clab.yml` gerado a partir dele · (c) outra fonte única (ex.: arquivo de dados no repo que gera clab, tofu e NetBox) | **Sem recomendação: decisão adiada pelo Allan.** Provisório até decidir: opção (a), que é descartável | **Aberta** | Fase 3 |
| DR7 | Local no repositório | **`targets/network/`** · `inventory/network/` · `platform/network/` | `targets/` já guarda o que é alvo da automação (`vm-images/`); switches são alvos | Recomendada | Fase 0 |
| DR8 | Versão do cEOS-lab | Qualquer ≥ 4.32.0F · **última 4.36.xF disponível no download** | ≥ 4.32.0F é obrigatório (antes disso exige cgroups v1; o Mint 22.3 usa v2). 4.36 é o trem mais recente | Recomendada | Fase 0 |
| DR9 | Instalação do containerlab | **Pacote oficial (.deb) na versão fixada** · binário pelo mise (backend GitHub) · script de instalação | Pacote: é o caminho documentado e configura a operação sem sudo, se houver. **[verificar]** como a v0.82.x trata a execução sem sudo (grupo `clab_admins`) | Recomendada | Fase 0 |
| DR10 | Credenciais dos switches na Fase 2 | **`admin/admin` padrão, alcançável só pela rede de gerência local** · usuário próprio com senha no sops desde já | Na Fase 2 a rede de gerência só é alcançável pelo host. A troca por usuário de automação com senha no sops entra na Fase 3, junto com o Ansible | Recomendada | Fase 2 |
| DR11 | Quem configura a NIC de dados das VMs | cloud-init (network-config) · **Ansible** | A network-config do cloud-init é aplicada, por padrão, só no primeiro boot da instância; mudar por ele exige recriar a VM. Pelo Ansible é idempotente | Recomendada | Fase 1 |
| DR12 | Fonte do IP de dados para o Ansible | **NetBox (inventário dinâmico)** · `host_vars` no repo | NetBox: o IP já é registrado pelo OpenTofu, sem segunda cópia | Recomendada | Fase 1 |
| DR13 | Gateway das VMs na rede de dados | **Convenção: primeiro host do prefixo (`.1`)** · campo customizado no NetBox | Convenção simples e documentada; campo customizado só se a convenção quebrar | Recomendada | Fase 1 |
| DR14 | Nome da interface de dados na VM | Nome do kernel (provável `enp2s0`, **[verificar]**) · nome fixo via netplan `set-name` | Usar o nome real que o kernel der (conferido com `ip -br link` após o boot) e registrar esse nome no NetBox. O netplan casa a interface **por MAC**, então o nome não precisa ser adivinhado | Recomendada | Fase 1 |
| DR15 | Prefixos no IPAM do NetBox | **Registrar** `10.20.1.0/24`, `10.20.2.0/24`, `10.20.255.0/31`, `10.20.254.0/24`, `10.10.20.0/24` · não registrar | IPAM é o núcleo do NetBox; custo baixo | Recomendada | Fase 1 |
| DR16 | Quem registra os switches no NetBox | **OpenTofu (provider netbox)** · script Python · manual | Mesmo padrão das VMs. Depende de DR6: se os cabos vierem do NetBox, o OpenTofu registra a intenção e o clab é gerado | Recomendada (depende de DR6) | Fase 3 |
| DR17 | Dono da configuração dos switches após a Fase 3 | **startup-config só com Day 0 + Ansible com Day 1** · startup-config completa | Separa "alcançável" de "configurado"; o Ansible passa a ser o único dono das interfaces e rotas | Recomendada | Fase 3 |

---

## 4. Topologia e endereçamento

### 4.1 Topologia alvo

```
                      gerência (fora do plano de dados)
  lab-dev 10.10.10.0/24 (libvirt, NAT)       clab-mgmt 10.10.20.0/24 (Docker)
     │enp1s0          │enp1s0                   │Ma0             │Ma0
     │                │                         │(VRF MGMT)      │(VRF MGMT)
 ┌───┴───┐        ┌───┴───┐                 ┌───┴───┐        ┌───┴───┐
 │ app01 │        │ db01  │                 │ ceos1 │        │ ceos2 │
 └───┬───┘        └───┬───┘                 └─┬───┬─┘        └─┬───┬─┘
     │enp2s0          │enp2s0                 │Et2│Et1   Et1   │Et2│
     │.11             │.12                    │.1 │.0 ──────.1 │   │.1
     │                │                       │   └─10.20.255.0/31 │
     └── br-sw1 ──────┼───────────────────────┘                    │
         rede-app     │                                            │
         10.20.1.0/24 └── br-sw2 ──────────────────────────────────┘
                          rede-db 10.20.2.0/24

  caminho de dados app01 → db01:  app01 → ceos1 → ceos2 → db01
```

### 4.2 Plano de endereçamento

Plano de dados inteiro em `10.20.0.0/16`, para que cada VM precise de uma única rota.

| Rede | Prefixo | Endereços |
|---|---|---|
| Gerência das VMs (existente) | `10.10.10.0/24` | app01 `.11`, db01 `.12`, gateway libvirt `.1` |
| Gerência dos switches (nova) | `10.10.20.0/24` | bridge no host `.1`, ceos1 `.11`, ceos2 `.12` |
| rede-app | `10.20.1.0/24` | ceos1 Ethernet2 `.1`, app01 NIC de dados `.11` |
| rede-db | `10.20.2.0/24` | ceos2 Ethernet2 `.1`, db01 NIC de dados `.12` |
| Enlace ceos1–ceos2 | `10.20.255.0/31` | ceos1 Ethernet1 `.0`, ceos2 Ethernet1 `.1` |
| Loopbacks | `10.20.254.0/24` | ceos1 Loopback0 `10.20.254.1/32`, ceos2 Loopback0 `10.20.254.2/32` |

### 4.3 MACs das NICs de dados

Mesma regra das NICs de gerência (MAC derivado do IP):

| VM | IP de dados | MAC |
|---|---|---|
| app01 | `10.20.1.11` | `52:54:00:14:01:0b` |
| db01 | `10.20.2.12` | `52:54:00:14:02:0c` |

### 4.4 Redes libvirt novas

| Rede libvirt | Bridge no host | Tipo | IP no host | DHCP |
|---|---|---|---|---|
| `rede-app` | `br-sw1` | isolada (sem encaminhamento) | **nenhum** | não |
| `rede-db` | `br-sw2` | isolada (sem encaminhamento) | **nenhum** | não |

**Por que sem IP no host:** com IP, o host vira vizinho L3 nas duas redes e pode rotear entre elas por fora dos switches. Sem IP, o host só comuta quadros, e o único caminho entre rede-app e rede-db passa por ceos1 e ceos2.

### 4.5 Estimativa de RAM

| Item | Acréscimo estimado |
|---|---|
| 2 × cEOS-lab | ~2,2–2,5 GB (referência comunitária de 2023, ~1,1 GB por nó; medir) |
| Segunda NIC das VMs, bridges, redes | desprezível |

Critério: com tudo no ar (NetBox, MySQL, 2 VMs, 2 cEOS), a coluna `available` do `free -h` deve ficar **≥ 2 GB**. Se não ficar, desligar o MySQL durante os estudos de rede.

---

## 5. Mecanismo de ligação VM ↔ switch

### 5.1 Caminho de um quadro

```
 app01 (VM)                 host (namespace raiz)                 ceos1 (container)
 ┌──────────┐           ┌──────────────────────────┐          ┌─────────────────┐
 │ enp2s0   │──virtio──▶│ vnetN (tap)               │          │                 │
 └──────────┘           │      │                    │          │                 │
                        │   br-sw1 (bridge, sem IP) │          │                 │
                        │      │                    │   veth   │                 │
                        │ ceos1-et2 ◀═══════════════╪══════════╪▶ eth2 → Ethernet2│
                        └──────────────────────────┘          └─────────────────┘
```

O libvirt pluga a tap da VM em `br-sw1`. O containerlab cria um par veth: uma ponta vai para dentro do ceos1 como `eth2` (o EOS a expõe como `Ethernet2`), e a outra (`ceos1-et2`) é plugada em `br-sw1`.

### 5.2 Regras do kind `bridge` do containerlab

- O containerlab **não cria** a bridge. Ela precisa existir e estar ativa antes do `deploy`.
- A bridge entra na topologia como um nó de `kind: bridge` com o nome exato da bridge.
- O nome da ponta do lado da bridge (`ceos1-et2`) não pode coincidir com nenhuma interface existente no host. Nomes de interface no Linux têm no máximo 15 caracteres.

### 5.3 Ordem obrigatória

```
redes libvirt ativas (br-sw1, br-sw2 existem)  →  containerlab deploy  →  Ansible
```

### 5.4 Docker, br_netfilter e a chain FORWARD

O Docker carrega `br_netfilter` e coloca a política da chain `FORWARD` em `DROP`. Com o módulo carregado, quadros que só atravessam uma bridge também passam pela `FORWARD`, em qualquer bridge do sistema. Sem uma regra de aceite, app01 não consegue nem fazer ARP com o ceos1.

O containerlab insere, para cada bridge referenciada, regras `ACCEPT` de entrada (`-i`) e de saída (`-o`) na `FORWARD`. **As regras ficam no sistema depois do `destroy`.** Para conferir e remover (sudo, terminal separado):

```bash
# conferir: esperado 2 regras ACCEPT por bridge, com o comentário "set by containerlab"
sudo iptables -vL FORWARD --line-numbers -n | grep -E 'br-sw[12]'

# remover as regras do containerlab (script da documentação oficial)
sudo iptables -vL FORWARD --line-numbers -n | grep "set by containerlab" | \
  awk '{print $1}' | sort -r | xargs -I {} sudo iptables -D FORWARD {}
```

---

## 6. Estrutura proposta no repositório

(Depende de DR7. Proposta com `targets/network/`.)

```
targets/network/
├── lab.clab.yml            # topologia containerlab (provisório até DR6)
├── configs/
│   ├── ceos1.cfg           # startup-config (Day 0 + linha de base estática até a Fase 3)
│   └── ceos2.cfg
├── clab.sh                 # wrapper: valida pré-requisitos, chama containerlab
└── README.md               # como subir, derrubar e testar

iac/tofu/
├── modules/vm/             # + NIC de dados opcional
└── envs/dev/               # + redes rede-app/rede-db, NIC de dados de app01/db01, prefixos e IPs no NetBox

iac/ansible/
├── requirements.yml        # + arista.eos (Fase 3), versão fixada
└── roles/rede_dados/       # NIC de dados + rota 10.20.0.0/16 nas VMs (Fase 1)
```

Acrescentar ao `.gitignore`:

```
# containerlab: diretório de artefatos do lab (flash dos nós, certificados TLS com chave privada, inventário gerado)
targets/network/clab-*/
# imagem cEOS baixada da Arista
*.tar.xz
```

O diretório `clab-<nome-do-lab>/` gerado pelo containerlab contém `node.key` de cada switch. Ele não pode ir para o git.

---

## 7. Fase 0: preparação

**Objetivo:** ferramentas e imagem prontas e versões registradas, sem mudar nada no lab.

| Passo | O que fazer | Quem |
|---|---|---|
| 0.1 | Medir a linha de base de RAM: `free -h`, `docker stats --no-stream --format 'table {{.Name}}\t{{.MemUsage}}'`, `virsh -c qemu:///system dominfo app01` (e db01). Registrar no Registro de execução | Allan |
| 0.2 | Criar conta em arista.com, baixar `cEOS64-lab-<versão>.tar.xz` (DR8) e anotar o sha256 do arquivo (`sha256sum`) | Allan |
| 0.3 | Importar a imagem: `docker import cEOS64-lab-<versão>.tar.xz ceos:<versão>`. Registrar o ID com `docker image inspect --format '{{.Id}}' ceos:<versão>` | Allan |
| 0.4 | Instalar o containerlab na versão fixada (DR9). A instalação usa sudo | Allan (terminal separado) |
| 0.5 | Confirmar se `containerlab deploy` roda sem sudo na instalação feita **[verificar]**. Se exigir sudo, as tasks do mise imprimem o comando em vez de executá-lo | Claude Code + Allan |
| 0.6 | Registrar versões em `docs/manuais/versoes-e-dependencias.md`: containerlab, cEOS (versão, sha256 do `.tar.xz`, ID da imagem) | Claude Code |
| 0.7 | Criar `targets/network/` com README e `.gitignore` (seção 6) | Claude Code |

**Critério de aceite da Fase 0:**

- `containerlab version` mostra a versão fixada.
- `docker image ls ceos` mostra a imagem com a tag da versão.
- Versões registradas no manual; PR com CI verde.

---

## 8. Fase 1: redes de dados e segunda NIC das VMs

**Objetivo:** app01 e db01 com NIC de dados endereçada, cada uma numa bridge isolada. Os switches ainda não existem, então ainda não há conectividade entre as VMs pelo plano de dados.

### 8.1 OpenTofu: libvirt

- Criar as redes `rede-app` (bridge `br-sw1`) e `rede-db` (bridge `br-sw2`): isoladas, **sem IP e sem DHCP**, com autostart. **[verificar]** o schema do recurso de rede no provider `dmacvicar/libvirt` 0.9.9 (`tofu providers schema -json` ou a doc da versão); a série 0.9 mudou o schema em relação à 0.8.
- No módulo `modules/vm`: aceitar uma NIC de dados opcional (rede + MAC), sem afetar VMs que não a declarem.
- app01: NIC de dados em `rede-app`, MAC `52:54:00:14:01:0b`. db01: NIC de dados em `rede-db`, MAC `52:54:00:14:02:0c`.
- Rodar `tofu plan` e conferir se a mudança **acrescenta a interface** ou **recria a VM**. Se recriar, mostrar o plano ao Allan antes do `apply`.

### 8.2 OpenTofu: NetBox

Seguir o mesmo padrão já usado para a interface de gerência `enp1s0`:

- Interface de VM com o nome real da NIC de dados (DR14) e o MAC.
- Endereço IP (`10.20.1.11/24`, `10.20.2.12/24`) atribuído a essa interface.
- **Não** marcar como IP primário: o primário continua sendo o de gerência (`10.10.10.x`).
- Prefixos do IPAM (DR15): `10.20.1.0/24`, `10.20.2.0/24`, `10.20.255.0/31`, `10.20.254.0/24`, `10.10.20.0/24`, com descrição.
- **[verificar]** os nomes exatos dos recursos no provider `e-breuninger/netbox` 5.8.0 (interface de VM, IP, prefixo) na doc do registry.

### 8.3 Ansible: role `rede_dados`

- Ler do inventário do NetBox o IP da NIC de dados de cada VM (DR12). **[verificar]** a opção do plugin `netbox.netbox.nb_inventory` que expõe interfaces e IPs nas host vars (ex.: `interfaces: true`) na versão instalada da coleção.
- Gerar `/etc/netplan/60-dados.yaml` com:
  - interface casada **por MAC** (`match: macaddress`);
  - endereço estático da NIC de dados;
  - **sem** rota default;
  - rota `10.20.0.0/16` via o primeiro host do prefixo (DR13): app01 → `10.20.1.1`, db01 → `10.20.2.1`.
- Aplicar com `netplan apply` só quando o arquivo mudar (handler).
- Permissão do arquivo: `0600` (o netplan avisa quando o arquivo é legível por todos).

Exemplo do arquivo esperado em app01 (o nome da interface depende de DR14):

```yaml
network:
  version: 2
  ethernets:
    dados:
      match:
        macaddress: "52:54:00:14:01:0b"
      addresses:
        - 10.20.1.11/24
      routes:
        - to: 10.20.0.0/16
          via: 10.20.1.1
```

### 8.4 Critério de aceite da Fase 1

Em cada VM:

```bash
ip -br addr                 # NIC de dados com 10.20.1.11/24 (app01) ou 10.20.2.12/24 (db01)
ip route                    # default via 10.10.10.1 dev enp1s0 + 10.20.0.0/16 via 10.20.x.1
```

No host:

```bash
ip -br link show master br-sw1    # esperado: a tap de app01 (vnetN)
ip -br addr show br-sw1           # esperado: sem endereço IPv4
```

No NetBox: interface de dados e IP aparecem em app01 e db01; os prefixos aparecem no IPAM.

A segunda execução de `mise run ansible:site` termina com `changed=0` na role `rede_dados`.

---

## 9. Fase 2: switches com linha de base estática

**Objetivo:** ceos1 e ceos2 no ar, ligados entre si e às bridges, roteando a linha de base. Tráfego app01 ↔ db01 passando pelos dois.

Configuração **provisória** até DR6: topologia escrita à mão e startup-configs com a linha de base.

### 9.1 Topologia `targets/network/lab.clab.yml`

Rascunho. **[verificar]** cada chave na doc do containerlab da versão fixada.

```yaml
# Topologia do lab de rede: dois cEOS roteando entre si, cada um com uma VM atrás.
# Provisório até a decisão DR6 (onde as conexões são declaradas).
name: infra-lab-rede

mgmt:
  network: clab-mgmt
  ipv4-subnet: 10.10.20.0/24
  ipv4-gw: 10.10.20.1

topology:
  kinds:
    arista_ceos:
      image: ceos:<versão-fixada>     # DR8
      env:
        CLAB_MGMT_VRF: MGMT           # DR4

  nodes:
    ceos1:
      kind: arista_ceos
      mgmt-ipv4: 10.10.20.11
      startup-config: configs/ceos1.cfg
    ceos2:
      kind: arista_ceos
      mgmt-ipv4: 10.10.20.12
      startup-config: configs/ceos2.cfg

    # bridges criadas pelas redes libvirt (Fase 1); o containerlab não as cria
    br-sw1:
      kind: bridge
    br-sw2:
      kind: bridge

  links:
    - endpoints: ["ceos1:eth1", "ceos2:eth1"]          # enlace roteado 10.20.255.0/31
    - endpoints: ["ceos1:eth2", "br-sw1:ceos1-et2"]    # rede-app (app01)
    - endpoints: ["ceos2:eth2", "br-sw2:ceos2-et2"]    # rede-db (db01)
```

### 9.2 Startup-configs

Regras para o Claude Code:

1. Partir do **template de configuração do cEOS do containerlab na versão fixada** (arquivo `nodes/ceos/ceos.cfg` no repositório `srl-labs/containerlab`, na tag correspondente). Ao passar uma `startup-config` própria, ela substitui o template, então a parte de gerência (usuário, VRF `MGMT`, eAPI, gNMI, NETCONF, SSH) precisa ser reproduzida.
2. O endereço da `Management0` pode ser omitido: o containerlab o configura no boot a partir de `mgmt-ipv4`. **[verificar]** se isso continua valendo com a interface na VRF `MGMT`.
3. A `startup-config` só é aplicada no **primeiro** deploy; nos seguintes, a configuração salva no diretório do nó tem precedência. Para reaplicar depois de mudar o arquivo: `containerlab deploy --reconfigure` (recria os nós).
4. Validar o boot: erros de sintaxe aparecem no log do container e o comando fica fora do `show running-config`.

Rascunho do que acrescentar ao template para o **ceos1** (EOS; **[verificar]** sintaxe contra o template e o manual do EOS da versão):

```
hostname ceos1
!
ip routing
!
interface Loopback0
   description router-id
   ip address 10.20.254.1/32
!
interface Ethernet1
   description p2p ceos2:Ethernet1
   no switchport
   ip address 10.20.255.0/31
!
interface Ethernet2
   description rede-app app01
   no switchport
   ip address 10.20.1.1/24
!
! linha de base estática (DR5); substituída nos experimentos de protocolo
ip route 10.20.2.0/24 10.20.255.1
ip route 10.20.254.2/32 10.20.255.1
!
! gerência na VRF MGMT (DR4): manter o bloco equivalente do template do containerlab
ip route vrf MGMT 0.0.0.0/0 10.10.20.1
```

**ceos2**: mesma estrutura, com estes valores:

| Item | ceos2 |
|---|---|
| hostname | `ceos2` |
| Loopback0 | `10.20.254.2/32` |
| Ethernet1 | `10.20.255.1/31`, descrição `p2p ceos1:Ethernet1` |
| Ethernet2 | `10.20.2.1/24`, descrição `rede-db db01` |
| Rotas estáticas | `10.20.1.0/24` via `10.20.255.0`; `10.20.254.1/32` via `10.20.255.0` |

Credenciais na Fase 2: `admin/admin` do template (DR10). A rede `10.10.20.0/24` só é alcançável a partir do host.

### 9.3 Wrapper e tasks do mise

`targets/network/clab.sh`, seguindo o padrão dos wrappers existentes:

- `up`: verifica se a imagem `ceos:<versão>` existe e se `br-sw1` e `br-sw2` existem (`ip link show br-sw1`). Se faltar algo, falha com mensagem clara ("rode `mise run tofu dev apply` primeiro"). Depois executa `containerlab deploy -t lab.clab.yml`.
- `down`: `containerlab destroy -t lab.clab.yml` e lembrete sobre as regras da `FORWARD` (seção 5.4).
- `status`: `containerlab inspect -t lab.clab.yml`.
- Se 0.5 concluir que o containerlab exige sudo: o wrapper **imprime** o comando para o Allan rodar em terminal separado, em vez de executar.

Tasks no `mise.toml`:

| Task | Ação |
|---|---|
| `mise run clab:up` | `targets/network/clab.sh up` |
| `mise run clab:down` | `targets/network/clab.sh down` |
| `mise run clab:status` | `targets/network/clab.sh status` |

### 9.4 Ordem de subida do lab completo

```
1. mise run netbox:up
2. mise run tofu dev apply        (redes libvirt ativas + VMs)
3. mise run clab:up               (exige br-sw1 e br-sw2)
4. mise run ansible:site          (VMs: NIC de dados e rota)
```

### 9.5 Critério de aceite da Fase 2

Nos switches (`docker exec -it clab-infra-lab-rede-ceos1 Cli`):

```
show ip interface brief           ! Et1, Et2 e Lo0 up/up com os IPs do plano
show ip route                     ! rotas estáticas na tabela global, SEM default de gerência
show ip route vrf MGMT            ! default via 10.10.20.1
ping 10.20.255.1                  ! (no ceos1) resposta do ceos2
```

Em app01:

```bash
ip route get 10.20.2.12           # esperado: via 10.20.1.1 dev <NIC de dados>
traceroute -n 10.20.2.12          # esperado: 10.20.1.1 → 10.20.255.1 → 10.20.2.12
ping -c 3 10.20.254.2             # loopback do ceos2 alcançável
```

No host:

```bash
free -h                           # available ≥ 2 GB com tudo no ar
```

Se o traceroute mostrar `10.10.10.1`, a rota `10.20.0.0/16` não está na VM. Se o ARP de app01 para `10.20.1.1` falhar, conferir as regras da `FORWARD` (seção 5.4).

---

## 10. Fase 3: switches no NetBox e configuração pelo Ansible

**Bloqueada por DR6.** O conteúdo abaixo vale para qualquer resposta de DR6; os pontos que mudam estão marcados.

### 10.1 NetBox (DR16)

Modelagem DCIM a registrar:

| Objeto NetBox | Valor |
|---|---|
| Fabricante | `Arista` |
| Plataforma | `eos` (fabricante Arista) |
| Tipo de device | `cEOS-lab` |
| Função de device | ex.: `roteador-lab` |
| Site | o mesmo site usado pelo cluster das VMs, ou um site `lab` |
| Devices | `ceos1`, `ceos2` |
| Interfaces | `Management0` (gerência), `Ethernet1`, `Ethernet2`, `Loopback0` (virtual) |
| IPs | conforme a seção 4.2; `Management0` na VRF `MGMT` do NetBox |
| IP primário | IP da `Management0` (`10.10.20.11`/`.12`) |
| Cabos | **depende de DR6** |

**[verificar]** no provider `e-breuninger/netbox` 5.8.0: os recursos de device, interface de device, IP primário de device e **se existe recurso de cabo**. Se não existir e DR6 exigir cabos no NetBox, a alternativa é registrá-los por script via API.

### 10.2 Credenciais (substitui DR10)

- Criar `secrets/network.env` (cifrado com sops) com usuário e senha de automação dos switches.
- O wrapper do Ansible já roda com `sops exec-env`; acrescentar esse arquivo.
- Uma task do Ansible cria o usuário de automação e **remove** `admin/admin`.

### 10.3 Ansible

- Instalar a coleção `arista.eos` em versão fixada no `requirements.yml`. Ela suporta `network_cli` e `httpapi` e foi testada com Ansible ≥ 2.16 (o lab usa `ansible-core` 2.21.5).
- Inventário: o mesmo `inventories/netbox.yml`, passando a trazer devices de plataforma `eos`. **[verificar]** os nomes das opções de `group_by` e de filtro do plugin na versão instalada.
- Variáveis de grupo para os switches:
  - `ansible_connection: ansible.netcommon.httpapi`
  - `ansible_network_os: arista.eos.eos`
  - `ansible_httpapi_use_ssl: true`
  - `ansible_httpapi_validate_certs: false` (certificado de CA local do containerlab; ver seção 11)
- Nova role `eos_base` com módulos de recurso idempotentes: hostname (`eos_hostname`), interfaces (`eos_interfaces`), endereços L3 (`eos_l3_interfaces`) e rotas estáticas, alimentados pelos dados do NetBox.
- DR17: as startup-configs são reduzidas ao Day 0 (gerência). Interfaces e rotas passam a vir só do Ansible.

### 10.4 Critério de aceite da Fase 3

- `mise run ansible:site --check --diff` não mostra diferença com a configuração em execução (sem drift).
- Segunda execução: `changed=0` nos switches.
- Teste: mudar a descrição de uma interface no NetBox → o Ansible mostra a mudança e aplica.
- Teste de aceitação da Fase 2 continua passando.

---

## 11. No lab × em produção

| Aspecto | No lab | Em produção/empresa |
|---|---|---|
| Equipamento | cEOS-lab, encaminhamento por software | Switch físico com ASIC; cEOS/vEOS como gêmeo para testar mudanças |
| Gerência | Bridge Docker alcançável só pelo host, VRF `MGMT` | Rede OOB dedicada, VRF de gerência, ACL de gerência |
| Autenticação | Usuário local com senha no sops | AAA central (TACACS+/RADIUS), contas de serviço com escopo |
| Certificado da eAPI | CA local do containerlab; validação desligada | PKI interna; validação ligada |
| Aplicação de configuração | Ansible direto pela eAPI | Ansible ou orquestrador (ex.: CloudVision), com janela de mudança e aprovação |
| Fonte de verdade | NetBox local, um operador | NetBox com permissões, revisão e integração ao ITSM |

---

## 12. Fase 4: backlog de experimentos (após a Fase 3)

| Experimento | O que observar | Liga com |
|---|---|---|
| Trocar estáticas por OSPF (área 0, enlace /31 ponto a ponto) | Adjacência, LSDB, rotas aprendidas × estáticas | — |
| eBGP entre loopbacks | Sessão via loopback, `update-source`, necessidade de IGP ou estática para os loopbacks | — |
| VRF de dados (`APP`, `DB`) e vazamento de rotas entre VRFs | Isolamento entre tabelas, `show ip route vrf` | DR4 (mesmo conceito da `MGMT`) |
| Telemetria por gNMI (`gnmic`) | Contadores de interface, estado BGP | Tópico 9 |
| Agente propondo mudança de rede a partir do NetBox | Diff proposto, aprovação humana | Tópico 12 |

Limitações conhecidas do cEOS-lab (fonte comunitária, netlab): gateway anycast e cliente DHCP não funcionam nas interfaces Ethernet; plano de dados MPLS só a partir do 4.32.1F.

---

## 13. Estado desejado × estado real

| Camada | Estado desejado | Estado real | Quem compara e corrige |
|---|---|---|---|
| Redes e NICs das VMs | código `.tf` | redes e domínios no libvirt | `tofu plan` / `apply` |
| Switches e cabos | `lab.clab.yml` (até DR6) | containers, veth, portas nas bridges | `containerlab deploy` |
| Inventário de rede | código `.tf` | objetos no NetBox | `tofu plan` / `apply` |
| Endereçamento das VMs | NetBox | IPs e rotas nas VMs | Ansible (`rede_dados`) |
| Configuração dos switches | NetBox + role `eos_base` (Fase 3) | `running-config` do EOS | Ansible (`--check --diff` mostra o drift) |
| Caminho de tráfego | seção 4.1 | resultado do traceroute | teste de aceitação (só detecta) |

Mudança de conceito em relação às VMs: nas VMs, **quem cria registra** (OpenTofu cria e documenta no NetBox). Nos switches, a partir da Fase 3, **o NetBox é a intenção** e o Ansible faz o equipamento obedecer.

---

## 14. Registro de execução

| Data | Fase/passo | Resultado | Observações (versões, medições, problemas) |
|---|---|---|---|
| | 0.1 | | RAM: `used` = … / `available` = … |
| | | | |

---

## 15. Fontes

- containerlab: kind Arista cEOS (credenciais, serviços habilitados, VRF de gerência, cgroups, startup-config) — https://containerlab.dev/manual/kinds/ceos/ (doc atual, v0.82)
- containerlab: kind Linux bridge (bridge pré-criada, regras de FORWARD) — https://containerlab.dev/manual/kinds/bridge
- containerlab: rede de gerência (`ipv4-subnet`, `ipv4-gw`, `bridge`) — https://containerlab.dev/manual/network/
- containerlab: inventário Ansible gerado — https://containerlab.dev/manual/inventory
- containerlab: kinds suportados — https://containerlab.dev/manual/kinds/
- containerlab: releases (v0.82.0, 23/10/2026) — https://github.com/srl-labs/containerlab/releases/
- Arista: documentação de software (boletins EOS 4.36.x) — https://www.arista.com/support/product-documentation/policies
- Arista: requisitos do vEOS Router em KVM — https://arista.com/en/support/advisories-notices/end-of-support/85-support/quick-start-guide/cg-veos-router?start=10
- Coleção `arista.eos` (conexões suportadas, versões de Ansible) — https://catalog.redhat.com/software/collection/arista/eos
- Provider netbox (e-breuninger) 5.7.0, espelho no Pulumi Registry: IP primário de device — https://www.pulumi.com/registry/packages/netbox/api-docs/deviceprimaryip/
- netlab: limitações do cEOS (comunitária) — https://netlab.tools/caveats
- moby/libnetwork #2488: Docker liga `bridge-nf-call-iptables` para todas as bridges — https://github.com/docker/libnetwork/issues/2488
- ipSpace: consumo de memória de containers de rede (comunitária, 2023) — https://blog.ipspace.net/2023/06/learn-routing-protocols-frr/
- RFC 3021: prefixos /31 em enlaces ponto a ponto — https://www.rfc-editor.org/rfc/rfc3021

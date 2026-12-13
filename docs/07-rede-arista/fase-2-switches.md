# Fase 2: switches cEOS com linha de base estática

> Terceira fase da entrada dos switches Arista no lab: subir ceos1 e ceos2 com o containerlab, ligá-los entre si e às bridges das VMs, configurar à mão a linha de base de roteamento estático e torná-la reproduzível pela startup-config. Destino: `docs/07-rede-arista/fase-2-switches.md`. Conceitos em `docs/fundamentos_para_estudo/equipamentos-de-rede.md` (seções 4, 6 e 9).

---

## 1. Resumo da fase

| Item | Valor |
|---|---|
| Objetivo | Tráfego app01 ↔ db01 passando por ceos1 e ceos2, com rotas estáticas; configuração dos switches no repositório |
| Pré-requisitos | Fase 0 (containerlab e imagem) e Fase 1 (bridges `br-sw1`/`br-sw2` e NIC de dados das VMs) |
| Decisões aplicadas | DR3 (porta roteada), DR4 (VRF `MGMT`), DR5 (estático), DR10 (`admin/admin` só na gerência local) |
| Decisão em aberto | **DR6 (conexões)**: esta fase usa o `lab.clab.yml` escrito à mão como **provisório** |
| Branch | `feat/rede-fase-2` |
| RAM | Acréscimo esperado: 2 × o valor medido no teste de fumaça da Fase 0 |

### 1.1 Estado ao fim da fase

```
                      gerência (fora do plano de dados)
  lab-dev 10.10.10.0/24 (libvirt, NAT)       clab-mgmt 10.10.20.0/24 (br-clab-mgmt)
     │enp1s0          │enp1s0                   │Ma0 .11         │Ma0 .12
     │                │                         │(VRF MGMT)      │(VRF MGMT)
 ┌───┴───┐        ┌───┴───┐                 ┌───┴───┐        ┌───┴───┐
 │ app01 │        │ db01  │                 │ ceos1 │        │ ceos2 │
 └───┬───┘        └───┬───┘                 └─┬───┬─┘        └─┬───┬─┘
     │.11             │.12                    │Et2│Et1   Et1   │Et2│
     │                │                       │.1 │.0 ──────.1 │   │.1
     └── br-sw1 ──────┼───────────────────────┘   10.20.255.0/31   │
         10.20.1.0/24 └── br-sw2 ──────────────────────────────────┘
                          10.20.2.0/24
  Loopback0: ceos1 10.20.254.1/32 · ceos2 10.20.254.2/32
```

### 1.2 O que muda no repositório

```
targets/network/
├── lab.clab.yml           # topologia (provisória até DR6)
├── configs/
│   ├── ceos1.cfg          # startup-config salva depois da configuração manual
│   └── ceos2.cfg
├── clab.sh                # wrapper: pré-requisitos + containerlab
└── testar-switches.sh     # verificação nos switches
iac/ansible/playbooks/verificar-rede.yml   # + testes através dos switches
mise.toml                  # + clab:up, clab:down, clab:status, clab:reconfigurar, rede:fase2, rede:up
```

---

## 2. Seção A: passo a passo explicativo

A seção A segue um caminho didático: subir os switches **com a configuração padrão**, configurar à mão pela CLI, testar, salvar e só então tornar a configuração reproduzível. A seção B parte da configuração já salva.

### 2.1 Escrever a topologia

`targets/network/lab.clab.yml`:

```yaml
# Lab de rede do infra-lab: dois cEOS roteando entre si, cada um com uma VM atrás.
# Provisório até a decisão DR6 (onde as conexões são declaradas).
name: infra-lab-rede

mgmt:
  network: clab-mgmt          # nome da rede Docker de gerência
  bridge: br-clab-mgmt        # nome da bridge Linux por trás dela (legível no `ip link`)
  ipv4-subnet: 10.10.20.0/24
  ipv4-gw: 10.10.20.1         # IP do host nessa bridge

topology:
  kinds:
    arista_ceos:
      image: ceos:<versão>    # mesma de targets/network/versoes.env
      env:
        CLAB_MGMT_VRF: MGMT   # gerência na VRF MGMT (DR4)

  nodes:
    ceos1:
      kind: arista_ceos
      mgmt-ipv4: 10.10.20.11
    ceos2:
      kind: arista_ceos
      mgmt-ipv4: 10.10.20.12

    # Bridges criadas pelas redes libvirt da Fase 1. O containerlab não as cria.
    br-sw1:
      kind: bridge
    br-sw2:
      kind: bridge

  links:
    - endpoints: ["ceos1:eth1", "ceos2:eth1"]          # enlace roteado 10.20.255.0/31
    - endpoints: ["ceos1:eth2", "br-sw1:ceos1-et2"]    # rede-app (app01)
    - endpoints: ["ceos2:eth2", "br-sw2:ceos2-et2"]    # rede-db (db01)
```

| Trecho | O que define |
|---|---|
| `mgmt` | Rede de gerência: a `eth0` de cada nó (no EOS, `Management0`) fica aqui, com o IP de `mgmt-ipv4` |
| `kinds.arista_ceos` | Padrões para todos os nós desse kind: imagem e variável de ambiente |
| `br-sw1` / `br-sw2` | Bridges existentes tratadas como nós; o nome do nó é o nome exato da bridge |
| `ceos1:eth1` | No containerlab, `eth1` do container; no EOS, `Ethernet1` |
| `br-sw1:ceos1-et2` | Do lado da bridge, a ponta do veth se chama `ceos1-et2` no host (máximo de 15 caracteres; não pode coincidir com interface existente) |

**[verificar]** as chaves `bridge` e `ipv4-gw` de `mgmt` na doc da versão instalada.

### 2.2 Subir o lab

Confira os pré-requisitos e suba:

```bash
ip -br link show br-sw1 br-sw2        # as duas precisam existir (Fase 1)
cd targets/network
containerlab deploy -t lab.clab.yml
```

**Saída esperada:** tabela com `clab-infra-lab-rede-ceos1` e `clab-infra-lab-rede-ceos2`, estado `running`, IPv4 `10.10.20.11` e `10.10.20.12`.

**O que o containerlab criou** (vale olhar cada um):

```bash
docker network inspect clab-mgmt --format '{{json .IPAM.Config}}'
ip -br addr show br-clab-mgmt               # 10.10.20.1/24 no host
ip -br link show master br-sw1              # duas portas: a tap de app01 (vnetN) e ceos1-et2
ip -br link show master br-sw2              # a tap de db01 e ceos2-et2
ls clab-infra-lab-rede/                     # ceos1/, ceos2/, ansible-inventory.yml, certificados
cat clab-infra-lab-rede/ansible-inventory.yml
```

E as regras de firewall para as bridges (sudo, **terminal separado**):

```bash
sudo iptables -vL FORWARD --line-numbers -n | grep -E 'br-sw[12]'
```

**Saída esperada:** duas regras `ACCEPT` por bridge (`-i` e `-o`). Sem elas, o Docker descartaria os quadros entre a VM e o switch (`br_netfilter` + política `DROP` da `FORWARD`).

### 2.3 Conhecer a configuração padrão

Espere 1 a 2 minutos e entre no ceos1:

```bash
docker exec -it clab-infra-lab-rede-ceos1 Cli
```

Se o prompt for `ceos1>`, digite `enable` para chegar ao modo privilegiado (`ceos1#`).

```
show running-config
show vrf
show ip route vrf MGMT
show ip route
show interfaces status
show lldp neighbors
```

| Comando | O que observar |
|---|---|
| `show running-config` | O que o template do containerlab gerou: usuário `admin`, `vrf instance MGMT`, `interface Management0` com `vrf MGMT`, blocos `management api` |
| `show vrf` | VRFs `default` e `MGMT`; `Management0` na `MGMT` |
| `show ip route vrf MGMT` | Default `0.0.0.0/0` via `10.10.20.1`: a gerência tem sua própria saída |
| `show ip route` | Tabela global **vazia** (nenhuma default): é aqui que a linha de base vai entrar |
| `show interfaces status` | `Et1` e `Et2` em modo de switch (L2), ainda sem IP |
| `show lldp neighbors` | `Et1` vê o `ceos2` em `Ethernet1`: o cabo virtual está certo. Em `Et2` não há vizinho (a VM não roda LLDP) |

O LLDP confirma a topologia pelo próprio equipamento: é o que, em produção, se compara com os cabos registrados no NetBox (DR6).

### 2.4 Configurar o ceos1 à mão

Na CLI do ceos1 (modo privilegiado):

```
configure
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
ip route 10.20.2.0/24 10.20.255.1
ip route 10.20.254.2/32 10.20.255.1
end
```

| Comando | Por quê |
|---|---|
| `configure` | Entra no modo de configuração. Cada linha vale imediatamente na running-config |
| `ip routing` | Liga o roteamento IP; sem ele o switch não encaminha entre as interfaces L3 |
| `interface Loopback0` + `ip address …/32` | Endereço estável do equipamento, usado como router-id nos experimentos |
| `no switchport` | Tira a porta do modo L2 (switching) e a torna uma porta roteada (L3), que aceita IP (DR3) |
| `ip address 10.20.255.0/31` | Enlace ponto a ponto com prefixo /31: dois endereços, sem rede nem broadcast |
| `ip address 10.20.1.1/24` | Gateway da rede-app: é o next-hop que app01 já tem na rota `10.20.0.0/16` |
| `ip route 10.20.2.0/24 10.20.255.1` | Linha de base estática (DR5): a rede-db está atrás do ceos2 |
| `ip route 10.20.254.2/32 …` | Alcançar o loopback do ceos2 (útil para testar e, depois, para BGP entre loopbacks) |
| `end` | Sai do modo de configuração |

Confira:

```
show ip interface brief
show ip route
show running-config interfaces Ethernet1
```

**Saída esperada:** `Ethernet1`, `Ethernet2` e `Loopback0` up/up com os IPs; em `show ip route`, as conectadas (`C`) e as estáticas (`S`).

### 2.5 Configurar o ceos2 à mão

```bash
docker exec -it clab-infra-lab-rede-ceos2 Cli
```

```
configure
ip routing
!
interface Loopback0
   description router-id
   ip address 10.20.254.2/32
!
interface Ethernet1
   description p2p ceos1:Ethernet1
   no switchport
   ip address 10.20.255.1/31
!
interface Ethernet2
   description rede-db db01
   no switchport
   ip address 10.20.2.1/24
!
ip route 10.20.1.0/24 10.20.255.0
ip route 10.20.254.1/32 10.20.255.0
end
```

### 2.6 Testar nos switches

No ceos1:

```
ping 10.20.255.1          ! ceos2 pelo enlace
ping 10.20.254.2          ! loopback do ceos2 (usa a rota estática)
ping 10.20.1.11           ! app01 pela rede-app
show arp                  ! 10.20.255.1 em Ethernet1 e 10.20.1.11 em Ethernet2
```

**Se o `ping 10.20.1.11` falhar:** confira, nesta ordem: (1) regras da `FORWARD` (passo 2.2); (2) `ip -br link show master br-sw1` com as duas portas; (3) IP e MAC da NIC de dados de app01 (Fase 1).

### 2.7 Testar a partir das VMs

Em app01 (`ssh <usuario>@10.10.10.11`):

```bash
ip route get 10.20.2.12
ping -c 3 10.20.2.12
tracepath -n 10.20.2.12
ping -c 3 10.20.254.2
```

**Saída esperada:**

```
10.20.2.12 via 10.20.1.1 dev enp2s0 src 10.20.1.11 ...
3 packets transmitted, 3 received ...
 1:  10.20.1.1      ...      ← ceos1 (Ethernet2)
 2:  10.20.255.1    ...      ← ceos2 (Ethernet1)
 3:  10.20.2.12     ...      ← db01
```

Os três saltos provam que o tráfego passou pelos dois switches e não pelo host. Se o primeiro salto for `10.10.10.1`, falta a rota `10.20.0.0/16` na VM (Fase 1). `tracepath` vem no pacote `iputils-tracepath`; **[verificar]** se está na imagem cloud. Se não estiver, acrescente-o à role `base`.

Em db01, o caminho inverso: `tracepath -n 10.20.1.11` → `10.20.2.1`, `10.20.255.0`, `10.20.1.11`.

### 2.8 Falar com o switch pela eAPI (opcional, didático)

Do host, a eAPI na VRF `MGMT` responde em HTTPS. O par `admin/admin` é o padrão público do template do containerlab (DR10):

```bash
curl -sk https://10.10.20.11/command-api \
  -H 'Content-Type: application/json' \
  -d '{"jsonrpc":"2.0","method":"runCmds","params":{"version":1,"cmds":["show ip route"],"format":"json"},"id":"1"}' \
  -u admin:admin | jq '.result[0].vrfs.default.routes | keys'  # gitleaks:allow (senha padrão pública do template do containerlab, DR10)
```

**O que acontece:** o `runCmds` executa comandos de CLI e devolve o resultado em JSON. A saída esperada é a lista dos prefixos da tabela global (`10.20.1.0/24`, `10.20.2.0/24`, …). É assim que o Ansible conversa com o switch na Fase 3, sem interpretar texto de tela.

### 2.9 Salvar a configuração e trazê-la para o repositório

Grave a running-config na flash dos dois nós:

```bash
cd targets/network
containerlab save -t lab.clab.yml
```

`save` executa o equivalente a `write memory` em cada nó. A configuração vai para `clab-infra-lab-rede/<nó>/flash/startup-config`.

Copie para o repositório:

```bash
mkdir -p configs
cp clab-infra-lab-rede/ceos1/flash/startup-config configs/ceos1.cfg
cp clab-infra-lab-rede/ceos2/flash/startup-config configs/ceos2.cfg
```

Se o `cp` reclamar de permissão, os arquivos foram criados como root; **[verificar]** o dono com `ls -l clab-infra-lab-rede/ceos1/flash/`.

Revise os dois arquivos antes do commit:

| O que procurar | Ação |
|---|---|
| Linha `username admin … secret sha512 …` | É o hash da senha padrão pública `admin` (DR10). Aceitável no lab até a Fase 3, que troca o usuário. Se o gitleaks bloquear o commit, acrescente uma exceção só para `targets/network/configs/*.cfg`, com comentário explicando o motivo |
| Certificados ou chaves embutidos | Não devem aparecer (os certificados ficam em arquivos separados no diretório do lab). Se aparecerem, não commitar |
| `interface Management0` com o IP de gerência | Esperado; é consistente com `mgmt-ipv4` fixo |

### 2.10 Tornar a configuração reproduzível

Acrescente a `startup-config` a cada nó em `lab.clab.yml`:

```yaml
    ceos1:
      kind: arista_ceos
      mgmt-ipv4: 10.10.20.11
      startup-config: configs/ceos1.cfg
    ceos2:
      kind: arista_ceos
      mgmt-ipv4: 10.10.20.12
      startup-config: configs/ceos2.cfg
```

Recrie os nós a partir do repositório:

```bash
containerlab deploy -t lab.clab.yml --reconfigure
```

**Por que `--reconfigure`:** sem ele, a configuração salva no diretório do lab tem precedência sobre a `startup-config` (a flash é o "disco" do switch). `--reconfigure` apaga esse estado e força o boot pela configuração do repositório.

Repita os testes dos passos 2.6 e 2.7. Se passarem, a configuração do repositório é suficiente para reconstruir os switches do zero: o estado desejado está no git.

### 2.11 Wrapper e tasks

Crie o wrapper e as tasks da seção 3.1 e 3.4. A partir daqui, use `mise run clab:up` e `mise run clab:down` em vez de chamar o containerlab direto.

---

## 3. Seção B: caminho automatizado

Parte do estado ao fim da seção A (configurações em `configs/`). Com Fases 0 e 1 prontas, a Fase 2 inteira é `mise run rede:fase2`; o lab completo, depois de um reboot, é `mise run rede:up`.

### 3.1 `targets/network/clab.sh`

```bash
#!/usr/bin/env bash
# Wrapper do containerlab do lab de rede: valida pré-requisitos e chama o containerlab.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOPO="${DIR}/lab.clab.yml"
# shellcheck source=/dev/null
source "${DIR}/versoes.env"

falha(){ printf '[FALHA] %s\n' "$*" >&2; exit 1; }

checar_prereqs() {
  command -v containerlab >/dev/null || falha "containerlab não encontrado (Fase 0)"
  docker image inspect "ceos:${CEOS_VERSAO}" >/dev/null 2>&1 || falha "imagem ceos:${CEOS_VERSAO} ausente (Fase 0)"
  for br in br-sw1 br-sw2; do
    ip link show "$br" >/dev/null 2>&1 || falha "bridge $br ausente: rode 'mise run tofu dev apply' (Fase 1)"
  done
}

lembrete_forward() {
  echo "Lembrete: as regras ACCEPT da chain FORWARD para br-sw1/br-sw2 continuam no host."
  echo "Para remover (sudo, terminal separado): ver seção 5 de docs/07-rede-arista/fase-2-switches.md"
}

cd "$DIR"
case "${1:-}" in
  up)           checar_prereqs; containerlab deploy -t "$TOPO" ;;
  reconfigurar) checar_prereqs; containerlab deploy -t "$TOPO" --reconfigure ;;
  status)       containerlab inspect -t "$TOPO" ;;
  salvar)       containerlab save -t "$TOPO" ;;
  down)         containerlab destroy -t "$TOPO"; lembrete_forward ;;
  limpar)       containerlab destroy -t "$TOPO" --cleanup; lembrete_forward ;;
  *) echo "uso: $0 {up|reconfigurar|status|salvar|down|limpar}"; exit 2 ;;
esac
```

| Subcomando | Quando usar |
|---|---|
| `up` | Uso normal: sobe os switches com a última configuração salva no diretório do lab (ou com a do repositório, na primeira vez) |
| `reconfigurar` | Depois de mudar `configs/*.cfg`, ou para voltar ao estado do repositório |
| `salvar` | Antes de copiar mudanças feitas à mão para o repositório |
| `down` | Fim do estudo: remove containers, mantém a flash |
| `limpar` | Remove também o diretório do lab (o próximo `up` usa o repositório) |

### 3.2 `targets/network/testar-switches.sh`

```bash
#!/usr/bin/env bash
# Verificação da Fase 2 nos switches: interfaces L3, rotas estáticas, VRF de gerência, vizinho LLDP.
set -euo pipefail
falha(){ printf '  [FALHA] %s\n' "$*" >&2; exit 1; }
ok(){ printf '  [ok] %s\n' "$*"; }

cli(){ docker exec "clab-infra-lab-rede-$1" Cli -p 15 -c "$2"; }

declare -A vizinho=( [ceos1]=ceos2 [ceos2]=ceos1 )
declare -A rota=( [ceos1]=10.20.2.0/24 [ceos2]=10.20.1.0/24 )

for sw in ceos1 ceos2; do
  echo "$sw"
  cli "$sw" "show ip interface brief" | grep -E '^Ethernet1 .* up +up' >/dev/null && ok "Ethernet1 up/up" || falha "Ethernet1"
  cli "$sw" "show ip interface brief" | grep -E '^Ethernet2 .* up +up' >/dev/null && ok "Ethernet2 up/up" || falha "Ethernet2"
  cli "$sw" "show ip route" | grep -q "${rota[$sw]}" && ok "rota estática ${rota[$sw]}" || falha "rota ${rota[$sw]}"
  cli "$sw" "show ip route" | grep -q '0.0.0.0/0' && falha "default na tabela global" || ok "tabela global sem default"
  cli "$sw" "show ip route vrf MGMT" | grep -q '0.0.0.0/0' && ok "default na VRF MGMT" || falha "VRF MGMT sem default"
  cli "$sw" "show lldp neighbors" | grep -q "${vizinho[$sw]}" && ok "LLDP vê ${vizinho[$sw]}" || falha "LLDP sem ${vizinho[$sw]}"
done
```

**[verificar]** `Cli -p 15 -c` (o mesmo do teste de fumaça da Fase 0) e o formato das colunas de `show ip interface brief` na versão do EOS. Ajuste as expressões regulares se o layout for diferente.

### 3.3 Playbook `verificar-rede.yml` estendido

Acrescente ao playbook da Fase 1 os testes através dos switches:

```yaml
- name: Verificar caminho de dados através dos switches
  hosts: <grupo das VMs>
  gather_facts: false
  vars:
    caminho:
      app01: { destino: "10.20.2.12", gw: "10.20.1.1", meio: "10.20.255.1" }
      db01:  { destino: "10.20.1.11", gw: "10.20.2.1", meio: "10.20.255.0" }
  tasks:
    - name: Rota escolhida para a outra VM
      ansible.builtin.command: "ip route get {{ caminho[inventory_hostname].destino }}"
      register: rota
      changed_when: false

    - name: Ping para a outra VM pelo plano de dados
      ansible.builtin.command: "ping -c 3 -W 2 {{ caminho[inventory_hostname].destino }}"
      changed_when: false

    - name: Saltos até a outra VM
      ansible.builtin.command: "tracepath -n {{ caminho[inventory_hostname].destino }}"
      register: saltos
      changed_when: false

    - name: Conferir que o tráfego passa pelos dois switches
      ansible.builtin.assert:
        that:
          - ("via " ~ caminho[inventory_hostname].gw) in rota.stdout
          - caminho[inventory_hostname].gw in saltos.stdout
          - caminho[inventory_hostname].meio in saltos.stdout
          - "'10.10.10.1' not in saltos.stdout"
        success_msg: "{{ inventory_hostname }}: caminho passa pelos dois switches"
```

### 3.4 Tasks do mise

```toml
[tasks."clab:up"]
description = "Sobe os switches cEOS (containerlab)"
run = "targets/network/clab.sh up"

[tasks."clab:reconfigurar"]
description = "Recria os switches a partir das startup-configs do repositório"
run = "targets/network/clab.sh reconfigurar"

[tasks."clab:status"]
description = "Mostra os nós do lab de rede"
run = "targets/network/clab.sh status"

[tasks."clab:salvar"]
description = "Grava a running-config dos switches na flash"
run = "targets/network/clab.sh salvar"

[tasks."clab:down"]
description = "Derruba os switches (mantém a flash)"
run = "targets/network/clab.sh down"

[tasks."rede:fase2"]
description = "Fase 2: sobe os switches e verifica switches e caminho de dados"
run = [
  "targets/network/clab.sh up",
  "sleep 90",                                  # tempo de boot do EOS
  "targets/network/testar-switches.sh",
  "mise run ansible:verificar-rede",
]

[tasks."rede:up"]
description = "Lab de rede completo: NetBox, VMs e redes, switches, configuração e verificação"
run = [
  "mise run netbox:up",
  "mise run tofu dev apply",
  "mise run ansible:site",
  "mise run rede:fase2",
]
```

**[verificar]** se o `sleep` fixo basta na máquina. A alternativa robusta é um laço que espera `Cli -p 15 -c "show version"` responder, como no `preparar.sh` da Fase 0.

### 3.5 Uso

```bash
mise run rede:up          # depois de um reboot: tudo, em ordem
mise run clab:down        # fim do estudo
```

---

## 4. Critério de aceite

- [ ] `mise run clab:status`: dois nós `running`, IPs `10.10.20.11` e `.12`
- [ ] `testar-switches.sh`: todas as linhas `[ok]` nos dois switches
- [ ] De app01: `tracepath` mostra `10.20.1.1 → 10.20.255.1 → 10.20.2.12`; de db01, o inverso
- [ ] `mise run clab:limpar && mise run clab:up` reconstrói tudo e os testes passam (configuração vem do repositório)
- [ ] `free -h`: `available` ≥ 2 GB com tudo no ar
- [ ] Configurações revisadas e no repositório; CI verde

---

## 5. Como desfazer

| O que desfazer | Comando |
|---|---|
| Switches e diretório do lab | `mise run clab:down` ou `targets/network/clab.sh limpar` |
| Regras da `FORWARD` deixadas pelo containerlab (sudo, terminal separado) | `sudo iptables -vL FORWARD --line-numbers -n \| grep "set by containerlab" \| awk '{print $1}' \| sort -r \| xargs -I {} sudo iptables -D FORWARD {}` |
| Rede de gerência, se sobrar | `docker network rm clab-mgmt` |
| Voltar a configuração dos switches ao repositório | `mise run clab:reconfigurar` |

As VMs e as redes da Fase 1 não são afetadas: sem os switches, app01 e db01 só perdem o caminho entre si pelo plano de dados.

---

## 6. Problemas comuns

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| `deploy` falha: bridge não encontrada | Rede libvirt da Fase 1 inativa | `virsh -c qemu:///system net-start rede-app` (e `rede-db`); conferir autostart |
| `ping` do switch para a VM falha, ARP incompleto | Regras da `FORWARD` ausentes | Conferir com `iptables -vL FORWARD` (passo 2.2) |
| `ip address` recusado na Ethernet | Porta ainda em modo switch | `no switchport` antes do IP |
| Mudança em `configs/*.cfg` não aparece | A flash do diretório do lab tem precedência | `mise run clab:reconfigurar` |
| Configuração feita à mão sumiu após `down`/`up` | Não foi gravada | `mise run clab:salvar` antes do `down` |
| Primeiro salto do tracepath é `10.10.10.1` | VM sem a rota `10.20.0.0/16` | Rodar o Ansible (Fase 1) |
| Tracepath para no `10.20.1.1` | Falta rota estática no ceos1 ou volta no ceos2 | `show ip route` nos dois switches |
| Switch sem gerência (`10.10.20.11` não responde) | Faixa de gerência ou VRF | `ip -br addr show br-clab-mgmt`; `show ip route vrf MGMT` |
| RAM disponível abaixo de 2 GB | Tudo ligado ao mesmo tempo | Desligar o MySQL durante os estudos de rede: `mise run mysql:down` |

---

## 7. Registro de execução

| Data | Passo | Resultado | Observações |
|---|---|---|---|
| | 2.2 | | regras FORWARD presentes? |
| | 2.7 | | saída do tracepath |
| | 2.10 | | reconstrução pelo repositório ok? |
| | 4 | | RAM `available` com tudo no ar = … |

---

## 8. Fontes

- containerlab, kind Arista cEOS (template, VRF de gerência, startup-config, `save`, precedência da flash, `--reconfigure`): https://containerlab.dev/manual/kinds/ceos/
- containerlab, kind Linux bridge (bridge pré-criada, nomes das pontas, regras da FORWARD e remoção): https://containerlab.dev/manual/kinds/bridge
- containerlab, rede de gerência (`bridge`, `ipv4-subnet`, `ipv4-gw`): https://containerlab.dev/manual/network/
- containerlab, inventário Ansible gerado: https://containerlab.dev/manual/inventory
- containerlab, issue #1470 (eAPI na VRF de gerência no template do cEOS): https://github.com/srl-labs/containerlab/issues/1470
- Arista EOS, manual do usuário 4.36.1F: https://www.arista.com/jp/um-eos
- RFC 3021, prefixos /31: https://www.rfc-editor.org/rfc/rfc3021

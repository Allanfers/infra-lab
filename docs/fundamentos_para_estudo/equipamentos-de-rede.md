# Equipamentos de rede no lab: Arista cEOS, containerlab e a rede virtual do Linux

> Conceitos por trás da entrada de dois switches Arista (ceos1, ceos2) no infra-lab, com app01 e db01 atrás deles. Destino: `docs/fundamentos_para_estudo/equipamentos-de-rede.md`. Plano de execução: `docs/07-rede-arista/` (um documento por fase). Estado em 02/11/2026.

---

## 1. Por que colocar equipamentos de rede no lab

Até aqui, o lab automatiza **computação**: VMs criadas pelo OpenTofu, registradas no NetBox e configuradas pelo Ansible. A rede entre elas é uma bridge do libvirt (`lab-dev`), que ninguém configura: ela simplesmente existe.

Com switches no meio do caminho, três coisas novas passam a ser exercitadas:

| O que muda | Por quê importa |
|---|---|
| A rede vira um **alvo** da automação, como as VMs | Configuração de equipamento de rede tem modelo próprio: sem Python no equipamento, APIs do fabricante, configuração em texto |
| O NetBox passa a usar o modelo **DCIM** (devices, interfaces, cabos) | Até aqui só o modelo de virtualização (VMs, interfaces de VM) foi usado |
| O caminho do tráfego passa a ser **projetado** | Roteamento, VRFs e protocolos podem ser testados com consequência real: se a rota falta, app01 não fala com db01 |

**Tópicos do mapa:** fora do mapa (equipamentos de rede), apoiado em 1, 2, 3, 4, 5 e 7. Prepara o 9 (telemetria por gNMI) e o 12 (agente propondo mudança de rede).

---

## 2. Arista EOS

### 2.1 O que é

**EOS** (*Extensible Operating System*) é o sistema operacional dos switches Arista. Por dentro, é um Linux sem modificações de kernel, sobre o qual rodam dezenas de processos chamados **agentes** (um para cada função: interfaces, roteamento, LLDP, gerência).

### 2.2 Mecanismo: Sysdb

Os agentes não conversam diretamente entre si. Todo o estado do equipamento (configuração e estado operacional) fica num banco em memória chamado **Sysdb**. Cada agente publica o que sabe e assina o que precisa:

```
   CLI / eAPI / gNMI ──escreve config──▶ ┌───────┐ ◀──publica estado── agente de interfaces
                                         │ Sysdb │ ◀──publica rotas─── agente de roteamento
   agente de roteamento ◀──lê config──── └───────┘ ──notifica──▶ agente de encaminhamento
```

Consequência prática: se um agente reinicia, ele relê o estado do Sysdb em vez de recomeçar do zero. Para quem automatiza, a consequência é outra: **CLI, eAPI e gNMI são portas diferentes para o mesmo estado**. Configurar por eAPI tem o mesmo efeito que digitar na CLI.

### 2.3 Versões: trens F e M

Versões do EOS são agrupadas em **trens** (4.32, 4.33, … 4.36). O sufixo indica a fase:

| Sufixo | Significado |
|---|---|
| **F** | O release traz funcionalidade nova |
| **M** | O trem está em fase de manutenção (correções) |

Segundo a política de ciclo de vida da Arista (citada por fonte secundária, ver Fontes), cada trem tem suporte por até 36 meses a partir do primeiro release. No lab isso pesa pouco; em produção define a janela de atualização.

### 2.4 As formas de EOS

| Forma | Empacotamento | Plano de dados | Uso |
|---|---|---|---|
| EOS em switch físico | Firmware do equipamento | ASIC (hardware) | Produção |
| **cEOS-lab** | Imagem de container | Software | Laboratório, CI, testes de automação |
| **vEOS-lab** | VM (qcow2 + boot pelo Aboot) | Software | Laboratório quando é preciso uma VM inteira (boot, ZTP) |
| CloudEOS | VM ou container para nuvem | Software com DPDK | Roteador virtual em produção (nuvem) |

**Plano de dados** é a parte do equipamento que encaminha pacotes; **plano de controle** é a parte que decide para onde (protocolos, tabela de rotas). No cEOS-lab e no vEOS-lab o encaminhamento é feito por um agente de software. Desde o EOS 4.30.1F o agente padrão é o **Arfa** (*Arista Forwarding Agent*), que substituiu o agente antigo escrito em Python.

O lab usa **cEOS-lab** por causa da RAM (seção 3). A partir do EOS 4.32.0F, o cEOS-lab detecta sozinho se o host usa cgroups v1 ou v2. Antes disso exigia v1. O Mint 22.3 usa v2, então a versão mínima utilizável é 4.32.0F.

---

## 3. Três formas de virtualizar um sistema de rede

| Forma | Mecanismo | Memória | Exemplo |
|---|---|---|---|
| **Container nativo** | O sistema de rede roda como processos num namespace, usando o kernel do host | Só o que os processos usam | cEOS, SR Linux, FRR |
| **VM** | O sistema roda com kernel próprio sobre hardware virtual (KVM) | Toda a RAM alocada à VM, mais o overhead do QEMU | vEOS no libvirt |
| **VM dentro de container** | Um container com QEMU dentro, que sobe a VM do fabricante (projeto vrnetlab) | Igual à VM: o container é só a embalagem | vEOS, Junos, IOS-XR no containerlab |

A terceira forma confunde com frequência: ela **parece** container (aparece no `docker ps`, é declarada no containerlab), mas consome memória de VM. Por isso rodar vEOS pelo containerlab não economiza RAM.

Ordem de grandeza (fonte comunitária, 2023): ~1,1 GB por nó cEOS; FRR e VyOS na casa de dezenas a poucas centenas de MB. A Fase 0 mede o valor real no lab.

---

## 4. containerlab

### 4.1 O que é

**containerlab** é uma ferramenta de linha de comando que sobe laboratórios de rede a partir de um arquivo YAML declarativo. Ela faz para equipamentos de rede o que o Docker Compose faz para aplicações, com uma diferença central: o Compose liga containers a **redes**; o containerlab liga **interfaces específicas** de containers entre si, como cabos.

### 4.2 Conceitos do arquivo de topologia

```yaml
name: infra-lab-rede            # nome do lab: prefixo dos containers (clab-infra-lab-rede-ceos1)
mgmt:                           # rede de gerência (uma rede Docker)
  network: clab-mgmt
  ipv4-subnet: 10.10.20.0/24
topology:
  kinds:                        # padrões por tipo de nó
    arista_ceos: { image: ceos:4.36.xF }
  nodes:                        # os equipamentos
    ceos1: { kind: arista_ceos, mgmt-ipv4: 10.10.20.11 }
    br-sw1: { kind: bridge }    # uma bridge Linux já existente, tratada como nó
  links:                        # os cabos
    - endpoints: ["ceos1:eth1", "ceos2:eth1"]
```

| Conceito | Definição |
|---|---|
| **kind** | Perfil de inicialização de um tipo de sistema: variáveis de ambiente, comando de entrada, diretórios montados, configuração padrão. `arista_ceos` sabe como subir um cEOS |
| **node** | Um equipamento do lab: um container (ou uma referência a algo externo, como uma bridge) |
| **link** | Um cabo: um par veth entre duas interfaces |
| **rede de gerência** | Rede Docker onde fica a `eth0` de todo nó. Por padrão `172.20.20.0/24`; no lab, `10.10.20.0/24` |
| **diretório do lab** | `clab-<nome>/`, criado ao lado do arquivo de topologia. Guarda o "disco" de cada nó (no cEOS, a `flash`), certificados TLS e o inventário Ansible gerado |

### 4.3 Ciclo de vida de um lab

| Comando | O que faz |
|---|---|
| `containerlab deploy -t lab.clab.yml` | Cria a rede de gerência, os containers e os veth; aplica a configuração inicial |
| `containerlab inspect -t lab.clab.yml` | Lista os nós, estado e IPs de gerência |
| `containerlab save -t lab.clab.yml` | Pede a cada nó para gravar a configuração em execução (no cEOS, equivale a `write`) |
| `containerlab destroy -t lab.clab.yml` | Remove containers e veth; **mantém** o diretório do lab |
| `containerlab deploy … --reconfigure` | Recria os nós descartando o que estava salvo no diretório do lab |

**O que persiste e onde** (ligação com o tópico 2): a configuração do cEOS mora na `flash`, que é um diretório do host montado no container (`clab-infra-lab-rede/ceos1/flash`). Por isso um `destroy` seguido de `deploy` traz o switch de volta com a última configuração salva, e só `--reconfigure` volta à `startup-config` do repositório.

### 4.4 Startup-config no cEOS

- Sem `startup-config`, o containerlab gera uma configuração a partir de um template próprio: usuário `admin/admin`, hostname, interface de gerência, eAPI, gNMI e NETCONF habilitados.
- Com `startup-config`, o arquivo **substitui** o template. O kind `arista_ceos` não tem a modalidade "parcial" que outros kinds têm, então o arquivo precisa conter também a parte de gerência.
- A `startup-config` só vale no primeiro deploy (ou com `--reconfigure`).

### 4.5 Execução sem sudo

A partir da v0.63, o containerlab funciona sem sudo. O pacote instala o binário com o bit **setuid** (o programa roda com permissão de root mesmo chamado por usuário comum) e cria o grupo `clab_admins`. O próprio containerlab verifica se quem chamou pertence ao grupo antes de executar ações privilegiadas.

- **No lab:** é o que permite chamar o containerlab de uma task do mise.
- **Em produção:** setuid root amplia a superfície de ataque; o grupo `clab_admins` passa a ser um grupo privilegiado e deve ser tratado como tal.

### 4.6 Alternativas

| Ferramenta | Abordagem | Diferença para o containerlab |
|---|---|---|
| GNS3, EVE-NG, Cisco CML | Interface gráfica, centradas em VMs | Topologia desenhada, não declarada em arquivo; mais pesadas |
| **netlab** | Camada acima do containerlab e do libvirt | Você declara a intenção (ex.: "OSPF entre r1 e r2") e ele gera topologia **e** configuração |
| Docker Compose | Redes, não cabos | Não liga uma interface específica a outra |

O lab usa containerlab direto porque o objetivo é exercitar cada camada (topologia, NetBox, Ansible) separadamente. O netlab esconderia justamente essas camadas.

---

## 5. A rede virtual do Linux

Toda a conectividade do lab (libvirt, Docker, containerlab) é construída com quatro peças do kernel.

### 5.1 As quatro peças

| Peça | Definição | Comando para ver |
|---|---|---|
| **netns** (*network namespace*) | Pilha de rede isolada: interfaces, rotas, tabela ARP, regras de firewall. Cada container tem a sua | `ip netns` (os do Docker não aparecem por padrão) |
| **veth** | Par de interfaces ligadas como um cabo: o que entra numa ponta sai na outra. As pontas podem estar em netns diferentes | `ip -br link show type veth` |
| **tap** | Interface que entrega quadros Ethernet a um programa em vez de a um cabo. O QEMU usa uma tap para cada NIC de VM (`vnetN`) | `ip -br link show type tun` |
| **bridge** | Switch L2 em software: aprende MACs e encaminha quadros entre as portas plugadas nela | `ip -br link show type bridge`; `bridge link` |

### 5.2 Como cada ferramenta do lab usa essas peças

| Ferramenta | Bridge | O que pluga nela |
|---|---|---|
| libvirt (`lab-dev`) | `virbrN`, com IP `10.10.10.1` no host | Taps das VMs (`enp1s0`) |
| libvirt (`rede-app`, `rede-db`) | `br-sw1`, `br-sw2`, **sem IP** no host | Taps das VMs (NIC de dados) + ponta de veth do containerlab |
| Docker (Compose do NetBox) | `br-<id>` | Ponta de veth de cada container |
| containerlab (gerência) | `br-clab-mgmt`, com IP `10.10.20.1` | Ponta de veth da `eth0` de cada nó |
| containerlab (links) | nenhuma | veth direto entre dois containers |

### 5.3 Por que as bridges de dados não têm IP no host

Uma bridge com IP faz do host um participante L3 daquela rede: ele responde ARP, aceita pacotes e pode rotear entre redes. Se `br-sw1` e `br-sw2` tivessem IP, um pacote de app01 para db01 poderia ser roteado pelo host, contornando os switches. Sem IP, o host só comuta quadros, e o único caminho L3 entre rede-app e rede-db passa por ceos1 e ceos2.

### 5.4 br_netfilter e a chain FORWARD

- O Docker carrega o módulo **`br_netfilter`**. Com ele carregado, quadros que só atravessam uma bridge (sem roteamento) também passam pelas chains do iptables.
- O Docker coloca a política da chain `FORWARD` em **DROP**.
- Somando os dois: qualquer bridge do host, inclusive as do libvirt, passa a descartar tráfego que não tenha regra de aceite.

O containerlab insere regras `ACCEPT` para cada bridge do kind `bridge` que aparece na topologia. As regras **ficam** depois do `destroy`, e a remoção é manual.

---

## 6. Gerência de equipamentos de rede

### 6.1 Gerência dentro e fora de banda

| Modelo | Definição | No lab |
|---|---|---|
| **Dentro de banda** (*in-band*) | A gerência usa a mesma rede que o tráfego de produção | — |
| **Fora de banda** (*out-of-band*, OOB) | Rede separada só para gerência, com interface dedicada | `Management0` dos switches em `10.10.20.0/24`; `enp1s0` das VMs em `10.10.10.0/24` |

Com gerência fora de banda, um erro de configuração no plano de dados (rota apagada, interface desligada) não corta o acesso de quem vai corrigir.

### 6.2 VRF de gerência

**VRF** (*Virtual Routing and Forwarding*) é uma tabela de rotas separada dentro do mesmo equipamento. Cada interface pertence a uma VRF, e um pacote só é roteado com as rotas da VRF da interface por onde entrou.

Colocar a `Management0` na VRF `MGMT` resolve um problema concreto: a gerência precisa de uma rota default (para alcançar o host em `10.10.20.1`). Na tabela global, essa default capturaria qualquer destino desconhecido e mascararia erros de roteamento nos experimentos. Na VRF `MGMT`, a tabela global fica só com o que o laboratório de roteamento declarar.

### 6.3 Formas de falar com o EOS

| Interface | Transporte | Formato | Porta no cEOS do containerlab | Uso típico |
|---|---|---|---|---|
| CLI por SSH | SSH | Texto | 22 | Humano; Ansible `network_cli` |
| **eAPI** | HTTPS | JSON-RPC: envia comandos de CLI, recebe JSON | 443 | Ansible `httpapi`, scripts |
| NETCONF | SSH | XML (modelos YANG) | 830 | Ferramentas baseadas em modelo |
| **gNMI** | gRPC | Protobuf (modelos YANG, OpenConfig) | 6030 (sem TLS no padrão do containerlab) | Telemetria por streaming (tópico 9) |

**eAPI** é o caminho do lab para configuração: o Ansible manda os mesmos comandos que um humano digitaria, mas recebe as respostas estruturadas em JSON, sem precisar interpretar texto de tela.

---

## 7. Ansible para equipamentos de rede

### 7.1 A diferença de execução

| | Linux (app01, db01) | Equipamento de rede (ceos1, ceos2) |
|---|---|---|
| Onde o módulo roda | **No alvo**: o Ansible copia o módulo Python por SSH e executa lá | **No nó de controle** (o notebook): o equipamento não roda Python |
| Como fala com o alvo | SSH + Python remoto | Plugin de conexão: `network_cli` (CLI por SSH) ou `httpapi` (eAPI) |
| Variáveis que mudam | `ansible_user`, `ansible_host` | Também `ansible_connection` e `ansible_network_os` (`arista.eos.eos`) |

### 7.2 Módulos de recurso e seus estados

A coleção `arista.eos` tem **módulos de recurso**: cada um cuida de uma parte da configuração (`eos_interfaces`, `eos_l3_interfaces`, `eos_static_routes`, …) e aceita um `state` que diz **como** a configuração declarada se compara com a existente:

| `state` | Efeito |
|---|---|
| `merged` | Acrescenta o que foi declarado; não remove nada |
| `replaced` | Para cada item declarado (ex.: cada interface), substitui a configuração dele pela declarada |
| `overridden` | Toda a configuração daquele recurso passa a ser exatamente a declarada; o que não foi declarado é removido |
| `deleted` | Remove a configuração dos itens declarados |
| `gathered` | Lê a configuração atual e devolve em formato estruturado (não muda nada) |
| `rendered` | Gera os comandos que seriam aplicados, sem conectar no equipamento |
| `parsed` | Converte um texto de configuração em dados estruturados |

`overridden` é a forma mais pura de "estado desejado": o equipamento passa a ter **só** o que está declarado. É também a mais perigosa, porque remove o que não foi declarado.

### 7.3 Configuração em execução × configuração de inicialização

| Termo | Onde vive | Quando muda |
|---|---|---|
| **running-config** | Memória (Sysdb) | A cada comando aplicado |
| **startup-config** | `flash` (`/mnt/flash/startup-config`) | Só com `write memory` (ou `containerlab save`) |

Uma mudança feita e não gravada some no próximo reinício. O Ansible deve gravar ao final (os módulos da coleção têm opção para isso, ou se usa um handler com `write memory`).

---

## 8. NetBox para rede

### 8.1 Os dois modelos

| Modelo | Objetos | Usado no lab para |
|---|---|---|
| Virtualização | Cluster, Virtual Machine, VM Interface | app01, db01 (já em uso) |
| **DCIM** (*Data Center Infrastructure Management*) | Manufacturer, Device Type, Platform, Device Role, Site, Device, Interface, Cable | ceos1, ceos2 (Fase 3) |
| IPAM (comum aos dois) | VRF, Prefix, IP Address | Todos os endereços do plano |

| Objeto DCIM | Valor no lab |
|---|---|
| Manufacturer | `Arista` |
| Device Type | `cEOS-lab` (fabricante Arista) |
| Platform | `eos`: liga o device ao sistema operacional (o Ansible agrupa por ela) |
| Device Role | função no desenho, ex.: `roteador-lab` |
| Device | `ceos1`, `ceos2` |
| Interface | `Management0`, `Ethernet1`, `Ethernet2`, `Loopback0` |
| Cable | liga duas interfaces (ex.: `ceos1:Ethernet1` ↔ `ceos2:Ethernet1`) |
| VRF | `MGMT` |

### 8.2 Config context

O NetBox não tem um modelo nativo de rota estática. Para dados que o modelo não cobre, existe o **config context**: um documento JSON associado a devices (por site, função, plataforma ou diretamente). O inventário do Ansible entrega esse JSON como variável do host. É o lugar natural para as rotas estáticas da linha de base no lab.

### 8.3 Sentido do fluxo: documentação × intenção

| Fluxo | Quem é a verdade | Exemplo no lab |
|---|---|---|
| **Quem cria registra** | O código que criou o recurso; o NetBox documenta | VMs: OpenTofu cria no libvirt e registra no NetBox |
| **O NetBox é a intenção** | O NetBox; a automação faz o equipamento obedecer | Switches (Fase 3): o Ansible lê o NetBox e configura o EOS |

O segundo é o padrão de mercado para rede: projeta-se no NetBox (endereços, cabos, funções) e a configuração é gerada a partir dele.

---

## 9. Roteamento mínimo para o lab

### 9.1 Tabela de rotas e maior prefixo

Cada rota diz "para este destino, mande para este próximo salto (*next-hop*)". Quando várias rotas cobrem o mesmo destino, vence a **mais específica** (maior prefixo, *longest prefix match*).

Em app01, depois da Fase 1:

| Rota | Próximo salto | Interface |
|---|---|---|
| `0.0.0.0/0` (default) | `10.10.10.1` | `enp1s0` (gerência) |
| `10.10.10.0/24` | — (diretamente conectada) | `enp1s0` |
| `10.20.0.0/16` | `10.20.1.1` (ceos1) | NIC de dados |
| `10.20.1.0/24` | — (diretamente conectada) | NIC de dados |

Para `10.20.2.12` (db01), as rotas que cobrem são a default (/0) e a `10.20.0.0/16`. Vence a /16: o pacote vai para o ceos1. Para `8.8.8.8`, só a default cobre: o pacote sai pelo NAT do libvirt.

### 9.2 Peças usadas na linha de base

| Peça | Definição | No lab |
|---|---|---|
| `ip routing` | Liga o roteamento IP no EOS; sem ele o switch não encaminha entre interfaces L3 | ceos1, ceos2 |
| `no switchport` | Transforma uma porta de switch (L2) em porta roteada (L3, com IP) | Ethernet1, Ethernet2 |
| Rota estática | Rota declarada à mão | ceos1: `10.20.2.0/24` via `10.20.255.1` |
| **/31** | Prefixo de 2 endereços, sem rede nem broadcast, para enlaces ponto a ponto (RFC 3021) | `10.20.255.0/31` |
| Loopback | Interface lógica sempre ativa; endereço estável do equipamento | `10.20.254.1/32`, `10.20.254.2/32` |
| Router-id | Identificador de um roteador num protocolo (OSPF, BGP); costuma ser o loopback | Experimentos futuros |

### 9.3 Próximos passos (experimentos)

| Tema | O que muda em relação à linha de base |
|---|---|
| OSPF | As rotas deixam de ser declaradas e passam a ser aprendidas; os dois switches trocam o que conhecem |
| BGP | Sessão entre os loopbacks; políticas decidem o que anunciar |
| VRFs de dados | rede-app e rede-db em tabelas separadas; comunicação só com vazamento de rotas (*route leaking*) declarado |

---

## 10. Day 0, Day 1, Day 2

| Fase | Pergunta que responde | No lab |
|---|---|---|
| **Day 0** | O equipamento é alcançável? | `startup-config` mínima: gerência, usuário, APIs |
| **Day 1** | O equipamento faz o seu papel? | Interfaces, endereços, rotas (Fase 2 pela startup-config; Fase 3 pelo Ansible) |
| **Day 2** | O equipamento continua como deveria? | Detecção de drift (`--check --diff`), mudanças controladas, telemetria |

Separar Day 0 de Day 1 tem um efeito prático: a `startup-config` do repositório muda raramente, e todo o resto passa a ter um único dono (o Ansible lendo o NetBox).

---

## 11. Estado desejado × estado real

| Camada | Estado desejado | Estado real | Quem compara e corrige |
|---|---|---|---|
| Redes e NICs das VMs | código `.tf` | redes e domínios no libvirt | `tofu plan` / `apply` (sob comando) |
| Switches e cabos | `lab.clab.yml` | containers, veth, portas nas bridges | `containerlab deploy` (sob comando) |
| Inventário de rede | código `.tf` | objetos no NetBox | `tofu plan` / `apply` |
| Endereçamento das VMs | NetBox | IPs e rotas nas VMs | Ansible |
| Configuração dos switches | NetBox + roles | running-config do EOS | Ansible (`changed` só quando difere) |
| Caminho do tráfego | o desenho | resultado do traceroute | teste de aceitação (só detecta) |

---

## 12. No lab × em produção

| Aspecto | No lab | Em produção/empresa |
|---|---|---|
| Equipamento | cEOS-lab, encaminhamento por software | Switch físico com ASIC; cEOS como gêmeo para testar mudanças |
| Cabos | veth criados por software | Cabos físicos; o NetBox documenta e o LLDP confirma |
| Gerência | Bridge Docker alcançável só pelo host | Rede OOB dedicada, VRF de gerência, ACL de gerência |
| Autenticação | Usuário local com senha no sops | AAA central (TACACS+/RADIUS), contas de serviço com escopo |
| Certificado da eAPI | CA local do containerlab, validação desligada | PKI interna, validação ligada |
| Mudanças | Ansible direto | Janela de mudança, aprovação, às vezes orquestrador (ex.: CloudVision) |

---

## 13. Fontes

- containerlab, kind Arista cEOS (template padrão, startup-config, VRF de gerência, cgroups, Arfa, portas de gerência): https://containerlab.dev/manual/kinds/ceos/ (v0.82)
- containerlab, kind Linux bridge (bridge pré-criada, regras de FORWARD): https://containerlab.dev/manual/kinds/bridge
- containerlab, rede de gerência: https://containerlab.dev/manual/network/
- containerlab, instalação e operação sem sudo: https://containerlab.dev/install/
- containerlab, kinds suportados: https://containerlab.dev/manual/kinds/
- Arista, documentação de software (boletins EOS 4.36.x): https://www.arista.com/support/product-documentation/policies
- Política de ciclo de vida do EOS, citada por endoflife.ai (fonte secundária, 10/2026): https://endoflife.ai/article-arista-eos-eol
- Coleção `arista.eos` (conexões, versões de Ansible): https://catalog.redhat.com/software/collection/arista/eos
- Plugin de inventário `netbox.netbox.nb_inventory`: https://docs.ansible.com/ansible/latest/collections/netbox/netbox/nb_inventory_inventory.html
- moby/libnetwork #2488 (Docker liga a filtragem em todas as bridges): https://github.com/docker/libnetwork/issues/2488
- ipSpace, memória de containers de rede (comunitária, 2023): https://blog.ipspace.net/2023/06/learn-routing-protocols-frr/
- RFC 3021, prefixos /31: https://www.rfc-editor.org/rfc/rfc3021

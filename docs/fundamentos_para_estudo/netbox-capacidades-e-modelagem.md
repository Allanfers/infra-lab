# NetBox: capacidades, casos de uso e modelagem de dados

> Referência para a Fase 0 de `../06-plano-implementacao-banco-de-dados.md` (estudar o modelo do NetBox antes de desenhar o seu).
> Números e estruturas conferidos no banco do lab em 26/10/2026: NetBox 4.6.5, PostgreSQL 18.6. Como explorar: `manual-banco-de-dados.md`.

**Conteúdo**

1. O que o NetBox é (e o que não é)
2. Capacidades, por módulo
3. Caso de uso: rede de datacenter, VMware com vDS, clusters e nodes
4. Análise de DBA: a modelagem de dados do NetBox
5. O que levar para o seu schema

---

## 1. O que o NetBox é (e o que não é)

O NetBox é uma **fonte de verdade** (*source of truth*) de infraestrutura. Ele registra o **estado pretendido**: o que deveria existir, onde, ligado a quê, com qual endereço. A automação lê dele para configurar a infraestrutura, e as ferramentas de verificação comparam o real com o que está registrado.

| É | Não é |
|---|---|
| Inventário de equipamentos, racks, cabos, energia | Ferramenta de monitoramento (não sabe se algo está no ar) |
| IPAM: redes, IPs, VLANs, VRFs | Ferramenta de descoberta automática (não varre a rede sozinho) |
| Inventário de virtualização: clusters, hosts, VMs | Gerenciador de configuração (não aplica nada nos equipamentos) |
| API para a automação (REST e GraphQL) | Banco de dados de métricas ou logs |

A descoberta e a sincronização existem, mas como ferramentas em volta: scripts próprios, plugins e produtos da NetBox Labs. No lab, quem registra é o OpenTofu, e quem lê é o Ansible.

## 2. Capacidades, por módulo

Os módulos aparecem no prefixo das tabelas do banco (`dcim_`, `ipam_`…), por isso estão na mesma ordem da seção 4.

| Módulo | O que modela | Objetos principais |
|---|---|---|
| **Organização** (parte de `dcim`) | Onde as coisas estão | Regiões e grupos de sites (hierárquicos), sites, locais (salas, andares; hierárquicos) |
| **Racks** (`dcim`) | Espaço físico | Racks, tipos e funções de rack, reservas de unidades (U), peso e dimensões |
| **Equipamentos** (`dcim`) | O que está instalado | Fabricantes, tipos de dispositivo (modelos), funções, plataformas (sistema operacional), dispositivos, módulos e baias, chassis virtual (pilha de switches), contextos virtuais (VDC) |
| **Componentes** (`dcim`) | As portas de cada equipamento | Interfaces físicas, virtuais e LAG; portas de console, de energia e tomadas; portas frontais e traseiras (patch panels); itens de inventário; MACs |
| **Cabeamento** (`dcim`) | O que está ligado a quê | Cabos com as duas pontas, feixes de cabos, e o **caminho** calculado de ponta a ponta (atravessando patch panels) |
| **Energia** (`dcim`) | Alimentação elétrica | Quadros de energia, circuitos de alimentação (feeds), portas e tomadas |
| **IPAM** (`ipam`) | Endereçamento | RIRs, agregados, prefixos (hierárquicos, com utilização calculada), faixas de IP, IPs, VRFs, route targets, VLANs e grupos de VLAN, tradução de VLAN, ASNs, grupos FHRP (VRRP/HSRP), serviços (porta e protocolo) |
| **Circuitos** (`circuits`) | Links de operadoras | Provedores, contas, redes de provedor, circuitos e terminações, circuitos virtuais |
| **Virtualização** (`virtualization`) | Ambientes virtuais | Tipos de cluster (vSphere, Proxmox, libvirt…), grupos de cluster, clusters, VMs, tipos de VM, interfaces e discos de VM |
| **VPN** (`vpn`) | Túneis e serviços L2 | Túneis e terminações, políticas IKE/IPsec, L2VPN (VXLAN, EVPN, VPLS) |
| **Wireless** (`wireless`) | Redes sem fio | Redes (SSIDs), grupos, enlaces ponto a ponto |
| **Tenancy** (`tenancy`) | Para quem / de quem | Tenants (clientes, áreas), grupos; contatos, funções e atribuições de contato |

Recursos de plataforma, que valem para todos os módulos:

| Recurso | Para que serve |
|---|---|
| **API REST e GraphQL** | Tudo o que a interface faz; é por ela que o OpenTofu e o Ansible conversam com o NetBox |
| **Tokens e permissões por objeto** | Permissões com filtro (por exemplo, "pode editar só os dispositivos do site X") |
| **Campos personalizados** | Acrescentar atributos a qualquer tipo de objeto sem alterar o código (por exemplo, "contrato de suporte") |
| **Tags** | Marcar objetos de qualquer tipo; no lab: `opentofu`, `role-app`, `role-db` |
| **Config contexts e config templates** | Dados de configuração (JSON) herdados por região, site, função, plataforma…; templates Jinja2 que geram a configuração do equipamento a partir desses dados |
| **Registro de mudanças** | Toda alteração fica registrada com quem, quando, o antes e o depois |
| **Journal** | Anotações datadas em qualquer objeto (por exemplo, "trocada a fonte em 12/03") |
| **Event rules e webhooks** | Disparar uma chamada HTTP ou um script quando um objeto muda |
| **Scripts personalizados** | Código Python executado dentro do NetBox (validações, criação em lote) |
| **Data sources** | Sincronizar scripts, templates e config contexts a partir de um repositório git |
| **Busca global, favoritos, notificações, filtros salvos, exportação** | Uso diário pela interface |
| **Plugins** | Extensões que acrescentam modelos e telas: por exemplo, o de *branching* (mudanças em ramificações, com revisão antes de aplicar) e o de objetos personalizados |

## 3. Caso de uso: rede de datacenter, VMware com vDS, clusters e nodes

### O cenário

Uma empresa com um datacenter (`DC-SP1`) e uma sala técnica de contingência (`DC-SP2`):

- **Rede**: dois *spines* e quatro *leafs* (topologia spine-leaf), um par de firewalls em alta disponibilidade, um switch de gerência fora de banda (OOB) e um servidor de console. Dois links de internet de operadoras diferentes.
- **VMware vSphere**: um vCenter com dois clusters:
  - `PROD-01`: 4 hosts ESXi (nodes), vSAN, para as aplicações;
  - `MGMT-01`: 3 hosts ESXi, para vCenter, NSX e ferramentas.
- Cada cluster usa um **vSphere Distributed Switch (vDS)** com *port groups* por VLAN (aplicação, banco, vMotion, vSAN, gerência). Cada host tem 4 placas físicas (vmnic0 a vmnic3), duas ligadas a cada leaf do par.

### Como fica no NetBox

**Local físico**

| Objeto | Registro |
|---|---|
| Região | `Brasil` → `São Paulo` |
| Sites | `DC-SP1`, `DC-SP2` |
| Local | `DC-SP1` → `Sala 1` |
| Racks | `R01` a `R06`, com cada equipamento numa posição (U) e face |

**Rede**

| Objeto | Registro |
|---|---|
| Tipos de dispositivo | Os modelos reais dos spines, leafs e firewalls, com todas as portas. A biblioteca comunitária (*devicetype-library*) já tem a maioria; ao criar um dispositivo, as portas são criadas a partir do tipo |
| Dispositivos | `sp1-spine-01/02`, `sp1-leaf-01..04` (função `leaf`), `sp1-fw-01/02` (função `firewall`), `sp1-oob-01`, `sp1-console-01` |
| Chassis virtual | O par de firewalls em HA, ou um par de leafs em MLAG, como uma pilha lógica |
| Interfaces | `Ethernet1/1..48` nos leafs; `Port-Channel10` como LAG, com as interfaces-membro apontando para ele; `Vlan100` como interface virtual com IP |
| Cabos | Leaf `Ethernet1/10` ↔ porta traseira do patch panel ↔ porta frontal ↔ `vmnic0` do ESXi. O NetBox calcula o caminho completo |
| Circuitos | Duas operadoras, um circuito cada, com terminação no `sp1-fw-01/02` |
| IPAM | VRF `PROD`; agregado `10.0.0.0/8`; prefixos `10.20.0.0/16` (site) → `10.20.10.0/24` (VLAN 10, aplicação); IP de gerência de cada equipamento como *OOB IP* |

**Virtualização**

| Objeto | Registro |
|---|---|
| Tipo de cluster | `VMware vSphere` |
| Grupo de cluster | `vCenter SP1` (o datacenter lógico do vCenter) |
| Clusters | `PROD-01` e `MGMT-01`, com escopo no site `DC-SP1` |
| Nodes (hosts ESXi) | **Dispositivos** com função `hypervisor`, tipo do servidor real (por exemplo, um modelo de 2U), no rack e posição certos, **associados ao cluster** (campo `cluster` do dispositivo) |
| Interfaces físicas dos hosts | `vmnic0..3` no dispositivo, cada uma cabeada a um leaf |
| Interfaces VMkernel | Interfaces virtuais no dispositivo: `vmk0` (gerência), `vmk1` (vMotion), `vmk2` (vSAN), cada uma com seu IP e VLAN |
| VMs | No cluster `PROD-01`, com vCPU, memória, discos virtuais, plataforma (sistema operacional), função, tenant e interfaces com IP |

**O vDS**

O NetBox **não tem um objeto "distributed switch" nem "port group"**. As modelagens usadas na prática:

1. **Grupo de VLAN com escopo no cluster** (a mais comum): um grupo `vds-prod-01` com escopo `cluster = PROD-01`, contendo as VLANs que são os port groups (10 aplicação, 20 banco, 30 vMotion, 40 vSAN). As interfaces de VM recebem a VLAN do port group (modo *access*, `untagged_vlan`).
2. **Campos personalizados** nas interfaces de VM (`port_group`) e no cluster (`vds_name`), quando o nome do port group não corresponde a uma VLAN.
3. **Plugin de objetos personalizados**, para modelar vDS e port group como objetos próprios, com relações.

### O que esse registro permite

- **Configuração dos leafs a partir do NetBox**: as portas dos leafs ligadas a `vmnic*` recebem, em modo *tagged*, as VLANs do grupo `vds-prod-01`. Um *config template* (Jinja2) gera a configuração, e o Ansible aplica. O port group criado no vCenter e a VLAN liberada no switch vêm do mesmo registro.
- **Verificação de consistência**: um script compara as VLANs do grupo do cluster com as VLANs *tagged* nas portas dos leafs ligadas aos hosts do cluster. Uma VLAN que falta numa porta é um vMotion que vai falhar só naquele host.
- **Análise de impacto**: "vou desligar o `sp1-leaf-03` para atualizar o firmware". Pelos cabos: leaf-03 → `vmnic1` e `vmnic3` dos hosts → hosts do cluster `PROD-01` → VMs do cluster. A pergunta "algum host fica sem uplink?" tem resposta pelo registro, antes da janela.
- **Planejamento de capacidade**: soma de vCPU e memória das VMs por cluster × recursos dos hosts (campos personalizados ou a plataforma); utilização dos prefixos.
- **Alocação de IP para uma VM nova**: a API devolve o próximo IP livre do prefixo da VLAN 10 (`/api/ipam/prefixes/<id>/available-ips/`), e o OpenTofu ou o Ansible o reserva e usa. É o mesmo princípio do lab, em escala.

### Limites, para registrar no ADR do plano

- **A VM aponta para o cluster, não para o host em que está rodando.** O DRS e o vMotion movem as VMs o tempo todo; o NetBox até aceita o host (`device`) numa VM, mas manter isso atualizado exige sincronização frequente. A prática é registrar só o cluster.
- **O vCenter continua sendo a fonte de verdade das VMs** na maioria das empresas: elas são criadas lá, e uma sincronização (scripts próprios, ferramentas da comunidade ou produtos de descoberta) as traz para o NetBox. Quando a criação nasce na automação (como no lab), o NetBox pode ser a origem.
- O NetBox não sabe se o cabo está realmente ligado nem se a VLAN está realmente liberada: quem compara o registro com a realidade são os scripts e as ferramentas de verificação.

## 4. Análise de DBA: a modelagem de dados do NetBox

> Esta seção é a leitura de um DBA sobre o schema, a partir do próprio banco do lab (`information_schema`, `pg_constraint`, `pg_index`). Os "prováveis motivos" são a interpretação de quem analisa: a documentação do NetBox explica parte das decisões, mas não todas.

### Visão geral

| Item | Valor no lab |
|---|---|
| SGBD | PostgreSQL 18.6 (o NetBox exige PostgreSQL; não aceita MySQL nem SQLite) |
| Quem gera o schema | O ORM do Django, a partir das classes Python; **770 migrations** aplicadas |
| Tabelas no schema `public` | **198**, em 15 prefixos |
| Chaves estrangeiras | **520**, todas `ON DELETE NO ACTION` e `DEFERRABLE INITIALLY DEFERRED` |
| Tabelas com `custom_field_data` (JSONB) | 94 |
| Tabelas com `owner_id` | 96 |
| Tamanho do banco | 26 MB (2 VMs, 50 mudanças registradas) |

### As tabelas, por módulo

Lista completa do banco do lab, sem o prefixo do módulo. Tabelas com dois nomes (`interface_tagged_vlans`) são **tabelas de ligação** de relações muitos-para-muitos.

| Módulo | Tabelas |
|---|---|
| `dcim` (53) | cable, cablebundle, cablepath, cabletermination, consoleport, consoleporttemplate, consoleserverport, consoleserverporttemplate, device, devicebay, devicebaytemplate, devicerole, devicetype, frontport, frontporttemplate, interface, interface_tagged_vlans, interface_vdcs, interface_wireless_lans, interfacetemplate, inventoryitem, inventoryitemrole, inventoryitemtemplate, location, macaddress, manufacturer, module, modulebay, modulebaytemplate, moduletype, moduletypeprofile, platform, portmapping, porttemplatemapping, powerfeed, poweroutlet, poweroutlettemplate, powerpanel, powerport, powerporttemplate, rack, rackgroup, rackreservation, rackrole, racktype, rearport, rearporttemplate, region, site, site_asns, sitegroup, virtualchassis, virtualdevicecontext |
| `ipam` (21) | aggregate, asn, asnrange, fhrpgroup, fhrpgroupassignment, ipaddress, iprange, prefix, rir, role, routetarget, service, service_ipaddresses, servicetemplate, vlan, vlangroup, vlantranslationpolicy, vlantranslationrule, vrf, vrf_export_targets, vrf_import_targets |
| `virtualization` (8) | cluster, clustergroup, clustertype, virtualdisk, virtualmachine, virtualmachinetype, vminterface, vminterface_tagged_vlans |
| `circuits` (12) | circuit, circuitgroup, circuitgroupassignment, circuittermination, circuittype, provider, provider_asns, provideraccount, providernetwork, virtualcircuit, virtualcircuittermination, virtualcircuittype |
| `vpn` (14) | ikepolicy, ikepolicy_proposals, ikeproposal, ipsecpolicy, ipsecpolicy_proposals, ipsecprofile, ipsecproposal, l2vpn, l2vpn_export_targets, l2vpn_import_targets, l2vpntermination, tunnel, tunnelgroup, tunneltermination |
| `wireless` (3) | wirelesslan, wirelesslangroup, wirelesslink |
| `tenancy` (7) | contact, contact_groups, contactassignment, contactgroup, contactrole, tenant, tenantgroup |
| `extras` (43) | bookmark, cachedvalue, configcontext, configcontext_cluster_groups, configcontext_cluster_types, configcontext_clusters, configcontext_device_types, configcontext_locations, configcontext_platforms, configcontext_regions, configcontext_roles, configcontext_site_groups, configcontext_sites, configcontext_tags, configcontext_tenant_groups, configcontext_tenants, configcontextprofile, configtemplate, customfield, customfield_object_types, customfieldchoiceset, customlink, customlink_object_types, dashboard, eventrule, eventrule_object_types, exporttemplate, exporttemplate_object_types, imageattachment, journalentry, notification, notificationgroup, notificationgroup_groups, notificationgroup_users, savedfilter, savedfilter_object_types, script, subscription, tableconfig, tag, tag_object_types, taggeditem, webhook |
| `core` (8) | autosyncrecord, configrevision, datafile, datasource, job, managedfile, objectchange, objecttype |
| `users` (15) | group, group_object_permissions, group_permissions, objectpermission, objectpermission_object_types, owner, owner_user_groups, owner_users, ownergroup, token, user, user_groups, user_object_permissions, user_user_permissions, userconfig |
| `django`, `auth`, `taggit`, `social`, `thumbnail` (14) | Infraestrutura do Django e de bibliotecas: content_type, migrations, session; group, group_permissions, permission; tag, taggeditem (vazias, ver adiante); tabelas de login social; cache de miniaturas |

### O núcleo que o lab usa

```
virtualization_clustertype ──< virtualization_cluster >── virtualization_clustergroup
                                     │  scope (genérico: site, região, local…)
                                     │
dcim_device (hosts) >── cluster ─────┤
                                     │
                     virtualization_virtualmachine ──── primary_ip4_id ──> ipam_ipaddress
                                     │                                        │
                                     └──< virtualization_vminterface <── assigned_object (genérico)
                                                 │
                                                 └── primary_mac_address_id ──> dcim_macaddress
                                                                                    │
                                                         assigned_object (genérico) ┘

extras_tag ──< extras_taggeditem >── (content_type_id, object_id) → qualquer objeto
ipam_prefix (cidr) ── scope (genérico) / vrf / vlan
```

`──<` = um para muitos. "Genérico" = referência por tipo + id, sem chave estrangeira (padrão 4).

### Padrões de modelagem e prováveis motivos

**1. Schema gerado pelo ORM, não desenhado em SQL**

- Nomes `<módulo>_<modelo>`, chave primária `id bigint` em todas as entidades, `created` e `last_updated` em quase todas.
- O NetBox é uma aplicação Django: o modelo vive no código Python e as migrations são geradas a partir dele. O schema acompanha o código versão a versão (770 migrations), e a mesma definição gera o banco, os formulários, a API e os filtros.
- **Consequência para o DBA**: o banco não é a interface. Escrever direto nas tabelas fura validações, caches, contadores e o registro de mudanças (padrões 6, 7 e 10). Ler direto é seguro; escrever é pela API.

**2. Chaves estrangeiras `NO ACTION` e `DEFERRABLE INITIALLY DEFERRED` (todas as 520)**

- O banco não faz `CASCADE` nem `SET NULL`: quem decide o que acontece ao apagar um objeto é o Django, que executa os `DELETE` e `UPDATE` na ordem certa.
- **Motivos prováveis**: (a) o Django precisa ver cada objeto apagado para registrar a mudança e disparar eventos (webhooks); um `CASCADE` no banco apagaria linhas sem que a aplicação soubesse. (b) Referências circulares: a VM aponta para o IP primário, e o IP aponta para a interface da VM. Com a verificação adiada para o fim da transação, dá para criar e apagar os dois lados na mesma transação sem violar a chave no meio do caminho.

**3. Chave substituta + unicidade natural com expressões e índices parciais**

Exemplos reais do banco:

```sql
-- nome de dispositivo único por site, sem diferenciar maiúsculas, quando não há tenant...
CREATE UNIQUE INDEX dcim_device_unique_name_site
  ON dcim_device (lower(name), site_id) WHERE tenant_id IS NULL;
-- ...e por site + tenant quando há
CREATE UNIQUE INDEX dcim_device_unique_name_site_tenant
  ON dcim_device (lower(name), site_id, tenant_id);
-- VM: nome único por cluster (e variações por tenant e por host)
CREATE UNIQUE INDEX virtualization_virtualmachine_unique_name_cluster
  ON virtualization_virtualmachine (lower(name), cluster_id) WHERE tenant_id IS NULL;
-- interface: nome único por dispositivo
CREATE UNIQUE INDEX dcim_interface_unique_device_name ON dcim_interface (device_id, name);
```

- **Por que o índice parcial**: em SQL, `NULL` não é igual a `NULL`. Um `UNIQUE (name, site_id, tenant_id)` aceitaria dois `app01` no mesmo site se os dois tivessem `tenant_id` nulo. Dois índices (um para "sem tenant", outro para "com tenant") resolvem.
- **Por que `lower(name)`**: `App01` e `app01` são o mesmo equipamento para quem opera.
- **Por que chave substituta (`id`) e não o nome**: nomes mudam (renomear um equipamento não pode reescrever todas as tabelas que o referenciam), e a unicidade natural depende de contexto (site, tenant).
- **IP não é único no banco**: `ipam_ipaddress.address` tem índice, mas não `UNIQUE`. O mesmo IP pode existir em VRFs diferentes, ou duplicado de propósito (anycast, VIPs); a unicidade é uma regra configurável, verificada pela aplicação.

**4. Relações genéricas (tipo do objeto + id)**

| Tabela | Colunas | Pode apontar para |
|---|---|---|
| `ipam_ipaddress` | `assigned_object_type_id`, `assigned_object_id` | Interface de dispositivo, interface de VM, grupo FHRP |
| `dcim_macaddress` | `assigned_object_type_id`, `assigned_object_id` | Interface de dispositivo ou de VM |
| `dcim_cabletermination` | `termination_type_id`, `termination_id` | Interface, porta de console, de energia, frontal, traseira, terminação de circuito… |
| `extras_taggeditem` | `content_type_id`, `object_id` | Qualquer objeto |
| `core_objectchange` | `changed_object_type_id`, `changed_object_id` | Qualquer objeto |
| `ipam_prefix`, `virtualization_cluster`, `ipam_vlangroup`, `wireless_wirelesslan` | `scope_type_id`, `scope_id` | Região, grupo de sites, site, local (e cluster, no grupo de VLAN) |

O tipo aponta para `django_content_type` (estendida por `core_objecttype`, que acrescenta os recursos de cada tipo).

- **Motivo**: polimorfismo. Um IP numa interface física e um IP numa interface de VM são o mesmo conceito; sem a relação genérica, seriam necessárias uma coluna (e uma chave estrangeira) por tipo possível, ou uma tabela de IP por tipo de interface.
- **Custo**: o banco não garante que o `assigned_object_id` exista; não há chave estrangeira. A integridade é da aplicação. Os índices compostos `(tipo, id)` existem para as buscas (`ipam_ipaddr_assigne_890ab8_idx`, `ipam_prefix_scope_t_fe84a6_idx`).

**5. Tipos nativos do PostgreSQL para rede**

- `inet` (IP com máscara: `10.10.10.11/24`) em `ipam_ipaddress.address`; `cidr` (rede) em `ipam_prefix.prefix`, `ipam_aggregate`, `ipam_iprange`; `macaddr` em `dcim_macaddress`; `macaddr8` (WWN) em `dcim_interface.wwn`.
- **Índice GiST** em `ipam_prefix (prefix inet_ops)`: acelera "quais prefixos contêm este IP" e "quais estão dentro deste" (operadores `>>=` e `<<=`), que são a base da hierarquia do IPAM.
- **Índice funcional** em `ipam_ipaddress (host(address)::inet)`: busca pelo IP sem a máscara.
- **Motivo**: o banco valida o formato e entende contenção de redes. É a razão principal de o NetBox exigir PostgreSQL. No MySQL, isso vira texto ou binário e lógica na aplicação (decisão D1 do plano).

**6. Hierarquias: árvore pré-calculada (MPTT) e hierarquia derivada**

- Colunas `lft`, `rght`, `tree_id`, `level` (biblioteca *django-mptt*) em: `dcim_region`, `dcim_sitegroup`, `dcim_location`, `dcim_devicerole`, `dcim_platform`, `dcim_inventoryitem`, `dcim_inventoryitemtemplate`, `dcim_modulebay`, `tenancy_tenantgroup`, `tenancy_contactgroup`, `wireless_wirelesslangroup`.
- Cada nó guarda o intervalo `[lft, rght]` dos descendentes: "todos os locais dentro de `Sala 1`" vira um `BETWEEN`, sem consulta recursiva.
- **Custo**: inserir ou mover um nó renumera parte da árvore. Funciona porque essas árvores mudam pouco e são lidas o tempo todo (filtros por região, por local).
- **Prefixos não usam MPTT**: a hierarquia deles é derivada do próprio endereço (e da VRF). O NetBox guarda o resultado em `_depth` e `_children` e recalcula quando um prefixo muda.

**7. Desnormalização controlada (colunas com `_` na frente)**

| Coluna | Onde | O que guarda |
|---|---|---|
| `_site_id`, `_region_id`, `_site_group_id`, `_location_id` | `ipam_prefix`, `virtualization_cluster`, `dcim_interface`, `dcim_cabletermination` | O local resolvido a partir do escopo genérico ou do dispositivo |
| `interface_count`, `console_port_count`… | `dcim_device`, `virtualization_virtualmachine` | Contadores de componentes |
| `_name` | `dcim_interface`, `dcim_interfacetemplate`, `virtualization_vminterface` | O nome "naturalizado" para ordenar `Ethernet1/2` antes de `Ethernet1/10` |
| `_abs_length`, `_abs_weight` | `dcim_cable`, `dcim_rack` | Comprimento e peso convertidos para uma unidade única |
| `_path_id` → `dcim_cablepath` (`path` JSONB, `_nodes` array com índice GIN) | `dcim_interface` e outros | O caminho de cabos calculado de ponta a ponta |
| `_depth`, `_children` | `ipam_prefix` | Posição na hierarquia de prefixos |

- **Motivo**: desempenho de leitura. Filtrar "prefixos do site X" quando o escopo é genérico exigiria resolver o tipo e subir hierarquias a cada consulta; a interface lista contadores em toda página; o caminho de cabos atravessa patch panels e seria caro recalcular.
- **Custo**: a consistência depende da aplicação (sinais do Django recalculam ao salvar). É mais um motivo para nunca escrever direto no banco.

**8. JSONB para extensibilidade**

- `custom_field_data` em 94 tabelas: os campos personalizados de cada objeto, num JSON. A definição dos campos (tipo, validação, obrigatoriedade) fica em `extras_customfield`.
- `local_context_data` em dispositivos e VMs, `extras_configcontext.data`: dados de configuração mesclados por hierarquia.
- `core_objectchange.prechange_data` e `postchange_data`: o objeto inteiro antes e depois de cada mudança.
- **Motivo**: o usuário acrescenta atributos sem migration (a alternativa clássica seria uma tabela "entidade-atributo-valor", difícil de consultar). **Custo**: tipagem e validação ficam na aplicação; não há índice nesses campos.

**9. Valores de escolha como texto, sem `CHECK`**

- `status`, `type`, `mode`, `role` são `varchar`. Os `CHECK` existentes só garantem números não negativos (`mtu >= 0`, `vc_position >= 0`).
- **Motivo**: as listas de escolhas são extensíveis por configuração (`FIELD_CHOICES`) e mudam entre versões; um `CHECK` ou `ENUM` exigiria migration a cada mudança. A validação é do Django.

**10. Modelo e instância: templates de componentes**

- `dcim_devicetype` + `dcim_interfacetemplate`, `consoleporttemplate`, `powerporttemplate`… descrevem o modelo de equipamento. Ao criar um dispositivo, o NetBox **copia** os templates para `dcim_interface`, `dcim_consoleport`…
- **Motivo**: cada equipamento pode divergir do modelo (uma interface acrescentada, uma placa trocada) sem afetar os outros. Mudar o template não altera os dispositivos existentes.

**11. Histórico, busca e auditoria em tabelas próprias**

- `core_objectchange`: o registro de mudanças, com usuário, `request_id` (agrupa as mudanças de uma requisição) e os dados antes e depois. Já tem 50 linhas no lab, do OpenTofu criando e recriando as VMs.
- `extras_cachedvalue`: o índice da busca global (objeto, campo, valor, peso). O NetBox mantém o próprio índice em vez de usar a busca textual do PostgreSQL, para pesquisar todos os tipos de objeto de uma vez, com pesos por campo.
- `extras_journalentry`: anotações manuais.

**12. Tabelas de ligação e herança**

- Relações muitos-para-muitos viram tabelas de ligação (`vrf_import_targets`, `interface_tagged_vlans`, as 13 `configcontext_*`).
- `core_objecttype` herda de `django_content_type` por herança multi-tabela (`contenttype_ptr_id` é chave primária e estrangeira ao mesmo tempo).
- `taggit_tag` e `taggit_taggeditem` estão **vazias**: são da biblioteca de tags original; o NetBox usa as próprias (`extras_tag`, `extras_taggeditem`: 3 tags e 12 marcações no lab).
- `owner_id` em 96 tabelas, ligado a `users_owner`: um responsável por objeto, recurso recente (as tabelas `users_owner*` são novas na série 4).

### Leitura de DBA: pontos fortes e cuidados

| Pontos fortes | Cuidados |
|---|---|
| Integridade forte onde importa: unicidades contextuais bem pensadas, tipos de rede validados pelo banco | Parte da integridade só existe na aplicação: relações genéricas, choices, desnormalizações |
| Índices certos para as consultas de IPAM (GiST, funcional) | Escrever direto no banco quebra caches, contadores e o histórico: só a API escreve |
| Extensível sem migration (JSONB, campos personalizados, tags) | Campos em JSONB não têm índice nem tipo no banco |
| Histórico completo de mudanças, sem depender de triggers | `core_objectchange` cresce sem parar: o NetBox tem retenção configurável (`CHANGELOG_RETENTION`) |
| Backup simples: um `pg_dump` cobre tudo (é o que o `scripts/backup.sh` faz) | Atualizar o NetBox = rodar as migrations da versão nova; não se altera o schema à mão |

## 5. O que levar para o seu schema

As decisões do `06-plano-implementacao-banco-de-dados.md`, à luz do que o NetBox fez:

| Decisão do plano | O que o NetBox mostra |
|---|---|
| **D1** Como guardar IP | O NetBox usa `inet` e `cidr` e índice GiST. No MySQL, `VARBINARY(16)` com `INET6_ATON()` é o mais próximo: ordena e compara corretamente. Contenção de redes vai ter de ser calculada (`BETWEEN` entre o primeiro e o último endereço) |
| **D2/D3** Ambiente e funções | O NetBox usa tags (muitos-para-muitos genérico) para funções no lab, e campos próprios (`role_id`) para a função "oficial" do equipamento. Você pode escolher um dos dois, ou ambos, como ele |
| Unicidade do hostname | Pense no contexto (único por ambiente? global?), em maiúsculas/minúsculas e em `NULL` (padrão 3) |
| Interfaces e IPs | Um host tem interfaces; cada IP pertence a uma interface; o host aponta para o IP primário (padrão 4, sem precisar do genérico, já que você só tem um tipo de interface) |
| **D4** Migrations | O NetBox depende inteiramente delas (770). É o argumento para ter um mecanismo desde o início |
| **D6** VM destruída | O NetBox apaga e guarda o histórico em `core_objectchange`. Uma tabela de histórico (ou a coluna de status) cumpre esse papel no seu |
| Chaves estrangeiras | No seu schema, sem uma aplicação na frente, vale o contrário do NetBox: deixe o banco fazer `ON DELETE CASCADE` ou `RESTRICT`, porque não há ORM para garantir |

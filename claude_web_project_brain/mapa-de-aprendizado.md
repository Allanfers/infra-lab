# Mapa de aprendizado (versão curta)

> Versão completa no repositório: `docs/fundamentos_para_estudo/mapa-de-aprendizado.md` (com o que se aprende em cada tópico e onde está no lab).
> Estado em 02/11/2026: ✅ exercitado · 🔄 em andamento · ⏸ fase futura.

| # | Tópico | Situação | Núcleo do tópico |
|---|---|---|---|
| 1 | Virtualização e sistema operacional | ✅ | KVM/QEMU/libvirt, redes NAT e DHCP, qcow2, cloud-init |
| 2 | Containers | ✅ | Imagem, volume, rede, Compose; o que persiste e onde |
| 3 | IaC: provisionamento | ✅ | OpenTofu declarativo, `plan`/`apply`, state cifrado, vários providers |
| 4 | Gerência de configuração | ✅ | Ansible sem agente, roles, idempotência, inventário dinâmico |
| 5 | Inventário e fonte de verdade (CMDB) | ✅ | NetBox, modelo de dados, ciclo OpenTofu → NetBox → Ansible |
| 6 | Banco de dados | 🔄 | Modelagem, tipos de rede, migrations, sincronização idempotente |
| 7 | Segredos e criptografia | ✅ | Envelope do sops + age, consumidores, onde ainda há texto puro |
| 8 | Engenharia de plataforma e fluxo | ✅ | Versões fixadas, wrappers e tasks, git, pre-commit e CI, backup testado |
| 9 | Observabilidade | ⏸ | Métricas, logs, traces, alertas por sintoma, retenção |
| 10 | Orquestração (Kubernetes) | ⏸ | Loop de reconciliação, objetos declarativos |
| 11 | GitOps | ⏸ | Git como estado desejado, modelo pull, drift |
| 12 | IA aplicada à operação | 🔄 | Local × API, tool use e MCP, agente com aprovação humana, evals. Primeiro passo: MCP remoto (`docs/03.5-plano-implantacao-mcp-remoto/`) |

Frentes novas:
- **Equipamentos de rede (Arista)**: em implantação (`docs/07-rede-arista/`, fases 0 a 3; plano em `docs/07-plano-implementacao-rede-arista.md`). Ligado aos tópicos 2, 5 e 4 (container ou VM, modelagem no NetBox, configuração por automação).
- **MCP remoto**: plano no repositório (`docs/03.5-plano-implantacao-mcp-remoto/`), fases 1 a 3 concluídas (servidor `lab-hello` no notebook; CI com testes, Trivy, contrato e publicação no GHCR; VM `mcp01` com deploy por digest e PR de deploy aberto pelo CI), fases 4 e 5 não iniciadas. Primeiro passo do tópico 12 (IA dando acesso controlado a inventário e telemetria).

## O conceito que atravessa tudo: estado desejado × estado real

Alguém declara o estado desejado, algo observa o estado real e uma ação reduz a diferença.

| Tópico | Estado desejado | Estado real | Quem compara e corrige |
|---|---|---|---|
| 3. Provisionamento | código `.tf` | recursos + state | `tofu plan` / `apply` (sob comando) |
| 4. Configuração | playbook | pacotes e arquivos na VM | Ansible (`changed` só quando difere) |
| 6. Banco de dados | `tofu output` / NetBox | tabelas do MySQL | script de sincronização |
| 6. Migrations | arquivos de schema | schema no banco | tabela de controle + migração |
| 8. CI | regras de lint e segurança | o código do PR | pre-commit e CI (bloqueiam) |
| 9. Observabilidade | regras de alerta | métricas e logs | Prometheus / Alertmanager (avisam) |
| 10. Kubernetes | manifestos | pods em execução | controladores (sozinhos, em loop) |
| 11. GitOps | git | cluster | ArgoCD (sozinho, em loop) |
| 12. IA | inventário + intenção | telemetria | agente (propõe; o humano aprova) |

A evolução do lab é a evolução de quem corrige: primeiro eu, por comando; depois um controlador, sozinho; por fim um agente que propõe para eu aprovar.

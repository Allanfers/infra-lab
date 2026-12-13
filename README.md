# infra-lab

Laboratório de infraestrutura automatizável para estudar na prática: inventário (NetBox + MySQL), VMs com libvirt/KVM criadas pelo OpenTofu, configuração com Ansible, CI/CD e servidores MCP.

## Qual branch usar

| Branch | Para quem | O que tem |
|---|---|---|
| **`new`** | **Quem vai seguir a trilha** | Ponto de partida limpo: planos com os checkboxes desmarcados, registros de execução vazios, sem segredos nem chaves de ninguém |
| `main` | Consulta | O meu lab em andamento: progresso marcado, registros preenchidos, segredos (criptografados) e decisões tomadas pelo caminho |

```bash
git clone -b new https://github.com/Allanfers/infra-lab.git
```

Use a `new` para trabalhar e a `main` como gabarito quando travar ou quiser comparar o seu caminho com o meu (`git diff new main -- <pasta>`).

Antes de começar na `new`, gere o que é seu:

- uma chave age e o seu `.sops.yaml` (ver [`docs/manuais/segredos.md`](docs/manuais/segredos.md));
- a chave SSH das VMs: `ssh-keygen -t ed25519 -f iac/tofu/chaves/lab_ed25519`;
- os IPs da sua rede no lugar dos `10.10.10.x`.

## O objetivo

Aprender infraestrutura **fazendo**, com cada passo prático amparado por um **pilar de conceito**, e usando **IA como copiloto** do começo ao fim.

### Linear ou não, você escolhe

- **Linear**: siga os planos na ordem numérica (`01` → `08`). Cada um tem passos com objetivo, comandos, validação e como desfazer. Marque `[x]` ao concluir e anote problemas e desvios no "Registro de execução" do próprio plano.
- **Não linear**: comece pelo [mapa de aprendizado](docs/fundamentos_para_estudo/mapa-de-aprendizado.md), escolha o tópico que mais interessa e vá aos documentos e ao código que ele aponta.

### Os pilares de conceito

A prática não fica solta: cada parte do lab se apoia em um dos 12 tópicos do [mapa de aprendizado](docs/fundamentos_para_estudo/mapa-de-aprendizado.md):

virtualização e SO · containers · IaC (provisionamento) · gerência de configuração · inventário/CMDB · banco de dados · segredos e criptografia · engenharia de plataforma · observabilidade · Kubernetes · GitOps · IA aplicada à operação.

O fio que liga todos é o **estado desejado × estado real**: descrever no repositório como as coisas devem estar e deixar as ferramentas convergirem para isso. Os textos de base estão em [`docs/fundamentos_para_estudo/`](docs/fundamentos_para_estudo/) e em [`docs/01-fundamentos.md`](docs/01-fundamentos.md).

### IA como copiloto

A IA entra em dois papéis, e os dois importam:

- **Execução**: um agente no terminal (eu uso o Claude Code) roda os passos do plano junto com você, com branch, PR e CI. Você revisa e decide; ele executa e explica o que fez.
- **Entendimento**: um chat com o contexto do repositório para perguntar, pesquisar e destrinchar os conceitos antes ou durante a prática. Como montar: [`docs/fundamentos_para_estudo/projeto-claude-ai.md`](docs/fundamentos_para_estudo/projeto-claude-ai.md).

A regra é não aceitar nada que você não entenda: se a IA fez, peça que explique; se não ficou claro, volte ao pilar de conceito.

## Por onde começar

1. [`docs/01-fundamentos.md`](docs/01-fundamentos.md): os conceitos e as escolhas de ferramentas.
2. [`docs/04-plano-implantacao.md`](docs/04-plano-implantacao.md): o plano principal, do zero ao lab funcionando.
3. [`docs/manuais/`](docs/manuais/): regras de operação (git, segredos, mudanças, backup).
4. Depois, os planos seguintes: MCP remoto (`03.5`), banco de dados (`06`), rede Arista (`07`), OpenBao (`08`).

## Estrutura

| Pasta | Conteúdo |
|---|---|
| `inventory/` | NetBox (`netbox/`) e MySQL com schema próprio (`custom-db/`) |
| `iac/tofu/` | Módulos e ambientes do OpenTofu |
| `iac/ansible/` | Inventários, roles e playbooks |
| `apps/mcp-servers/` | Servidores MCP do lab |
| `targets/` | Apps e imagens de VM |
| `secrets/` | Segredos **criptografados** com sops + age |
| `platform/` | Observabilidade e Kubernetes (fases futuras) |
| `docs/` | Planos, fundamentos, manuais e ADRs |

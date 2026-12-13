# infra-lab

Um laboratório para estudar os **conceitos** por trás da cultura DevOps e da engenharia de plataforma: infraestrutura como código, estado desejado, esteiras de CI/CD, GitOps, segredos e fonte de verdade. O foco não é decorar ferramentas. A infraestrutura que construímos aqui é o **meio** para exercitar esses conceitos na prática. As ferramentas mudam com o tempo; os conceitos continuam valendo.

Com os conceitos aplicados, o resultado é uma infraestrutura **descartável e fácil de administrar**: tudo é criado, alterado e recriado a partir do código. Nesse ambiente entram os tópicos de **IA**, estudados com o mesmo olhar nos conceitos. O ponto de partida são os **servidores MCP**, que dão à IA acesso ao lab (inventário, VMs, rede), e a partir deles começa o estudo de arquiteturas de IA. Daqui o caminho pode crescer como você quiser: peça à própria IA para ampliar o roadmap de estudo e acrescente o que ela propuser ao [mapa de aprendizado](docs/fundamentos_para_estudo/mapa-de-aprendizado.md).

## Como usar este repositório

**Faça um fork.** Este repositório é um ponto de partida para cada pessoa seguir o próprio estudo. Ele não recebe contribuições: pull requests não são aceitos. Todo o trabalho acontece no seu fork, e lá você usa as branches como quiser.

| Branch | O que é |
|---|---|
| `main` | A branch original, onde o estudo foi feito: progresso marcado, registros de execução preenchidos, segredos (criptografados) e decisões tomadas pelo caminho |
| **`new`** | Uma versão limpa da mesma trilha, para compartilhar ou reiniciar o estudo do zero: checkboxes desmarcados, registros vazios, sem segredos nem chaves de ninguém |

Para começar do zero, faça o fork e trabalhe a partir da `new`:

```bash
git clone -b new https://github.com/<seu-usuario>/infra-lab.git
```

Antes do primeiro passo, gere o que é seu:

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

As ferramentas do lab aplicam práticas difundidas pela cultura DevOps e por suas vertentes, SRE e engenharia de plataforma: infraestrutura como código, automação, integração e entrega contínuas, segurança desde o início e feedback rápido. Algumas, como virtualização, banco de dados e rede, são fundamentos de infraestrutura em que essas práticas se apoiam.

### Ferramentas e pilares

| Ferramenta | O que entrega no lab | Pilar |
|---|---|---|
| libvirt/KVM | VMs locais, a "nuvem" do lab | Virtualização e SO |
| Docker / Compose | NetBox, bancos e servidores MCP empacotados e reproduzíveis | Containers |
| OpenTofu (+ tflint) | Cria e destrói as VMs a partir de código versionado | IaC: provisionamento |
| Ansible | Deixa as VMs no estado desejado (pacotes, SSH, runtime dos MCPs) | Gerência de configuração |
| NetBox | Fonte de verdade da infra; alimenta o inventário do Ansible | Inventário/CMDB |
| MySQL / PostgreSQL | Schema próprio e o banco do NetBox | Banco de dados |
| sops + age, gitleaks (OpenBao planejado) | Segredos criptografados no git e varredura contra vazamentos | Segredos e criptografia |
| mise, pre-commit, GitHub Actions, act, trivy | Mesmas versões para todos, validação antes do commit, CI/CD e varredura de imagens | Engenharia de plataforma |
| containerlab + Arista cEOS (planejado) | Rede de dados com switches virtuais, configurados a partir do NetBox | Rede (fundamento) |
| Python, uv, FastMCP | Servidores MCP que dão à IA acesso ao lab | IA aplicada à operação |
| Claude Code e Claude web | Copiloto de execução e de estudo | IA aplicada à operação |
| *(fases futuras)* | Observabilidade, Kubernetes e GitOps em `platform/` | Observabilidade · Kubernetes · GitOps |

### Pastas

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

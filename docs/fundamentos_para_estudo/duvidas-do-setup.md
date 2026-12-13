# Dúvidas do setup inicial

> Perguntas que estavam nas seções **❓ Dúvidas** de `~/workspace/SETUP.md` (o roteiro de ferramentas, fora do repositório), movidas para cá em 31/10/2026.
> O texto das dúvidas está como foi escrito. Ficaram de fora os blocos vazios (`escreva aqui`) e os que só diziam `ok`.
> Cada dúvida aponta para onde foi respondida. Dúvidas novas: escrever no fim, na seção [Dúvidas novas](#dúvidas-novas).

## Respondidas

### Visão geral da arquitetura (SETUP §1)

> ok ja entendi sobre o opentofu
>
> me explique mais sobre o inventario. o que sera provisionado exatamente (postgre e netbox? como assim) e onde (acho que a resposta esta na linha alvo. mas confirme)
>
> linha alvos, nao entendi muito bem. tbm me explique a escolha do k3s. por que nao usar apenas docker com docker files ou compose? (pensando que quero simplificação no lab pra simular evolução dps)
>
> observabilidade e i.a: vamos colocar em pause e deixar para explicar/ instalar dps, vamos focar no setup inicial

- Inventário: `docs/01-fundamentos.md` §2 ("O que será provisionado exatamente").
- Alvos: `docs/01-fundamentos.md` §1 ("Plano de controle × alvos").
- k3s × Docker/Compose: `docs/01-fundamentos.md` §3 ("Containers, VMs e Kubernetes: por que essa evolução").
- Observabilidade e IA ficaram pausadas (`PROXIMOS-PASSOS.md`, "Fases seguintes").

### Estrutura de pastas (SETUP §2)

> me explique no geral a função de cada pasta e qual ferramenta que usa e por que
>
> mesmo com os itens que coloquei em pausa, pode manter a estrutura de pastas dos mesmos e explicações

- `docs/01-fundamentos.md` §5 ("Estrutura de pastas explicada").

### ripgrep / fzf / tmux (SETUP §3)

> me explique melhor esses conceitos, termos e pq a escolha desses e nao as alternativas

- `docs/01-fundamentos.md` §6 ("Ferramentas de terminal").

### mise (SETUP §4)

> ok mas crie documento de conceito para eu entender melhor

- `docs/01-fundamentos.md` §7 e, com mais profundidade, `mise-e-wrappers.md`.

### Dev Containers (SETUP §4)

> ok mas crie documento de conceito para eu entender melhor

- `docs/01-fundamentos.md` §7 ("Dev Containers").

### libvirt / KVM + virt-manager (SETUP §5)

> me explique melhor, por exemplo o libvirt eh uma cosa o kvm eh outra e o cirt-manager? me explique melhor o conceito de virtualização desse caso a diferença entre as ferramentas e o motivo da escolha

- `docs/01-fundamentos.md` §4 ("As camadas (de baixo para cima)").

### Multipass / Vagrant (SETUP §5)

> qual diferença pro item anterior?

- `docs/01-fundamentos.md` §4 ("Multipass e Vagrant: qual a diferença para o item anterior?"). Os dois saíram do setup.

### Terragrunt (SETUP §6)

> ok mas adicione no documento de fundamentos

- `docs/01-fundamentos.md` §8 ("Terragrunt"). Adiado no lab.

### NetBox (SETUP §7)

> me explique a escolha pelo netbox perante aos outros, vamos usa-lo mas quero uma abordgem de schema proprio com mysql para comparar os dois mundos

- `docs/01-fundamentos.md` §2 ("Por que NetBox e não as alternativas" e "Os dois mundos: NetBox × schema próprio").
- Capacidades e modelo de dados: `netbox-capacidades-e-modelagem.md`.
- O schema próprio: `docs/06-plano-implementacao-banco-de-dados.md`.

### PostgreSQL (SETUP §7)

> ok,mas vamos instalar tbm um mysql para schema proprio

- `docs/01-fundamentos.md` §2 ("PostgreSQL × MySQL"). O MySQL roda em `inventory/custom-db/`.

### Redis / Valkey (SETUP §7)

> adicione no arquivo de explicação de fundamentos

- `docs/01-fundamentos.md` §2 ("Redis / Valkey").

### Observabilidade: Alloy, Prometheus, Loki, Tempo, Grafana (SETUP §8)

> ok, mas vou explorar observabilidade depois

- Pausada (`PROXIMOS-PASSOS.md`, "Fases seguintes").

### CI/CD, qualidade e segurança: pre-commit, act, tflint / ansible-lint, Trivy / Checkov, sops + age (SETUP §9)

> de uma atenção adicionar no documento de conceitos, tbm explique as alternativas

(A mesma dúvida estava em cada uma das cinco ferramentas.)

- `docs/01-fundamentos.md` §9 ("Qualidade e segurança no fluxo (CI/CD)").
- sops + age em detalhe: `01-chaves-e-segredos.md`.

### Kubernetes e GitOps: kind / k3s / k3d, kubectl / helm / k9s, ArgoCD (SETUP §10)

> crie um documento de conceitos para essa fase (fase avançanda), depois voltamos a falar de duvidas e provisionamento

- `docs/02-fase-avancada.md`. O provisionamento é uma fase futura (`PROXIMOS-PASSOS.md`).

### Inteligência Artificial: Ollama, Claude, MCP, LiteLLM, Langfuse, evals (SETUP §11)

> crie um documento de conceitos para essa fase (fase I.A), depois voltamos a falar de duvidas e provisionamento

- `docs/03-fase-ia.md`. O provisionamento é uma fase futura (`PROXIMOS-PASSOS.md`).

### Roteiro de laboratórios (SETUP §12)

> vamos falar disso depois, primeiro vou focar no provisionamento, apesar de pedir pra vc, eu quero entender cada passo. acho que deu pra perceber isso devido minhas dúvidas

- O provisionamento foi feito passo a passo em `docs/04-plano-implantacao.md`. Os laboratórios 1 (só o NetBox), 2, 3 e 4 foram feitos; observabilidade, IA (5 e 6) e Kubernetes (7) estão nas fases seguintes.

### Boas práticas (SETUP §13)

> me explique melhor sobre segredos
>
> crie manuais operacionais (nao muito extensos) em relação ás boas práticas

- Segredos: `01-chaves-e-segredos.md`.
- Manuais: `docs/manuais/` (backup e recuperação, git e commits, mudanças de infra, segredos, versões e dependências).

## Dúvidas novas

<!-- escreva aqui -->

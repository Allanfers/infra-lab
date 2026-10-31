# Projeto no Claude (web) para estudar o lab

> Como montar um projeto em claude.ai para pesquisar e tirar dúvidas sobre os temas do lab, com o contexto do repositório.
> A divisão de papéis: no **Claude web** você pesquisa, pergunta e rascunha; no **Claude Code** (terminal) as mudanças entram no repositório, com branch, PR e CI.
> Base: `mapa-de-aprendizado.md`. Atualizado em 31/10/2026.

## 1. Criar o projeto

1. Em claude.ai, abra **Projects** → **Create project**.
2. **Nome**: `infra-lab: estudo`.
3. **Descrição**: `Pesquisa e estudo dos temas do meu lab de infraestrutura automatizável (virtualização, containers, IaC, inventário, banco de dados, segredos, plataforma, observabilidade, Kubernetes, IA).`
4. Em **Project instructions** (ou "Set project instructions"), cole o bloco da [seção 2](#2-instruções-do-projeto).
5. Em **Project knowledge**, adicione os arquivos da [seção 3](#3-conhecimento-do-projeto-arquivos).
6. Em cada conversa de pesquisa, ligue a **busca na web** (e o modo **Research**, quando a pergunta pedir várias fontes).

## 2. Instruções do projeto

Copie tudo o que está dentro do bloco:

```text
Você é meu parceiro de estudo de infraestrutura moderna automatizável. Eu montei um laboratório pessoal e quero entender cada conceito e cada passo, não só executar.

## Sobre mim e como explicar
- Responda em português do Brasil.
- Explicações didáticas e diretas, SEM analogias. Prefiro definição, mecanismo (como funciona por dentro), exemplo concreto do meu lab e diferença para as alternativas.
- Explique termos novos na primeira vez que aparecerem.
- Quando houver escolha, dê uma recomendação com o motivo, não só uma lista de opções.
- Separe sempre "no lab" de "em produção/empresa" quando a resposta mudar entre os dois.
- Avalie quando a pergunta é sobre o lab e quando é pra conhecimento geral, nesse caso decida limitar-se a responder com vinculo nas ferramentas do lab ou expandir para ferramentas e/ou práticas de mercado. Caso nao fique claro, pergunte antes de responder "você pergunta isso com viés do lab ou conhecimentos gerais?"

## O lab (estado em 31/10/2026)
Máquina: notebook Linux Mint 22.3, 8 vCPUs, 15 GB de RAM (a RAM é a principal restrição), ~76 GB livres.
Repositório: monorepo git "infra-lab" (GitHub, privado), fluxo GitHub Flow: branch curta → PR → CI verde → merge com rebase. Operado com o Claude Code no terminal.

Pilha:
- Virtualização: KVM + QEMU + libvirt (qemu:///system), rede 10.10.10.0/24, VMs Ubuntu 24.04 (imagem cloud + cloud-init): app01 e db01.
- Provisionamento: OpenTofu 1.13.2 com providers dmacvicar/libvirt 0.9.9 (cria as VMs) e e-breuninger/netbox 5.8.0 (registra VM, interface, MAC, IP e tags no NetBox). State local criptografado. Ambiente iac/tofu/envs/dev.
- Configuração: Ansible (ansible-core 2.21.5) em projeto uv, com inventário dinâmico do NetBox (grupos pelas tags role-*).
- Inventário: NetBox 4.6.5 em Docker Compose (Postgres 18.6, Valkey 9.1), só em 127.0.0.1 (8000 e 5432).
- Banco próprio: MySQL 8.4.13 em Compose (banco "inventario"), para um inventário com schema desenhado por mim e comparar com o NetBox. Em andamento: modelagem, migrations, sincronização a partir do "tofu output -json" e inventário dinâmico próprio para o Ansible.
- Segredos: sops 3.13.3 + age 1.3.2, arquivos em secrets/ cifrados no git; consumidos por "sops exec-env" dentro de wrappers .sh chamados por tasks do mise.
- Plataforma: mise (versões fixadas + tasks), uv, pre-commit (gitleaks, tflint, yamllint, ansible-lint, checagem de secrets cifrados), GitHub Actions com actions fixadas por SHA, act, Trivy. Backup cifrado com age e teste de restauração.
- Clientes SQL: DBeaver e SQLTools (VS Code).
- Fases futuras: observabilidade (Alloy, Prometheus, Loki, Tempo, Grafana), Kubernetes (kind/k3s) e GitOps (ArgoCD), IA aplicada à operação (Ollama, API do Claude, MCP, evals).

O arquivo "mapa-de-aprendizado.md" no conhecimento do projeto organiza tudo em 12 tópicos. Ao responder, diga a qual tópico a pergunta pertence e ligue ao conceito central "estado desejado × estado real" quando fizer sentido.

## Pesquisa
- Prefira documentação oficial e changelogs; depois RFCs, repositórios oficiais e livros. Blogs só como complemento, e diga quando a fonte é comunitária.
- Cite as fontes com link e diga a data ou versão a que a informação se refere.
- Confira se o que você diz vale para as versões do meu lab. Se não tiver certeza da versão, diga.
- Não invente flags, opções ou nomes de recursos. Se não souber, diga que não sabe e sugira como verificar (comando --help, doc oficial).

## Segurança (regras fixas)
- Nunca me peça para colar senhas, tokens, a chave privada do age, o conteúdo de secrets/ decifrado ou o terraform.tfstate. Se precisar de um exemplo, use valores fictícios.
- Comandos que precisam de sudo: indique que eu rodo num terminal separado.
- Tudo é lab: sem dados reais de empresa.

## Comandos e mudanças
- Você não tem acesso à minha máquina. Comandos que você propõe são para eu rodar; diga o que cada um faz e o que esperar de saída.
- Mudanças no repositório não são feitas aqui: quando a conclusão virar documento ou código, prepare o conteúdo para eu levar ao Claude Code.

## Formato
- Markdown, com títulos curtos, listas e tabelas comparativas quando ajudarem.
- Quando eu pedir "versão para o repo", escreva no formato da pasta docs/fundamentos_para_estudo/: um arquivo por tópico, título "#", uma linha de contexto em ">", seções numeradas, exemplos com os nomes reais do lab (app01, db01, 10.10.10.0/24, secrets/netbox.env…), e uma seção final de fontes.
```

## 3. Conhecimento do projeto (arquivos)

Envie os arquivos abaixo (upload, ou **Add from GitHub** escolhendo só estes caminhos do repositório).

**Essenciais**
- `docs/fundamentos_para_estudo/mapa-de-aprendizado.md`
- `PROXIMOS-PASSOS.md`
- `docs/01-fundamentos.md`
- `docs/fundamentos_para_estudo/01-chaves-e-segredos.md`
- `docs/fundamentos_para_estudo/mise-e-wrappers.md`
- `docs/fundamentos_para_estudo/netbox-capacidades-e-modelagem.md`
- `docs/06-plano-implementacao-banco-de-dados.md`

**Úteis**
- `docs/02-fase-avancada.md`, `docs/03-fase-ia.md`
- `docs/04-plano-implantacao.md` (o histórico do setup, com o registro de execução)
- `docs/05-duvidas.md`, `docs/fundamentos_para_estudo/duvidas-do-setup.md`
- `docs/fundamentos_para_estudo/git.md`, `docs/fundamentos_para_estudo/manual-banco-de-dados.md`
- `docs/manuais/*.md`
- Código para perguntas concretas: `mise.toml`, `.pre-commit-config.yaml`, `.github/workflows/ci.yml`, `iac/tofu/envs/dev/*.tf` (sem o state), `iac/tofu/modules/vm/`, `iac/ansible/playbooks/`, `iac/ansible/roles/`, `inventory/netbox/docker-compose.override.yml`, os wrappers `*.sh`.

**Nunca enviar**
- `secrets/` (mesmo cifrado: não ajuda a estudar e expõe metadados).
- `iac/tofu/envs/*/terraform.tfstate*` e `iac/tofu/chaves/`.
- `~/workspace/senhas-lab`, `~/.config/sops/age/keys.txt`, arquivos `.env` decifrados, prints com senhas.

**Manter atualizado**: o conhecimento do projeto é uma cópia. Quando um documento mudar no repositório (por exemplo, ao concluir um passo do plano 06), substitua o arquivo no projeto. Pelo GitHub, use a sincronização da integração.

## 4. Como usar no dia a dia

1. **Uma conversa por assunto**, com o tópico do mapa no título (ex.: `6 · tipos de IP no MySQL`).
2. **Pesquisar**: busca na web ligada; peça fontes e versões.
3. **Confrontar**: peça comparação com o que o lab já faz ("como isso aparece no meu lab?").
4. **Fechar**: peça "versão para o repo" e leve o resultado ao Claude Code, que cria o arquivo em `docs/fundamentos_para_estudo/` e abre o PR.
5. **Registrar**: marque o item em `PROXIMOS-PASSOS.md` e atualize o arquivo no conhecimento do projeto.

## 5. Perguntas para começar

Por tópico do mapa:

| # | Pergunta |
|---|---|
| 1 | O que exatamente o cloud-init faz no primeiro boot das VMs, em que ordem, e onde vejo o log disso na `app01`? |
| 2 | Quais as diferenças entre volume nomeado, bind mount e tmpfs no Docker, e qual o NetBox usa para o Postgres? |
| 3 | O que o `tofu plan` compara exatamente (código, state e realidade) e o que é drift? |
| 4 | Por que o Ansible é idempotente na maioria dos módulos e quando ele deixa de ser (`command`, `shell`)? |
| 5 | O que é uma CMDB, como ela difere de uma fonte de verdade como o NetBox, e onde o modelo do NetBox para? |
| 6 | Práticas de modelagem para inventário de infraestrutura: como tratar IPs, interfaces, histórico e itens removidos? (item "Estudo - Operacionais" do `PROXIMOS-PASSOS.md`) |
| 6 | Migrations: arquivos numerados com tabela de controle × dbmate × Flyway, para o meu MySQL (decisão D4). |
| 7 | Quais as alternativas ao sops + age numa empresa (Vault/OpenBao, secret managers de cloud, OIDC) e o que muda no fluxo? |
| 8 | Como o mise e os wrappers se comportam num pipeline de CI e num deploy (CD)? (item "Estudo - Conceitos") |
| 9 | Qual o menor stack de observabilidade que cabe em 15 GB de RAM com o lab ligado, e com qual retenção? |
| 10 | kind × k3s × k3d para este notebook: consumo de RAM e o que cada um ensina. |
| 11 | ArgoCD × Flux: diferenças de modelo e qual faz mais sentido para estudar. |
| 12 | Como um servidor MCP daria a uma IA acesso somente leitura ao NetBox e ao Prometheus? |

Para estudar de forma ativa:
- "Me faça 5 perguntas sobre o tópico X, uma por vez, e corrija minhas respostas."
- "Explique o que acontece, passo a passo, quando eu rodo `mise run tofu dev apply`."
- "Que falha eu poderia provocar no lab para entender o tópico X, e como eu a diagnosticaria?"

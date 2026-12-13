# Projeto no Claude (web) para estudar o lab

> Como montar um projeto em claude.ai para pesquisar e tirar dúvidas sobre os temas do lab, com o contexto do repositório.
> A divisão de papéis: no **Claude web** você pesquisa, pergunta e rascunha; no **Claude Code** (terminal) as mudanças entram no repositório, com branch, PR e CI.
> Base: `mapa-de-aprendizado.md`. Atualizado em 15/11/2026.

## 1. Criar o projeto

1. Em claude.ai, abra **Projects** → **Create project**.
2. **Nome**: `infra-lab: estudo`.
3. **Descrição**: `Pesquisa e estudo dos temas do meu lab de infraestrutura automatizável (virtualização, containers, IaC, inventário, banco de dados, segredos, plataforma, observabilidade, Kubernetes, IA).`
4. Em **Project instructions** (ou "Set project instructions"), cole o bloco da [seção 2](#2-instruções-do-projeto).
5. Em **Project knowledge**, use **Add from GitHub** e selecione as pastas `claude_web_project_brain/` e `docs/fundamentos_para_estudo/` do repositório (ver a [seção 3](#3-conhecimento-do-projeto-a-pasta-claude_web_project_brain)).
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

## O lab
O contexto está no conhecimento do projeto (pasta claude_web_project_brain do repositório):
- 00-leia-primeiro.md: como este projeto se relaciona com o repositório e com o Claude Code.
- contexto-do-lab.md: máquina, pilha com versões, topologia, fluxo, estrutura e decisões já tomadas. Use estas versões nas respostas.
- mapa-de-aprendizado.md: os 12 tópicos. Diga a qual tópico a pergunta pertence e ligue ao conceito "estado desejado × estado real" quando fizer sentido.
- estado-atual.md: onde estou agora e as decisões em aberto.
- indice-de-documentos.md: os documentos do repositório.

Os documentos de estudo (pasta docs/fundamentos_para_estudo do repositório) também estão no conhecimento do projeto: use-os e cite o arquivo e a seção. Para os demais documentos do índice (planos, manuais), peça que eu anexe na conversa em vez de supor o conteúdo.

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

## 3. Conhecimento do projeto: a pasta `claude_web_project_brain/`

O conhecimento do projeto tem duas partes, ambas sincronizadas pela integração com o GitHub:

- **Esta pasta**: arquivos curtos escritos para o projeto web (cerca de 15 KB, uns 5 mil tokens), o contexto mínimo de toda conversa.
- **`docs/fundamentos_para_estudo/`** (desde 15/11/2026): os documentos de estudo completos, para estudar pelo celular com perguntas e quiz ancorados no que o lab construiu. Cerca de 220 KB, uns 55 mil tokens.

| Arquivo | Conteúdo | Muda quando |
|---|---|---|
| `00-leia-primeiro.md` | Para que serve a pasta, papéis de repositório, Claude Code e projeto web, regras do contexto | Quase nunca |
| `contexto-do-lab.md` | Máquina e limite de RAM, pilha com versões, topologia, fluxo da automação, tasks, estrutura, decisões tomadas | Mudança de versão ou de arquitetura |
| `mapa-de-aprendizado.md` | Versão curta do mapa: 12 tópicos com status e a tabela estado desejado × estado real | Um tópico muda de status |
| `estado-atual.md` | Em andamento, decisões em aberto, estudos pendentes | Toda sessão de trabalho |
| `indice-de-documentos.md` | Uma linha por documento do repositório | Entra ou sai um documento |

**Por que não copiar os outros documentos**: cópias desatualizam e pesam em toda conversa. Por isso entram pela integração (sincronizada, não copiada) e só os de estudo. Planos e manuais continuam fora: quando um for necessário, anexe-o **na conversa** (pesa só nela). Se o projeto ficar lento ou misturar assuntos, reduza a seleção aos documentos do tópico em estudo.

**Manter atualizado**: o Claude Code atualiza a pasta no mesmo PR da mudança que a afeta (no mínimo o `estado-atual.md` ao fim de cada sessão). Depois do merge, sincronize no claude.ai: a sincronização traz tanto esta pasta quanto os documentos de estudo novos ou alterados.

**Subpastas**: `docs/fundamentos_para_estudo/` pode ter subpastas por assunto (hoje `ci-cd/` e `mcp/`). Verificado em 22/11/2026: a sincronização do GitHub no claude.ai traz os arquivos das subpastas junto com a pasta já adicionada, sem precisar adicioná-las uma a uma.

**Nunca entram na pasta nem na conversa**
- `secrets/` (mesmo cifrado), `iac/tofu/envs/*/terraform.tfstate*`, `iac/tofu/chaves/`.
- `~/workspace/senhas-lab`, `~/.config/sops/age/keys.txt`, arquivos `.env` decifrados, prints com senhas.

**Código**: cole na conversa só o trecho em questão.

## 4. Como usar no dia a dia

1. **Uma conversa por assunto**, com o tópico do mapa no título (ex.: `6 · tipos de IP no MySQL`).
2. **Pesquisar**: busca na web ligada; peça fontes e versões.
3. **Confrontar**: peça comparação com o que o lab já faz ("como isso aparece no meu lab?").
4. **Fechar**: peça "versão para o repo" e leve o resultado ao Claude Code, que cria o arquivo em `docs/fundamentos_para_estudo/` e abre o PR.
5. **Registrar**: no mesmo PR, o Claude Code marca o item em `PROXIMOS-PASSOS.md` e atualiza `claude_web_project_brain/` (`estado-atual.md` e, se entrou documento, `indice-de-documentos.md`). Depois, sincronize o projeto.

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

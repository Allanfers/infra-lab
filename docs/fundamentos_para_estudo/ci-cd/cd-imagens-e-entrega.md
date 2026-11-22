# CD: da imagem testada ao servidor

> Tópico do mapa: plataforma (com ponte para GitOps). Consolida o estudo de 22/11/2026 sobre o `mcp-servers.yml` e a relação entre CI e CD no infra-lab. Conceito central: o digest declarado no `group_vars` é o **estado desejado**, o container rodando é o **estado real**, e o deploy reconcilia os dois.

## 1. Relação entre CI e CD

O CD só deve entregar o que o CI aprovou. O que o CI produz e valida é a entrada do CD.

| Depende diretamente do CI | Independe do CI |
|---|---|
| Qual artefato (imagem, plan) é entregue | Para qual ambiente |
| A garantia de que ele passou nos testes | Estratégia de implantação (recriar, rolling, blue/green) |
| A identidade imutável do artefato (digest) | Rollback e verificação de saúde pós-deploy |

## 2. Termos

- **Imagem:** sistema de arquivos empacotado e imutável, com o runtime, as dependências, o código e o comando de início.
- **Container:** a imagem em execução, um processo isolado. Regra geral: um container por processo.
- **Tag:** nome móvel apontando para uma imagem (`:ci`, `:sha-<12>`). Pode ser reapontada.
- **Digest:** `sha256:…` do manifesto da imagem; identifica **exatamente** aquele conteúdo e não muda.
- **Registry:** repositório de imagens. No lab é o GHCR (`ghcr.io/allanfers/mcp-lab-hello`).
- **Construir uma vez e promover:** a imagem testada é a mesma que vai para produção, referenciada pelo digest; não se reconstrói no caminho.

## 3. Ciclo manual (sem CI), para referência

| Passo | Comando típico | Quem faz no pipeline |
|---|---|---|
| Editar e testar o código | `uv run --frozen ruff check .`, `uv run --frozen pytest` | CI, job `testar` |
| Descrever a imagem | `Dockerfile` | (versionado) |
| Gerar a imagem | `docker build -t <imagem>:<tag> <dir>` → fica no Docker local (`docker images`) | CI, job `imagem` |
| Executar e testar | `docker run …` + chamada ao `/health` e às tools | CI, job `imagem` |
| Escanear | `trivy image <imagem>:<tag>` | CI, job `imagem` |
| Publicar | `docker push` | CI na main |
| Implantar | pull + subir container no destino | CD: `mise run mcp:deploy` (Ansible) |

### `docker run` × Docker Compose

| | `docker run` | `docker compose up` |
|---|---|---|
| Modelo | imperativo: tudo na linha de comando | declarativo: `compose.yaml` versionado |
| Escopo | um container | um ou vários serviços, redes, volumes, dependências |
| Bom para | teste rápido e descartável (é o que o smoke do CI usa) | serviço que fica rodando no lab (NetBox, MySQL, servidor MCP) |

Para um servidor MCP: com transporte **stdio**, o cliente MCP inicia o processo (por exemplo um `docker run -i`) e o container vive durante a sessão. Com transporte **HTTP** (o caso do `lab-hello`, que expõe `/mcp` e `/health`), o servidor fica escutando numa porta, e o Compose faz mais sentido.

## 4. O fluxo real do `mcp-servers.yml`

```
① PR mexendo em apps/mcp-servers/**
   testar ── ruff, pytest
     └─needs─► imagem ── docker build → $IMAGEM:ci (Docker local do runner)
                         trivy image
                         docker run (read-only, cap-drop ALL, 256m) → /health
                         smoke.sh + contrato/tools.json
                         NÃO publica
   runner descartado → a imagem do PR deixa de existir

② merge na main → o mesmo workflow roda de novo
   testar ─► imagem ── build NOVO, scan, smoke, contrato
                       docker tag :ci → :sha-<12>; docker push → GHCR
                       captura o digest (RepoDigests) → output "ref"
     └─needs─► propor-deploy
                 branch deploy/lab-hello-<sha12>
                 sed troca o digest em iac/ansible/inventories/group_vars/role_mcp.yml
                 gh pr create
                 gh workflow run ci.yml --ref <branch>

③ PR de digest: ci.yml valida; você revisa e faz o merge

④ no notebook: mise run mcp:deploy:check (o que mudaria) → mise run mcp:deploy
   Ansible puxa do GHCR pelo digest e sobe o container
```

### 4.1 Onde a imagem está em cada momento

| Momento | Onde está |
|---|---|
| Job `imagem` no PR | Docker daemon do runner (`$IMAGEM:ci`) |
| Fim do job no PR | em lugar nenhum: o runner hospedado é efêmero |
| Push na main, após os testes | GHCR, tag `sha-<12>` + digest |
| Aguardando o PR de digest | já no GHCR, ainda não referenciada pelo `group_vars` |
| Após `mcp:deploy` | no host de destino, puxada pelo digest |

Correções de modelo mental:

- **Quem publica é o CI da main, não o CD.** O merge do PR de digest decide **qual digest roda**, não se a imagem existe.
- **O CI não faz push na main.** Ele empurra uma branch `deploy/...` e abre um PR.
- **"Construir uma vez e promover" vale dentro da execução da main.** A imagem publicada é a mesma `:ci` que passou no smoke daquele job, retagueada. Não é a imagem do PR.

### 4.2 Por que o `gh workflow run ci.yml`

Eventos gerados com o `GITHUB_TOKEN` (push, abertura de PR) não criam novas execuções de workflow, para evitar recursão. As exceções são `workflow_dispatch` e `repository_dispatch`. Por isso o `propor-deploy` dispara o `ci.yml` explicitamente na branch de deploy, e o `ci.yml` declara `workflow_dispatch`.

### 4.3 Permissões por job

| Job | Permissões | Motivo |
|---|---|---|
| `testar` | `contents: read` | só lê |
| `imagem` | `+ packages: write` | único que publica no GHCR |
| `propor-deploy` | `contents: write`, `pull-requests: write`, `actions: write` | push da branch, PR, `workflow_dispatch` |

## 5. Divergência entre o build do PR e o da main

PR e main constroem a imagem a partir do mesmo código, mas em momentos diferentes. Se algo externo mudar entre os dois, as imagens diferem. O caso clássico é o `FROM` com tag móvel (`python:3.x-slim` recebe patch). O `uv.lock` fixa as dependências Python, mas não a imagem base.

> A verificar: se o `Dockerfile` do `lab-hello` fixa o `FROM` por digest.

O fluxo continua seguro, porque a main testa de novo antes de publicar. O efeito é que um PR verde não garante a main verde.

| Padrão | Como funciona | Custo |
|---|---|---|
| Rebuild na main (atual) | PR testa e descarta; main reconstrói, testa e publica | build duplicado; possível divergência PR × main |
| Publicar no PR com tag temporária | PR faz push `:pr-<n>`; no merge, retag pelo digest, sem rebuild | `packages: write` em PR (cuidado com forks); limpeza de tags no registry |
| Artefato do workflow | `docker save` + upload-artifact; outro job faz `load` | só dentro da retenção e do repo; não substitui o registry |

- **No lab:** manter o rebuild na main e fixar o `FROM` por digest, com Renovate ou Dependabot atualizando.
- **Em produção/empresa:** promover o mesmo digest entre ambientes (dev → staging → prod) sem rebuild, com assinatura da imagem (ex.: cosign) e política de admissão que só aceita imagens assinadas.

## 6. Entrega contínua × implantação contínua

| | Entrega contínua (lab hoje) | Implantação contínua |
|---|---|---|
| Artefato pronto e publicado automaticamente | sim | sim |
| Implantação | passo humano: merge do PR de digest + `mise run mcp:deploy` | automática após o merge |
| Motivo no lab | o runner hospedado do GitHub não alcança o libvirt nem as VMs do notebook | — |

Para tornar a implantação automática no lab seria preciso um runner self-hosted dentro da rede 10.10.10.0/24. Numa empresa, o runner (ou o agente de deploy) fica na rede do ambiente.

## 7. Rollback

`git revert` do commit do PR de digest seguido de `mise run mcp:deploy`. O git volta a declarar o digest anterior, e o Ansible reconcilia o estado real. É o mesmo mecanismo do deploy, na direção oposta.

## 8. O paralelo com OpenTofu

| Imagem | OpenTofu |
|---|---|
| imagem identificada por digest | plan salvo (`tofu plan -out`) |
| CI testa e publica | CI mostra o plan no PR (diferença entre desejado e real) |
| CD implanta o digest | CD aplica o mesmo plan, ou um novo plan comparado ao anterior |

Temas novos que surgem aí: acesso do pipeline ao state e aos segredos (hoje no `secrets/` via sops), aprovação manual antes do apply e detecção de drift. No lab, o `ci.yml` só faz `tofu init -backend=false` + `validate`; plan e apply continuam locais (`docs/manuais/mudancas-de-infra.md`).

## 9. Próximo passo: GitOps

Com ArgoCD (fase futura), o modelo se inverte: em vez de o pipeline ou o notebook empurrar o deploy, um agente no cluster **puxa** o estado do git e reconcilia continuamente. O PR de digest que o lab já usa é exatamente a forma de mudar o estado desejado nesse modelo.

## 10. Se houvesse branch protection

Com status check obrigatório + exigência de PR na main, o PR de digest só poderia ser mergeado com o `ci.yml` verde, e nenhum push direto mudaria o `group_vars`. A cadeia "imagem testada → digest revisado → deploy" passaria a ter garantia técnica, não só de disciplina.

## 11. Fontes

- GitHub Docs, Triggering a workflow from a workflow (`GITHUB_TOKEN`, exceções `workflow_dispatch`/`repository_dispatch`): https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/trigger-a-workflow
- GitHub Docs, About the GITHUB_TOKEN: https://docs.github.com/en/actions/automating-your-workflow-with-github-actions/authenticating-with-the-github_token
- GitHub Changelog, 08/09/2022, GITHUB_TOKEN com `workflow_dispatch` e `repository_dispatch`: https://github.blog/changelog/2022-09-08-github-actions-use-github_token-with-workflow_dispatch-and-repository_dispatch/
- GitHub Docs, Working with the Container registry (GHCR): https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry
- Docker Docs, `docker build`, `docker run`, Compose: https://docs.docker.com/
- OpenTofu Docs, `plan -out` e `apply` de plano salvo: https://opentofu.org/docs/cli/commands/plan/
- Argo CD, conceitos: https://argo-cd.readthedocs.io/
- Arquivos do lab: `.github/workflows/mcp-servers.yml`, `.github/workflows/ci.yml`, `iac/ansible/inventories/group_vars/role_mcp.yml`, `docs/03.5-plano-implantacao-mcp-remoto/`

# CI: pre-commit, pipeline e etapas de verificação

> Tópico do mapa: plataforma. Consolida o estudo de 22/11/2026 sobre pre-commit, `ci.yml` e `mcp-servers.yml` no infra-lab. Conceito central: o `.pre-commit-config.yaml`, o `mise.toml` e os lockfiles declaram o **estado desejado** do repositório; cada camada verifica se o **estado real** do código bate com ele.

## 1. Hook do git × hook do pre-commit

O nome "hook" aparece em dois níveis diferentes:

| Nível | O que é | Onde fica |
|---|---|---|
| Hook do git | Executável que o git chama num evento (`pre-commit`, `commit-msg`, `pre-push`). Se sair com código ≠ 0, o git aborta a operação | `.git/hooks/<evento>` |
| Framework pre-commit | `pre-commit install` grava um script em `.git/hooks/pre-commit` que só chama o framework, e o framework lê o `.pre-commit-config.yaml` | o pacote `pre-commit` |
| Hook do pre-commit | Cada entrada do config: uma checagem (`tflint`, `yamllint`, `sops-cifrado`…), identificada pelo `id` | `.pre-commit-config.yaml` |

O fluxo é: um único hook do git dispara várias checagens.

```
git commit
  └─ .git/hooks/pre-commit   (instalado por: pre-commit install)
       └─ pre-commit (framework) lê .pre-commit-config.yaml
            ├─ trailing-whitespace
            ├─ tofu-fmt
            ├─ tflint
            ├─ ...
            └─ sops-cifrado
       qualquer falha → exit ≠ 0 → git aborta o commit
```

## 2. Estrutura do `.pre-commit-config.yaml`

| Chave | Papel |
|---|---|
| `repo` | De onde vem a definição do hook. Num repo remoto (`pre-commit-hooks`, `gitleaks`), o comando, a linguagem e os filtros padrão estão no `.pre-commit-hooks.yaml` daquele repositório, clonado na `rev` fixada. Com `repo: local`, você define tudo no próprio config |
| `rev` | Versão do repo remoto. No lab ela é fixada por SHA com `pre-commit autoupdate --freeze`, e o comentário `# frozen: v6.0.0` mostra a tag correspondente |
| `id` | Nome do hook; permite rodar só ele (`pre-commit run tflint --all-files`) |
| `entry` | Comando executado (só em `local` ou para sobrescrever) |
| `language: system` | O pre-commit não instala nada: chama o comando que estiver no PATH. No lab, as versões vêm do `mise exec --` e do `uv run --frozen` |
| `files` / `exclude` / `types` | Filtros que decidem em quais arquivos staged o hook roda. Ex.: `tflint` só com `\.(tf\|tofu)$` |
| `pass_filenames: false` | O hook roda **uma vez**, sem receber a lista de arquivos. Ele **só roda se pelo menos um arquivo passar no filtro** |
| `always_run: true` | Roda mesmo sem nenhum arquivo correspondente |
| `stages` | Em qual evento do git o hook participa (seção 3) |

Exemplo (correção de um ponto do estudo): se você alterar só o `README.md`, o `tflint` (`files: \.(tf|tofu)$`, `pass_filenames: false`) **não roda**. Os filtros são avaliados antes, e nenhum arquivo staged passou.

## 3. Stages e o stage `manual`

- `stages` é declarado **dentro da entrada do hook**, ao lado do `id`, e recebe uma lista (`[pre-commit]`, `[pre-commit, pre-push]`, `[manual]`).
- `default_stages`, no topo do arquivo, é o padrão para hooks sem `stages` próprio. Sem nenhum dos dois, vale "todos os stages". Na prática o hook roda no commit, porque `pre-commit` é o único hook do git instalado por padrão.
- Os nomes atuais são iguais aos hooks do git (`pre-commit`, `pre-push`). Os antigos `commit` e `push` foram descontinuados.
- `manual` não corresponde a nenhum evento do git, então **nenhuma operação do git o dispara**. Ele só roda quando você chama:

```bash
# todos os hooks do stage manual, em todos os arquivos
pre-commit run --hook-stage manual --all-files
# só um
pre-commit run tofu-validate --hook-stage manual --all-files
```

Assim, uma checagem pesada fica **declarada no mesmo config**, não trava cada commit e o CI a chama explicitamente.

Hoje no lab nenhum hook declara `stages` e não há `default_stages`, então todos rodam no commit. Candidato a `manual`, para levar ao Claude Code e testar:

```yaml
  - repo: local
    hooks:
      - id: tofu-validate
        name: tofu validate (dev)
        entry: >-
          bash -c 'cd iac/tofu/envs/dev
          && mise exec -- tofu init -backend=false -input=false
          && mise exec -- tofu validate'
        language: system
        files: \.(tf|tofu)$
        pass_filenames: false
        stages: [manual]
```

> A verificar: no CI o `ci.yml` define `TF_VAR_state_passphrase` fictícia. Localmente pode ser preciso o mesmo para o `validate` com a criptografia de state do OpenTofu 1.13.2. Teste antes de confiar.

## 4. Hooks que corrigem × hooks que verificam

- **Corrigem** (`trailing-whitespace`, `end-of-file-fixer`): quando alteram um arquivo, o pre-commit considera que o hook **falhou** e o commit é **abortado**. A correção fica no diretório de trabalho, fora do staging. Você revisa, roda `git add` e repete o commit.
- **Verificam** (`yamllint`, `tflint`, `sops-cifrado`): só reportam e falham.
- No CI, `pre-commit run --all-files --show-diff-on-failure` falha também quando um hook modifica arquivo, e mostra o diff.

## 5. Mesma configuração local e no CI

O `ci.yml` roda o **mesmo** `.pre-commit-config.yaml` com `--all-files`; ele não reimplementa as checagens. Isso reduz divergência, mas **só se as versões das ferramentas também forem as mesmas**. Com `language: system`, a definição está no config, mas o binário vem do ambiente.

| Peça | O que fixa | Onde aparece no CI |
|---|---|---|
| `rev` por SHA | Versão dos hooks remotos | o próprio config |
| `mise.toml` | tofu, tflint, trivy, gitleaks, uv, python, node | `jdx/mise-action` fixada por SHA |
| `uv.lock` + `--frozen` | yamllint, ansible-lint, ruff, pytest | `uv sync --frozen` |
| `requirements.yml` | coleções do Ansible | `ansible-galaxy collection install` |

Quando divergem: o CI sem `mise-action` usaria o tflint da imagem do runner (ou nenhum), e o `uv` sem `--frozen` poderia resolver outra versão do `ansible-lint`. O mesmo config dá resultados diferentes.

O CI usa `SKIP: no-commit-to-branch` porque, num push na main, o checkout já está na própria main e o hook falharia sem que houvesse erro.

## 6. Onde cada camada barra (e onde não barra)

```
local:  git commit ──(pre-commit)──► push
         └─ pulável com --no-verify

GitHub Free, repo privado (situação atual do lab):
  push direto na main ──► entra ──► CI roda DEPOIS ──► vermelho = só aviso
  PR ──► CI roda ──► botão de merge continua habilitado ──► você decide

Com branch protection / ruleset (planos pagos em repo privado):
  push direto na main ──► recusado (exigir PR)
  PR ──► merge bloqueado até o status check obrigatório ficar verde
```

| Cenário | Pre-commit local | CI hoje (Free) | CI com status check obrigatório |
|---|---|---|---|
| `commit --no-verify` + push na main | pulado | detecta depois que entrou | push recusado |
| PR com CI vermelho | — | detecta; merge possível | merge bloqueado |
| Admin ignora a regra | — | — | possível, se o bypass de admin não for desativado |

- **No lab:** nenhuma camada é inviolável. A barreira real é a disciplina do GitHub Flow (PR + merge só com CI verde), documentada em `docs/manuais/git-e-commits.md`, mais o `no-commit-to-branch` local.
- **Em produção/empresa:** branch protection ou rulesets com "exigir PR", status checks obrigatórios e sem bypass de admin. Só então o CI vira de fato a barreira final.

## 7. Pre-commit ou só CI: critério

Pesar o **benefício** (o erro aparece cedo, quando corrigir é barato) contra o **custo** (o hook roda a cada commit).

| Vai no pre-commit se… | Fica no CI (ou em `manual`) se… |
|---|---|
| leva poucos segundos | é lento |
| roda sem rede | precisa de rede (ex.: `tofu init` baixa providers) |
| é determinístico | depende de estado local (`.terraform/`, caches) |
| olha só o que mudou | é exaustivo (histórico inteiro, repo inteiro) |

Aplicação no lab:

| Checagem | Onde | Motivo |
|---|---|---|
| `tofu-fmt`, `tflint`, `yamllint`, `ansible-lint`, `ruff`, `sops-cifrado`, `gitleaks` (staged) | pre-commit | rápidas, locais, sobre o que mudou |
| `tofu validate` | CI (candidato a `manual`) | exige `init` |
| `gitleaks git .` (histórico) | CI | exaustivo |
| `trivy config` | CI | varre o repo inteiro |
| `trivy image`, smoke | CI (`mcp-servers.yml`) | exigem build da imagem |

## 8. Limitações do pre-commit e mitigação

| Limitação | Mitigação |
|---|---|
| Pode ser pulado (`--no-verify`, ou `pre-commit install` nunca rodado num clone novo) | CI com `--all-files`; em empresa, status check obrigatório |
| Hooks lentos levam as pessoas a pular | stage `manual` ou mover para o CI |
| Ambiente diferente entre máquinas (`language: system`) | `mise.toml` + `uv.lock` + `--frozen`; mesmas versões no CI |
| Só vê arquivos staged | `--all-files` no CI e antes de abrir PR |
| Hook com escopo errado passa "verde" | revisar `files` × `entry` (ver 9.1) |

## 9. Depurar: passa local, falha no CI

1. **Versões:** faça o CI imprimir `mise ls` e `tflint --version` e compare com o notebook.
2. **Escopo:** rode localmente `pre-commit run --all-files`. Muitas vezes o hook passou local só porque olhou os arquivos staged.
3. **Ambiente limpo:** clone novo ou `act`, para revelar o que só existe na sua máquina.
4. **Estado local:** no `tflint`, os plugins declarados no `.tflint.hcl` ficam em cache na home depois de `tflint --init`. No CI esse init precisa rodar antes do hook. **A verificar no lab:** o `ci.yml` não tem um `tflint --init`; se o `.tflint.hcl` declarar plugins, ele precisa existir.

### 9.1 Pendência: escopo do hook `ruff-mcp-servers`

O filtro é `^apps/mcp-servers/.*\.py$`, mas o `entry` entra só em `apps/mcp-servers/lab-hello`. Com um segundo servidor, uma mudança nele dispara o hook, o ruff verifica apenas o `lab-hello` e o resultado é verde. Sugestão para levar ao Claude Code:

```yaml
      - id: ruff-mcp-servers
        name: ruff (apps/mcp-servers)
        entry: >-
          bash -c 'r=0; for d in apps/mcp-servers/*/; do
          [ -f "$d/pyproject.toml" ] || continue;
          (cd "$d" && mise exec -- uv run --frozen ruff check .
          && mise exec -- uv run --frozen ruff format --check .) || r=1;
          done; exit $r'
        language: system
        files: ^apps/mcp-servers/.*\.py$
        pass_filenames: false
```

O mesmo vale para a `matrix.servidor` do `mcp-servers.yml`, que hoje lista só `lab-hello`.

## 10. Etapas de verificação de um pipeline

Cada etapa verifica algo que a anterior não consegue ver.

| Etapa | Natureza | Exemplos | No lab |
|---|---|---|---|
| 1. Código-fonte | estática + unitária | lint, formatação, segredos, políticas de IaC, vulnerabilidades em lockfile, testes unitários | `ci.yml` inteiro; job `testar` (ruff, pytest) |
| 2. Artefato | estática do artefato | o build em si, scan de vulnerabilidades da imagem, SBOM, assinatura | job `imagem`: `docker build`, `trivy image` |
| 3. Artefato em execução | dinâmica, ambiente descartável | smoke, contrato, integração com dependências | job `imagem`: `docker run` com restrições do `compose.yaml`, `/health`, `smoke.sh` + `contrato/tools.json` |
| 4. Implantação | mudança de estado real | plan, aprovação, apply, health check, drift | PR de digest + `mise run mcp:deploy` (ver documento de CD) |

O gating entre etapas é a chave `needs`: `imagem` só roda se `testar` passar.

Requisitos para a etapa 3: runtime de containers no runner (o Ubuntu do GitHub já tem Docker), a imagem disponível no mesmo job (ou passada por registry ou artefato), a configuração de execução (variáveis, portas, segredos fictícios), as dependências ao lado com healthcheck e um cliente de teste. O runner é descartado no fim.

Cuidado de nome: `trivy config` (etapa 1) analisa arquivos de IaC e Dockerfiles; `trivy image` (etapa 2) analisa a imagem construída.

## 11. Temas de CI cobertos

| Tema | Onde aparece |
|---|---|
| Preparação do repositório | `.pre-commit-config.yaml`, `pre-commit install` |
| Paridade de ambiente | seção 5 |
| Supply chain | `rev` e actions por SHA, `persist-credentials: false`, login no GHCR sem action de terceiro |
| Gating / política de merge | seção 6, `needs` |
| Shift-left | seções 3 e 7 |
| Depuração de divergência | seção 9 |

## 12. Fontes

- pre-commit, documentação oficial (versão 4.6.2 mostrada na página, consultada em 22/11/2026): https://pre-commit.com/ (`stages`, `default_stages`, `pass_filenames`, `always_run`, `language: system`, `SKIP`, `autoupdate --freeze`)
- pre-commit, `constants.py` (comentário "`manual` is not invoked by any installed git hook"): https://github.com/pre-commit/pre-commit
- GitHub Docs, About protected branches (disponibilidade por plano): https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches
- GitHub Docs, About GitHub's plans: https://docs.github.com/en/get-started/learning-about-github/githubs-plans
- GitHub Docs, workflow syntax (`needs`, `permissions`, `concurrency`): https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax
- TFLint, plugins e `--init`: https://github.com/terraform-linters/tflint
- Trivy, `config` × `image`: https://trivy.dev/
- Arquivos do lab: `.pre-commit-config.yaml`, `.github/workflows/ci.yml`, `.github/workflows/mcp-servers.yml`

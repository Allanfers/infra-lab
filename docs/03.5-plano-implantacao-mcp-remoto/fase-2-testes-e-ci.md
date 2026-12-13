# Fase 2 — Testes automatizados e CI do código MCP

> Testes unitários em memória, teste de contrato e de fumaça na imagem, varredura com Trivy e publicação da imagem testada no GHCR, num workflow separado do CI de infraestrutura. Tópicos 8 e 12. Estado em 02/11/2026.

---

## 1. Objetivo e critérios de pronto

```
PR que toca apps/mcp-servers/**
   │
   ▼
┌─ job testar ───────────────┐    ┌─ job imagem ─────────────────────────────────────────┐
│ uv sync --frozen           │    │ docker build  → imagem :ci                           │
│ ruff check / format        │──▶ │ trivy image   → falha em CRITICAL/HIGH com correção  │
│ pytest (Client em memória) │    │ docker run    → /health                              │
└────────────────────────────┘    │ smoke.sh      → contrato + tools/call                │
                                  │ (só na main)  → push da MESMA imagem no GHCR         │
                                  │               → digest no resumo do job              │
                                  └──────────────────────────────────────────────────────┘
```

A fase está pronta quando:

- [ ] `uv run pytest -q` passa localmente (3 testes).
- [ ] Um PR que muda `apps/mcp-servers/` dispara o workflow `mcp-servers` e ele fica verde.
- [ ] Um PR que só muda `iac/` **não** dispara o workflow `mcp-servers`.
- [ ] Uma quebra proposital do contrato faz o CI falhar com o diff visível no log.
- [ ] Após o merge, a imagem `ghcr.io/allanfers/mcp-lab-hello:sha-<12>` existe, privada, e o digest aparece no resumo do job.
- [ ] O job `testar` roda localmente com `act`.

## 2. Pré-requisitos

| Item | Como conferir |
|---|---|
| Fase 1 concluída e mergeada | `mise run mcp:hello:smoke` passa na `main` |
| `gh` autenticado | `gh auth status` |
| Método do lab para fixar actions por SHA | `docs/manuais/versoes-e-dependencias.md` |
| Como o `ci.yml` instala o Trivy | Ler o `ci.yml` atual; o novo workflow usa o mesmo método e versão |

## 3. O que muda no repositório

| Arquivo | Novo/alterado |
|---|---|
| `apps/mcp-servers/lab-hello/tests/test_tools.py` | novo |
| `apps/mcp-servers/lab-hello/Dockerfile` | + `LABEL org.opencontainers.image.source` |
| `.github/workflows/mcp-servers.yml` | novo |
| `.pre-commit-config.yaml` | + hook local de ruff para `apps/mcp-servers/` |
| `mise.toml` | + tasks `mcp:hello:test` e `mcp:hello:ci` |

---

## 4. Caminho A — passo a passo explicado

### 4.1 Testes unitários em memória

`apps/mcp-servers/lab-hello/tests/test_tools.py`:

```python
from datetime import datetime

from fastmcp import Client

from server import mcp


async def test_tools_publicadas():
    async with Client(mcp) as client:
        nomes = {tool.name for tool in await client.list_tools()}
    assert nomes == {"eco", "hora_do_servidor"}


async def test_eco_devolve_o_texto():
    async with Client(mcp) as client:
        resultado = await client.call_tool("eco", {"texto": "teste do lab"})
    assert resultado.data == "teste do lab"


async def test_hora_em_iso8601_com_fuso():
    async with Client(mcp) as client:
        resultado = await client.call_tool("hora_do_servidor", {})
    momento = datetime.fromisoformat(resultado.data)
    assert momento.tzinfo is not None
```

Como funciona:

- `Client(mcp)` recebe o **objeto** do servidor, não uma URL. O FastMCP liga cliente e servidor por um transporte em memória e executa o protocolo MCP real (`tools/list`, `tools/call`) sem abrir porta. Os testes rodam em segundos e não dependem de Docker.
- `resultado.data` é o valor já convertido para o tipo Python de retorno da tool.
- As funções são `async` porque o cliente é assíncrono. O `asyncio_mode = "auto"` no `pyproject.toml` (fase 1) faz o pytest-asyncio rodá-las sem decorador.
- `from server import mcp` funciona por causa de `pythonpath = ["src"]` no `pyproject.toml`.
- Sem `MCP_AUTH_TOKEN` no ambiente, o servidor nasce sem autenticação; o teste unitário não precisa de token.

```bash
cd apps/mcp-servers/lab-hello
uv run pytest -q
```

Esperado: `3 passed`. Este arquivo foi executado com FastMCP 4.1.4 e 4.1.5 em 02/11/2026.

| Camada | O que este teste cobre | O que não cobre |
|---|---|---|
| Unitário em memória | Lógica das tools, schema gerado, registro das tools | HTTP, autenticação, imagem, variáveis de ambiente |
| Fumaça (passo 4.4) | O que o unitário não cobre | Lógica detalhada |

### 4.2 Lint

```bash
uv run ruff check .
uv run ruff format --check .
```

Esperado: `All checks passed!` e `2 files already formatted` (ou mais, conforme os arquivos). O código das fases 1 e 2 passou com ruff 0.17.3. Repare que a partir da 0.16 o ruff liga muito mais regras por padrão; foi isso que levou o `server.py` a usar `datetime.UTC` em vez de `timezone.utc`.

Hook no `.pre-commit-config.yaml`, como repositório local para não acrescentar dependência externa:

```yaml
  - repo: local
    hooks:
      - id: ruff-mcp-servers
        name: ruff (apps/mcp-servers)
        entry: bash -c 'cd apps/mcp-servers/lab-hello && uv run ruff check . && uv run ruff format --check .'
        language: system
        files: ^apps/mcp-servers/
        pass_filenames: false
```

`files` faz o hook rodar só quando há arquivo alterado nessa pasta. Quando houver um segundo servidor, troque o `entry` por um script que percorre as pastas.

### 4.3 Vincular a imagem ao repositório

No `Dockerfile`, logo após o `FROM`:

```dockerfile
LABEL org.opencontainers.image.source="https://github.com/Allanfers/infra-lab"
```

Esse rótulo padrão OCI (*Open Container Initiative*) indica o repositório de origem. O GHCR o usa para associar o pacote ao repositório, o que define quem enxerga o pacote privado.

⚠ **Verificar:** depois do primeiro push (passo 4.8), confira em *GitHub → seu perfil → Packages → mcp-lab-hello* se o pacote aparece ligado a `infra-lab` e com visibilidade privada.

### 4.4 O workflow

`.github/workflows/mcp-servers.yml`. Substitua cada `<SHA>` seguindo o método de `docs/manuais/versoes-e-dependencias.md`, com a versão em comentário ao lado:

```yaml
name: mcp-servers

on:
  pull_request:
    paths:
      - "apps/mcp-servers/**"
      - ".github/workflows/mcp-servers.yml"
  push:
    branches: [main]
    paths:
      - "apps/mcp-servers/**"
      - ".github/workflows/mcp-servers.yml"

permissions:
  contents: read

concurrency:
  group: mcp-servers-${{ github.ref }}
  cancel-in-progress: true

env:
  UV_VERSION: "0.13.5"
  NODE_VERSION: "22.23.4"
  INSPECTOR_VERSION: "2.13.0"

jobs:
  testar:
    name: testes (${{ matrix.servidor }})
    runs-on: ubuntu-24.04
    strategy:
      fail-fast: false
      matrix:
        servidor: [lab-hello]
    defaults:
      run:
        working-directory: apps/mcp-servers/${{ matrix.servidor }}
    steps:
      - uses: actions/checkout@<SHA> # vX.Y.Z
      - uses: astral-sh/setup-uv@<SHA> # vX.Y.Z
        with:
          version: ${{ env.UV_VERSION }}
      - run: uv sync --frozen
      - run: uv run ruff check .
      - run: uv run ruff format --check .
      - run: uv run pytest -q

  imagem:
    name: imagem (${{ matrix.servidor }})
    needs: testar
    runs-on: ubuntu-24.04
    permissions:
      contents: read
      packages: write
    strategy:
      fail-fast: false
      matrix:
        include:
          - servidor: lab-hello
            smoke_tool: eco
            smoke_args: '{"texto":"fumaca"}'
    env:
      DIR: apps/mcp-servers/${{ matrix.servidor }}
      IMAGEM: ghcr.io/allanfers/mcp-${{ matrix.servidor }}
    steps:
      - uses: actions/checkout@<SHA> # vX.Y.Z

      - name: Construir a imagem
        run: docker build -t "$IMAGEM:ci" "$DIR"

      - name: Instalar o Trivy
        run: |
          echo "Copiar daqui o mesmo método e a mesma versão usados no ci.yml"
          exit 1

      - name: Varredura de vulnerabilidades
        run: trivy image --exit-code 1 --severity CRITICAL,HIGH --ignore-unfixed "$IMAGEM:ci"

      - name: Subir o container de teste
        run: |
          docker run -d --name smoke -p 127.0.0.1:8100:8000 \
            -e FASTMCP_SHOW_SERVER_BANNER=false -e FASTMCP_CHECK_FOR_UPDATES=off \
            --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges:true \
            "$IMAGEM:ci"
          for _ in $(seq 1 30); do
            curl -fsS http://127.0.0.1:8100/health && exit 0
            sleep 1
          done
          docker logs smoke
          exit 1

      - uses: actions/setup-node@<SHA> # vX.Y.Z
        with:
          node-version: ${{ env.NODE_VERSION }}

      - name: Fumaça e contrato
        env:
          SMOKE_TOOL: ${{ matrix.smoke_tool }}
          SMOKE_ARGS: ${{ matrix.smoke_args }}
        run: apps/mcp-servers/scripts/smoke.sh http://127.0.0.1:8100/mcp "$DIR/contrato/tools.json"

      - name: Logs do container
        if: failure()
        run: docker logs smoke

      - name: Login no GHCR
        if: github.event_name == 'push' && github.ref == 'refs/heads/main'
        uses: docker/login-action@<SHA> # vX.Y.Z
        with:
          registry: ghcr.io
          username: ${{ github.actor }}
          password: ${{ secrets.GITHUB_TOKEN }}

      - name: Publicar a imagem testada
        if: github.event_name == 'push' && github.ref == 'refs/heads/main'
        run: |
          tag="sha-${GITHUB_SHA::12}"
          docker tag "$IMAGEM:ci" "$IMAGEM:$tag"
          docker push "$IMAGEM:$tag"
          ref="$(docker inspect --format '{{index .RepoDigests 0}}' "$IMAGEM:$tag")"
          {
            echo "### ${{ matrix.servidor }}"
            echo ""
            echo "Referência para o group_vars (fase 3):"
            echo ""
            echo '```'
            echo "$ref"
            echo '```'
          } >> "$GITHUB_STEP_SUMMARY"
```

Decisões do desenho:

| Escolha | Motivo |
|---|---|
| `paths` no gatilho | Separa os dois mundos: mudança só em `iac/` não roda este workflow; mudança só em `apps/` não precisa do CI de infra além dos controles gerais |
| `permissions: contents: read` no topo e `packages: write` só no job `imagem` | Menor privilégio por job |
| `matrix` com um servidor | O segundo servidor próprio entra acrescentando uma linha |
| Build sem push, depois `docker tag` + `docker push` | **A imagem publicada é exatamente a que passou no Trivy e na fumaça.** Construir de novo para publicar geraria outro artefato, não testado |
| Container de teste com `--read-only`, `--cap-drop ALL` | Testa com as mesmas restrições do compose; se a imagem só funciona com privilégio, o CI descobre |
| Tag `sha-<12 caracteres do commit>` | Rastreabilidade: da imagem chega-se ao commit. Nunca `latest`. |
| Digest no `$GITHUB_STEP_SUMMARY` | O resumo do job vira a "nota de release" que a fase 3 consome |
| `--ignore-unfixed` no Trivy | Não bloqueia por vulnerabilidade sem correção publicada (não há ação possível); as corrigíveis bloqueiam |

### 4.5 Filtro de caminho e checks obrigatórios

Se a proteção da `main` exigir este workflow como check obrigatório, PRs que não tocam `apps/mcp-servers/` não disparam o workflow e o check fica pendente para sempre. Comportamento conhecido do GitHub; confira em *Settings → Branches* se os checks atuais são obrigatórios.

| Situação | Recomendação |
|---|---|
| Checks não são obrigatórios na proteção da `main` | Manter o filtro `paths` acima. Mais simples. |
| São obrigatórios | Tirar `paths` do gatilho, acrescentar um job inicial que detecta mudança com `git diff --name-only` e condiciona os outros com `if:`, e um job final sempre executado (`if: always()`) que falha se algum anterior falhou. Só esse job final entra como obrigatório. |

### 4.6 Rodar o job de testes com act

```bash
act pull_request -W .github/workflows/mcp-servers.yml -j testar
```

Esperado: o job `testar` executado num container local, terminando com `3 passed`. O job `imagem` usa Docker dentro do job e é mais fácil reproduzir pela task local do passo 5.2.

### 4.7 PR e exercício de falha

```bash
git switch -c feat/mcp-ci
git add apps/mcp-servers .github/workflows/mcp-servers.yml .pre-commit-config.yaml mise.toml
git commit -m "ci(mcp): testes, contrato, Trivy e publicação no GHCR"
git push -u origin feat/mcp-ci
gh pr create --fill
gh pr checks --watch
```

Esperado: `mcp-servers / testes (lab-hello)` e `mcp-servers / imagem (lab-hello)` verdes. Os passos de login e publicação aparecem como pulados (só rodam na `main`).

Exercício de falha, no mesmo PR:

1. Renomeie o parâmetro de `eco` de `texto` para `mensagem` no `server.py` e ajuste o teste unitário para o nome novo.
2. Commit e push.
3. Esperado: `testar` passa (o teste foi ajustado), mas `imagem` falha em "Fumaça e contrato" com o diff de `texto` para `mensagem`.
4. Leitura: o teste unitário acompanhou a mudança; o contrato, não. É o contrato que protege o modelo de uma mudança de interface feita sem intenção.
5. Desfaça com `git revert HEAD` e push.

### 4.8 Merge e publicação

Faça o merge pelo fluxo de sempre (rebase). Depois:

```bash
gh run list --workflow mcp-servers --branch main --limit 1
gh run view <id-da-execução>
```

Esperado: execução verde. No resumo da execução (aba *Summary* na interface), a seção `lab-hello` mostra uma linha como:

```
ghcr.io/allanfers/mcp-lab-hello@sha256:<64 caracteres hexadecimais>
```

Guarde essa referência: é o estado desejado que a fase 3 vai implantar.

Conferir o pacote no notebook (opcional):

```bash
gh auth token | docker login ghcr.io -u Allanfers --password-stdin
docker pull ghcr.io/allanfers/mcp-lab-hello@sha256:<digest>
docker logout ghcr.io
```

⚠ **Verificar:** o token do `gh` precisa do escopo `read:packages`. Se o `pull` negar acesso, rode `gh auth refresh -s read:packages` ou veja o pacote pela interface web.

---

## 5. Caminho B — empacotado

### 5.1 Pedido para o Claude Code

```text
Implemente a fase 2 do plano docs/03.5-plano-implantacao-mcp-remoto/fase-2-testes-e-ci.md.

Regras:
- Leia o documento inteiro e os arquivos de referência citados na seção 2
  (ci.yml e docs/manuais/versoes-e-dependencias.md) antes de começar.
- Branch feat/mcp-ci; PR com CI verde.
- Actions fixadas por SHA com a versão em comentário, pelo método do manual.
- Instale o Trivy no workflow novo com o mesmo método e versão do ci.yml.
- Verifique se a proteção da main exige checks: se exigir, implemente a
  variante com job agregador do passo 4.5; se não, use o filtro paths.
- Crie as tasks mcp:hello:test e mcp:hello:ci do passo 5.2 e rode as duas.
- Rode o job testar com act.
- Não faça merge: eu faço depois de revisar. Me mostre o link do PR e o
  resultado dos checks.
```

### 5.2 Tasks locais que reproduzem o pipeline

No `mise.toml`:

```toml
[tasks."mcp:hello:test"]
description = "Lint e testes unitários do lab-hello"
dir = "apps/mcp-servers/lab-hello"
run = [
  "uv run ruff check .",
  "uv run ruff format --check .",
  "uv run pytest -q",
]

[tasks."mcp:hello:ci"]
description = "Reproduz localmente o job 'imagem' do CI: build, Trivy, fumaça e contrato"
depends = ["mcp:hello:test"]
env = { INSPECTOR_VERSION = "2.13.0", SMOKE_TOOL = "eco", SMOKE_ARGS = '{"texto":"fumaca"}' }
run = [
  "docker build -t mcp-lab-hello:ci apps/mcp-servers/lab-hello",
  "trivy image --exit-code 1 --severity CRITICAL,HIGH --ignore-unfixed mcp-lab-hello:ci",
  "docker rm -f mcp-smoke 2>/dev/null || true",
  "docker run -d --name mcp-smoke -p 127.0.0.1:8109:8000 -e FASTMCP_SHOW_SERVER_BANNER=false -e FASTMCP_CHECK_FOR_UPDATES=off --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges:true mcp-lab-hello:ci",
  "for _ in $(seq 1 30); do curl -fsS http://127.0.0.1:8109/health && break; sleep 1; done",
  "apps/mcp-servers/scripts/smoke.sh http://127.0.0.1:8109/mcp apps/mcp-servers/lab-hello/contrato/tools.json",
  "docker rm -f mcp-smoke",
]
```

A porta 8109 evita conflito com o `lab-hello` de desenvolvimento, se estiver no ar na 8100.

```bash
mise run mcp:hello:ci
```

Esperado: lint e testes, build, Trivy sem achados bloqueantes, `OK: contrato confere`, `OK: tools/call eco respondeu`.

Se um passo falhar, o container `mcp-smoke` pode ficar no ar; `docker rm -f mcp-smoke` limpa.

---

## 6. Verificação

| Teste | Como | Esperado |
|---|---|---|
| Unitários | `mise run mcp:hello:test` | `3 passed` |
| Pipeline local | `mise run mcp:hello:ci` | duas linhas `OK` |
| Isolamento do gatilho | PR que muda só um arquivo em `iac/` | workflow `mcp-servers` não aparece nos checks |
| Contrato | Exercício do passo 4.7 | Falha com diff legível |
| Publicação | Resumo da execução na `main` | Referência `@sha256:` |
| Privacidade | Página do pacote no GitHub | Visibilidade privada |

## 7. Problemas comuns

| Sintoma | Causa provável | Ação |
|---|---|---|
| `uv sync --frozen` falha no CI | `uv.lock` desatualizado em relação ao `pyproject.toml` | `uv lock` localmente e commit |
| Trivy acusa CVE da imagem base | Base `python:3.14-slim` desatualizada | Atualizar o digest do `FROM` para o mais recente; se não houver correção, o `--ignore-unfixed` já ignora. Se houver correção mas você decidir adiar, registre em `.trivyignore` com justificativa e data. |
| `denied: permission_denied` no push | Job sem `packages: write`, ou pacote já existe ligado a outro repositório | Conferir `permissions` do job; nas configurações do pacote, dar acesso de escrita ao repositório `infra-lab` |
| `imagem` falha no health | Container não sobe com `--read-only` ou `--cap-drop ALL` | O passo "Logs do container" mostra o motivo |
| Contrato falha depois de atualizar o FastMCP | A versão nova gera o schema de outra forma | Ler o diff; se a mudança for só de forma, regravar o contrato (`mise run mcp:hello:contrato`) no mesmo PR da atualização |
| `smoke.sh: Permission denied` no CI | Bit de execução não foi para o git | `git update-index --chmod=+x apps/mcp-servers/scripts/smoke.sh` |

## 8. Reverter

- Remova `.github/workflows/mcp-servers.yml` num PR.
- Versões publicadas no GHCR são apagadas pela página do pacote (*Package settings → Manage versions*). Apague só versões que nenhum `group_vars` referencia.

---

## 9. Registro da execução (17/11/2026)

Caminho A, branch `feat/mcp-ci`, PR #25; digest registrado no PR #26.

**Fase 2 concluída em 17/11/2026.** Referência para a fase 3: `ghcr.io/allanfers/mcp-lab-hello@sha256:216980de721f7db4385548985869ba955c8bc76589fe3160b70199fd2c173d5b`.

| Critério de pronto | Situação |
|---|---|
| `uv run pytest -q` passa (3 testes) | ✅ e um teste quebrado de propósito (`texto.upper()`) falha com diff legível |
| PR em `apps/mcp-servers/` dispara `mcp-servers` e fica verde | ✅ PR #25: `testes` 27 s, `imagem` 1 min 10 s; login e publicação pulados no PR |
| PR que não toca `apps/mcp-servers/` não dispara o workflow | ✅ PR #26 (só documentação): rodou apenas o `CI / validar` |
| Quebra proposital do contrato falha no CI | ⏳ passo operacional (exercício do 4.7, para observar a esteira) |
| Imagem `sha-<12>` no GHCR, privada, digest no resumo | ✅ execução 44210311920 na `main`: `ghcr.io/allanfers/mcp-lab-hello:sha-a32e3ce1d9d0` → `ghcr.io/allanfers/mcp-lab-hello@sha256:216980de721f7db4385548985869ba955c8bc76589fe3160b70199fd2c173d5b`; pull anônimo recusado (`unauthorized`), logo privado |
| Job `testar` roda com `act` | ✅ 49 s, `Job succeeded` |

Diferenças em relação ao texto original:

- **Trivy reprovou a imagem da fase 1** (8 HIGH com correção, todos da base): `apt` e `zlib1g` do Debian; `urllib3`, `msgpack` e `setuptools` vendorizados dentro do pip da base. Correção, sem `.trivyignore`: base `python:3.14.10-slim` (corrige o `apt`), `zlib1g` fixada na versão do `trixie-security` (remover quando a base trouxer), pip/ensurepip removidos da imagem final (o servidor usa o `.venv` do uv). Resultado: 0 achados.
- **Build em dois estágios** (item trazido da fase 1): o uv fica só no estágio de build; imagem de 329 para 265 MB; RAM ociosa ~87 MiB.
- **Python 3.14.10 no `mise.toml`** para casar com a base. Recriar os venvs (`rm -rf .venv && uv sync --frozen`) e reinstalar o pre-commit (`mise uninstall pipx:pre-commit@4.7.0 && mise install pipx:pre-commit`); sem isso o pre-commit falha com `virtualenv python version did not match`.
- **`jdx/mise-action` (mesmo SHA do `ci.yml`) em vez de `setup-uv`, `setup-node` e instalação manual do Trivy**: as versões vêm do `mise.toml`; `install_args` limita às ferramentas de cada job.
- **Login no GHCR pela CLI do Docker** (`docker login --password-stdin`, token por `env`) em vez de `docker/login-action`: uma action de terceiro a menos.
- **`cancel-in-progress` só em PR**: na `main` uma publicação nunca é interrompida.
- **Container de teste com a proteção Host/Origin** ligada, igual ao `compose.yaml`.
- **4.5 resolvido**: repositório privado no plano Free não tem proteção de branch, logo não há check obrigatório; filtro `paths` mantido.
- **`act`**: `.actrc` na raiz fixa `catthehacker/ubuntu:act-24.04-20260815` por digest (a `20261111` ainda não tinha 7 dias). Sem ele o act pede a imagem de forma interativa e falha sem TTY.
- **Task `mcp:hello:ci`** com `shell = "bash -c"` (o padrão do mise é `sh`, sem `pipefail`) e `trap` que remove o container de teste mesmo em falha; a proteção Host/Origin usa a porta 8109.

Ainda da lista da fase 1, deixados como mudanças para observar a esteira (passos operacionais): `version=` no `FastMCP(...)`, smoke também com `--protocol-era modern`, FastMCP 4.1.6 e Inspector 2.14.0.

## 10. Fontes

Consultadas em 01 e 02/11/2026.

- FastMCP — testes com cliente em memória: https://gofastmcp.com/deployment/testing · https://gofastmcp.com/development/tests
- GitHub — publicar imagens no GHCR (permissões `packages: write`, `docker/login-action` com `GITHUB_TOKEN`, fixação de actions por SHA): https://docs.github.com/actions/use-cases-and-examples/publishing-packages/publishing-docker-images
- MCP Inspector — CLI, recomendações para CI: https://modelcontextprotocol.io/docs/2026-07-28/tools/inspector/cli.md
- mise — configuração de tasks (`depends`, `run` como lista): https://mise.jdx.dev/tasks/task-configuration.html
- Execução local em 02/11/2026: testes deste documento com FastMCP 4.1.4 e 4.1.5; lint com ruff 0.17.3

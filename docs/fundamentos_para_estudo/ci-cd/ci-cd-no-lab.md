# CI/CD no lab: conceitos e as peças de verdade

> Explicações da sessão de 20/11/2026, depois das fases 2 e 3 do MCP remoto (`docs/03.5-plano-implantacao-mcp-remoto/`). Cada parte termina com perguntas de confirmação; as respostas dadas estão marcadas. Decisões: `docs/adr/0001-mcp-remoto.md`.

---

## Parte 1: as peças de infraestrutura

### O mapa

```
┌───────────────────────────── GitHub (na internet) ─────────────────────────────┐
│  Repositório infra-lab        GitHub Actions             GHCR                  │
│  (o código e o estado         (roda o CI em máquinas     (guarda as imagens    │
│   desejado, no git)            do GitHub)                 de container)        │
└────────────────────────────────────────────────────────────────────────────────┘
          ▲ git push / PR                                         │ docker pull
          │                                                       │ (token de leitura)
┌─────────┴──────────────────── Notebook ─────────────────────────┼──────────────┐
│  Docker (no notebook)            libvirt/KVM (hipervisor)       │              │
│  ├─ NetBox  :8000                ├─ rede lab-dev 10.10.10.0/24  │              │
│  ├─ MySQL                        ├─ app01  10.10.10.11          │              │
│  └─ lab-hello :8100 (dev)        ├─ db01   10.10.10.12          ▼              │
│                                  └─ mcp01  10.10.10.13 ─ Docker ─ lab-hello    │
│  Ferramentas: OpenTofu · Ansible · sops+age · mise · Docker                    │
└────────────────────────────────────────────────────────────────────────────────┘
```

### Quem cuida de cada peça

| Peça | O que é | Quem cria / configura |
|---|---|---|
| libvirt/KVM | Hipervisor do notebook | Instalado uma vez, à mão |
| Rede `lab-dev` | Rede virtual privada das VMs | **OpenTofu** |
| VMs `app01`, `db01`, `mcp01` | Computadores virtuais Ubuntu | **OpenTofu** cria (disco, cloud-init, CPU, RAM, IP); **Ansible** configura por dentro |
| NetBox | Fonte de verdade do inventário | **OpenTofu escreve**, **Ansible lê** |
| sops + age | Segredos cifrados no git | Os dois, pelos wrappers `.sh` |
| Docker e `lab-hello` na `mcp01` | O servidor MCP "em produção" | **Ansible** (role `mcp_runtime`) |
| Imagem do `lab-hello` | O artefato | **GitHub Actions** constrói, testa e publica no GHCR |

### OpenTofu × Ansible

| | OpenTofu | Ansible |
|---|---|---|
| Analogia | Constrói a casa | Mobília e manutenção |
| Pergunta | "Esta VM **existe**? Com quanta RAM, qual IP?" | "O que está **instalado e rodando** dentro dela?" |
| Frequência | Raramente (VM nasce ou morre) | A cada deploy |
| Comandos | `mise run tofu dev plan` / `apply` | `mise run ansible:site`, `mise run mcp:deploy` |

O **NetBox liga os dois**: o OpenTofu registra a `mcp01` com a tag `role-mcp`; o inventário dinâmico do Ansible (`inventories/netbox.yml`) consulta a API e monta o grupo `role_mcp`. O IP existe num lugar só.

```
OpenTofu ──escreve──▶ NetBox ◀──lê── Ansible
```

**O GitHub não alcança o notebook nem as VMs** (rede `lab-dev` privada): ele testa e publica; quem aplica na `mcp01` é sempre algo rodando no notebook (o Ansible).

### Confirmação (respondida)

1. VM nova `mcp02`: quem entra primeiro? → **OpenTofu** (existir); depois o **Ansible** (configurar). ✅
2. Mudança só na tool `eco`: o OpenTofu participa? → **Não**, ele só provisiona a VM. ✅ Trabalham o CI (imagem nova) e o Ansible (troca o container).
3. Como o Ansible sabe que a `mcp01` existe? → **Busca no NetBox** (inventário dinâmico). ✅

| Mudança | Quem trabalha |
|---|---|
| Mais uma VM, mais RAM/disco | OpenTofu, depois Ansible |
| Outro programa, configuração ou versão dentro da VM | Ansible |
| Outro código no servidor MCP | CI (imagem) e Ansible (deploy) |

---

## Parte 2a: os conceitos

| Sigla | Nome | Pergunta | Termina quando |
|---|---|---|---|
| CI | Integração contínua | "Esta mudança está boa?" | Existe um **artefato testado** |
| CD | **Entrega** contínua | "Esta versão está pronta para ir?" | Existe uma **proposta de deploy**; um humano aperta o botão |
| CD | **Implantação** contínua | "Esta versão já está em produção?" | Está rodando, sem humano no meio |

O lab usa **entrega contínua** (ADR 0001): o botão é o merge do PR de deploy + `mise run mcp:deploy`.

**Artefato**: o produto do CI (a imagem). Construído **uma vez** e promovido, nunca reconstruído para publicar.

**Digest × tag**

| | Tag (`:sha-a32e3ce1d9d0`) | Digest (`@sha256:2169…`) |
|---|---|---|
| É como | Um apelido / etiqueta na caixa | Um CPF / o conteúdo resumido num número |
| Pode mudar? | Sim: alguém com escrita no GHCR republica a tag com outra imagem | Não: conteúdo diferente, digest diferente |

Se o `group_vars` usasse a tag, um `docker push` de outra imagem com a mesma tag faria o próximo deploy levar uma imagem **não testada sem nenhuma linha mudar no git**. Com o digest, o Docker só aceita aquele conteúdo exato. Mesmo motivo do `FROM python:…@sha256:` no Dockerfile e do caso do Trivy (03/2026).

**Estado desejado no git (GitOps)**: o deploy é uma linha num arquivo.

```yaml
# iac/ansible/inventories/group_vars/role_mcp.yml
imagem: ghcr.io/allanfers/mcp-lab-hello@sha256:14cd24df…
```

- Todo deploy é um commit revisado.
- **Rollback é `git revert`**: o Ansible não "lembra" de nada, ele aplica o que o arquivo manda.

```
commit A   imagem: …2169…   ← v1 funciona
commit B   imagem: …7c7c…   ← v2 com bug → deploy → problema
commit C = git revert B
           imagem: …2169…   ← merge + mise run mcp:deploy → volta para a v1
```

O revert não apaga B: cria C com a mudança contrária. A imagem antiga continua no GHCR (e na VM), já testada.

- **Drift**: estado real ≠ desejado. `mise run mcp:deploy:check` compara; `mise run mcp:deploy` corrige. Mexer na VM à mão não "fica": o próximo deploy volta a VM para o que o git diz (observado no 4.13 da fase 3: `compose down` na VM → check `changed=1` → deploy corrige).

### Confirmação

1. Entrega × implantação → "entrega demanda o humano aprovar; implantação vai direto". ✅
2. Por que digest e não tag → reexplicado acima. Tag `sha-a32e3ce1d9d0` republicada com outra imagem: o próximo deploy leva a mesma imagem de antes, porque o `group_vars` fixa o digest e a tag nunca é lida. ✅ (sessão de 22/11)
3. Rollback → `git revert` (reexplicado acima). Container trocado à mão na `mcp01` + `mise run mcp:deploy` → volta a versão do git. ✅ Como a diferença é detectada, em duas camadas:
   - **Arquivo**: o Ansible renderiza `compose.yaml.j2` e compara com `/opt/mcp/lab-hello/compose.yaml`; se difere, reescreve (`changed`).
   - **Container**: o Compose grava labels no container (`com.docker.compose.project`, `…service`, `…config-hash`). No `up`, recalcula o hash da configuração desejada e compara com o gravado, e compara a imagem; se difere ou o container sumiu, recria. Se bate, nada (`changed=0`). O `--check` faz as mesmas comparações sem aplicar.
   - Limite: um container criado fora do Compose (`docker run`) não tem as labels e não é removido; o deploy garante o **projeto** `lab-hello`, não a VM inteira (se ocupasse a porta 8100, o deploy falharia por conflito).

---

## O primeiro ciclo completo (20/11/2026)

```
merge do PR #28 na main (mudou o workflow mcp-servers.yml)
  └─▶ mcp-servers na main: testes ✅ → imagem ✅ (build, Trivy, smoke) → publicou 14cd24df no GHCR
        └─▶ propor-deploy ✅ abriu o PR #29 (autor app/github-actions), trocando 216980de → 14cd24df
              └─▶ disparou o CI no branch (workflow_dispatch): validar ✅
VOCÊ: revisou e fez merge do #29 → mise run mcp:deploy → mcp01 roda 14cd24df
check depois: changed=0 (git = VM); smoke com token OK
merge do #29 rodou só o CI: o mcp-servers não roda para iac/ (sem laço de deploys)
```

O digest mudou sem mudança de código: a imagem foi **reconstruída** (o `apt-get` da zlib e os metadados de data mudam). Conteúdo diferente, digest diferente.

A VM guarda a imagem anterior (`216980de…`): um rollback nem precisa baixar nada (`pull: missing`).

---

## Parte 2b (começo): o que é "uma alteração no código"

É qualquer arquivo que bata com os `paths` do gatilho do `mcp-servers.yml`:

```yaml
on:
  pull_request:
    paths: ["apps/mcp-servers/**", ".github/workflows/mcp-servers.yml"]
  push:
    branches: [main]
    paths: [ …os mesmos… ]
```

O GitHub compara os arquivos do PR com a `main`; se **um** bate (`**` = qualquer profundidade), o workflow roda.

| O que muda | Bate? | No PR | Depois do merge |
|---|---|---|---|
| `lab-hello/src/server.py` | ✅ | `mcp-servers` + `CI` | Imagem nova → PR de deploy |
| `tests/test_tools.py` | ✅ | idem | Imagem nova → PR de deploy (servidor igual!) |
| `Dockerfile`, `pyproject.toml`, `uv.lock` | ✅ | idem | Imagem nova → PR de deploy |
| `contrato/tools.json` | ✅ | idem | Imagem nova → PR de deploy |
| `.github/workflows/mcp-servers.yml` | ✅ | idem | Imagem nova → PR de deploy (caso do #28) |
| `iac/…/group_vars/role_mcp.yml` (PR de deploy) | ❌ | só `CI` | Nada automático: você roda `mise run mcp:deploy` |
| `docs/`, `PROXIMOS-PASSOS.md` | ❌ | só `CI` | Nada (caso do #26) |

Nuances:

1. **O filtro é pelo caminho, não pelo conteúdo**: um comentário ou um teste também gera digest novo e PR de deploy. Se não vale implantar agora, feche o PR; o próximo deploy leva a mudança junto.
2. **PR testa, `main` publica**: no PR, login e publicação aparecem como *skipped*. Uma mudança só existe para o CD depois do merge.
3. **Duas esteiras**: mudança de **aplicação** (`apps/`: "qual software existe?", produz um digest) × mudança de **estado desejado** (`iac/`: "qual versão roda onde?", produz um commit). O PR de deploy é a ponte: o bot escreve o digest de uma na outra.

### Confirmação (respondida em 22/11)

| Caso | `mcp-servers`? | PR de deploy? | Resposta |
|---|---|---|---|
| 1. Docstring da `eco` no `server.py` | ✅ | ✅ | ✅ Caminho bate. A docstring vira a *description* da tool, mas o `contrato/tools.json` só guarda `name` e `inputSchema`: o contrato não acusa |
| 2. `compose.yaml` de **dev** (`apps/mcp-servers/lab-hello/compose.yaml`) | ✅ | ✅ (pode fechar) | ❌ Era a pegadinha: o filtro olha o **caminho**, não o uso. O arquivo nem entra na imagem, mas o merge reconstrói e o digest muda |
| 3. `README` de `iac/ansible/` | ❌ | ❌ | ✅ Só o `CI` roda (não tem filtro de caminho) |

Refinar o filtro (`paths-ignore`) evitaria o caso 2, ao custo de arriscar não testar um arquivo que importa: gatilho largo é a escolha comum.

**Por que o digest muda sem mudar código?** O digest é o sha256 de todos os bytes (config + camadas), e o build **não é reproduzível**: o `config` guarda a data do build (`created`), os arquivos das camadas guardam o horário de modificação e o `apt-get` deixa logs e índices com data. Mesmo software, bytes diferentes. Dois builds do mesmo commit: digests diferentes se forem do zero (CI, `--no-cache`); iguais no notebook se o cache reaproveitar todas as camadas. ✅ Builds reproduzíveis existem (`SOURCE_DATE_EPOCH`, snapshot de pacotes), mas o lab não usa: é por isso que se **constrói uma vez e promove** o digest testado.

---

## O segundo ciclo: a mudança de verdade (25/11/2026)

`"versao"` no `/health` e `version` do `pyproject.toml` 0.1.0 → 0.2.0 (PR #34). Um teste garante `VERSAO` = `version` do pyproject: o projeto é *virtual* no uv (`source = { virtual = "." }` no `uv.lock`), não é instalado como pacote, então não há metadado para ler em tempo de execução.

```
PR #34 (apps/mcp-servers/**)
  ├─ CI            validar ✅
  └─ mcp-servers   testes ✅ (5) → imagem ✅ build, Trivy, smoke, contrato
                   └─ login e publicar: skipped        ← PR testa
                   propor deploy: skipped
merge do #34 → main 8f9ddff
  └─ mcp-servers   testes ✅ → imagem ✅ → PUBLICOU sha-8f9ddff04877 = sha256:e5314d53…   ← main publica
                   propor deploy ✅ → PR #35 (bot): uma linha em role_mcp.yml, 14cd24df → e5314d53
                   └─ CI no branch por workflow_dispatch ✅ (o pull_request do bot fica action_required)
merge do #35 → git pull → mise run mcp:deploy:check → mise run mcp:deploy
  └─ /health na mcp01: {"status":"ok","servidor":"lab-hello","versao":"0.2.0"}
     check depois: changed=0; smoke com token OK; a VM guarda 216980de, 14cd24df e e5314d53
```

### Previsões

| Pergunta | Resposta |
|---|---|
| 1. O que roda no PR? | Os dois workflows; login, publicação e `propor-deploy` *skipped* ✅ |
| 2. O contrato muda? | Não: o `/health` é rota HTTP, não tool MCP ("contrato confere") ✅ |
| 3. O que o bot faz? | Abre o PR que troca só a linha `imagem:` do `role_mcp.yml`, sem código ✅ |
| 4. O que o `--check` mostra antes do deploy? | Previsto `changed=2` (template + compose). Deu **`changed=1`**: só o template |

### Lição 1: o `--check` não encadeia simulações

```
--check (nada é gravado)
 1) template → git × arquivo na VM → diferente → "changed" (não grava)
 2) compose  → lê o compose.yaml que ESTÁ na VM (o antigo) × container (o antigo) → igual → "ok"
deploy real
 1) template → grava o arquivo novo → changed
 2) compose  → arquivo novo × container antigo → recria → changed      (changed=2)
```

No check, cada task vê o mundo real, não o efeito simulado das anteriores. `changed≥1` já denuncia o drift; o check só pode **subestimar a cascata**.

### Lição 2: o mundo muda sem você mudar nada

O primeiro build local falhou no Trivy: entre 20/11 e 25/11 saiu a CVE-2026-124851 (HIGH, `libzstd1`, com correção no Debian). O Dockerfile passou a fixar `libzstd1=1.5.7+dfsg-1+deb13u1`, como a `zlib1g`. Consequência: a imagem que rodava (`14cd24df`) tinha a CVE e ninguém foi avisado, porque o Trivy só olha **no build**. Varrer periodicamente o que está em produção (agendado, não só no PR) fecha essa lacuna; o lab ainda não faz.

### Lição 3: o Ansible lê a cópia local

O bot abrir o PR não muda nada na `mcp01`, nem o merge sozinho: o deploy roda o que está no clone do notebook. Sem `git pull`, o check daria `changed=0`.

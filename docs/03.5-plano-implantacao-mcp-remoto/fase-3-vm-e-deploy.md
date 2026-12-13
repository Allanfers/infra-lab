# Fase 3 — VM `mcp01` e deploy por digest

> Criar a VM `mcp01` pelo ciclo OpenTofu → NetBox → Ansible, instalar Docker nela com uma role, implantar o `lab-hello` a partir do digest publicado na fase 2, com token e proteção de Host, e praticar atualização, rollback e detecção de drift. Tópicos 3, 4, 5 e 7. Estado em 02/11/2026.

---

## 1. Objetivo e critérios de pronto

```
 git (main)                                    notebook                           mcp01 10.10.10.13
┌──────────────────────────────┐   mise run    ┌─────────────────────┐   SSH     ┌──────────────────────────────┐
│ envs/dev: mcp01 (OpenTofu)   │──tofu apply──▶│ libvirt + NetBox    │           │ Docker Engine                │
│ group_vars:                  │               │                     │           │ /opt/mcp/lab-hello/          │
│   imagem: …@sha256:abc       │──mcp:deploy──▶│ Ansible ────────────┼──────────▶│   compose.yaml (digest)      │
│ secrets/mcp.env (cifrado)    │  sops exec-env│ (role mcp_runtime)  │           │   .env (token, 0600)         │
└──────────────────────────────┘               └─────────────────────┘           │ container lab-hello :8100    │
                                                 Claude Code ──Bearer──────────▶ └──────────────────────────────┘
                                                 smoke.sh ────Bearer──────────▶      ▲ pull do GHCR (token leitura)
```

A fase está pronta quando:

- [ ] `mcp01` existe no libvirt e no NetBox com a tag `role-mcp`, e aparece num grupo próprio no inventário dinâmico.
- [ ] `mise run mcp:deploy` instala Docker e sobe o `lab-hello` na `10.10.10.13:8100`; uma segunda execução termina com `changed=0`.
- [ ] O script de fumaça passa a partir do notebook **com** token e sai com código 3 **sem** token.
- [ ] O Claude Code usa o `lab-hello-mcp01` iniciando pelo wrapper de segredos.
- [ ] Você fez uma atualização por digest, um rollback por `git revert` e viu o drift no modo `--check`.
- [ ] ADR das decisões M2, M3 e M6 escrito.

## 2. Pré-requisitos

| Item | Como conferir |
|---|---|
| Fase 2 concluída | Referência `ghcr.io/allanfers/mcp-lab-hello@sha256:…` no resumo da última execução do `mcp-servers` na `main` |
| RAM livre para mais 1 GiB | `free -h`; se preciso, `mise run mysql:down` durante esta fase |
| NetBox no ar (inventário dinâmico depende dele) | `mise run netbox:up` |
| Formato do módulo `iac/tofu/modules/vm` e do `envs/dev` | Ler como `app01` e `db01` estão declarados |
| Como o `iac/ansible/run.sh` recebe argumentos e quais segredos carrega | Ler o script |

## 3. O que muda no repositório

| Arquivo | Novo/alterado | Lado |
|---|---|---|
| `iac/tofu/envs/dev/*` | + `mcp01` | infra |
| `secrets/mcp.env` | novo, cifrado | infra |
| `iac/ansible/requirements.yml` | + `community.docker` | infra |
| `iac/ansible/roles/mcp_runtime/` | novo | infra |
| `iac/ansible/inventories/group_vars/<grupo-mcp>.yml` | novo (contém o digest) | infra |
| `iac/ansible/playbooks/site.yml` | + play `mcp` | infra |
| `iac/ansible/run-mcp.sh` | novo wrapper | infra |
| `mise.toml` | + `mcp:deploy`, `mcp:deploy:check`, `mcp:mcp01:smoke`, `claude` | infra |
| `.mcp.json` | + `lab-hello-mcp01` | cliente |
| `docs/adr/NNNN-mcp-remoto.md` | novo | — |

Nenhum arquivo de `apps/` muda: esta fase é toda do lado da infraestrutura.

---

## 4. Caminho A — passo a passo explicado

### 4.1 Declarar a VM

Em `iac/tofu/envs/dev/`, acrescente `mcp01` **no mesmo formato** de `app01` e `db01`. Valores:

| Atributo | Valor | Motivo |
|---|---|---|
| Nome | `mcp01` | — |
| IP | `10.10.10.13` | Fora da faixa DHCP dinâmica (`.100–.199`) |
| MAC | `52:54:00:0a:0a:0d` | Convenção do lab: derivado do IP (`13` = `0x0d`) |
| vCPU / memória / disco | 1 / 1 GiB / 10 GiB | Mesmo perfil das outras VMs |
| Função | `mcp` → tag `role-mcp` no NetBox | O inventário dinâmico agrupa por essa tag |

Uma linha nova no mapa `local.vms` de `iac/tofu/envs/dev/main.tf`, no formato das existentes. O MAC não é declarado: o `local.macs` o deriva do IP, e a reserva de DHCP e a tag `role-mcp` saem do mesmo mapa.

```hcl
mcp01 = { ip = cidrhost(local.network_cidr, 13), role = "mcp", vcpu = 1, memory_mib = 1024, disk_gib = 10 }
```

```bash
mise run tofu dev plan
```

O que ler no plano:

- Só criações relacionadas à `mcp01`: volume, disco de cloud-init, domínio no libvirt, VM, interface, MAC e IP no NetBox.
- A linha final deve ser `Plan: N to add, 0 to change, 0 to destroy`.
- Qualquer `change` ou `destroy` em `app01` ou `db01` é sinal de que a declaração mudou algo compartilhado. Pare e investigue antes do `apply`.

```bash
mise run tofu dev apply
```

Conferir o estado real nas três fontes:

```bash
virsh -c qemu:///system list --all          # mcp01 running
ping -c 2 10.10.10.13                       # resposta
ssh <usuario-do-lab>@10.10.10.13 hostname   # mcp01
```

No NetBox (`http://127.0.0.1:8000`), em *Virtualization → Virtual Machines*: `mcp01` com interface `enp1s0`, o MAC, o IP e as tags `opentofu` e `role-mcp`.

### 4.2 Inventário dinâmico e role base

Pelo wrapper do Ansible do lab (o `ansible.cfg` já aponta para `inventories/netbox.yml`):

```bash
mise run ansible ansible-inventory --graph
```

Esperado: um grupo novo derivado da tag `role-mcp`, contendo `mcp01`, ao lado dos grupos de `app01` e `db01`. **Anote o nome exato do grupo**: ele é o `<grupo-mcp>` usado no resto deste documento.

Aplique a role base na VM nova antes de qualquer coisa:

```bash
mise run ansible:site
```

Esperado: tarefas `changed` só na `mcp01` (pacotes, fuso, SSH endurecido); `app01` e `db01` com `changed=0`. Se `app01` ou `db01` mudarem, houve drift nelas: investigue separadamente.

### 4.3 Segredos

Três valores, todos em `secrets/mcp.env`:

| Variável | O que é | Como gerar |
|---|---|---|
| `MCP_LAB_TOKEN` | Token que o Claude Code envia ao `lab-hello` | `openssl rand -hex 32` |
| `GHCR_PULL_USER` | Seu usuário do GitHub | — |
| `GHCR_PULL_TOKEN` | Token de acesso pessoal **só com `read:packages`**, com validade | GitHub → *Settings → Developer settings → Personal access tokens* |

```bash
openssl rand -hex 32                 # copie a saída
sops edit secrets/mcp.env            # cole as três linhas VAR=valor; ao salvar, o sops cifra
sops exec-env secrets/mcp.env 'test -n "$MCP_LAB_TOKEN" && echo ok'
```

Esperado: `ok`. Confira que o arquivo no disco está cifrado (`head secrets/mcp.env` mostra valores `ENC[...]`) e que a regra do `.sops.yaml` cobre o caminho. O hook do pre-commit que checa segredos cifrados é a garantia final.

⚠ **Verificar:** se o GHCR já aceita tokens *fine-grained* para leitura de pacotes. Historicamente era necessário um token clássico com `read:packages`. Use o tipo que a documentação atual do GitHub indicar e, em qualquer caso, só o escopo de leitura de pacotes.

Por que um token de pull separado: a VM só precisa **ler** a imagem. Se a `mcp01` for comprometida, o token vazado não publica imagem nem lê código.

Registre o novo consumidor de segredo em `docs/fundamentos_para_estudo/01-chaves-e-segredos.md`.

### 4.4 Wrapper que carrega os segredos do MCP

O Ansible desta fase precisa de dois arquivos de segredo: o do NetBox (inventário dinâmico, já carregado pelo `run.sh`) e o `secrets/mcp.env`. `iac/ansible/run-mcp.sh`:

```bash
#!/usr/bin/env bash
# Executa o Ansible com os segredos do MCP além dos que o run.sh já carrega.
# 1ª passagem: sem MCP_LAB_TOKEN no ambiente → reexecuta a si mesmo dentro do sops exec-env.
# 2ª passagem: variáveis presentes → delega ao run.sh (que carrega o segredo do NetBox).
set -euo pipefail
raiz="$(git rev-parse --show-toplevel)"

if [[ -z "${MCP_LAB_TOKEN:-}" ]]; then
  exec sops exec-env "$raiz/secrets/mcp.env" "$0 $*"
fi
exec "$raiz/iac/ansible/run.sh" "$@"
```

Mecanismo: `sops exec-env` decifra o arquivo em memória e executa o comando com as variáveis no ambiente daquele processo; quando ele termina, as variáveis somem. O segredo nunca vai para disco no notebook.

Limitação: `"$0 $*"` junta os argumentos numa string, então argumentos com espaço se perdem. Para `--tags mcp --check` não importa.

⚠ **Verificar:** que o `run.sh` repassa `"$@"` ao `ansible-playbook`. Se ele tiver outra interface, ajuste a última linha.

### 4.5 Coleção `community.docker`

`iac/ansible/requirements.yml` (acrescente à lista `collections` existente):

```yaml
collections:
  - name: community.docker
    version: "5.2.1"
```

```bash
mise run ansible ansible-galaxy collection install -r requirements.yml
mise run ansible ansible-doc community.docker.docker_compose_v2 | head -40
```

Esperado: a instalação da coleção e a documentação do módulo. O módulo `docker_compose_v2` exige no host gerenciado a CLI do Docker com o plugin Compose 2.18.0 ou mais novo, suporta modo `--check` e não suporta `--diff`.

### 4.6 A role `mcp_runtime`

```
iac/ansible/roles/mcp_runtime/
├── defaults/main.yml
├── handlers/main.yml          (vazio por ora)
├── tasks/
│   ├── main.yml
│   ├── docker.yml
│   └── servidores.yml
└── templates/
    ├── compose.yaml.j2
    └── env.j2
```

`defaults/main.yml`:

```yaml
mcp_raiz: /opt/mcp
mcp_servidores: []
mcp_ghcr_usuario: ""
mcp_ghcr_token: ""
```

`tasks/main.yml`:

```yaml
- name: Docker Engine
  ansible.builtin.import_tasks: docker.yml

- name: Servidores MCP
  ansible.builtin.import_tasks: servidores.yml
```

`tasks/docker.yml` (repositório oficial do Docker, chave em `/etc/apt/keyrings`):

```yaml
- name: Diretório de chaves do apt
  ansible.builtin.file:
    path: /etc/apt/keyrings
    state: directory
    mode: "0755"

- name: Chave do repositório do Docker
  ansible.builtin.get_url:
    url: https://download.docker.com/linux/ubuntu/gpg
    dest: /etc/apt/keyrings/docker.asc
    mode: "0644"

- name: Repositório do Docker
  ansible.builtin.apt_repository:
    repo: >-
      deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.asc]
      https://download.docker.com/linux/ubuntu {{ ansible_distribution_release }} stable
    filename: docker
    state: present

- name: Pacotes do Docker Engine e do Compose
  ansible.builtin.apt:
    name:
      - docker-ce
      - docker-ce-cli
      - containerd.io
      - docker-buildx-plugin
      - docker-compose-plugin
    state: present
    update_cache: true

- name: Serviço do Docker ativo
  ansible.builtin.service:
    name: docker
    state: started
    enabled: true
```

`tasks/servidores.yml`:

```yaml
- name: Login no GHCR (credencial só de leitura)
  ansible.builtin.command:
    cmd: docker login ghcr.io --username {{ mcp_ghcr_usuario }} --password-stdin
    stdin: "{{ mcp_ghcr_token }}"
  changed_when: false
  no_log: true

- name: Diretório de cada servidor
  ansible.builtin.file:
    path: "{{ mcp_raiz }}/{{ item.nome }}"
    state: directory
    mode: "0750"
  loop: "{{ mcp_servidores }}"
  loop_control:
    label: "{{ item.nome }}"

- name: Arquivo de ambiente com o token (0600)
  ansible.builtin.template:
    src: env.j2
    dest: "{{ mcp_raiz }}/{{ item.nome }}/.env"
    mode: "0600"
  loop: "{{ mcp_servidores }}"
  loop_control:
    label: "{{ item.nome }}"
  no_log: true

- name: Compose de cada servidor
  ansible.builtin.template:
    src: compose.yaml.j2
    dest: "{{ mcp_raiz }}/{{ item.nome }}/compose.yaml"
    mode: "0640"
  loop: "{{ mcp_servidores }}"
  loop_control:
    label: "{{ item.nome }}"

- name: Servidor no ar (estado desejado = compose com o digest)
  community.docker.docker_compose_v2:
    project_src: "{{ mcp_raiz }}/{{ item.nome }}"
    state: present
    pull: missing
    wait: true
    wait_timeout: 60
    remove_orphans: true
  loop: "{{ mcp_servidores }}"
  loop_control:
    label: "{{ item.nome }}"

- name: Health check pela interface da rede do lab
  ansible.builtin.uri:
    url: "http://{{ ansible_default_ipv4.address }}:{{ item.porta }}/health"
    status_code: 200
  register: saude
  retries: 10
  delay: 2
  until: saude.status == 200
  loop: "{{ mcp_servidores }}"
  loop_control:
    label: "{{ item.nome }}"
  when: not ansible_check_mode
```

`templates/env.j2`:

```
MCP_AUTH_TOKEN={{ lookup('ansible.builtin.env', item.token_env) }}
```

`templates/compose.yaml.j2`:

```yaml
# Gerado pelo Ansible (role mcp_runtime). Não editar na VM.
services:
  {{ item.nome }}:
    image: "{{ item.imagem }}"
    restart: unless-stopped
    ports:
      - "{{ ansible_default_ipv4.address }}:{{ item.porta }}:8000"
    env_file: .env
    environment:
      MCP_HOST: "0.0.0.0"
      MCP_PORT: "8000"
      FASTMCP_SHOW_SERVER_BANNER: "false"
      FASTMCP_CHECK_FOR_UPDATES: "off"
      FASTMCP_HTTP_HOST_ORIGIN_PROTECTION: "true"
      FASTMCP_HTTP_ALLOWED_HOSTS: '["{{ ansible_default_ipv4.address }}:{{ item.porta }}"]'
    read_only: true
    tmpfs:
      - /tmp
    cap_drop: [ALL]
    security_opt:
      - "no-new-privileges:true"
    mem_limit: 256m
    healthcheck:
      test: ["CMD", "python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health')"]
      interval: 30s
      timeout: 5s
      retries: 3
```

Como a role funciona, tarefa a tarefa:

| Tarefa | Mecanismo | Idempotência |
|---|---|---|
| Repositório e pacotes | Mesmo procedimento da instalação oficial do Docker em Ubuntu, em forma declarativa | `changed` só na primeira vez |
| Login no GHCR | `docker login` com a senha pela entrada padrão (não aparece na lista de processos) | Sempre executa; `changed_when: false` porque não muda o estado observável |
| `.env` com token | Arquivo 0600 lido pelo Compose via `env_file` | `changed` só se o token mudar |
| `compose.yaml` | Contém o digest: é **o estado desejado materializado na VM** | `changed` quando o digest no `group_vars` muda |
| `docker_compose_v2` | Equivale a `docker compose up -d --wait`; com `pull: missing` baixa a imagem só se aquele digest não existir na VM | Recria o container só se a definição mudou |
| Health check | Requisição a partir da própria VM, pelo IP da rede do lab | Só leitura |

Por que `docker login` por comando e não pelo módulo `community.docker.docker_login`: o módulo usa o SDK Python do Docker, que precisaria ser instalado na VM. O comando usa só a CLI, que já está lá. Efeito colateral a conhecer: a credencial fica em `/root/.docker/config.json`, codificada em base64 (não cifrada). Em empresa usa-se um *credential helper* ou a credencial da identidade da máquina.

**Docker e firewall da VM.** Se a role base habilita o `ufw`: a documentação do Docker afirma que Docker e ufw são incompatíveis para portas publicadas, porque o tráfego para o container é desviado na tabela `nat` antes de chegar às cadeias que o ufw filtra. Uma regra do ufw **não** restringe quem acessa a 8100. No lab, o limite é a própria rede `lab-dev` (só o notebook e as VMs chegam a ela) e o token. Em empresa, filtra-se na cadeia `DOCKER-USER` ou num firewall de rede.

### 4.7 O estado desejado: `group_vars`

`iac/ansible/inventories/group_vars/<grupo-mcp>.yml`:

```yaml
mcp_servidores:
  - nome: lab-hello
    imagem: ghcr.io/allanfers/mcp-lab-hello@sha256:<digest-da-fase-2>
    porta: 8100
    token_env: MCP_LAB_TOKEN

mcp_ghcr_usuario: "{{ lookup('ansible.builtin.env', 'GHCR_PULL_USER') }}"
mcp_ghcr_token: "{{ lookup('ansible.builtin.env', 'GHCR_PULL_TOKEN') }}"
```

A linha `imagem:` é a única coisa que muda num deploy. Ela é revisada em PR como qualquer código.

### 4.8 O play e as tasks

Em `iac/ansible/playbooks/site.yml`, acrescente:

```yaml
- name: Servidores MCP
  hosts: <grupo-mcp>
  become: true
  roles:
    - role: mcp_runtime
      tags: [mcp]
```

No `mise.toml`:

```toml
[tasks."mcp:deploy"]
description = "Implanta os servidores MCP na mcp01 a partir do group_vars"
run = "iac/ansible/run-mcp.sh --tags mcp"

[tasks."mcp:deploy:check"]
description = "Mostra o que mudaria na mcp01 (estado desejado × real), sem aplicar"
run = "iac/ansible/run-mcp.sh --tags mcp --check"

[tasks."mcp:mcp01:smoke"]
description = "Fumaça e contrato do lab-hello na mcp01, com token"
env = { INSPECTOR_VERSION = "2.13.0", SMOKE_TOOL = "eco", SMOKE_ARGS = '{"texto":"fumaca"}' }
run = "sops exec-env secrets/mcp.env 'MCP_AUTH_TOKEN=$MCP_LAB_TOKEN apps/mcp-servers/scripts/smoke.sh http://10.10.10.13:8100/mcp apps/mcp-servers/lab-hello/contrato/tools.json'"

[tasks.claude]
description = "Inicia o Claude Code com o token do MCP no ambiente"
run = "sops exec-env secrets/mcp.env 'claude'"
```

Repare que o teste de fumaça da VM usa o **mesmo contrato** da fase 2: o que está implantado é comparado com o que o código declara.

### 4.9 Primeiro deploy e idempotência

```bash
mise run mcp:deploy
```

Esperado na primeira execução, na `mcp01`: `changed` nas tarefas de repositório, pacotes, diretório, `.env`, `compose.yaml` e `docker_compose_v2`; `ok` no health check. As tarefas com segredo aparecem como `censored` por causa do `no_log`.

```bash
mise run mcp:deploy
```

Esperado na segunda: `changed=0` para a `mcp01`. Esse é o teste de idempotência do tópico 4: rodar de novo, sem mudança no estado desejado, não altera nada.

### 4.10 Testes a partir do notebook

```bash
curl -sS http://10.10.10.13:8100/health
mise run mcp:mcp01:smoke
INSPECTOR_VERSION=2.13.0 apps/mcp-servers/scripts/smoke.sh \
  http://10.10.10.13:8100/mcp apps/mcp-servers/lab-hello/contrato/tools.json; echo "saída=$?"
```

Esperado:

1. `{"status":"ok","servidor":"lab-hello"}` (o `/health` não exige token, por desenho).
2. Duas linhas `OK`.
3. Sem token: `saída=3` e `auth_required` em stderr.

Na VM:

```bash
ssh <usuario-do-lab>@10.10.10.13 'sudo docker ps --format "{{.Names}} {{.Image}} {{.Status}}"; free -h'
```

Esperado: o container com a imagem `ghcr.io/allanfers/mcp-lab-hello@sha256:…` e `(healthy)`. Anote a memória usada na seção 6 do `00-visao-geral.md`.

### 4.11 Claude Code com token

Acrescente ao `.mcp.json`, **à mão**:

```json
    "lab-hello-mcp01": {
      "type": "http",
      "url": "http://10.10.10.13:8100/mcp",
      "headers": {
        "Authorization": "Bearer ${MCP_LAB_TOKEN}"
      }
    }
```

```bash
mise run claude
```

No Claude Code: `/mcp` deve mostrar `lab-hello` (local, se estiver no ar) e `lab-hello-mcp01` conectados. Peça uma chamada de `hora_do_servidor` ao `lab-hello-mcp01`: a hora vem da VM.

Dois comportamentos para conhecer:

| Situação | Efeito |
|---|---|
| Claude Code iniciado sem o wrapper | A variável não existe; o Claude Code avisa em `claude mcp list` e envia o texto `${MCP_LAB_TOKEN}` literal (relato comunitário). Resultado: 401. |
| Iniciado pelo wrapper | O token fica no ambiente do processo do Claude Code e dos comandos que ele executa. Aceito no lab porque o token só abre um servidor de estudo. Em empresa: `headersHelper` ou OAuth. |

### 4.12 Ciclo de atualização e rollback

Uma mudança pequena no servidor para gerar imagem nova sem mudar o contrato, por exemplo acrescentar `"versao": "0.1.1"` no JSON do `/health` e subir a `version` do `pyproject.toml`:

1. PR em `apps/` → CI verde → merge → nova referência no resumo do job.
2. PR em `iac/` trocando só a linha `imagem:` do `group_vars` → CI de infra → merge.
3. `mise run mcp:deploy:check` → o `docker_compose_v2` aparece como `changed` (container seria recriado). Isso é a comparação estado desejado × real, sem aplicar.
4. `mise run mcp:deploy` → recria o container.
5. `curl -sS http://10.10.10.13:8100/health` mostra a versão nova.

Rollback:

```bash
git revert <commit-do-PR-de-digest>      # num branch, com PR, como sempre
mise run mcp:deploy                       # após o merge
curl -sS http://10.10.10.13:8100/health   # sem o campo novo
```

Nada foi reconstruído: o rollback reaplica uma imagem que já existe no GHCR e que já passou pelos testes.

### 4.13 Drift: alguém mexeu na VM

```bash
ssh <usuario-do-lab>@10.10.10.13 'cd /opt/mcp/lab-hello && sudo docker compose down'
mise run mcp:deploy:check
mise run mcp:deploy
```

Esperado: o `--check` aponta `changed` no `docker_compose_v2` (estado real diferente do desejado); o deploy corrige. Hoje quem corrige é você, sob comando. No tópico 11, o ArgoCD faz essa comparação sozinho, em loop.

### 4.14 ADR

`docs/adr/NNNN-mcp-remoto.md`, no formato dos ADRs do lab, com as decisões M2 (VM própria), M3 (GHCR privado com token só de leitura) e M6 (CD manual), o contexto (RAM, runner sem acesso ao notebook) e as consequências (credencial do GHCR em base64 na VM; ufw não filtra portas do Docker).

---

## 5. Caminho B — empacotado

### 5.1 Pedido para o Claude Code

Divida em dois PRs, porque a VM precisa existir antes da role ser testada:

```text
Implemente a fase 3 do plano docs/03.5-plano-implantacao-mcp-remoto/fase-3-vm-e-deploy.md,
em dois PRs.

PR 1 (branch feat/mcp01-vm): passo 4.1.
- Declare a mcp01 em iac/tofu/envs/dev no mesmo formato de app01 e db01.
- Rode mise run tofu dev plan e me mostre o resumo. Se houver qualquer change
  ou destroy fora da mcp01, pare e me explique. Só rode apply depois do meu ok.
- Depois do apply, rode mise run ansible:site e confirme changed=0 em app01 e db01.
- Me diga o nome exato do grupo da mcp01 no inventário dinâmico.

PR 2 (branch feat/mcp-deploy): passos 4.4 a 4.11 e 4.14.
- Leia o iac/ansible/run.sh e adapte o run-mcp.sh à interface real dele.
- NÃO crie nem edite secrets/mcp.env: eu faço isso com sops edit (passo 4.3).
  Pare e me peça quando chegar nesse ponto.
- Use como digest a referência da última execução verde do workflow
  mcp-servers na main (gh run view).
- Rode mise run mcp:deploy duas vezes e me mostre o recap das duas
  (a segunda deve ter changed=0 na mcp01), depois mise run mcp:mcp01:smoke.
- Edite o .mcp.json à mão (sem claude mcp add).
- Escreva o ADR.
```

Os passos que dependem de você: aprovar o `apply`, criar o `secrets/mcp.env` (passo 4.3) e o teste com `mise run claude` (passo 4.11).

### 5.2 PR de deploy aberto pelo CI

Para não copiar o digest à mão, acrescente ao `.github/workflows/mcp-servers.yml` da fase 2:

1. No job `imagem`, declare a saída e grave-a no passo de publicação:

```yaml
  imagem:
    # ... como na fase 2 ...
    outputs:
      ref: ${{ steps.publicar.outputs.ref }}
    steps:
      # ...
      - name: Publicar a imagem testada
        id: publicar
        if: github.event_name == 'push' && github.ref == 'refs/heads/main'
        run: |
          # ... comandos da fase 2 ...
          echo "ref=$ref" >> "$GITHUB_OUTPUT"
```

2. Um job novo:

```yaml
  propor-deploy:
    needs: imagem
    if: github.event_name == 'push' && github.ref == 'refs/heads/main'
    runs-on: ubuntu-24.04
    permissions:
      contents: write
      pull-requests: write
    env:
      REF: ${{ needs.imagem.outputs.ref }}
      ARQUIVO: iac/ansible/inventories/group_vars/<grupo-mcp>.yml
      GH_TOKEN: ${{ github.token }}
    steps:
      - uses: actions/checkout@<SHA> # vX.Y.Z
      - name: Abrir PR trocando o digest
        run: |
          sed -i -E "s#ghcr.io/allanfers/mcp-lab-hello@sha256:[0-9a-f]{64}#${REF}#" "$ARQUIVO"
          if git diff --quiet; then
            echo "Digest já é o atual"; exit 0
          fi
          ramo="deploy/lab-hello-${GITHUB_SHA::12}"
          git switch -c "$ramo"
          git -c user.name="github-actions[bot]" \
              -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
              commit -am "deploy(mcp): lab-hello ${GITHUB_SHA::12}"
          git push origin "$ramo"
          gh pr create --base main --head "$ramo" \
            --title "deploy(mcp): lab-hello ${GITHUB_SHA::12}" \
            --body "Imagem testada e publicada pelo workflow mcp-servers: \`${REF}\`. Após o merge: \`mise run mcp:deploy\`."
```

Limitações a conhecer:

| Limitação | Efeito | O que fazer no lab |
|---|---|---|
| O repositório precisa permitir que o GitHub Actions crie PRs | Sem isso, `gh pr create` falha | *Settings → Actions → General → Workflow permissions* |
| Eventos gerados com o `GITHUB_TOKEN` não disparam outros workflows | O CI de infra não roda sozinho nesse PR | Feche e reabra o PR (a reabertura feita por você dispara os checks), ou faça um commit vazio no branch |
| Saída de job com `matrix` | Com mais de um servidor, as saídas da matriz se sobrescrevem | Com um servidor funciona; com vários, trocar por artefato por servidor |

O fluxo empacotado fica:

```
merge em apps/ ──▶ CI publica ──▶ CI abre PR de digest ──▶ você revisa, reabre, merge ──▶ mise run mcp:deploy
```

---

## 6. Verificação

| Teste | Comando | Esperado |
|---|---|---|
| VM no NetBox | Interface do NetBox | `mcp01`, IP `10.10.10.13`, tag `role-mcp` |
| Grupo no inventário | `ansible-inventory --graph` (pelo wrapper) | `mcp01` no grupo da tag |
| Idempotência | `mise run mcp:deploy` duas vezes | 2ª com `changed=0` |
| Drift | `mise run mcp:deploy:check` sem mudanças | `changed=0` |
| Autenticação | Smoke sem token | código 3 |
| Contrato no implantado | `mise run mcp:mcp01:smoke` | duas linhas `OK` |
| Proteção de Host | `curl -s -o /dev/null -w '%{http_code}' -X POST -H 'Host: x.example' http://10.10.10.13:8100/mcp` | `421` |
| Cliente real | `mise run claude` → `/mcp` | `lab-hello-mcp01` conectado |

## 7. Problemas comuns

| Sintoma | Causa provável | Ação |
|---|---|---|
| `tofu plan` com mudança em `app01`/`db01` | Declaração da `mcp01` alterou algo compartilhado (lista, `for_each`) | Não aplicar; revisar a estrutura do `envs/dev` |
| `mcp01` sem IP | Reserva de DHCP/MAC divergente | Conferir MAC derivado do IP e a reserva na rede `lab-dev` |
| Ansible não encontra o grupo | Nome do grupo diferente do esperado | Usar o nome exato do `--graph` |
| `denied` no pull | Token sem `read:packages`, expirado, ou pacote sem acesso para o seu usuário | Conferir escopo e validade; página do pacote no GitHub |
| `421 Misdirected Request` no Claude Code | `Host` enviado (`10.10.10.13:8100`) fora de `FASTMCP_HTTP_ALLOWED_HOSTS` | Conferir o template do compose |
| `401` no Claude Code | Iniciado sem `mise run claude` | Reiniciar pelo wrapper |
| Container reiniciando | `mem_limit` baixo ou erro de leitura de arquivo | `sudo docker compose logs` na VM |
| Porta acessível mesmo com regra de ufw | Comportamento documentado do Docker | Ver seção 4.6; restrição real é a rede e o token |

## 8. Reverter

| O quê | Como |
|---|---|
| Só o servidor | Esvaziar `mcp_servidores` não remove containers; use `ssh` + `sudo docker compose -f /opt/mcp/lab-hello/compose.yaml down` e remova o item do `group_vars` |
| A VM inteira | Remover a `mcp01` do código OpenTofu, `plan` (só `destroy` da `mcp01`) e `apply`. O provider do NetBox remove o registro. |
| Credencial | Revogar o token de pull no GitHub; apagar `secrets/mcp.env` |
| Cliente | Remover `lab-hello-mcp01` do `.mcp.json` |

---

## 9. Registro da execução (17–20/11/2026)

Caminho A com o job de PR de deploy do 5.2 (entrega contínua, decisão M6). Branch `feat/mcp-deploy`, PR #28; correção prévia do módulo de VM no PR #27.

| Critério de pronto | Situação |
|---|---|
| `mcp01` no libvirt e no NetBox com `role-mcp`, em grupo próprio | ✅ grupo **`role_mcp`** |
| `mise run mcp:deploy` sobe o `lab-hello` na `10.10.10.13:8100`; 2ª execução `changed=0` | ✅ 1ª: `changed=4`; 2ª: `changed=0` |
| Fumaça com token passa; sem token sai com 3 | ✅ duas linhas `OK`; sem token `saída=3` e `auth_required`; token errado → 401 |
| Claude Code usa o `lab-hello-mcp01` pelo wrapper | ✅ `hora_do_servidor` devolveu a hora da VM (`claude -p` via `sops exec-env`) |
| Atualização por digest, rollback por `git revert`, drift no `--check` | ✅ drift: `docker compose down` na VM → `--check` `changed=1` em "Servidor no ar" → deploy corrige. Atualização e rollback: passo operacional (primeiro ciclo completo da esteira) |
| ADR de M2, M3 e M6 | ✅ `docs/adr/0001-mcp-remoto.md` |

**Fase 3 concluída em 20/11/2026.** Primeiro ciclo da esteira no mesmo dia: o merge do #28 publicou `sha256:14cd24df…`, o `propor-deploy` abriu o PR #29 (CI do PR por `workflow_dispatch`: verde; o evento `pull_request` do bot fica como `action_required` e pode ser ignorado), o usuário fez o merge e o `mise run mcp:deploy`; depois, `--check` com `changed=0` e smoke OK. O merge do #29 rodou só o `CI`. RAM: `lab-hello` ~85 MiB na VM; `mcp01` com ~480 MiB livres de 961 MiB.

Diferenças em relação ao texto original:

- **O plan da `mcp01` destruía `app01` e `db01`.** Causa anterior à fase: o ISO do `libvirt_cloudinit_disk` fica em `/tmp`, some no reboot do notebook, e o `replace_triggered_by` apontado para ele recriava disco e domínio de todas as VMs. Corrigido no PR #27 (gatilho num `terraform_data` com o hash do cloud-init; migração em dois passos, porque um gatilho que aponta para um recurso sendo criado também dispara). Simulação de reboot: 0 destroy.
- **Acrescentar uma VM recria a rede `lab-dev`**: o provider libvirt 0.9.9 não muda a lista de reservas de DHCP no lugar (`ips` força substituição). Aplicado com as VMs desligadas.
- **`-exclude` e `-target`**: o `apply` usou `-exclude` nos domínios de `app01`/`db01` (para não ligá-los pelo `running = true`); isso também excluiu os registros da `mcp01` no NetBox, que dependem do módulo inteiro. Um segundo `apply -target` completou, e ligou as VMs.
- **Variáveis da role com prefixo `mcp_runtime_`** (`ansible-lint` perfil *production*); fatos por `ansible_facts[...]`; grupo `role_mcp` em `inventories/group_vars/role_mcp.yml`.
- **`run-mcp.sh`** segue a interface real do `run.sh` (recebe o comando inteiro) e monta o comando com `printf '%q'`: sem a limitação de argumentos com espaço.
- **`community.docker` 5.4.0** (a mais nova com mais de 7 dias). Docker na VM: Engine 29.10.0, Compose v5.8.0, pelo repositório oficial, sem versão fixada (como os pacotes da role `base`).
- **`--check` do primeiro deploy**: o diretório do compose ainda não existe; a role pula o `docker_compose_v2` nesse caso. **`get_url` no `--check`** sempre diz `changed`; a chave do Docker só é baixada se não existir, para o `--check` mostrar só drift real.
- **`/opt/mcp/<servidor>` é `0750` do root**: o usuário `ubuntu` não lê o `.env` sem `sudo` (o exercício de drift precisa de `sudo docker compose --project-directory ...`).
- **`mise run mcp:claude`** entrega ao Claude Code só o `MCP_LAB_TOKEN` (`env -u GHCR_PULL_USER -u GHCR_PULL_TOKEN`). No `.mcp.json`, `${MCP_LAB_TOKEN:-sem-token-...}` deixa claro o 401 quando o Claude Code é iniciado sem o wrapper.
- **Segredo gerado direto no arquivo cifrado** (`openssl rand | sops --encrypt --filename-override`): o token do `lab-hello` nunca aparece em claro. O usuário acrescentou a credencial do GHCR com `sops edit` (token *classic* só com `read:packages`).
- **PR de deploy (5.2)**: o `ci.yml` ganhou `workflow_dispatch`, e o job `propor-deploy` dispara o CI no branch do PR (eventos do `GITHUB_TOKEN` não disparam workflows, `workflow_dispatch` é a exceção). Exige *Settings → Actions → General → Allow GitHub Actions to create and approve pull requests* (feito pelo usuário).
- **`lab.sh`**: `mcp01` entrou na lista padrão de VMs de `lab:up`/`lab:down`/`lab:status`.

## 10. Fontes

Consultadas em 01 e 02/11/2026.

- Ansible — `community.docker.docker_compose_v2` (requisitos, `pull`, `wait`, modo check; coleção 5.2.1): https://docs.ansible.com/ansible/latest/collections/community/docker/docker_compose_v2_module.html
- Docker — filtragem de pacotes e firewalls (incompatibilidade com ufw em portas publicadas): https://docs.docker.com/engine/network/packet-filtering-firewalls/
- Docker — instalação do Engine no Ubuntu (repositório oficial e pacotes): https://docs.docker.com/engine/install/ubuntu/ ; guias comunitários com a mesma sequência em Ansible: https://digitalocean.com/community/tutorials/how-to-use-ansible-to-install-and-set-up-docker-on-ubuntu-20-04 · https://oneuptime.com/blog/post/2026-02-21-how-to-install-docker-with-ansible-on-ubuntu/view
- GitHub — publicar e consumir imagens no GHCR: https://docs.github.com/actions/use-cases-and-examples/publishing-packages/publishing-docker-images
- FastMCP — Host/Origin, autenticação, rotas próprias: https://gofastmcp.com/deployment/http.md
- Claude Code — expansão de variáveis em `headers` (via espelho comunitário da documentação): https://glama.ai/mcp/servers/@marc-shade/universal-ai-chat/blob/3d65574a888705c4f462b8331a186f0721e0e115/docs/claude-code-mcp-docs.md ; comportamento com variável ausente (relato comunitário): https://dev.to/rulestack/six-var-forms-five-mcpjson-fields-two-tiny-servers-what-claude-code-mcp-expansion-actually-5a1f
- Comportamentos do Inspector e do servidor (códigos 3, 421): execução local em 02/11/2026, registrada na fase 1

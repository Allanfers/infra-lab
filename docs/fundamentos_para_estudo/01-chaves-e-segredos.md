# Chaves e segredos: age, sops e quem consome os segredos

> Contexto: passos 0.6 (age + sops), 1.6 a 1.8 (segredos do NetBox e do MySQL), 2.6 (state cifrado), 3.2 (inventário do Ansible).
> Regras do dia a dia: `../manuais/segredos.md`. Exemplos conferidos no lab em 25/10/2026 (sops 3.13.3, age 1.3.2).

**Perguntas que este documento responde**

1. Quais os conceitos (chave, segredo, par de chaves) e o papel de cada ferramenta? → §1 e §2
2. Como o sops cifra um arquivo, e onde entra o age? → §3
3. Como o sops acha as chaves? Por que o `.sops.yaml` fica na raiz? → §4
4. É arriscado criar o arquivo aberto antes de cifrar? Como criar um segredo com segurança? → §5
5. Como cada ferramenta do lab (NetBox, MySQL, OpenTofu, Ansible, backup, CI) recebe os segredos? → §6
6. Como acesso o banco pelo console sem expor a senha? → §7
7. Onde os segredos ficam em texto puro, apesar de tudo? → §8
8. Como separar dev e prod no mesmo repositório? → §9
9. De onde vieram o sops e o age, e qual o equivalente na AWS, na Azure e on-premises? → §10 e §11
10. Do sops ao consumidor na mcp01: onde o segredo está aberto ou cifrado, em disco ou em memória, a cada passo? E o que muda com um cofre remoto (OpenBao)? → §12

---

## 1. Conceitos

**Segredo** é qualquer dado que dá acesso a algo: senha de banco, token de API, chave privada, a senha que cifra o state do OpenTofu.
**Não é segredo**: IPs e nomes do lab, chaves **públicas**.

O conflito: segredo em texto puro no git vaza (o histórico e todos os clones guardam o valor para sempre). Segredo fora do git não tem histórico nem backup, e some junto com o disco. O sops resolve guardando no git **só a versão cifrada**.

**Criptografia assimétrica** usa um **par de chaves** gerado junto:

| Chave | Pode ser divulgada? | Para que serve |
|---|---|---|
| **Pública** | Sim (fica no git) | **Cifrar** dados para o dono do par (age) ou **verificar** uma assinatura (SSH) |
| **Privada** | Não. Nunca no git, no chat ou em print | **Decifrar** o que foi cifrado com a pública (age) ou **assinar** para provar identidade (SSH) |

O lab tem **dois pares**, com funções separadas:

| Par | Pública | Privada | Quem usa |
|---|---|---|---|
| **age** | `age1j335…` no `.sops.yaml` | `~/.config/sops/age/keys.txt` (permissão 600) | sops (segredos em `secrets/`) e `scripts/backup.sh` (dumps) |
| **SSH** `lab_ed25519` | `iac/tofu/chaves/lab_ed25519.pub`, entra nas VMs pelo cloud-init | `~/.ssh/lab_ed25519` | Você e o Ansible, para entrar nas VMs |

As duas privadas têm cópia em `~/workspace/senhas-lab/`. Sem a privada do age, nenhum arquivo de `secrets/` e nenhum backup decifra. Sem a privada SSH, não se entra nas VMs (só recriando-as com outra chave).

## 2. Papel de cada ferramenta

| Ferramenta | O que é | No lab |
|---|---|---|
| **`age`** | Programa de criptografia de arquivos: gera pares de chaves (`age-keygen`) e cifra/decifra arquivos e fluxos | Gerou o `keys.txt` (passo 0.6). O sops usa o age **como biblioteca interna**, sem chamar o comando `age`. O comando `age` é usado direto só no backup |
| **`sops`** | Editor e decifrador de arquivos estruturados (YAML, JSON, ENV, INI) que cifra **só os valores**, deixando os nomes legíveis | Cifra os quatro arquivos de `secrets/` e os entrega decifrados, em memória, aos comandos (`sops exec-env`) |
| **`.env`** | Formato de arquivo `NOME=valor`, um por linha | Três dos arquivos de `secrets/` estão nesse formato, **cifrados e versionados**. O `.gitignore` recusa qualquer `*.env` fora de `secrets/` |
| **`mise`** | Fixa as versões das ferramentas e define as tasks | As tasks (`mise run netbox:up`, `mise run tofu …`) chamam os scripts que chamam o `sops exec-env` |
| **`ssh-keygen`** | Gera pares de chaves SSH | Gerou `lab_ed25519` (passo 2.5) |
| **`gitleaks`** | Procura padrões de segredo (tokens conhecidos, chaves, textos muito aleatórios) | No pre-commit e no CI, sobre todo o histórico. **Não pega tudo**: uma senha aleatória pode passar. Em `secrets/`, quem garante é o hook `sops-cifrado` (§6.7) |

## 3. Como o sops cifra um arquivo (e onde entra o age)

O age **não cifra os valores**. O processo, ao cifrar:

1. O sops sorteia uma **chave de dados** (data key) de 256 bits, nova para cada arquivo.
2. Cifra **cada valor** com essa chave, em AES-256-GCM. O nome do campo entra como dado autenticado: mover um valor cifrado para outro campo faz a decifragem falhar.
3. Calcula um **MAC** sobre todos os valores: se alguém editar, apagar ou trocar um valor cifrado à mão, o sops recusa o arquivo.
4. Cifra a **chave de dados** com a chave pública de cada destinatário do `.sops.yaml` (aqui, a chave age) e grava o resultado **no próprio arquivo**, no bloco `sops`.

Como fica `secrets/netbox.yaml` (valores cortados):

```yaml
netbox_url: ENC[AES256_GCM,data:...,iv:...,tag:...,type:str]
netbox_api_token: ENC[AES256_GCM,data:...,iv:...,tag:...,type:str]
sops:
    age:
        - recipient: age1j33555eq0uwvuz6uxf36v8e0ktptv3hnry062hpnvtu6sng46s9qnam3cp
          enc: |                       # a chave de dados, cifrada pelo age
            -----BEGIN AGE ENCRYPTED FILE-----
            ...
    lastmodified: "..."
    mac: ENC[AES256_GCM,...]          # integridade de todos os valores
    version: 3.13.3
```

Nos `.env` o bloco `sops` vira linhas planas no fim do arquivo: `sops_age__list_0__map_recipient=…`, `sops_age__list_0__map_enc=…`, `sops_mac=…`.

Ao decifrar, o caminho é o inverso: o sops usa a **chave privada** age para abrir a chave de dados, confere o MAC e decifra os valores.

Consequências práticas:
- **Trocar o "dono" da chave-mestra** (age → AWS KMS, por exemplo) é só cifrar de novo a chave de dados com o novo destinatário; os valores não mudam. É por isso que o sops funciona igual no lab e na empresa (§11).
- **Vários destinatários**: com duas chaves age (você e um colega, ou você e o CI), a chave de dados é cifrada duas vezes, uma para cada; qualquer um dos dois decifra.
- **`git diff` legível**: mudou uma senha, muda só aquela linha (e o `mac`/`lastmodified`).

## 4. Setup: o que cada ferramenta precisa

Visão em matriz (a do rascunho `../duvidas.drawio`, corrigida):

| | age | sops | ferramentas que consomem (§6) |
|---|---|---|---|
| **Setup (uma vez)** | Instalar; `age-keygen` gera o par em `keys.txt` | Instalar; `.sops.yaml` na raiz diz **quais arquivos** cifrar e **para qual chave pública** | Cada uma ganha um script que chama `sops exec-env` (`compose.sh`, `tofu.sh`, `run.sh`) |
| **Criação de segredos** | Nenhuma ação: o sops usa o age por dentro | `sops` cifra seguindo o `.sops.yaml` (§5) | Nenhuma ação |
| **Consumo** | Só a **chave privada** é lida (pelo sops). O comando `age` só é usado direto pelo backup | `sops exec-env` decifra em memória e entrega as variáveis ao comando | Leem **variáveis de ambiente**; nenhuma lê `secrets/` diretamente |

### Gerar a chave age (já feito no passo 0.6)

```bash
mkdir -p ~/.config/sops/age
age-keygen -o ~/.config/sops/age/keys.txt    # imprime a chave pública
chmod 600 ~/.config/sops/age/keys.txt
```

### Como o sops acha a chave privada

Ele junta as chaves privadas que encontrar na variável `SOPS_AGE_KEY` (a chave em si), no arquivo indicado por `SOPS_AGE_KEY_FILE` e no caminho padrão do Linux, `~/.config/sops/age/keys.txt`, e tenta cada uma contra os destinatários gravados no arquivo. No lab não há variável: vale o caminho padrão. Os scripts de backup seguem a mesma convenção (`${SOPS_AGE_KEY_FILE:-$HOME/.config/sops/age/keys.txt}`).

### O `.sops.yaml` (real, na raiz do repositório)

```yaml
creation_rules:
  - path_regex: secrets/.*\.(ya?ml|json|env)$
    age: age1j33555eq0uwvuz6uxf36v8e0ktptv3hnry062hpnvtu6sng46s9qnam3cp
```

- **Por que na raiz**: o sops procura o `.sops.yaml` a partir do **diretório atual**, subindo até encontrar. Na raiz, ele é achado de qualquer subpasta do repositório (`inventory/netbox/compose.sh` roda o sops de dentro de `inventory/netbox/` e funciona).
- **Só vale para cifrar**. Para decifrar, o sops usa o bloco `sops` do próprio arquivo (§3); o `.sops.yaml` nem é lido. Por isso, mudar o `.sops.yaml` **não altera arquivos que já existem**: depois de trocar ou acrescentar uma chave, é preciso rodar `sops updatekeys secrets/<arquivo>` em cada um.
- **Vale a primeira regra que casar** com o caminho do arquivo. Regras específicas vêm antes das genéricas (§9).

## 5. Criar e alterar segredos

Três jeitos de criar, do pior para o melhor:

| Jeito | Comando | Texto puro em disco? |
|---|---|---|
| Arquivo aberto, depois cifrar | escrever `secrets/x.env` e rodar `sops -e -i secrets/x.env` | **Sim**, até cifrar; se esquecer, o hook `sops-cifrado` recusa o commit, mas o arquivo continua no disco |
| Editor do sops | `sops secrets/x.env` | **Sim, temporariamente**: o sops decifra para um arquivo temporário em `/tmp` (aqui no disco, não em memória), abre o editor nele e apaga ao fechar. O editor pode deixar cópias (`.swp`, histórico de undo do vim) |
| Gerar e cifrar por pipe | abaixo | **Não**: o valor passa de um processo para o outro sem tocar o disco |

O lab usou o terceiro. Gerar uma senha nova e cifrar:

```bash
python3 -c 'import secrets; print("NOVA_SENHA=" + secrets.token_urlsafe(32))' \
  | sops -e --filename-override secrets/novo.env /dev/stdin > secrets/novo.env
```

`--filename-override` diz ao sops qual caminho usar para casar com o `.sops.yaml` e para escolher o formato (`.env`), já que a entrada é `/dev/stdin`.

Acrescentar ou trocar **um** valor num arquivo que já existe, sem a senha aparecer na linha de comando (`ps`, histórico do shell):

```bash
python3 -c 'import secrets, json; print(json.dumps(secrets.token_urlsafe(32)))' \
  | sops set --value-stdin secrets/mysql.env '["MYSQL_PASSWORD"]'
```

(O valor vai em JSON, por isso o `json.dumps`, que coloca as aspas.)

**Conferir antes do commit**: no `git diff`, os valores aparecem como `ENC[...]`. Trocar a senha no arquivo **não troca a senha no banco** que já existe (§6.1).

## 6. Os consumidores: como cada um recebe os segredos

### O mecanismo comum: `sops exec-env`

```bash
sops exec-env <arquivo cifrado> '<comando>'
```

1. Decifra o arquivo **em memória** (§3).
2. Inicia um processo filho `sh -c '<comando>'` (conferido: o pai é `sops`, o filho é `sh`). O ambiente do filho é o ambiente atual **mais uma variável por chave do arquivo**, com o mesmo nome da chave.
3. Espera o comando terminar e sai com o mesmo código de saída. As variáveis existiam só no ambiente do filho e dos processos que ele iniciou.

Detalhes que explicam os scripts do lab:
- Nos `.env`, as variáveis já saem com o nome certo (`DB_PASSWORD`). No `netbox.yaml` saem com o nome da chave do YAML (`netbox_url`, `netbox_api_token`), que **não** é o nome que as ferramentas esperam. Por isso o `tofu.sh` e o `run.sh` renomeiam dentro do comando: `NETBOX_API_TOKEN="$netbox_api_token" …`.
- Como o comando passa por `sh -c`, os argumentos precisam ser escapados: os scripts montam o comando com `printf '%q '`.

| Consumidor | Arquivo | Entrada | Variáveis que recebe | Onde o segredo vai parar |
|---|---|---|---|---|
| NetBox (compose) | `netbox.env` | `mise run netbox …` → `inventory/netbox/compose.sh` | `DB_PASSWORD`, `REDIS_PASSWORD`, `REDIS_CACHE_PASSWORD`, `SECRET_KEY`, `API_TOKEN_PEPPER_1` | Ambiente dos 5 containers (gravado na configuração deles pelo Docker) |
| MySQL (compose) | `mysql.env` | `mise run mysql …` → `inventory/custom-db/compose.sh` | `MYSQL_ROOT_PASSWORD`, `MYSQL_PASSWORD` | Ambiente do container |
| OpenTofu | `netbox.yaml` + `tofu.env` | `mise run tofu dev …` → `iac/tofu/tofu.sh` | `NETBOX_SERVER_URL`, `NETBOX_API_TOKEN`, `TF_VAR_state_passphrase` | Só no processo do `tofu` |
| Ansible | `netbox.yaml` | `mise run ansible …` → `iac/ansible/run.sh` | `NETBOX_API`, `NETBOX_TOKEN` | Só no processo do Ansible |
| Ansible (deploy MCP) | `mcp.env` + `netbox-mcp.env` + `netbox.yaml` | `mise run mcp:deploy` → `iac/ansible/run-mcp.sh` → `run.sh` | `MCP_LAB_TOKEN`, `GHCR_PULL_USER`, `GHCR_PULL_TOKEN`, `NETBOX_MCP_API_TOKEN`, `NETBOX_MCP_AUTH_TOKEN` (+ os do NetBox) | Na `mcp01`: os tokens em `/opt/mcp/<servidor>/.env` (0600, root) e no ambiente dos containers (o do NetBox entra no `netbox-mcp` como `NETBOX_TOKEN`); a credencial do GHCR em `/root/.docker/config.json` (base64) |
| Smoke e Claude Code (MCP) | `mcp.env` + `netbox-mcp.env` | `mise run mcp:mcp01:smoke`, `mcp:netbox:smoke`, `mcp:netbox:contrato`, `mise run mcp:claude` | `MCP_LAB_TOKEN`, `NETBOX_MCP_AUTH_TOKEN` (o `mcp:claude` remove as do GHCR e o `NETBOX_MCP_API_TOKEN`) | Processo do Inspector (no argumento `--header`) / do Claude Code |
| Varredura das imagens MCP | `mcp.env` | `mise run mcp:varredura` → `scripts/varrer-imagens-mcp.sh` | `GHCR_PULL_USER`, `GHCR_PULL_TOKEN` (como `TRIVY_USERNAME`/`TRIVY_PASSWORD`) | Só no processo do Trivy |
| Backup | nenhum (usa o age direto) | `mise run backup` → `scripts/backup.sh` | — | — |
| pre-commit e CI | nenhum | `git commit`, GitHub Actions | — | Não decifram nada |

### 6.1 NetBox: `compose.sh` → `docker compose` → containers

```
mise run netbox:up
  └─ inventory/netbox/compose.sh up -d
       └─ sops exec-env ../../secrets/netbox.env 'docker compose up -d'
            └─ docker compose lê docker-compose.yml + docker-compose.override.yml
                 └─ substitui ${DB_PASSWORD} etc. e cria os containers com esses valores no ambiente
```

- O `docker-compose.override.yml` só **referencia** as variáveis: `DB_PASSWORD: ${DB_PASSWORD:?use ./compose.sh ou mise run netbox}`. Sem o wrapper, o `:?` faz o compose parar com erro em vez de subir com senha vazia.
- `env_file: !reset []` desliga os `env/*.env` do upstream: a única fonte é o ambiente.
- A mesma variável alimenta os dois lados: `DB_PASSWORD` vira `POSTGRES_PASSWORD` no Postgres e `DB_PASSWORD` no NetBox, que assim conseguem conversar.
- **O Postgres só usa `POSTGRES_PASSWORD` na primeira subida**, quando o volume está vazio e ele cria o banco. Trocar a senha no `netbox.env` depois disso faz o NetBox usar a senha nova e o Postgres continuar com a antiga: é preciso também rodar `ALTER USER netbox PASSWORD '…'` no banco. O mesmo vale para o MySQL.
- **Ressalva**: o sops não grava nada em disco, mas o **Docker grava**. As variáveis de um container fazem parte da configuração dele, em `/var/lib/docker/containers/<id>/config.v2.json` (só root lê), e aparecem em `docker inspect` para qualquer usuário do grupo `docker`. Isso é inerente a passar segredo por variável de ambiente para container; a alternativa é `secrets:` do compose (arquivo montado em `/run/secrets/`), que nem todas as imagens aceitam.

### 6.2 MySQL: mesmo caminho, mais o healthcheck

Igual ao NetBox, com `secrets/mysql.env` e `inventory/custom-db/compose.sh`. A imagem cria o root com `MYSQL_ROOT_PASSWORD` e o usuário `inventario` com `MYSQL_PASSWORD`, também só na primeira subida.

O healthcheck usa a senha que **já está dentro do container**:

```yaml
test: ["CMD-SHELL", "MYSQL_PWD=$$MYSQL_ROOT_PASSWORD mysqladmin ping -h 127.0.0.1 -u root --silent"]
```

`$$` impede o compose de substituir a variável no host: o `$MYSQL_ROOT_PASSWORD` chega intacto e é expandido pelo shell do container. `MYSQL_PWD` em vez de `-p<senha>` evita a senha na lista de processos.

### 6.3 OpenTofu: dois arquivos, dois `exec-env` aninhados

```
mise run tofu dev plan
  └─ iac/tofu/tofu.sh dev plan             (entra em iac/tofu/envs/dev)
       └─ sops exec-env secrets/netbox.yaml 'NETBOX_SERVER_URL="$netbox_url" NETBOX_API_TOKEN="$netbox_api_token" sops exec-env secrets/tofu.env "tofu plan"'
            └─ sops exec-env secrets/tofu.env 'tofu plan'
                 └─ tofu plan               (com as 3 variáveis no ambiente)
```

O `sops exec-env` aceita um arquivo por vez, por isso há dois. O de fora decifra o `netbox.yaml` e renomeia as chaves; o de dentro decifra o `tofu.env`.

Para que cada variável serve:
- **`NETBOX_SERVER_URL` e `NETBOX_API_TOKEN`**: nomes que o provider `e-breuninger/netbox` lê sozinho quando o bloco `provider "netbox" {}` está vazio. Por isso não há token em nenhum `.tf`.
- **`TF_VAR_state_passphrase`**: o OpenTofu transforma toda variável `TF_VAR_<nome>` no valor de `var.<nome>`. A `var.state_passphrase` vai para o bloco `encryption` (`envs/dev/versions.tf`): o `pbkdf2` deriva dela a chave do `aes_gcm`, que cifra o `terraform.tfstate` e os arquivos de plano. Com `enforced = true`, sem a senha certa o tofu se recusa a ler ou gravar o state. O state fica em disco **cifrado**; a senha, nunca.
- A chave **pública** SSH entra por `file("…/chaves/lab_ed25519.pub")` e vai para o `user-data` do cloud-init. Não é segredo, por isso não passa pelo sops.
- No **CI**, `TF_VAR_state_passphrase` recebe um valor fixo qualquer: lá só roda `tofu validate`, sem state, e o bloco `encryption` exige que a variável exista.

### 6.4 Ansible: token do NetBox pelo sops, chave SSH por arquivo

```
mise run ansible:site
  └─ iac/ansible/run.sh ansible-playbook playbooks/site.yml
       └─ sops exec-env secrets/netbox.yaml 'NETBOX_API="$netbox_url" NETBOX_TOKEN="$netbox_api_token" uv run --frozen ansible-playbook playbooks/site.yml'
```

- **Token do NetBox**: o plugin de inventário `netbox.netbox.nb_inventory` lê a URL de `NETBOX_API` (nome padrão do plugin). O token é lido explicitamente em `inventories/netbox.yml` com `lookup('ansible.builtin.env', 'NETBOX_TOKEN')`, porque os tokens v2 do NetBox 4.6 (`nbt_…`) exigem o tipo `Bearer`, configurado ali ao lado.
- **Chave SSH**: não passa pelo sops. O `ansible.cfg` aponta `private_key_file = ~/.ssh/lab_ed25519`, e o próprio `ssh` lê o arquivo. A chave não tem passphrase (para a automação não pedir senha), então a proteção dela é a permissão do arquivo e o disco do notebook.
- **Nenhum playbook usa senha hoje.** Quando um precisar (por exemplo, configurar um MySQL na `db01`), o caminho coerente com o lab é o mesmo: o `run.sh` passa a decifrar também o arquivo com a senha, e a tarefa lê a variável de ambiente, com `no_log: true` para a senha não sair no log:
  ```yaml
  - name: Cria o usuário da aplicação
    community.mysql.mysql_user:          # coleção ainda não instalada (iac/ansible/requirements.yml)
      name: app
      password: "{{ lookup('ansible.builtin.env', 'MYSQL_APP_PASSWORD') }}"
    no_log: true
  ```
  A alternativa é a coleção `community.sops` (tarefa `community.sops.load_vars`, lookup `community.sops.sops` ou plugin de vars para `group_vars/`), que chama o sops de dentro do Ansible. Atenção: um `vars_files:` comum apontando para um arquivo do sops **não decifra**; carrega as strings `ENC[...]` como valores.

### 6.5 Backup: o age sem o sops

O `scripts/backup.sh` cifra dumps inteiros (fluxos de bytes, não arquivos estruturados), então usa o comando `age` direto:

- **Para cifrar, só a chave pública**: o script lê o destinatário do próprio `.sops.yaml` (`yq '.creation_rules[0].age' .sops.yaml`) e roda `pg_dump … | gzip | age -r <pública> -o arquivo.sql.gz.age`. O dump nunca é gravado aberto.
- **Para conferir, a privada**: logo depois, `age -d -i ~/.config/sops/age/keys.txt` decifra o arquivo em memória e procura a marca de fim do dump.
- **As senhas dos bancos não passam pelo host.** O `pg_dump` roda **dentro** do container do Postgres, onde as conexões locais são aceitas sem senha (`trust` no `pg_hba.conf` da imagem oficial). O `mysqldump` roda dentro do container do MySQL, com `MYSQL_PWD="$MYSQL_ROOT_PASSWORD"` expandido **pelo shell do container** (aspas simples no host). Por isso o backup usa `docker exec`, que não lê o arquivo do compose e não precisa do wrapper.
- O `scripts/backup-testar.sh` segue o mesmo modelo para restaurar em bancos de teste.
- O **state do OpenTofu** é só copiado: já está cifrado pelo próprio tofu (§6.3).

### 6.6 Um script Python (futuro: inventário próprio, passo 3.4)

O script não lê `secrets/`; lê variáveis de ambiente:

```python
import os
import requests

url = os.environ["NETBOX_API"]
token = os.environ["NETBOX_TOKEN"]
r = requests.get(f"{url}/api/virtualization/virtual-machines/",
                 headers={"Authorization": f"Bearer {token}"}, timeout=10)
```

E roda pelo mesmo tipo de wrapper, renomeando as chaves do YAML:

```bash
sops exec-env secrets/netbox.yaml \
  'NETBOX_API="$netbox_url" NETBOX_TOKEN="$netbox_api_token" uv run python sincroniza.py'
```

O token do NetBox está em `secrets/netbox.yaml`, não no `netbox.env`, que guarda as senhas internas do NetBox.

### 6.7 pre-commit e CI: verificam, não decifram

- O hook **`sops-cifrado`** (`.pre-commit-config.yaml`) recusa o commit de qualquer arquivo em `secrets/` que não tenha o `mac` cifrado do sops (§3). É a garantia de que nada entra aberto ali.
- O **gitleaks** roda no commit (sobre o que está sendo commitado) e no CI (sobre o histórico inteiro).
- O **CI não tem a chave age** e não precisa: valida sintaxe, formato e más configurações, sem decifrar nada. `plan` e `apply` rodam só no notebook.

## 7. Acesso humano: o banco pelo console

**MySQL, sem a senha passar pela tela nem pelo histórico:**

```bash
mise run mysql exec mysql sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot inventario'
```

O wrapper é necessário porque `docker compose exec` lê o arquivo do compose (§6.1). Por que o `sops exec-env` sozinho não basta: as variáveis que ele cria ficam no **host**, e o `docker compose exec` não as repassa ao container. Aqui a senha já está **dentro** do container, e as aspas simples fazem o `$MYSQL_ROOT_PASSWORD` ser expandido lá. (O `MYSQL_PWD` está marcado como obsoleto no MySQL 8.4, mas funciona; é o mesmo usado no healthcheck e no backup.)

**Postgres do NetBox**, sem senha nenhuma (conexão local dentro do container):

```bash
docker exec -it netbox-postgres-1 psql -U netbox netbox
```

**Cliente no host** (DBeaver, SQLTools, pgcli), em `127.0.0.1:3306` (MySQL) ou `127.0.0.1:5432` (Postgres, publicado em 26/10/2026), que precisa da senha digitada: extraia só o valor necessário. Pela porta, o Postgres exige senha (`scram-sha-256`): a conexão chega pela rede do Docker, não como conexão local.

```bash
sops -d --extract '["MYSQL_PASSWORD"]' secrets/mysql.env              # imprime na tela
sops -d --extract '["DB_PASSWORD"]' secrets/netbox.env                # usuário netbox do Postgres
sops -d --extract '["MYSQL_PASSWORD"]' secrets/mysql.env | xclip -selection clipboard
```

O `xclip` não está instalado (`sudo apt install xclip`). Gerenciadores de área de transferência guardam histórico: a senha pode ficar lá. Prefira o usuário `inventario` ao root para o uso do dia a dia.

## 8. Onde os segredos ficam em texto puro, mesmo assim

| Onde | O quê | Proteção |
|---|---|---|
| `~/.config/sops/age/keys.txt` | Chave privada age | Permissão 600; a pasta, 700 |
| `~/workspace/senhas-lab/` | Cópias das duas chaves privadas | Decisão do lab; fora do repositório |
| `~/.ssh/lab_ed25519` | Chave privada SSH, sem passphrase | Permissão 600 |
| Configuração dos containers (`docker inspect`) | Senhas do NetBox e do MySQL | Root ou grupo `docker` (§6.1) |
| `/proc/<pid>/environ` dos processos | Variáveis do `exec-env` enquanto o comando roda | Só o mesmo usuário (ou root) lê |
| `/tmp`, durante `sops <arquivo>` | O arquivo decifrado inteiro | Apagado ao fechar o editor (§5) |
| `/opt/mcp/<servidor>/.env` na `mcp01` | Tokens dos servidores MCP (gravados pelo Ansible) | Permissão 0600, root (§12) |
| Configuração dos containers da `mcp01` (`docker inspect`) | Os mesmos tokens | Root ou grupo `docker` |
| Rede do lab (`http://10.10.10.1:8000`) | Token de API do NetBox, no cabeçalho `Authorization` | Nenhuma: HTTP sem TLS (§12) |

O que **não** está em texto puro: `secrets/` (sops), os backups (age), o state e os planos do OpenTofu (bloco `encryption`), o histórico do git.

## 9. Dev e prod no mesmo repositório

Chaves diferentes por pasta: quem tem só a chave de dev clona o repositório inteiro, mas não decifra nada de prod.

```yaml
creation_rules:
  - path_regex: secrets/prod/.*\.(ya?ml|json|env)$
    age: age1...PROD             # ou uma chave KMS acessível só ao pipeline de deploy e aos SREs
  - path_regex: secrets/dev/.*\.(ya?ml|json|env)$
    age: age1...DEV,age1...CI    # vários destinatários, separados por vírgula
  - path_regex: secrets/.*\.(ya?ml|json|env)$
    age: age1j335...             # regra genérica sempre por último
```

- **Ordem**: vale a primeira regra que casar. A regra atual do lab (`secrets/.*`) casa também com `secrets/prod/…`; se ficasse em primeiro, prod seria cifrado com a chave de dev.
- **Arquivos existentes** não mudam ao editar o `.sops.yaml`: `sops updatekeys` em cada um (§4).
- **Remover alguém** (um colega saiu) exige `sops updatekeys` **e trocar os segredos**: a pessoa pode ter guardado uma cópia decifrada ou a chave de dados antiga, e o histórico do git continua decifrável com a chave dela.

## 10. De onde vieram o sops e o age

1. **Até ~2012**: senhas em texto puro em scripts, ou fora do git (sem histórico nem backup).
2. **2012–2014: `git-crypt`, `ansible-vault`, GPG**: cifram o **arquivo inteiro**. Qualquer mudança altera todo o conteúdo cifrado, e o `git diff` não mostra o que mudou. Operar chaves GPG é trabalhoso.
3. **2015: sops**, criado na Mozilla: cifra só os valores, mantendo a estrutura legível; suporta vários destinatários e KMS de nuvem. Hoje é mantido na organização `getsops` da CNCF.
4. **2019: age**, de Filippo Valsorda (à época no time de segurança do Go, no Google) e Ben Cartwright-Cox: substituir o GPG para cifrar arquivos, com chaves curtas, sem configuração e com criptografia moderna (X25519, ChaCha20-Poly1305, HKDF-SHA256). Versão 1.0 em 2021. O sops ganhou suporte ao age em 2021 (versão 3.7); a combinação virou o padrão em GitOps (é a recomendada na documentação do Flux, por exemplo).

## 11. Lab, nuvem e on-premises

Muda **quem guarda a chave-mestra** que cifra a chave de dados (§3). O resto do fluxo (arquivo no git, `sops exec-env`, consumidores lendo variáveis) é igual.

| Função | No lab | AWS | Azure | On-premises |
|---|---|---|---|---|
| **Chave-mestra** | age: arquivo local `keys.txt` | AWS KMS; acesso por IAM | Azure Key Vault (Keys); acesso por RBAC / Entra ID | HashiCorp Vault ou OpenBao (motor Transit). HSM só por meio deles |
| **Segredo cifrado no git** | sops + age | sops + ARN da chave KMS | sops + URL da chave do Key Vault | sops + Vault Transit (ou age); Ansible Vault |
| **Servidor de segredos** (API, rotação, auditoria) | não há; OpenBao numa fase futura (`../01-fundamentos.md` §9) | AWS Secrets Manager, Parameter Store | Azure Key Vault (Secrets) | HashiCorp Vault, OpenBao, CyberArk, Infisical |

O `.sops.yaml` na empresa, com Azure (o sops autentica com o login do `az`):

```yaml
creation_rules:
  - path_regex: secrets/.*\.(ya?ml|json|env)$
    azure_keyvault: https://kv-empresa-prod.vault.azure.net/keys/chave-sops/<versão>
```

### Credenciais temporárias em produção

Em produção, pessoas normalmente não usam senhas fixas de banco. Usam credenciais que expiram:

- **AWS RDS com autenticação IAM**: `aws rds generate-db-auth-token` gera um token que vale como senha por **15 minutos**, ligado ao usuário IAM de quem pediu.
- **Azure Database (MySQL/PostgreSQL) com Entra ID**: um token de acesso do Entra ID vale como senha, com validade típica em torno de **1 hora**.
- **Vault / OpenBao, motor de banco de dados**: o servidor cria um usuário no banco na hora do pedido, com prazo (por exemplo, 1 hora), e o remove ao vencer, executando as instruções configuradas (`DROP USER …`).

No lab, o equivalente seria o OpenBao, numa fase futura.

## 12. Do arquivo cifrado ao consumidor: onde o segredo está a cada passo

> Escrito em 05/12/2026. Exemplo: o token de API que o `netbox-mcp` usa para acessar o NetBox (`NETBOX_MCP_API_TOKEN` em `secrets/netbox-mcp.env`, `NETBOX_TOKEN` dentro do container). Os passos com OpenBao (§12.5 e §12.6) descrevem a etapa futura (`../08-plano-implementacao-openbao.md`, fases 3 e 4) e ainda não existem no lab.

### 12.1 Vocabulário

| Termo | Significado |
|---|---|
| **Aberto** (texto puro) | Legível como está: `nbt_abc123…` |
| **Cifrado** | Ilegível sem a chave certa: `ENC[AES256_GCM,data:…]` |
| **Disco** | Arquivo; sobrevive ao reboot |
| **Memória** | RAM de um processo; some quando o processo termina |
| **Ambiente** (environ) | Lista de variáveis `NOME=valor` que cada processo recebe ao nascer, na memória dele, e que os processos filhos herdam |

### 12.2 As peças de hoje

| Peça | O que é | Forma | Onde fica |
|---|---|---|---|
| **Chave pública age** `age1j335…` | Metade do par que só **cifra** | Aberta (não é segredo) | `.sops.yaml`, disco, no git |
| **Chave privada age** `AGE-SECRET-KEY-1…` | Metade do par que **decifra** o que a pública cifrou | **Aberta** | `~/.config/sops/age/keys.txt`, disco, permissão 600, fora do git |
| **Chave de dados** | 256 bits aleatórios, uma por arquivo do sops. É ela que cifra os valores (§3) | Cifrada com a chave pública age | No rodapé do próprio arquivo (`sops_age__list_0__map_enc=`) |
| **O token** | `nbt_…` | Cifrado com a chave de dados | `secrets/netbox-mcp.env`, disco, no git: `NETBOX_MCP_API_TOKEN=ENC[…]` |

O nome da variável fica aberto no arquivo; só o valor é cifrado.

### 12.3 Fluxo de hoje, passo a passo

**Criação (uma vez)**

| Passo | O que acontece | O token está… |
|---|---|---|
| 1 | O NetBox gera o token e mostra uma vez na tela | Aberto, na tela. O NetBox guarda no Postgres dele **só um hash** (tokens v2, calculado com o `API_TOKEN_PEPPER_1` do `netbox.env`) |
| 2 | Você passa o token por pipe ao `sops` (§5) | Aberto, **na memória** do sops |
| 3 | O sops sorteia uma chave de dados, cifra o token com ela e cifra a chave de dados com a **chave pública** | A chave de dados aberta existe só na memória do sops |
| 4 | O sops grava `secrets/netbox-mcp.env` | **Cifrado, em disco.** O aberto nunca tocou o disco |
| 5 | `git commit` | Cifrado no git e no GitHub |

**Uso: `mise run mcp:deploy`**

| Passo | Processo | O token está… |
|---|---|---|
| 6 | `mise` → `iac/ansible/run-mcp.sh` → `sops exec-env secrets/netbox-mcp.env …` | Cifrado em disco |
| 7 | O sops lê o arquivo (cifrado) e o `keys.txt` (**chave privada**, aberta). Na memória: abre a chave de dados, confere o MAC e decifra o token | **Aberto na memória do sops** |
| 8 | O sops cria um processo filho com `NETBOX_MCP_API_TOKEN=nbt_…` no ambiente. O filho cria outros (`run.sh`, outro `sops exec-env`, `uv`), até o `ansible-playbook` | **Aberto no ambiente** do Ansible (memória). Outro processo do mesmo usuário consegue ler em `/proc/<pid>/environ` |
| 9 | O Ansible segue o `group_vars/role_mcp.yml` (`segredos: {NETBOX_TOKEN: NETBOX_MCP_API_TOKEN}`): o `env.j2` lê `lookup('ansible.builtin.env', 'NETBOX_MCP_API_TOKEN')`, que é o ambiente **do notebook**, e monta a linha `NETBOX_TOKEN=…` | Aberto, na memória do Ansible |
| 10 | O Ansible envia o arquivo por SSH para a `mcp01` | **Cifrado em trânsito** pelo SSH |
| 11 | Na `mcp01` é gravado `/opt/mcp/netbox-mcp/.env` com `NETBOX_TOKEN=nbt_…` | **Aberto em disco na `mcp01`.** Protegido só pela permissão 0600 do root, não por criptografia |
| 12 | Os processos do notebook terminam | O token some da memória do notebook. Lá ele fica só cifrado, em `secrets/` |

**No consumidor (`mcp01`)**

| Passo | O que acontece | O token está… |
|---|---|---|
| 13 | `docker compose` lê o `.env` (`env_file: .env` no `compose.yaml`) e cria o container | O Docker grava o ambiente do container em `/var/lib/docker/containers/<id>/config.v2.json`: **aberto em disco**, visível no `docker inspect` |
| 14 | O processo do `netbox-mcp` nasce com `NETBOX_TOKEN` no ambiente | **Aberto na memória** do container |
| 15 | O `netbox-mcp` chama `http://10.10.10.1:8000` com `Authorization: Bearer nbt_…` | **Aberto na rede**, porque a URL é HTTP, sem TLS |
| 16 | O NetBox calcula o hash do token recebido e compara com o hash guardado | O NetBox não guarda o token aberto |

Duas consequências:
- **O nome muda no caminho** (`NETBOX_MCP_API_TOKEN` → `NETBOX_TOKEN`): o nome no `secrets/` é organização do lab; o nome no container é o que o software espera ler. Quem traduz é o `group_vars`.
- **Trocar o valor no `secrets/` não muda nada na `mcp01`** até o próximo `mise run mcp:deploy`: o `.env` de lá é uma cópia feita no deploy. Já um consumidor que roda no notebook (`mise run mcp:claude`, os smokes) decifra o arquivo a cada execução e pega o valor novo sozinho.

### 12.4 Onde o token existe, em regime

| Lugar | Forma | Duração |
|---|---|---|
| `secrets/netbox-mcp.env` (notebook, git) | Cifrado | Permanente |
| `/opt/mcp/netbox-mcp/.env` (`mcp01`) | **Aberto**, 0600 | Até o próximo deploy |
| `config.v2.json` do Docker (`mcp01`) | **Aberto**, root | Enquanto o container existir |
| Memória do container | **Aberto** | Enquanto o container rodar |
| Postgres do NetBox | Hash | Até revogar |

### 12.5 Com cofre remoto (OpenBao), modo push

O notebook busca o valor no cofre e o Ansible entrega à `mcp01`, como hoje. As peças que mudam:

| Peça | Forma | Onde |
|---|---|---|
| Chave privada age | Não é usada para esse segredo | — |
| **O token** | Cifrado pelo próprio cofre, com uma chave interna que nenhum cliente vê. O cofre só consegue usá-la depois do *unseal* | Disco do **servidor** do cofre |
| **Seu token de sessão do cofre** (depois do `bao login`) | Aberto, com validade | Arquivo no seu home, gravado pelo CLI |
| Transporte cliente ↔ cofre | Cifrado com TLS | Rede |

O fluxo troca só os passos 1 a 7:

| Passo | O que acontece | O token está… |
|---|---|---|
| 1 | O NetBox gera o token | Aberto, na tela |
| 2 | `bao kv put -mount=lab mcp/netbox-mcp netbox_api_token=-` (o `-` lê o valor da entrada padrão) envia ao cofre por TLS | Aberto na memória do `bao`, cifrado na rede |
| 3 | O cofre grava no disco dele, como versão 1 | **Cifrado, no servidor do cofre.** Nada em `secrets/` nem no git |
| 6–7 | O wrapper roda `bao kv get` com o seu token de sessão; o cofre confere a policy e responde por TLS | **Aberto na memória** do wrapper |
| 8–16 | **Iguais a hoje** | Aberto no ambiente do Ansible, no `.env` da `mcp01`, no Docker e no container |

No Ansible, outra opção é o lookup `community.hashi_vault.vault_kv2_get` no lugar do `lookup('ansible.builtin.env')`, sem passar pelo wrapper.

### 12.6 Com cofre remoto, modo pull

A `mcp01` busca o valor sozinha, com um agente (`bao agent`). O Ansible instala o agente e entrega à VM uma identidade (AppRole), não o token. Peças novas na `mcp01`:

| Peça | Forma | Onde |
|---|---|---|
| `role_id` | Identificador, quase público | Arquivo na `mcp01` |
| `secret_id` | **Segredo**, aberto | Arquivo na `mcp01`, 0600, entregue uma vez pelo Ansible. É o "segredo zero": a credencial que dá acesso às outras, e que alguém precisa entregar (no lab, guardada no sops) |
| Token de sessão do agente | Aberto, com validade curta | Memória do `bao agent` |

| Passo | O que acontece | O token está… |
|---|---|---|
| 1–3 | Iguais ao push | Cifrado no cofre |
| 6' | O `bao agent` na `mcp01` troca `role_id` + `secret_id` por um token de sessão | — |
| 7' | O agente lê o segredo por TLS | Aberto na memória do agente |
| 11' | O agente grava `/opt/mcp/netbox-mcp/.env` a partir de um template e roda `docker compose up -d` | **Aberto em disco**, 0600 |
| 13–16 | Iguais a hoje | Aberto no Docker e no container |

O notebook não toca mais no token. O agente relê o cofre de tempos em tempos: um valor trocado no cofre chega à `mcp01` sem `mcp:deploy`.

No **Azure Key Vault** o desenho é o mesmo, com duas diferenças: o `secret_id` não existe, porque a `mcp01` se autentica com a identidade do Azure Arc, cuja chave o agente do Arc gera e guarda; e não há agente pronto para VM, então quem busca o segredo e grava o `.env` é um script com `az` (timer do systemd). Comparação geral em §11.

### 12.7 Conclusões

1. **A criptografia protege o armazenamento e o transporte, não o uso.** Em todos os modos, o consumidor termina com o token **aberto**: no `.env`, no Docker e na memória. O software precisa do valor aberto para enviá-lo ao NetBox.
2. **O que muda entre sops e cofre** é onde fica a versão cifrada (git × servidor) e o que libera a leitura (chave privada em disco × login ou identidade com permissão).
3. **O consumidor não muda.** Nos três modos, o contrato é o mesmo: a variável `NETBOX_TOKEN` existe no ambiente do container.
4. **Pontos de texto puro do lab hoje** (§8): a chave privada age, o `.env` da `mcp01`, o `config.v2.json` do Docker e o tráfego HTTP para o NetBox. O cofre elimina só o primeiro, e mesmo assim o troca por outra credencial: o seu login ou o `secret_id`.

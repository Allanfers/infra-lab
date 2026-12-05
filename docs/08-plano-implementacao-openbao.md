# Plano de implementação: OpenBao (cofre de segredos)

> Fase futura prevista em `01-fundamentos.md` (seção de segredos: "sops + age agora; OpenBao numa fase futura").
> Conceitos: `fundamentos_para_estudo/01-chaves-e-segredos.md`, sobretudo §11 (lab × nuvem × on-premises) e §12 (onde o segredo está a cada passo, hoje e com cofre). Wrappers: `fundamentos_para_estudo/mise-e-wrappers.md`.
> Plano escrito em 05/12/2026. Versões e sintaxe conferidas na documentação do OpenBao nessa data; o passo 0.2 confere de novo antes de executar.

## Objetivo

Subir um servidor de segredos (OpenBao) no lab e levar a ele, por etapas, os segredos que hoje ficam em `secrets/` com sops + age. Ao fim:

- O OpenBao roda numa VM própria (`bao01`), criada pelo ciclo do lab (OpenTofu → NetBox → Ansible), com TLS, storage Raft, auditoria e backup.
- Os tokens dos servidores MCP saem do `secrets/` e passam a viver no cofre.
- Primeiro no modo **push**: o notebook lê o cofre e o Ansible entrega à `mcp01`, como hoje.
- Depois no modo **pull**: um agente na `mcp01` busca os tokens sozinho e recria os containers quando um valor muda.
- (Opcional) Uma credencial **dinâmica** de banco, criada pelo cofre com validade.

O sops + age **não sai do lab**. Ele passa a guardar só a base: as chaves de unseal, o token root inicial, a chave da CA do lab e as credenciais que dão acesso ao cofre (o "segredo zero", §12.6 do documento de segredos).

```
 notebook 10.10.10.1                                  bao01 10.10.10.14                 mcp01 10.10.10.13
┌───────────────────────────────┐   HTTPS :8200    ┌──────────────────────────┐       ┌──────────────────────────┐
│ secrets/ (sops): unseal, CA,  │─────────────────▶│ OpenBao (systemd)        │◀──────│ bao agent (fase 4)       │
│   secret_id da mcp01          │  bao login       │  KV v2 "lab"             │ AppRole│  renderiza .env, recria  │
│ bao CLI · mise · Ansible ─────┼─push (fase 3)───────────────────────────────────────▶│  os containers MCP       │
└───────────────────────────────┘                  │  Raft em /var/lib/openbao│       └──────────────────────────┘
                                                   └──────────────────────────┘
```

## Como este plano funciona

- **Ritmo**: um passo por vez, com pausa, como no `04-plano-implantacao.md`.
- **Quem executa**:
  - 👤 **Você**: decide, roda os comandos que mexem em segredo de verdade (init, unseal, migração) e responde às perguntas de estudo.
  - 🤖 **Claude**: escreve roles, wrappers e tasks, revisa e valida.
- **Registro**: cada passo concluído recebe `[x]` e a data. Problemas e desvios vão no [Registro de execução](#registro-de-execução).
- **Fluxo de git**: uma branch e um PR por fase (ou por passo grande), com o CI verde.
- **Regra de segredo**: nenhum valor aberto em arquivo de disco. Os comandos usam pipe (`|`) ou `/dev/shm`, que é memória (tmpfs), e apagam o que criaram. Valor de segredo nunca vai como argumento de comando, porque aparece no `ps` e no histórico do shell.

## Estado de partida (05/12/2026)

| Item | Situação |
|---|---|
| Segredos | sops 3.13.3 + age 1.3.2; sete arquivos em `secrets/`, consumidos por `sops exec-env` nos wrappers |
| VMs | `app01` (.11), `db01` (.12), `mcp01` (.13), 1 vCPU e 1 GiB cada, em `iac/tofu/envs/dev/main.tf` (`local.vms`) |
| Inventário do Ansible | Dinâmico, do NetBox; grupos pelas tags `role-*` (`role_mcp`…) |
| Segredos da `mcp01` | `run-mcp.sh` → `lookup('env')` → `/opt/mcp/<servidor>/.env` (0600) |
| TLS no lab | Nenhum. NetBox e MCP em HTTP; TLS com Caddy está na fase 5 do MCP |
| RAM do notebook | 15 GiB, ~3,1 GiB disponíveis com o lab no ar: cabe mais uma VM de 1 GiB |
| OpenBao | 2.6.6 (19/11/2026) é o patch mais recente da linha 2.6; 2.7.2 (26/10/2026) na linha 2.7 |

## Decisões a tomar

Cada decisão é fechada no passo indicado e registrada aqui. A recomendação vem primeiro.

| # | Decisão | Opções | Passo |
|---|---|---|---|
| D1 | Onde o OpenBao roda | **VM `bao01`** (ciclo do lab; cofre separado do notebook e da `mcp01`) · container no notebook, como o NetBox | 0.3 |
| D2 | Como instalar | **Pacote `.deb` + systemd** (sem Docker na VM; mais perto de um servidor real) · container | 0.3 |
| D3 | TLS | **CA própria do lab** (openssl; chave da CA no sops; reaproveitável na fase 5 do MCP) · certificado autoassinado só do `bao01` · sem TLS (não recomendado: tokens em texto puro na rede) | 1.2 |
| D4 | Unseal | **Shamir manual**, 3 partes com mínimo de 2, guardadas no sops; task `bao:unseal` · *static seal* (auto-unseal com uma chave em arquivo na própria VM) | 1.5 |
| D5 | Configuração do cofre (mounts, policies, auth) | **CLI à mão para aprender (fase 2), depois OpenTofu** com o provider `hashicorp/vault` · só um script com a CLI | 2.6 |
| D6 | Login humano | **userpass** · OIDC (exige um provedor de identidade acessível ao `bao01`) | 2.3 |
| D7 | Linha de versão | **2.6.x** (patch mais recente, respeitando a espera de 7 dias do ADR 0001, item 8) · 2.7.x | 0.2 |
| D8 | Entrega do `secret_id` à `mcp01` | **Arquivo 0600 entregue pelo Ansible** · *response-wrapping* (token de uso único, expira em minutos) | 4.2 |

## Fase 0: preparação

### [ ] 0.1 Estudo 👤
- Ler §11 e §12 de `fundamentos_para_estudo/01-chaves-e-segredos.md`.
- Na documentação do OpenBao (`openbao.org/docs`), ler os conceitos:
  - **seal/unseal**: por que o servidor volta trancado depois de reiniciar;
  - **tokens e policies**: tudo no cofre é feito com um token, e o token só pode o que a policy dele permite;
  - **auth methods**: como se troca uma identidade por um token;
  - **KV v2**: segredos estáticos com versão.
- **Resultado**: responder, com suas palavras:
  - Por que o cofre precisa de unseal e o sops não precisa?
  - Qual a diferença entre o token root, o seu token de login e o token da `mcp01`?

### [ ] 0.2 Versão (D7) 🤖
- Conferir em `github.com/openbao/openbao/releases` a versão mais recente da linha escolhida, a data dela e o changelog.
- Anotar a versão, a URL do `.deb` e o SHA-256 publicado no release (arquivo de checksums). A role do 1.4 instala exatamente essa versão e confere o hash.

### [ ] 0.3 Decisões D1 e D2 👤 + 🤖
- Registrar na tabela, com o motivo. O resto do plano assume a recomendação (VM `bao01` com `.deb`); se a escolha for outra, a fase 1 é reescrita antes de começar.

## Fase 1: OpenBao no ar

### [ ] 1.1 VM `bao01` 🤖
Em `iac/tofu/envs/dev/main.tf`, um item a mais em `local.vms`:

```hcl
bao01 = { ip = cidrhost(local.network_cidr, 14), role = "bao", vcpu = 1, memory_mib = 1024, disk_gib = 10 }
```

O MAC, a reserva de DHCP, o registro no NetBox e a tag `role-bao` saem do mesmo `for_each` que criou a `mcp01`.

```bash
mise run tofu dev plan      # deve criar: 1 VM, 1 volume, registros no NetBox, a tag role-bao
mise run tofu dev apply
mise run ansible ansible-inventory --graph   # bao01 aparece no grupo role_bao
mise run ansible:site                        # role base na VM nova
```

- **Validação**: `ssh -i ~/.ssh/lab_ed25519 ubuntu@10.10.10.14 true` e o grupo `role_bao` no inventário.

### [ ] 1.2 CA do lab e certificado do `bao01` (D3) 👤 + 🤖
Gerar tudo em `/dev/shm`, que é memória. As chaves privadas vão direto para o sops; os certificados, que são públicos, vão para o git.

```bash
d=$(mktemp -d -p /dev/shm)          # tmpfs: nada vai para o disco
umask 077

# CA do lab (válida por 10 anos)
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$d/ca.key"
openssl req -x509 -new -key "$d/ca.key" -sha256 -days 3650 -subj "/CN=infra-lab CA" \
  -addext "basicConstraints=critical,CA:TRUE" -addext "keyUsage=critical,keyCertSign,cRLSign" \
  -out "$d/ca.crt"

# Certificado do bao01, assinado pela CA (o IP e o nome precisam estar no SAN)
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$d/bao01.key"
openssl req -new -key "$d/bao01.key" -subj "/CN=bao01" -out "$d/bao01.csr"
openssl x509 -req -in "$d/bao01.csr" -CA "$d/ca.crt" -CAkey "$d/ca.key" -CAcreateserial \
  -days 825 -sha256 -out "$d/bao01.crt" \
  -extfile <(printf 'subjectAltName=IP:10.10.10.14,DNS:bao01\nextendedKeyUsage=serverAuth\n')

# Chaves privadas → sops (YAML com dois valores), sem passar pelo disco aberto
yq -n ".ca_key = load_str(\"$d/ca.key\") | .bao01_key = load_str(\"$d/bao01.key\")" \
  | sops -e --filename-override secrets/lab-tls.yaml /dev/stdin > secrets/lab-tls.yaml

# Certificados (públicos) → git
mkdir -p iac/tls && cp "$d/ca.crt" "$d/bao01.crt" iac/tls/
rm -rf "$d"
```

- `openssl x509 -in iac/tls/bao01.crt -noout -text` mostra o SAN com o IP e o nome.
- Responder: o que acontece se alguém obtém o `ca.key`? Por que ele fica no sops e não no cofre? (O cofre depende do certificado assinado por essa CA para existir.)

### [ ] 1.3 Conferir o pacote 🤖
Numa VM descartável ou na própria `bao01`, antes de escrever a role:

```bash
dpkg -c bao_<versão>_linux_amd64.deb   # binário em /usr/bin/bao? traz openbao.service? cria usuário openbao?
```

A role do 1.4 usa a unidade e o usuário do pacote quando existirem, e cria os seus só quando faltarem.

### [ ] 1.4 Role `openbao` 🤖
`iac/ansible/roles/openbao/`, aplicada ao grupo `role_bao` por um play novo em `playbooks/site.yml` (tag `bao`):

| Tarefa | Detalhe |
|---|---|
| Pacote | Baixa o `.deb` da versão do 0.2, confere o SHA-256 (`get_url` com `checksum:`) e instala |
| Diretórios | `/var/lib/openbao/data` (Raft) e `/var/log/openbao` (auditoria), do usuário `openbao`, 0750 |
| TLS | `iac/tls/bao01.crt` e a chave (do ambiente, pelo `sops exec-env` do wrapper) em `/etc/openbao/tls/`, chave 0600 do usuário `openbao`; `no_log: true` |
| Configuração | `/etc/openbao/openbao.hcl` (abaixo) |
| Serviço | `openbao` habilitado e iniciado; handler de restart quando a configuração ou o certificado mudam |

```hcl
# /etc/openbao/openbao.hcl (gerado pelo Ansible)
ui            = true
disable_mlock = true          # recomendado com storage Raft
api_addr      = "https://10.10.10.14:8200"
cluster_addr  = "https://10.10.10.14:8201"

storage "raft" {
  path    = "/var/lib/openbao/data"
  node_id = "bao01"
}

listener "tcp" {
  address       = "0.0.0.0:8200"
  tls_cert_file = "/etc/openbao/tls/bao01.crt"
  tls_key_file  = "/etc/openbao/tls/bao01.key"
}
```

Wrapper `iac/ansible/run-bao.sh`, no padrão do `run-mcp.sh`:

```bash
exec sops exec-env "$raiz/secrets/lab-tls.yaml" "BAO01_TLS_KEY=\"\$bao01_key\" $cmd"
```

Tasks no `mise.toml`:
- `bao:deploy`: `iac/ansible/run-bao.sh ansible-playbook playbooks/site.yml --tags bao`;
- `bao:deploy:check`: o mesmo, com `--check`.

No `[env]` do `mise.toml` entram duas variáveis, que não são segredo:
- `BAO_ADDR = "https://10.10.10.14:8200"`;
- `BAO_CACERT = "iac/tls/ca.crt"`, para o `bao` do notebook confiar na CA do lab.

A CLI `bao` no notebook é instalada pelo mise se houver plugin para ela; se não houver, pelo mesmo `.deb`. Isso é conferido no passo.

- **Validação**: `mise run bao:deploy` duas vezes; a segunda termina com `changed=0`. `bao status` responde com `Initialized: false` e `Sealed: true`.

### [ ] 1.5 Inicializar e guardar as chaves de unseal (D4) 👤
O `init` imprime **uma única vez** as partes de unseal e o token root. A saída vai direto para o sops:

```bash
bao operator init -key-shares=3 -key-threshold=2 -format=json \
  | sops -e --filename-override secrets/openbao-init.json /dev/stdin > secrets/openbao-init.json
```

O `.sops.yaml` já cobre `secrets/*.json`. Conferir com `git diff`: os valores aparecem como `ENC[...]`.

O que o arquivo guarda:
- `unseal_keys_b64`: as 3 partes; quaisquer 2 destrancam o cofre;
- `root_token`: acesso total, sem limite. É usado só na fase 2 e revogado no 2.5.

Em produção, cada parte ficaria com uma pessoa diferente. No lab, as três ficam no mesmo arquivo; o conceito é o que importa.

### [ ] 1.6 Unseal pela API, sem a chave na linha de comando 🤖
`scripts/bao-unseal.sh`, chamado pela task `bao:unseal`. Envia duas partes pelo corpo da requisição (stdin do `curl`), nunca como argumento:

```bash
#!/usr/bin/env bash
# Destranca o OpenBao com 2 das 3 partes guardadas em secrets/openbao-init.json.
set -euo pipefail
for i in 0 1; do
  sops -d --extract "[\"unseal_keys_b64\"][$i]" secrets/openbao-init.json \
    | jq -Rc '{key: .}' \
    | curl -sS --fail --cacert "$BAO_CACERT" -X PUT --data @- "$BAO_ADDR/v1/sys/unseal" \
    | jq '{sealed, progress: .progress, t: .t}'
done
```

- **Validação**: `bao status` com `Sealed: false`. Reiniciar a VM (`sudo reboot` na `bao01`), ver `Sealed: true` e destrancar de novo com `mise run bao:unseal`.
- Integrar ao `scripts/lab.sh`: o `lab:up` roda `bao:unseal` depois de subir as VMs, e o `lab:status` mostra se o cofre está selado.

## Fase 2: configurar o cofre (primeiro à mão)

Todos os comandos rodam no notebook. Durante esta fase, o token root entra no ambiente só do comando, pelo sops:

```bash
sops exec-env secrets/openbao-init.json 'BAO_TOKEN="$root_token" bao <comando>'
```

O `sops exec-env` aceita JSON plano; `root_token` está no primeiro nível do arquivo.

### [ ] 2.1 Auditoria primeiro 👤
```bash
bao audit enable file file_path=/var/log/openbao/audit.log
```
A partir daqui, toda requisição fica registrada. Os valores aparecem como HMAC, não abertos. Conferir na `bao01`: `sudo tail -n 3 /var/log/openbao/audit.log | jq .`

### [ ] 2.2 Motor KV v2 👤
```bash
bao secrets enable -path=lab -version=2 kv
```

### [ ] 2.3 Policies e login humano (D6) 👤 + 🤖
`iac/openbao/policies/admin.hcl` (versionado; não é segredo):

```hcl
path "lab/*"          { capabilities = ["create", "read", "update", "delete", "list"] }
path "sys/policies/*" { capabilities = ["create", "read", "update", "delete", "list"] }
path "auth/*"         { capabilities = ["create", "read", "update", "delete", "list", "sudo"] }
path "sys/auth/*"     { capabilities = ["create", "read", "update", "delete", "sudo"] }
path "sys/mounts/*"   { capabilities = ["create", "read", "update", "delete", "list"] }
path "sys/audit*"     { capabilities = ["read", "list", "sudo"] }
path "sys/storage/raft/snapshot" { capabilities = ["read"] }
```

`iac/openbao/policies/mcp-leitura.hcl`, que vai ser usada pelo deploy e pela `mcp01`:

```hcl
path "lab/data/mcp/*" { capabilities = ["read"] }
```

Dois detalhes do KV v2 aparecem aqui:
- a CLI usa `lab/mcp/...`, mas a policy usa `lab/data/mcp/...`, porque a API do KV v2 põe `data/` no caminho;
- `metadata/` é outro caminho, com outra permissão.

```bash
bao policy write admin iac/openbao/policies/admin.hcl
bao policy write mcp-leitura iac/openbao/policies/mcp-leitura.hcl
bao auth enable userpass
read -rs s && printf %s "$s" | bao write auth/userpass/users/<seu-usuario> policies=admin token_ttl=8h password=- ; unset s
```

O `read -rs` lê a senha sem mostrá-la na tela e a guarda numa variável do shell, na memória. O `password=-` faz o `bao` ler o valor da entrada padrão.

A senha do userpass é guardada no seu gerenciador de senhas ou em `~/workspace/senhas-lab/`, como as chaves privadas. Ela não vai para o sops: não faz sentido o cofre depender de uma senha que só o sops abre.

### [ ] 2.4 Login e primeiro segredo de teste 👤
```bash
bao login -method=userpass username=<seu-usuario>    # pede a senha; o token fica no home do usuário
bao token lookup                                      # policies, TTL
openssl rand -hex 16 | bao kv put -mount=lab teste/eco valor=-
bao kv get -mount=lab teste/eco
openssl rand -hex 16 | bao kv put -mount=lab teste/eco valor=-   # versão 2
bao kv get -mount=lab -version=1 teste/eco
bao kv metadata delete -mount=lab teste/eco                       # apaga todas as versões
```

Responder: onde o `bao` guardou o seu token de login, e com que permissão? (§12.5 do documento de segredos.)

### [ ] 2.5 Revogar o token root 👤
```bash
sops exec-env secrets/openbao-init.json 'BAO_TOKEN="$root_token" bao token revoke -self'
```

Daqui em diante, tudo é feito com o login `admin`. Se um dia for preciso um root de novo, ele é gerado com `bao operator generate-root` e as partes de unseal. Esse é o motivo de as partes serem a base de tudo.

### [ ] 2.6 Configuração como código (D5) 🤖
Levar os passos 2.1 a 2.3 para um ambiente novo do OpenTofu, `iac/tofu/envs/bao/`, com o provider `hashicorp/vault` apontado para o `bao01`. A API do OpenBao é compatível com a do Vault nesses recursos; o passo confere cada um com `plan`.

| Recurso | Faz |
|---|---|
| `vault_audit` | Auditoria em arquivo |
| `vault_mount` | KV v2 em `lab` |
| `vault_policy` | `admin` e `mcp-leitura`, lidas de `iac/openbao/policies/` |
| `vault_auth_backend` | userpass (e approle, na fase 4) |

- O provider recebe o endereço, o token (`bao print token`, do seu login) e a CA por variável de ambiente. A task `mise run tofu bao …` faz isso no `tofu.sh`.
- O state é cifrado como o do `dev` (bloco `encryption`).
- **O usuário do userpass com senha fica fora do OpenTofu**, para a senha não entrar no state.
- **Validação**: `tofu import` dos recursos criados à mão e `plan` sem mudanças.

### [ ] 2.7 Backup 🤖
Acrescentar ao `scripts/backup.sh`: um snapshot do Raft, cifrado com age como os dumps.

```bash
d=$(mktemp -d -p /dev/shm)
bao operator raft snapshot save "$d/bao.snap"
age -r "$destinatario" -o "backups/openbao-$(date +%F).snap.age" "$d/bao.snap"
rm -rf "$d"
```

- O snapshot já é cifrado pelo cofre. Restaurá-lo exige as partes de unseal, que estão no sops. **Backup do cofre sem o `keys.txt` do age não serve para nada.**
- **Validação**, no `scripts/backup-testar.sh` ou à mão:
  1. subir um OpenBao descartável em container no notebook;
  2. `bao operator raft snapshot restore -force`;
  3. destrancar com as partes;
  4. ler `lab/teste/eco` (recriado para o teste).

## Fase 3: primeiro consumidor, modo push

Os segredos do `netbox-mcp` e do `netbox-inventario` saem do sops e vão para o cofre. A role `mcp_runtime` **não muda**: o `lookup('env')` continua lendo o ambiente; só muda quem enche o ambiente.

### [ ] 3.1 Migrar os valores 👤
Do sops para o cofre por pipe, um campo por comando:

```bash
sops -d --extract '["NETBOX_MCP_API_TOKEN"]' secrets/netbox-mcp.env \
  | bao kv put -mount=lab mcp/netbox api_token=-
sops -d --extract '["NETBOX_MCP_AUTH_TOKEN"]' secrets/netbox-mcp.env \
  | bao kv patch -mount=lab mcp/netbox mcp_auth_token=-
sops -d --extract '["NETBOX_INVENTARIO_AUTH_TOKEN"]' secrets/netbox-mcp.env \
  | bao kv patch -mount=lab mcp/netbox inventario_auth_token=-
bao kv get -mount=lab -format=json mcp/netbox | jq '.data.data | keys'   # só os nomes
```

### [ ] 3.2 Wrapper lendo o cofre 🤖
`run-mcp.sh` passa a buscar esses três valores com `bao kv get -field=…` e exportá-los com os **mesmos nomes de hoje** (`NETBOX_MCP_API_TOKEN`…), antes de chamar o `run.sh`. O resto do `secrets/mcp.env` (GHCR, `lab-hello`) continua no sops por enquanto.

- O script falha logo se não houver login válido no cofre: `bao token lookup >/dev/null || { echo "rode: bao login …"; exit 1; }`.
- Mudam também as tasks que hoje leem `secrets/netbox-mcp.env`: `mcp:claude`, `mcp:netbox:smoke`, `mcp:netbox:contrato` e o smoke do `netbox-inventario`. Um script comum (`scripts/bao-env.sh <comando>`) evita repetir a leitura em cada uma.
- **Validação**:
  - `mise run mcp:deploy:check` sem mudanças: os valores são os mesmos, então o `.env` da `mcp01` não muda;
  - os smokes passam;
  - na `bao01`, o log de auditoria mostra as leituras de `lab/data/mcp/netbox` feitas pelo seu usuário.

### [ ] 3.3 Rotação de verdade 👤
Trocar os valores **direto no cofre**. Assim, os valores que estão no histórico do git deixam de valer.

1. `NETBOX_INVENTARIO_AUTH_TOKEN`:
   ```bash
   openssl rand -hex 32 | bao kv patch -mount=lab mcp/netbox inventario_auth_token=-
   ```
2. `NETBOX_MCP_API_TOKEN`:
   1. criar um token novo no NetBox, para o usuário `mcp-full`;
   2. gravá-lo com `bao kv patch … api_token=-`, colando o valor;
   3. fazer o deploy (próximo item);
   4. **só depois** revogar o token antigo no NetBox.
3. `mise run mcp:deploy` e os smokes.
4. Na `mcp01`, conferir que o `.env` mudou: `sudo stat -c %y /opt/mcp/netbox-inventario/.env`.

### [ ] 3.4 Tirar os valores do sops 🤖
```bash
sops unset secrets/netbox-mcp.env '["NETBOX_MCP_API_TOKEN"]'   # idem para os outros dois
```

Quando o arquivo ficar vazio, ele sai do repositório e do `run-mcp.sh`. Antes de qualquer `unset`, a fase 3 precisa estar validada: até lá, o sops é o caminho de volta.

- **Como desfazer**: `git revert` do PR. Os valores antigos voltam do histórico, mas já foram rotacionados no 3.3; seria preciso gravar no sops os valores atuais, lidos do cofre.

## Fase 4: modo pull na `mcp01`

A `mcp01` passa a buscar os tokens sozinha. O Ansible entrega a identidade da VM, não os segredos.

### [ ] 4.1 AppRole para a `mcp01` 👤 + 🤖
No OpenTofu de `envs/bao` (ou à mão, e importado depois):

```bash
bao auth enable approle
bao write auth/approle/role/mcp01 token_policies=mcp-leitura token_ttl=1h token_max_ttl=4h \
  secret_id_ttl=0 secret_id_bound_cidrs=10.10.10.13/32 token_bound_cidrs=10.10.10.13/32
bao read -field=role_id auth/approle/role/mcp01/role-id        # identificador; não é segredo
bao write -f -field=secret_id auth/approle/role/mcp01/secret-id \
  | jq -R . | sops set --value-stdin secrets/mcp.env '["BAO_MCP01_SECRET_ID"]'
```

- `*_bound_cidrs` restringe o uso ao IP da `mcp01`: um `secret_id` vazado não funciona de outra máquina.
- O `jq -R .` põe o valor entre aspas, porque o `sops set --value-stdin` espera JSON (§5 do documento de segredos).
- O `secret_id` é o segredo zero da `mcp01`, por isso ele fica no sops, não no cofre.

### [ ] 4.2 Entrega do `secret_id` (D8) 🤖
- **Arquivo** (recomendado para começar): a role grava `/etc/openbao-agent/secret_id` com permissão 0600, do root, a partir do ambiente (`no_log: true`).
- **Response-wrapping** (passo opcional, depois): o notebook gera `bao write -wrap-ttl=10m -f auth/approle/role/mcp01/secret-id`, e o Ansible entrega só o *wrapping token*, de uso único. O agente o desembrulha (`secret_id_response_wrapping_path`). Quem interceptar e usar o token antes do agente faz o agente falhar, e a falha é visível.

### [ ] 4.3 Agente na `mcp01` 🤖
Na role `mcp_runtime`, um modo novo, escolhido por variável no `group_vars`:

```yaml
mcp_runtime_segredos_origem: agente    # "ansible" = o modo de hoje
```

Com `agente`, a role:
- instala o `.deb` do OpenBao, só para ter o binário `bao`;
- instala a CA do lab em `/usr/local/share/ca-certificates/` e roda `update-ca-certificates`;
- grava `role_id`, `secret_id` e `/etc/openbao-agent/agent.hcl`;
- cria a unidade `openbao-agent.service`, que roda como root, porque precisa gravar em `/opt/mcp` e chamar o Docker;
- **deixa de gravar** o `.env`: quem grava passa a ser o agente.

O mapa `segredos` de cada servidor passa a apontar para o caminho e o campo no cofre, em vez do nome da variável no ambiente:

```yaml
segredos:
  NETBOX_TOKEN:   {caminho: mcp/netbox, campo: api_token}
  MCP_AUTH_TOKEN: {caminho: mcp/netbox, campo: mcp_auth_token}
```

`agent.hcl` gerado (trecho de um servidor):

```hcl
vault {
  address = "https://10.10.10.14:8200"
  ca_cert = "/usr/local/share/ca-certificates/infra-lab-ca.crt"
}

auto_auth {
  method "approle" {
    config = {
      role_id_file_path                   = "/etc/openbao-agent/role_id"
      secret_id_file_path                 = "/etc/openbao-agent/secret_id"
      remove_secret_id_file_after_reading = false
    }
  }
}

template_config {
  static_secret_render_interval = "1m"   # de quanto em quanto tempo relê os segredos do KV
}

template {
  destination = "/opt/mcp/netbox-mcp/.env"
  perms       = "0600"
  contents    = <<-EOT
    {{ with secret "lab/data/mcp/netbox" }}NETBOX_TOKEN={{ .Data.data.api_token }}
    MCP_AUTH_TOKEN={{ .Data.data.mcp_auth_token }}{{ end }}
  EOT
  exec {
    command = ["docker", "compose", "--project-directory", "/opt/mcp/netbox-mcp", "up", "-d"]
  }
}
```

O `exec` roda quando o arquivo renderizado muda. O `docker compose up -d` recria o container, porque o ambiente dele mudou. Os nomes dos parâmetros (`exec`, `perms`, `static_secret_render_interval`) são conferidos na versão instalada, com `bao agent -h` e a documentação de *Agent → Template*.

- **Validação**:
  - `mise run mcp:deploy` duas vezes (`changed=0`);
  - `systemctl status openbao-agent` ativo;
  - os smokes passam;
  - `journalctl -u openbao-agent` mostra a autenticação e a renderização.

### [ ] 4.4 Observar o pull 👤
1. `openssl rand -hex 32 | bao kv patch -mount=lab mcp/netbox inventario_auth_token=-`.
2. Sem `mcp:deploy`, em até 1 minuto: `sudo stat -c %y /opt/mcp/netbox-inventario/.env` muda, e `docker ps` mostra o container recriado.
3. O smoke antigo falha, porque o cliente tem o valor velho. O cliente pega o novo na próxima execução, porque o wrapper do 3.2 lê o cofre.

### [ ] 4.5 Falhas de propósito 👤
| Teste | O que observar |
|---|---|
| Desligar a `bao01` | Os containers continuam no ar: o `.env` já existe. O agente registra erro e tenta de novo |
| Desligar a `bao01` e reiniciar a `mcp01` | Os containers sobem com o `.env` que ficou em disco. Responder: isso é bom ou ruim? |
| Cofre selado (`bao operator seal`) | Igual a desligado: o agente não autentica |
| Revogar o `secret_id` (`bao write auth/approle/role/mcp01/secret-id/destroy secret_id=-`) | O agente funciona até o token expirar (1 h) e depois para de renovar |
| Ler outro caminho com o token da `mcp01` | `403 permission denied` (policy `mcp-leitura`) |

### [ ] 4.6 Atualizar o documento de segredos 🤖
Em `fundamentos_para_estudo/01-chaves-e-segredos.md`:
- §6 e §8 passam a descrever o que mudou;
- §12.5 e §12.6 deixam de ser futuras.

## Fase 5 (opcional): credencial dinâmica de banco

O cofre cria um usuário no MySQL quando alguém pede e o apaga quando o prazo vence.

### [ ] 5.1 Rede 👤 + 🤖
O MySQL do notebook escuta só em `127.0.0.1:3306`, e a `bao01` não o alcança. Publicar também em `10.10.10.1:3306` (`inventory/custom-db/compose.yaml`), ou decidir usar o Postgres do NetBox, que tem o mesmo problema.

### [ ] 5.2 Motor `database` 👤
```bash
bao secrets enable database
read -rs s && printf %s "$s" | bao write database/config/inventario plugin_name=mysql-database-plugin \
  connection_url="{{username}}:{{password}}@tcp(10.10.10.1:3306)/" \
  allowed_roles=inventario-leitura username=bao password=- ; unset s   # usuário próprio do cofre, com GRANT OPTION
bao write -f database/rotate-root/inventario                    # o cofre troca a senha dele e só ele passa a sabê-la
bao write database/roles/inventario-leitura db_name=inventario default_ttl=1h max_ttl=4h \
  creation_statements="CREATE USER '{{name}}'@'%' IDENTIFIED BY '{{password}}'; GRANT SELECT ON inventario.* TO '{{name}}'@'%';"
bao read database/creds/inventario-leitura                      # usuário e senha novos, com validade de 1 h
```

- **Validação**:
  - `SELECT user FROM mysql.user` mostra o usuário temporário;
  - `bao lease revoke <lease_id>` o remove na hora;
  - sem revogar, ele some sozinho quando a validade acaba.
- Ligar ao `06-plano-implementacao-banco-de-dados.md`: a sincronização da Fase 3 de lá pode pedir uma credencial ao cofre em vez de usar o `MYSQL_PASSWORD` fixo.

## Fase 6 (opcional): o state do OpenTofu protegido pelo cofre

Hoje a senha do state (`TF_VAR_state_passphrase`) está no sops. O OpenTofu tem um *key provider* `openbao`, que pede a chave ao motor **Transit** do cofre. Com ele, a senha some, e quem roda o `tofu` precisa de login no cofre.

- `bao secrets enable transit` e `bao write -f transit/keys/tofu-dev`.
- No bloco `encryption` de `envs/dev/versions.tf`: `key_provider "openbao"` mais `fallback` para o `pbkdf2` atual, para migrar o state sem perdê-lo. A sintaxe é conferida na documentação do OpenTofu da versão em uso.
- **Atenção**: `envs/bao` (fase 2.6) **não pode** depender do cofre para abrir o próprio state. Ele continua com a senha do sops.

## Verificação final

| Critério | Como conferir |
|---|---|
| Cofre no ar, com TLS | `bao status` pelo notebook, sem `-tls-skip-verify` |
| Volta depois do reboot | `mise run lab:up` destranca sozinho |
| Configuração versionada | `mise run tofu bao plan` sem mudanças |
| Backup testado | Restauração num cofre descartável lê um segredo |
| Nenhum token MCP no sops | `sops -d secrets/netbox-mcp.env` sem as três chaves, ou arquivo removido |
| Pull funcionando | Valor trocado no cofre chega à `mcp01` sem deploy (4.4) |
| Auditoria | Leituras da `mcp01` e suas aparecem no log, com o caminho e quem leu |

## Problemas prováveis

| Sintoma | Causa provável |
|---|---|
| `x509: certificate signed by unknown authority` | `BAO_CACERT` não definido, ou a CA não instalada na `mcp01` |
| `x509: cannot validate certificate for 10.10.10.14 because it doesn't contain any IP SANs` | Certificado sem `IP:` no SAN (1.2) |
| `Vault is sealed` / `503` | A VM reiniciou: `mise run bao:unseal` |
| `permission denied` lendo `lab/mcp/…` | Policy com `lab/mcp/*` em vez de `lab/data/mcp/*` (2.3) |
| Agente autentica, mas o `.env` não aparece | Template com caminho ou campo errado; `journalctl -u openbao-agent` |
| `invalid secret id` depois de reiniciar o agente | `remove_secret_id_file_after_reading` ficou `true`: o arquivo foi apagado na primeira leitura |

## Fora deste plano

- **Alta disponibilidade** (3 nós Raft): a RAM do notebook não comporta, e o conceito pode ser lido na documentação.
- **Azure Key Vault**: exercício separado, com o GitHub Actions lendo um segredo por OIDC, sem segredo guardado no GitHub (§11 do documento de segredos).
- **PKI do OpenBao** emitindo os certificados do lab, no lugar da CA do 1.2. Bom par com a fase 5 do MCP (TLS com Caddy).

## Registro de execução

| Data | Passo | Observação / desvio / problema |
|---|---|---|
| 05/12/2026 | — | Plano criado |

## Fontes

- Documentação do OpenBao: `openbao.org/docs` (instalação, configuração do servidor, seal, Agent → Template e Process Supervisor, AppRole, KV v2, Database).
- Releases e changelog: `github.com/openbao/openbao/releases`.
- Static seal: `openbao.org/docs/configuration/seal/static/`.
- Key provider `openbao` do OpenTofu: `opentofu.org/docs/language/state/encryption/`.

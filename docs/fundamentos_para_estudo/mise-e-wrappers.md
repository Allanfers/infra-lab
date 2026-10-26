# mise e wrappers: quem prepara o ambiente antes da ferramenta rodar

> Contexto: `mise.toml`, `iac/tofu/tofu.sh`, `iac/ansible/run.sh`, `inventory/*/compose.sh`. Segredos: `01-chaves-e-segredos.md`.
> Conferido no lab em 26/10/2026 (mise 2026.10.19).

**Perguntas que este documento responde**

- O que é um wrapper? Criar um `.sh` em vez de chamar a ferramenta direto é prática de mercado?
- Qual a categoria do mise e quais as funções dele?
- Como o mise e os wrappers se encaixam na cadeia `mise run` → `.sh` → `sops` → ferramenta?
- O que daria para fazer sem wrapper, e com que consequências?

## Wrapper

É um programa, geralmente um script curto, que:

1. **prepara o contexto**: diretório de trabalho, variáveis de ambiente, segredos, versão da ferramenta;
2. **repassa os argumentos** sem interpretá-los (`"$@"`);
3. **executa a ferramenta real** e devolve o código de saída dela.

O `iac/tofu/tofu.sh` faz exatamente isso: entra em `envs/<ambiente>`, decifra os dois arquivos de segredos, renomeia as variáveis e roda `tofu` com os argumentos recebidos. Ele não sabe o que é `plan` ou `apply`.

### É prática de mercado?

Sim. Não existe um padrão único com esse nome, mas o mesmo problema aparece em vários lugares e é resolvido do mesmo jeito.

**Wrappers de segredos**, todos na forma `<ferramenta> run -- <comando>`:

| Ferramenta | De onde vêm os segredos |
|---|---|
| `sops exec-env` (o do lab) | Arquivo cifrado no git |
| `aws-vault exec perfil -- terraform plan` | Credenciais da AWS no keyring do sistema |
| `op run -- comando` | 1Password |
| `doppler run`, `infisical run` | Serviços de segredos |
| `envconsul`, `vault agent` | HashiCorp Vault |
| `chamber exec` | AWS Parameter Store |

**Wrappers de ferramenta:**
- **Terragrunt** é um wrapper do Terraform/OpenTofu: gera a configuração do backend, passa variáveis e chama o `tofu`.
- `gradlew` e `mvnw` (Java) são scripts versionados no repositório que baixam a versão certa do Gradle ou do Maven e a executam. Ali o wrapper é a forma oficial de uso.
- `ansible-navigator` executa o Ansible dentro de um container com as dependências fixadas.

**Executores de tarefas**: Makefile, `just`, Taskfile (go-task), `mise tasks`, os `scripts` do `package.json`. Não são wrappers em si, mas é onde os wrappers costumam ser registrados.

**"Scripts to Rule Them All"** (GitHub, 2015): todo repositório tem `script/bootstrap`, `script/test`, `script/server`, para qualquer pessoa rodar o projeto sem conhecer as ferramentas por baixo. A pasta `scripts/` do lab segue a mesma ideia.

### Vantagens e custos

| A favor | Contra |
|---|---|
| Um ponto de entrada: ninguém esquece um segredo, o diretório ou a variável | Esconde a ferramenta: quem só usa o wrapper pode não aprender a ferramenta |
| Reprodutível: o mesmo comando dá o mesmo resultado para todos | Mais uma camada para manter e depurar |
| Segredos só no processo, não no shell da sessão | *Quoting*: argumentos com espaço ou `$` quebram se o script não escapar (por isso o `printf '%q '`) |
| Documentação executável: o script mostra como a ferramenta é chamada | Quem chama a ferramenta direto (um plugin de IDE, por exemplo) fica sem os segredos |
| | Tende a crescer: começa com 5 linhas e vira um "framework" em bash, sem testes |

A regra que o mercado consolidou é **manter o wrapper fino**: ele só prepara o contexto e repassa tudo. Quando aparecem `if` por subcomando, opções próprias ou lógica de negócio, o problema pede uma ferramenta de verdade (Terragrunt, por exemplo) ou integração nativa.

## mise

O mise não é um wrapper: é um **gerenciador do ambiente de desenvolvimento**. Ele junta três funções que eram três ferramentas separadas:

| Função | O que resolve | Ferramentas que fazem só isso |
|---|---|---|
| **Versões de ferramentas** | "Qual `tofu` roda quando digito `tofu`?" Instala versões exatas e escolhe a certa por projeto | asdf (multilinguagem), nvm (Node), pyenv (Python), tfenv (Terraform), sdkman (Java) |
| **Variáveis de ambiente** | "Quais variáveis existem quando estou nesta pasta?" | direnv |
| **Tarefas** | "Quais são os comandos deste projeto e como rodá-los?" | make, just, Taskfile |

O nome vem de *mise en place* (francês: deixar tudo preparado antes de começar). Começou em 2023 como `rtx`, uma reescrita do asdf em Rust; é mantido pelo jdx e aceita os plugins do asdf.

No lab, as três funções ficam no `mise.toml`:

```toml
[tools]                                   # versões exatas
opentofu = "1.13.2"
sops = "3.13.3"

[env]                                     # variáveis fixas do projeto
LIBVIRT_DEFAULT_URI = "qemu:///system"

[tasks.tofu]                              # catálogo de comandos
description = "tofu com os segredos do sops (ex.: mise run tofu dev plan)"
run = "iac/tofu/tofu.sh"
```

### Como ele escolhe a versão

Cada versão fica numa pasta própria (`mise which tofu` → `~/.local/share/mise/installs/opentofu/1.13.2/tofu`). Para ela ser a que roda quando você digita `tofu`, essa pasta precisa estar no `PATH`. Três modos:

| Modo | Como funciona | Onde o lab usa |
|---|---|---|
| **`mise activate`** | `eval "$(mise activate bash)"` no `~/.bashrc` instala um *hook* que roda a cada prompt: lê o `mise.toml` da pasta atual (ou das pastas acima) e ajusta o `PATH` e o `[env]`. Ao sair da pasta, desfaz | No seu terminal: `tofu`, `sops`, `gh` funcionam direto |
| **`mise exec -- comando`** | Monta o mesmo ambiente só para aquele comando | No shell do Claude Code (não interativo, não carrega o hook) e no pre-commit (`entry: mise exec -- tofu fmt …`) |
| **Shims** | Executáveis pequenos em `~/.local/share/mise/shims/` que, chamados, escolhem a versão e a executam | Não usamos; servem para IDEs e programas que não carregam o `.bashrc` |

O **shim é um wrapper** no sentido exato da seção anterior: prepara o contexto (a versão) e repassa os argumentos. É também como funcionam asdf, pyenv e nvm.

O mesmo `mise.toml` vale no CI: a `jdx/mise-action` instala as mesmas versões, e o `tofu validate` do GitHub roda com o mesmo 1.13.2 do notebook.

### O que o `mise run` faz

```bash
mise run tofu dev plan
```

1. Procura o `mise.toml` a partir da pasta atual, subindo até a raiz do repositório.
2. Monta o ambiente: versões do `[tools]` no `PATH`, variáveis do `[env]`.
3. Executa o `run` da task **a partir da raiz do projeto**, com os argumentos extras (`dev plan`) no final.

Resultado: `iac/tofu/tofu.sh dev plan`, num ambiente em que `sops` e `tofu` são as versões fixadas. `mise tasks ls` lista as tasks do projeto.

## O encaixe: quem faz o quê

```
mise run tofu dev plan
 │  mise:     QUAL binário (sops 3.13.3, tofu 1.13.2), variáveis fixas, catálogo de comandos
 ▼
iac/tofu/tofu.sh dev plan
 │  wrapper:  ONDE rodar (envs/dev) e COM QUAIS segredos (decifra, renomeia variáveis)
 ▼
sops exec-env … 'tofu plan'
 │  sops:     decifra em memória, cria as variáveis só para o processo filho
 ▼
tofu plan
    ferramenta: faz o trabalho
```

Cada camada responde a uma pergunta diferente: o mise não sabe nada de segredos; o wrapper não sabe nada de versões (chama `sops` e `tofu` e confia no `PATH`); o sops não sabe qual ferramenta vem depois.

Por que o `.sh` e a task, e não só um dos dois:
- **O `.sh` é o wrapper**: funciona sem o mise (`iac/tofu/tofu.sh dev plan`), fica ao lado do que envolve (o `compose.sh` junto do compose), e o *quoting* é mais fácil de escrever e testar em bash.
- **A task é o catálogo**: só aponta para o script, sem lógica, e garante as versões.

## O mesmo objetivo sem wrapper: cinco cenários

Objetivo: rodar `tofu plan` em `envs/dev` com três segredos (senha do state, URL e token do NetBox).

### A. Tudo à mão, no shell

```bash
cd iac/tofu/envs/dev
export TF_VAR_state_passphrase=$(sops -d --extract '["TF_VAR_state_passphrase"]' ../../../../secrets/tofu.env)
export NETBOX_SERVER_URL=$(sops -d --extract '["netbox_url"]' ../../../../secrets/netbox.yaml)
export NETBOX_API_TOKEN=$(sops -d --extract '["netbox_api_token"]' ../../../../secrets/netbox.yaml)
tofu plan
```

- Funciona, e é útil uma vez para entender o que o wrapper faz.
- **Os segredos ficam no shell até fechar o terminal**: todo comando rodado depois herda as variáveis.
- Cada pessoa repete do seu jeito, e é fácil esquecer uma variável.

### B. A lógica dentro da task, sem `.sh`

```toml
[tasks.tofu-plan]
dir = "iac/tofu/envs/dev"
run = """
sops exec-env ../../../../secrets/netbox.yaml \
  'NETBOX_SERVER_URL="$netbox_url" NETBOX_API_TOKEN="$netbox_api_token" \
   sops exec-env ../../../../secrets/tofu.env "tofu plan"'
"""
```

- Funciona; para comandos de uma linha, é a melhor opção.
- Aqui há três níveis de aspas (TOML, `sh`, o `sh` do `exec-env`), e repassar argumentos variáveis com segurança dentro do TOML fica difícil de ler e de testar.
- Só funciona com o mise.

Regra prática: **comando de uma linha vai direto na task; lógica de preparação vai num `.sh` chamado pela task.**

### C. O mise (ou o direnv) carrega os segredos

O mise sabe decifrar arquivos do sops (`mise settings ls --all | grep sops`):

```toml
[env]
_.file = ["secrets/tofu.env"]       # decifrado pelo mise ao entrar na pasta
```

Com o `mise activate`, basta entrar no repositório para `TF_VAR_state_passphrase` existir, e `tofu plan` funciona direto.

- Prático: a ferramenta roda como no tutorial dela.
- **O mesmo custo do cenário A, automático**: o segredo fica no shell enquanto você estiver na pasta, visível para qualquer comando (um simples `env` o mostra).
- Os nomes continuariam precisando de renomeação (`netbox_api_token` → `NETBOX_API_TOKEN`), ou o segredo teria que ser guardado com o nome que cada ferramenta espera.

O direnv com sops faz o mesmo (`.envrc` com `eval "$(sops -d --output-type dotenv …)"`), com os mesmos prós e contras.

### D. A ferramenta lê o sops por conta própria (integração nativa)

**Ansible**, coleção `community.sops` (não instalada no lab):

```yaml
- name: Carrega os segredos
  community.sops.load_vars:
    file: "{{ playbook_dir }}/../../../secrets/app.yaml"
```

`ansible-playbook` direto; o segredo existe só no processo do Ansible, mesmo resultado do wrapper. Boa opção.

**OpenTofu**, provider `carlpett/sops`:

```hcl
data "sops_file" "netbox" { source_file = "../../../../secrets/netbox.yaml" }
provider "netbox" { api_token = data.sops_file.netbox.data["netbox_api_token"] }
```

- `tofu plan` direto.
- **O valor lido pelo data source é gravado no state.** O do lab é cifrado; num state sem cifra, o token estaria em texto puro.
- A senha que cifra o state não pode vir daqui: o tofu precisa dela **antes** de ler qualquer recurso.

### E. A plataforma entrega o segredo

GitHub Actions:

```yaml
env:
  NETBOX_API_TOKEN: ${{ secrets.NETBOX_API_TOKEN }}
steps:
  - run: tofu plan
```

Sem wrapper e sem sops: o executor do CI injeta a variável só naquele job e mascara o valor nos logs. No Kubernetes, a mesma ideia com um Secret montado no pod.

Um passo além, a **identidade substitui o segredo**: com OIDC, o job prova à AWS ou à Azure quem é e recebe credenciais temporárias, sem segredo guardado. É como pipelines corporativos rodam `terraform plan` hoje.

### Comparação

| Cenário | Precisa de wrapper? | Onde o segredo fica decifrado | Funciona sem o mise? |
|---|---|---|---|
| **Lab** (mise → `.sh` → `sops exec-env`) | Sim, fino | Só no processo da ferramenta | Sim (o `.sh`) |
| A. À mão | Não | No shell, até fechar o terminal | Sim |
| B. Lógica na task | Não (a task faz o papel) | Só no processo | Não |
| C. `[env]` do mise ou direnv | Não | No shell, enquanto estiver na pasta | Não (ou depende do direnv) |
| D. Integração nativa | Não | No processo; no OpenTofu, **também no state** | Sim |
| E. Plataforma ou identidade | Não | No job ou pod; com OIDC, não há segredo | Não se aplica ao notebook |

## O que isso diz sobre o lab

- O **mise** resolve versões, variáveis fixas e o catálogo de comandos; seria a escolha certa mesmo sem nenhum segredo no projeto.
- O **wrapper** existe por causa de uma decisão: **segredo só no processo que precisa dele**. Relaxada essa exigência, o cenário C eliminaria todos os `.sh`.
- Com CI de deploy ou Kubernetes, os cenários D e E viram o caminho natural nesses ambientes; no notebook, o wrapper continua.

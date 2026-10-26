# Plano de implantação: setup inicial do lab

> Plano executável, passo a passo, das fases 0 a 3. Observabilidade, IA e Kubernetes estão **fora** deste plano.
> Conceitos de cada passo: `01-fundamentos.md`. Regras de operação: `manuais/`.

## Como este plano funciona

- **Ritmo**: um passo por vez. Claude explica → executa → mostra a validação → **para** até você dizer "próximo".
- **Quem executa**:
  - 👤 **Você**: comandos com `sudo`, rodados **num terminal à parte** (o prefixo `!` do Claude Code não tem terminal interativo, então o `sudo` não consegue pedir a senha). Nos blocos abaixo, o `!` marca os comandos que são seus: rode-os sem o `!`. Depois avise no chat, e o Claude faz a validação.
  - 🤖 **Claude**: todo o resto (sem privilégio de root).
- **Registro**: cada passo concluído é marcado `[x]` neste arquivo, com data. Problemas e desvios vão em [Registro de execução](#registro-de-execução).
- **Estrutura de cada passo**: objetivo · comandos · validação · como desfazer.

## Decisões confirmadas (20/10/2026)

| # | Decisão |
|---|---|
| 2 | `sudo` executado por você via `!`; Claude executa o resto |
| 3 | Usuário nos grupos `docker` e `libvirt` (máquina de laboratório) |
| 4 | Escopo: fases 0 a 3 |
| 5 | Execução passo a passo, com pausa |
| 6 | Repositório `~/workspace/infra-lab`; git local primeiro, GitHub (privado) na fase 3 |
| 7 | Schema MySQL: você desenha, Claude revisa e explica |
| 8 | Portas só em `127.0.0.1` (NetBox 8000, MySQL 3306) |
| 9 | Orçamento de RAM do lab: ~8 GB |
| 10 | Versões estáveis mais recentes no dia, **fixadas** (nada de `latest`) |
| 12 | Este arquivo é o plano e o registro |
| 13 | (25/10/2026) Fase 3 executada pelo Claude sem intervenção: repositório GitHub **privado** `infra-lab`; Claude abre e mescla os PRs com CI verde |
| 14 | (25/10/2026) GitHub Free não protege branch em repo privado: fluxo de PR por disciplina; a validação do 3.8 passa a ser "o CI roda em todo PR" |
| 15 | (25/10/2026) 3.4 (inventário MySQL) adiado, junto com o schema (1.9) |
| 16 | (25/10/2026) 3.9 autorizado: destruir containers (com volumes) e VMs e reconstruir a partir do git, dos backups e da chave age |

## ⚠️ Pendências (confirmar no início da execução)

- [x] **Identidade do git**: `Allan Maia` <`allan.mfs@gmail.com`> (24/10/2026).
- [x] **Backup da chave privada do age**: `~/workspace/senhas-lab/` (fora do repositório, pasta 700). Decisão consciente: é um lab; o backup não protege contra perda do disco (24/10/2026).
- [x] **Versão do NetBox × provider OpenTofu** (24/10/2026): provider `5.8.0` + NetBox `4.6.5` + netbox-docker `5.0.2` (opção estável; o 6.0 era só rc e nenhum provider suporta o NetBox 4.7). Contexto original: escolher a versão do `netbox-docker` compatível com a versão do provider `e-breuninger/netbox` (o provider declara as versões de NetBox suportadas). Decidir no passo 1.5.

## Orçamento de recursos

| Fase | Componentes | RAM estimada | Disco estimado |
|---|---|---|---|
| 0 | Ferramentas | — | ~1 GB |
| 1 | NetBox (5 containers) + MySQL | ~2 GB | ~3 GB |
| 2 | 2 VMs Ubuntu (1 GB cada) | ~2 GB | ~10 GB |
| 3 | Ansible, CI local (`act`) | picos de ~1 GB | ~5 GB (imagens do act) |
| **Total** | | **~5–6 GB** (dentro dos 8 GB) | **~20 GB** (de 76 GB livres) |

---

## Fase 0: base

Objetivo: ferramentas instaladas, repositório criado, segredos e validações funcionando, antes de qualquer serviço.

### [x] 0.1 Pacotes base do sistema 👤 (24/10/2026)
```bash
! sudo apt update && sudo apt install -y git curl jq ripgrep fzf tmux direnv build-essential ca-certificates gnupg unzip tree
```
- O `yq` **não** vem do apt: no Ubuntu/Mint o pacote `yq` é outra ferramenta, com sintaxe diferente. Ele vem pelo mise (0.5).
- **Validação**: `git --version && rg --version && fzf --version && tmux -V && jq --version && tree --version`
- **Desfazer**: `sudo apt remove <pacote>`

### [x] 0.2 Identidade do git 🤖 (24/10/2026)
```bash
git config --global user.name  "<NOME>"
git config --global user.email "<EMAIL>"
git config --global init.defaultBranch main
```
- **Validação**: `git config --global --list`

### [x] 0.3 Instalar o mise (repositório apt oficial) 👤 (24/10/2026)
```bash
! sudo install -dm 755 /etc/apt/keyrings
! curl -fsSL https://mise.jdx.dev/gpg-key.pub | gpg --dearmor | sudo tee /etc/apt/keyrings/mise-archive-keyring.gpg >/dev/null
! echo "deb [signed-by=/etc/apt/keyrings/mise-archive-keyring.gpg arch=amd64] https://mise.jdx.dev/deb stable main" | sudo tee /etc/apt/sources.list.d/mise.list
! sudo apt update && sudo apt install -y mise
```
Depois 🤖: adicionar ao `~/.bashrc`:
```bash
eval "$(mise activate bash)"
eval "$(direnv hook bash)"   # opcional; o mise já cobre variáveis de ambiente
```
- Por que repositório apt em vez de `curl | sh`: atualizações pelo próprio `apt` e pacote assinado.
- **Validação**: abrir um terminal novo → `mise --version && mise doctor`
- **Desfazer**: `sudo apt remove mise` e remover as linhas do `.bashrc`

### [x] 0.4 Criar o repositório e a estrutura 🤖 (24/10/2026)
```bash
mkdir -p ~/workspace/infra-lab && cd ~/workspace/infra-lab && git init
mkdir -p .github/workflows inventory/{netbox,custom-db} \
         iac/tofu/{modules,envs/{dev,lab}} iac/ansible/{inventories,roles,playbooks} \
         targets/{apps,vm-images} secrets platform/{observability,k8s} docs/{manuais,adr}
mkdir -p ~/workspace/sandbox ~/backups
```
- Criar `.gitignore` (conteúdo em `manuais/git-e-commits.md`) e `README.md`.
- Mover a pasta `~/workspace/docs/` para `infra-lab/docs/`; o `SETUP.md` fica como índice na raiz do workspace.
- **Validação**: `tree -L 3 -a -I .git` (ou `find . -maxdepth 3 -type d`)
- **Desfazer**: `rm -rf ~/workspace/infra-lab` (só antes de ter conteúdo)

### [x] 0.5 Ferramentas fixadas no `mise.toml` 🤖 (24/10/2026)
Para cada ferramenta: consultar a versão estável (`mise latest <ferramenta>`) e fixar a versão exata:
```bash
mise use python@<X.Y.Z> uv@<X.Y.Z> opentofu@<X.Y.Z> tflint@<X.Y.Z> \
         yq@<X.Y.Z> sops@<X.Y.Z> age@<X.Y.Z> gitleaks@<X.Y.Z> act@<X.Y.Z> gh@<X.Y.Z>
mise use pipx:pre-commit@<X.Y.Z>   # depois do uv: o backend pipx do mise usa o uv quando ele existe
```
- O **Ansible não entra aqui**: ele terá um ambiente Python próprio com `uv` (passo 3.1), porque precisa de bibliotecas extras (`pynetbox`).
- O **Trivy** entra na fase 3. Antes de fixar, conferir o aviso de segurança do ataque de março/2026 e usar uma versão posterior à correção.
- Variáveis de ambiente do projeto no `mise.toml`, seção `[env]` (ex.: `LIBVIRT_DEFAULT_URI = "qemu:///system"`).
- **Validação**: `mise ls` (todas instaladas e na versão fixada) e `tofu version`
- **Desfazer**: `mise uninstall <ferramenta>` e remover a linha do `mise.toml`

### [x] 0.6 Chave age e regras do sops 🤖 + 👤 (backup) (24/10/2026)
```bash
mkdir -p ~/.config/sops/age
age-keygen -o ~/.config/sops/age/keys.txt && chmod 600 ~/.config/sops/age/keys.txt
```
- Criar `.sops.yaml` com a chave pública (modelo em `manuais/segredos.md`).
- 👤 **Fazer o backup da chave privada** no local definido nas pendências. **Não avance sem isso.**
- **Validação**: criar `secrets/teste.yaml`, criptografar com `sops -e -i`, conferir `ENC[...]`, ler com `sops -d`, apagar o teste.
- **Desfazer**: apagar `keys.txt` (só enquanto nenhum segredo real foi criado!)

### [x] 0.7 pre-commit 🤖 (24/10/2026)
`.pre-commit-config.yaml` com:
- `pre-commit-hooks`: espaços no fim de linha, YAML válido, arquivos grandes, chaves privadas
- `gitleaks`: segredos
- hook local `tofu fmt -check -recursive` (usa o `tofu` do mise, mesma versão do CI)
```bash
pre-commit install
pre-commit autoupdate --freeze   # fixa cada hook pelo SHA do commit, não por tag
pre-commit run --all-files
```
- **Validação**: um commit com um "token" falso de teste deve ser **bloqueado** pelo gitleaks.
- **Desfazer**: `pre-commit uninstall`

### [x] 0.8 Primeiro commit 🤖 (24/10/2026)
```bash
git add -A && git status        # revisar: nada de segredos ou lixo
git commit -m "chore: estrutura inicial do lab"
```
- **Marco da fase 0**: repositório versionado, ferramentas fixadas, segredos e validações funcionando.

---

## Fase 1: Docker e inventário

Objetivo: Docker instalado do jeito certo, NetBox e MySQL rodando, com segredos via sops e backup testado.

### [x] 1.1 Remover pacotes conflitantes 👤 (24/10/2026)
```bash
! for p in docker.io docker-doc docker-compose docker-compose-v2 podman-docker containerd runc; do sudo apt remove -y $p; done
```
- Pacotes não instalados só geram aviso; é esperado.

### [x] 1.2 Repositório oficial do Docker 👤 (24/10/2026)
⚠️ **Particularidade do Mint**: o repositório do Docker usa o codinome do **Ubuntu** (`noble`), não o do Mint (`zena`). Por isso o comando usa `UBUNTU_CODENAME`:
```bash
! sudo install -m 0755 -d /etc/apt/keyrings
! sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc && sudo chmod a+r /etc/apt/keyrings/docker.asc
! echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$UBUNTU_CODENAME") stable" | sudo tee /etc/apt/sources.list.d/docker.list
! sudo apt update && sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
```
- **Validação**: `sudo docker run --rm hello-world`
- **Desfazer**: `sudo apt purge docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin && sudo rm /etc/apt/sources.list.d/docker.list`

### [x] 1.3 Rotação de logs do Docker 👤 (24/10/2026)
Sem isso, logs de containers crescem sem limite e enchem o disco:
```bash
! echo '{ "log-driver": "json-file", "log-opts": { "max-size": "10m", "max-file": "3" } }' | sudo tee /etc/docker/daemon.json
! sudo systemctl restart docker
```
- **Validação**: `docker info --format '{{.LoggingDriver}}'` → `json-file`

### [x] 1.4 Grupo `docker` 👤 (24/10/2026)
```bash
! sudo usermod -aG docker $USER
```
- **Sair e entrar de novo na sessão** (logout/login), senão o grupo não vale.
- **Validação**: `docker run --rm hello-world` (sem sudo) e `docker compose version`
- **Desfazer**: `sudo gpasswd -d $USER docker`

### [x] 1.5 NetBox: obter o netbox-docker na versão fixada 🤖 (24/10/2026)
- Resolver a pendência de compatibilidade: versão do provider OpenTofu → versão do NetBox suportada → tag do `netbox-docker` correspondente.
- **Vendoring**: copiar o projeto nessa tag para `inventory/netbox/` (sem o `.git` dele), registrando a origem num arquivo `inventory/netbox/UPSTREAM` (URL + tag + data).
  - Por quê: o lab inteiro fica num só repositório e você vê exatamente o que muda quando atualizar.
- **Validação**: `cat inventory/netbox/UPSTREAM` e `docker compose config` (o compose é válido)

### [x] 1.6 NetBox: configuração local e segredos 🤖 (24/10/2026)
- `docker-compose.override.yml`:
  - Porta `127.0.0.1:8000:8080` (acessível só pelo notebook)
  - Imagens com tag fixada
  - Limites de memória por container
- Segredos (senha do Postgres, senhas do Valkey, `SECRET_KEY`, superusuário):
  - Ficam em `secrets/netbox.env` **criptografado** com sops (formato dotenv).
  - Uma task `mise run netbox:up` descriptografa para os `env/*.env` (que estão no `.gitignore`) e sobe o compose.
  - As senhas-padrão que vêm no `netbox-docker` são **substituídas** por senhas geradas.
- **Validação**: `git status` não mostra `.env` em texto puro; `gitleaks detect` não encontra nada.

### [x] 1.7 NetBox: subir e criar o acesso 🤖 (24/10/2026)
```bash
mise run netbox:up
docker compose ps                    # todos "healthy" (a 1ª subida demora alguns minutos: migrations)
docker compose exec netbox /opt/netbox/netbox/manage.py createsuperuser
```
- Criar um **token de API** na interface (`http://127.0.0.1:8000`) e guardá-lo em `secrets/netbox.yaml` (sops).
- **Validação**: `curl -s -H "Authorization: Bearer <token>" http://127.0.0.1:8000/api/status/ | jq` retorna versão e status. (NetBox 4.6 usa tokens v2, `nbt_<chave>.<segredo>`, com `Bearer`; ao copiar da tela, não levar o prefixo `Bearer ` junto.)
- **Desfazer**: `docker compose down` (mantém os dados) ou `docker compose down -v` (**apaga** os dados)

### [x] 1.8 MySQL: compose do schema próprio 🤖 (24/10/2026)
`inventory/custom-db/compose.yaml`:
- Imagem `mysql:8.4.x` (versão LTS, com tag exata)
- Porta `127.0.0.1:3306:3306`, volume nomeado, limite de memória
- Senhas via `secrets/mysql.env` (sops), mesmo padrão do NetBox
- `schema/` montado em `/docker-entrypoint-initdb.d` (executado só na **primeira** subida)
- **Validação**: `docker compose exec mysql mysql -u root -p -e "SELECT VERSION();"`

### [ ] 1.9 Sessão de modelagem: seu schema 👤 + 🤖 (⏸ adiado em 24/10/2026: por ora só `schema/001_teste.sql`, uma tabela de teste; continua em `06-plano-implementacao-banco-de-dados.md`)
- **Você** desenha as tabelas: o que um inventário precisa guardar (hosts, IPs, funções, ambientes, relações).
- **Claude** revisa: chaves primárias e estrangeiras, tipos (como guardar IP no MySQL), índices, normalização, e compara com o modelo do NetBox.
- Resultado: `inventory/custom-db/schema/001_init.sql`, versionado.
- **Validação**: recriar o banco do zero (`down -v` + `up`) e o schema é aplicado sozinho.

### [x] 1.10 Backup e teste de restauração 🤖 (24/10/2026)
- Seguir `manuais/backup-e-recuperacao.md`: dump do Postgres e do MySQL em `~/backups/`.
- **Validação (obrigatória)**: restaurar o dump do NetBox num banco de teste e conferir os dados.

### [x] 1.11 Commit da fase 🤖 (24/10/2026)
- `git commit -m "feat(inventory): netbox e mysql com segredos via sops"`
- **Marco da fase 1**: inventário funcionando, reproduzível e com backup testado.

---

## Fase 2: virtualização e primeira VM com OpenTofu

Objetivo: VMs criadas e destruídas pelo OpenTofu e registradas automaticamente no NetBox.

### [x] 2.1 Instalar a pilha de virtualização 👤 (24/10/2026)
```bash
! sudo apt install -y qemu-system-x86 libvirt-daemon-system libvirt-clients virtinst virt-manager cpu-checker
! sudo usermod -aG libvirt,kvm $USER
```
- **Logout/login** de novo.
- **Validação**: `kvm-ok` ("KVM acceleration can be used") e `virsh -c qemu:///system list --all`

### [x] 2.2 Rede e armazenamento padrão do libvirt 🤖 (24/10/2026)
```bash
virsh net-list --all                          # a rede "default" (NAT, 192.168.122.0/24)
virsh net-start default; virsh net-autostart default
virsh pool-list --all                         # pool "default" em /var/lib/libvirt/images
```
- Se o pool não existir: `virsh pool-define-as default dir --target /var/lib/libvirt/images && virsh pool-start default && virsh pool-autostart default`
- **Validação**: `virsh net-info default` e `virsh pool-info default` mostram "Active: yes".

### [x] 2.3 Chave SSH do lab 🤖 (24/10/2026)
```bash
ssh-keygen -t ed25519 -f ~/.ssh/lab_ed25519 -C "infra-lab"
```
- Chave **separada** da sua chave pessoal: se vazar, o estrago fica restrito ao lab.

### [x] 2.4 Primeira VM **à mão** (para entender) 🤖 (25/10/2026)
Antes de automatizar, fazer uma vez manualmente:
- Baixar a imagem cloud do Ubuntu 24.04 e conferir o checksum (SHA256SUMS).
- Criar um `user-data` do cloud-init (usuário, chave SSH).
- `virt-install --import --cloud-init user-data=... --memory 1024 --vcpus 1 ...`
- Ver no `virt-manager`, entrar por SSH, olhar o que o cloud-init fez.
- **Destruir**: `virsh destroy` + `virsh undefine --remove-all-storage`.
- Objetivo: quando o OpenTofu fizer isso, você reconhece cada peça.

### [x] 2.5 Módulo OpenTofu de VM 🤖 (25/10/2026)
- `iac/tofu/modules/vm/`: volume base (imagem cloud), disco por VM, disco do cloud-init, a VM (`domain`) e a saída do IP.
- Provider `dmacvicar/libvirt` com versão fixada. ⚠️ Ele passou por uma reescrita grande, então os exemplos antigos da internet podem não valer: usar só a documentação **da versão fixada**.
- `iac/tofu/envs/dev/`: usa o módulo para criar `app01` e `db01`.
- `.terraform.lock.hcl` versionado.

### [x] 2.6 State criptografado 🤖 (25/10/2026)
- Bloco `encryption` do OpenTofu (recurso exclusivo dele) com `key_provider "pbkdf2"`; a senha vem de `secrets/tofu.env` (sops), carregada pela task do mise.
- State local em `envs/dev/` (no `.gitignore`), mas criptografado.
- **Validação**: abrir o `terraform.tfstate` → conteúdo ilegível; `tofu plan` continua funcionando.

### [x] 2.7 Plan, apply, destroy e repetir 🤖 (25/10/2026)
```bash
cd iac/tofu/envs/dev
tofu init && tofu validate
tofu plan -out=plan.tfplan && tofu show plan.tfplan     # revisar juntos
tofu apply plan.tfplan
ssh -i ~/.ssh/lab_ed25519 ubuntu@<ip-de-app01>
tofu destroy && tofu apply                              # teste de reprodutibilidade
```
- Seguir `manuais/mudancas-de-infra.md`.
- **Validação**: o segundo `tofu plan` após o apply mostra **"No changes"** (idempotência).

### [x] 2.8 Registrar as VMs no NetBox via OpenTofu 🤖 (25/10/2026)
- Provider `e-breuninger/netbox`: criar o *cluster type* "libvirt", o *cluster* "notebook" e, para cada VM, `netbox_virtual_machine` + interface + IP.
- Token do NetBox via sops.
- **Validação**: as VMs aparecem na interface do NetBox com IP; `tofu destroy` as **remove** do NetBox também.

### [x] 2.9 Commit da fase 🤖 (25/10/2026)
- **Marco da fase 2**: `tofu apply` cria VMs prontas e registradas; `tofu destroy` limpa tudo.

---

## Fase 3: Ansible, inventário próprio e CI

Objetivo: Ansible configurando as VMs a partir dos dois inventários, com o pipeline validando tudo.

### [x] 3.1 Ambiente do Ansible com uv 🤖 (25/10/2026)
```bash
cd iac/ansible
uv init --bare && uv add ansible-core==<X.Y.Z> pynetbox==<X.Y.Z> ansible-lint==<X.Y.Z> PyMySQL==<X.Y.Z>
uv run ansible-galaxy collection install -r requirements.yml   # netbox.netbox, community.general, community.sops (versões fixadas)
```
- `uv.lock` versionado: o ambiente Python inteiro fica reproduzível.
- **Validação**: `uv run ansible --version`

### [x] 3.2 Inventário dinâmico: NetBox 🤖 (25/10/2026)
- `inventories/netbox.yml` (plugin `netbox.netbox.nb_inventory`), com grupos por função ou tag; token pela variável de ambiente (sops).
- `ansible.cfg`: chave SSH do lab, usuário, sem verificação interativa de host no lab.
- **Validação**: `uv run ansible-inventory -i inventories/netbox.yml --graph` e `uv run ansible all -m ping`

### [x] 3.3 Primeira role e playbook 🤖 (25/10/2026)
- Role `base`: pacotes essenciais, fuso horário, atualizações automáticas de segurança, SSH endurecido (sem senha, sem root).
- `playbooks/site.yml`.
- **Validação**: `--check --diff` → aplicar → **segunda execução com `changed=0`** (idempotência).

### [ ] 3.4 Inventário próprio: MySQL 🤖 + 👤 (⏸ adiado em 25/10/2026, junto com o schema do 1.9; continua em `06-plano-implementacao-banco-de-dados.md`)
- Script Python (você escreve, Claude orienta) que:
  1. **Sincroniza**: lê as saídas do OpenTofu (`tofu output -json`) e grava as VMs no seu schema.
  2. **Inventário dinâmico**: lê o MySQL e gera o JSON que o Ansible entende (`--list`).
- **Validação**: `ansible-inventory --graph` com os dois inventários mostra os mesmos hosts.
- Comparação final: escrever em `docs/adr/` o que cada mundo exigiu (esforço, flexibilidade, manutenção).

### [x] 3.5 Linters no pre-commit 🤖 (25/10/2026)
- Adicionar `tflint`, `ansible-lint` e `yamllint`; `pre-commit autoupdate --freeze`.
- **Validação**: `pre-commit run --all-files` passa.

### [x] 3.6 GitHub 👤 + 🤖 (25/10/2026)
```bash
! gh auth login            # interativo, você executa (o gh vem do mise, passo 0.5)
gh repo create infra-lab --private --source . --push
```
- **Validação**: o repositório aparece privado no GitHub e o `git push` funciona.

### [x] 3.7 Pipeline de CI 🤖 (25/10/2026)
`.github/workflows/ci.yml`, rodando em todo PR:
- `tofu fmt -check`, `tofu init -backend=false` + `tofu validate`, `tflint`
- `ansible-lint`, `yamllint`
- `gitleaks`
- `trivy config` (más configurações em IaC e Dockerfiles)
- **Todas as actions fixadas pelo SHA** (`manuais/versoes-e-dependencias.md`)
- Limite conhecido: o CI do GitHub **não alcança** o libvirt do seu notebook, então `plan` e `apply` continuam locais. O CI faz só validação estática.
- **Validação**: `act pull_request` local passa → abrir um PR de teste → CI verde no GitHub.

### [x] 3.8 Fluxo de PR 🤖 (25/10/2026)
- Proteção da branch `main`: merge só via PR com CI verde.
- **Validação**: um push direto na `main` é recusado.

### [x] 3.9 Teste final: reconstrução do zero 🤖 + 👤 (25/10/2026)
Seguir "Recuperação do lab do zero" em `manuais/backup-e-recuperacao.md`: destruir VMs e containers → recriar tudo a partir do git, dos backups e da chave age.
- **Marco do setup inicial**: o lab inteiro renasce a partir do repositório. A partir daqui, as fases de observabilidade, IA e Kubernetes podem começar.

---

## Registro de execução

| Data | Passo | Observação / desvio / problema |
|---|---|---|
| 24/10/2026 | 0.1 | `! sudo ...` falhou ("a terminal is required to read the password"): comandos com sudo passam a ser rodados num terminal à parte |
| 24/10/2026 | 0.1 | apt travado pelo Gerenciador de Atualizações (instalação do VS Code parada na pergunta do repositório da Microsoft); destravou após responder. `vscode.sources` criado |
| 24/10/2026 | 0.3 | mise 2026.10.19; chave `24853EC9…7413A06D`. Backup do `.bashrc` em `~/.bashrc.bak-2026-10-24`. O shell do Claude Code não é interativo: lá, usar `mise exec` ou os shims |
| 24/10/2026 | 0.4 | Pastas vazias recebem `.gitkeep`. `.gitignore` ignora `*.env` exceto em `secrets/` (lá só entra o que estiver criptografado). Links do `SETUP.md` apontam para `infra-lab/docs/` |
| 24/10/2026 | 0.5 | Python 3.14.9 em vez do 3.15.1 (compatibilidade das bibliotecas). Demais: as estáveis do dia, via aqua (ver `mise.toml`) |
| 24/10/2026 | 0.6 | `.sops.yaml` cobre `secrets/*.yaml`, `*.json` e `*.env` (o plano usa dotenv no 1.6). Teste de ida e volta ok, inclusive descriptografando com a cópia do backup |
| 24/10/2026 | 0.7 | Extras: `check-merge-conflict` e hook local `sops-cifrado` (barra arquivo em `secrets/` sem cifrar). Fixadores de espaço não mexem em `secrets/`. gitleaks fixado no SHA da v8.30.1 à mão (o `autoupdate` pegou a v8.30.0, porque a tag v8.30.1 está fora da branch padrão). Testes: token falso, segredo em texto puro e `.tf` mal formatado foram bloqueados; arquivo cifrado passou |
| 24/10/2026 | 1.2 | Docker 29.9.2, containerd 2.4.2, buildx 0.38.1, compose 5.6.1 (repo `noble`); chave `9DC8…CD88` |
| 24/10/2026 | 1.3/1.4 | Validado com `sg docker` (sessão ainda sem logout): `hello-world` ok, container novo com `json-file` 10m × 3 |
| 24/10/2026 | 1.5 | Vendoring sem `.github/` e sem o `.gitignore` do upstream (ignorava o override). Corretores de espaço do pre-commit não mexem no código copiado (mantém idêntico ao upstream). A imagem `v4.6.5-5.0.2` será fixada no override (1.6); o compose do upstream usa a tag móvel `v4.6-5.0.2` |
| 24/10/2026 | 1.6 | **Desvio (mais seguro)**: em vez de decifrar para `env/*.env`, o `inventory/netbox/compose.sh` usa `sops exec-env` (segredos só em memória); `env_file: !reset []` no override, e o `env/` do upstream foi removido. Imagens com tag exata + digest (netbox v4.6.5-5.0.2, postgres 18.6-alpine3.24, valkey 9.1.2-alpine3.24). Memória: 1g / 512m / 384m / 128m / 128m (~2,1 GB). `GRANIAN_WORKERS=2`. Testes do upstream removidos da cópia (gitleaks pegou credenciais fixas de teste). `check-yaml --unsafe` para aceitar `!reset`. Tasks: `mise run netbox[:up|:down]` |
| 24/10/2026 | 1.7 | 1ª subida: migrações levaram ~6,5 min e o `up` desistiu pelo healthcheck (`start_period` 90s); bastou esperar e rodar `netbox:up` de novo para subir o worker. Memória em repouso: ~740 MB no total |
| 24/10/2026 | 1.7 | Superusuário `lab`; token v2 com escrita, sem validade, em `secrets/netbox.yaml`. A cópia da tela trouxe o prefixo `Bearer ` junto (403); removido via pipe sops. Leitura (HTTP 200) e escrita (tag criada/apagada) ok |
| 24/10/2026 | 1.8 | MySQL 8.4.13 (LTS) com digest; segredos via `inventory/custom-db/compose.sh` (mesmo padrão do NetBox). `performance_schema` desligado e buffer pool de 128M: ~190 MB em uso. Schema de verdade adiado (1.9); `001_teste.sql` cria `teste_hosts` com 2 linhas |
| 24/10/2026 | 1.10 | `mise run backup` / `backup:testar`. Dumps cifrados com age (mesma chave do sops), nome com hora. Restauração conferida (usuários, tokens, 770 migrações; `teste_hosts`) e teste negativo: uma linha a mais no banco real fez o teste falhar |
| 24/10/2026 | 2.1 | QEMU 8.2.2, libvirt 10.0.0, virtinst 4.1.0; `kvm-ok` ok. O reboot também trocou o kernel (6.14 → 7.0.0-38, atualização do Mint). Containers não voltam sozinhos após o boot (sem `restart:`); dados intactos, sobem com `mise run netbox:up` / `mysql:up` (NetBox em ~50 s) |
| 24/10/2026 | 2.2 | Rede `default` já vinha ativa e com autostart (instalação do libvirt). Pool `default` criado (`/var/lib/libvirt/images`, 70 GB livres); criação de volume sem sudo ok. Sem conflito de faixa com as redes do Docker (172.17–19.x) |
| 24/10/2026 | 2.3 | `~/.ssh/lab_ed25519` sem senha (uso pela automação; só abre as VMs locais) |
| 25/10/2026 | 2.4 | Imagem `release-20261017` (o arquivo agora se chama `ubuntu-24.04-server-cloudimg-amd64.img`), assinatura GPG `D2EB…7C81` e SHA256 ok; base no pool como `ubuntu-24.04-20261017.qcow2`. VM com IP em ~15 s, cloud-init ok, disco crescido, senha desativada, **internet ok** (o Docker não bloqueou o NAT do libvirt). Conceitos em `05-duvidas.md` §4 |
| 25/10/2026 | 2.5 | Provider `dmacvicar/libvirt` 0.9.9. **Desvio**: rede própria `lab-dev` (10.10.10.0/24, NAT) gerenciada pelo OpenTofu, com reserva de DHCP por MAC (MAC derivado do IP): IPs fixos conhecidos no plan (app01 .11, db01 .12). Imagem base gerenciada pelo OpenTofu a partir de `~/.cache/infra-lab/images/`, baixada e verificada por `targets/vm-images/ubuntu-24.04.sh` (GPG + SHA256 fixado no repositório). **Problema**: discos `type='volume'` → "Permission denied" na imagem base (o virt-aa-helper do AppArmor não segue o backing file desse tipo); resolvido com discos `type='file'` (caminho). Mudança no cloud-init recria disco e VM (`replace_triggered_by`). Wrapper `iac/tofu/tofu.sh` / `mise run tofu dev <cmd>` |
| 25/10/2026 | 2.6 | Cifragem ativa desde o primeiro apply (`enforced` para state e planos); senha em `secrets/tofu.env`. Sem a senha: o tofu não roda; com senha errada: "decryption failed" |
| 25/10/2026 | 2.7 | apply → "No changes"; destroy (10 recursos) → apply em ~11 s → "No changes"; SSH e cloud-init ok nas duas VMs. Uma alteração no lugar de um domínio deu "Provider produced inconsistent result" (VM criada desligada no diagnóstico); a 2ª execução convergiu. Atenção a esse bug do provider em updates de domínio |
| 25/10/2026 | 2.8 | Provider `e-breuninger/netbox` 5.8.0 (usa `Bearer` para tokens `nbt_`). Registra cluster type `libvirt`, cluster `notebook`, prefixo 10.10.10.0/24, VMs com vCPU/memória/disco, interface `enp1s0`, MAC (objeto próprio no NetBox 4.6), IP primário e tags `opentofu` + `role-app`/`role-db` (para os grupos do Ansible). destroy removeu tudo do NetBox (26 recursos); apply recriou; "No changes". `mise run backup` passou a copiar o state (já cifrado) |
| 25/10/2026 | 3.1 | ansible-core 2.21.5, ansible-lint 26.10.1, pynetbox 7.9.0, yamllint 1.38.0, pytz 2026.5 (exigido pela coleção netbox.netbox e não declarado) em `iac/ansible/` (uv, Python 3.14.9). Coleções netbox.netbox 3.23.1 e community.general 13.5.0 em `iac/ansible/collections/` (ignorado). Wrapper `iac/ansible/run.sh` / `mise run ansible <cmd>` |
| 25/10/2026 | 3.2 | `nb_inventory` com token `Bearer`; só VMs ativas do cluster `notebook`; grupos `role_app`/`role_db` a partir das tags. `ansible_host` vem do IP primário (um `compose` manual sobrescrevia com o objeto inteiro) |
| 25/10/2026 | 3.3 | Role `base`: pacotes, fuso UTC, `20auto-upgrades`, drop-in `10-lab.conf` do sshd (validado com `sshd -t`). 2ª execução `changed=0`; root recusado, chave ok |
| 25/10/2026 | 3.5 | tflint (preset `recommended`, só em `iac/tofu/`), yamllint (`.yamllint.yaml`, ignora a cópia do netbox-docker e `secrets/`) e ansible-lint (perfil `production`). `tofu fmt` também restrito a `iac/tofu/` (as coleções do Ansible trazem `.tf` de teste). Os três testados com erros de propósito |
| 25/10/2026 | 3.6 | `Allanfers/infra-lab` privado. Antes do push: gitleaks no histórico inteiro (15 commits) e conferência de que todo arquivo de `secrets/`, em todas as versões, está cifrado |
| 25/10/2026 | 3.7 | `.github/workflows/ci.yml`: mise-action instala as versões do `mise.toml` → pre-commit `--all-files`, `tofu validate`, gitleaks no histórico, `trivy config`. Trivy 0.76.1 via mise (sem a trivy-action, alvo do ataque de 03/2026). Actions por SHA: checkout v7.0.1, mise-action v5.2.0 (a v5.2.3 tinha 1 dia: regra de esperar ≥ 7 dias). `act` local verde. A chave **pública** do lab passou a ser versionada (`iac/tofu/chaves/`): sem ela o `file()` falhava no CI |
| 25/10/2026 | 3.8 | Sem proteção de branch (GitHub Free, repo privado): hook `no-commit-to-branch` recusa commit na `main` no notebook (pulado no CI); merge só via PR com CI verde (`gh pr merge --rebase`) |
| 25/10/2026 | 3.9 | Desastre simulado: VMs, discos e rede apagados direto no libvirt; containers com `down -v`; chave age e cache da imagem retirados. Recuperação num clone novo do GitHub: chave do `senhas-lab`, dumps, state do backup, imagem baixada de novo. Plano recriou só as 8 peças do libvirt; NetBox (IDs inclusive), MySQL e outputs idênticos ao retrato de antes; Ansible `changed=0` na 2ª execução. Detalhe aprendido: restaurar o Postgres **antes** de subir o NetBox. Chave SSH do lab passou a ter cópia em `senhas-lab`. O provider libvirt não é assinado no registry do OpenTofu (só o hash do lock file o protege) |
| 24/10/2026 | revisão | `tree` e `jq` na validação do 0.1; `gh` adicionado ao `mise.toml` (0.5), antes só citado no 3.6 |

### ❓ Dúvidas
Ver [`05-duvidas.md`](05-duvidas.md).

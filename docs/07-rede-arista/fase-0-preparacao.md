# Fase 0: preparação (containerlab, imagem cEOS e medições)

> Primeira fase da entrada dos switches Arista no lab: instalar o containerlab na versão fixada, importar a imagem cEOS-lab e medir a RAM real antes de mudar qualquer coisa. Destino: `docs/07-rede-arista/fase-0-preparacao.md`. Conceitos em `docs/fundamentos_para_estudo/equipamentos-de-rede.md`; decisões DR1–DR17 em `docs/07-plano-implementacao-rede-arista.md`.

---

## 1. Resumo da fase

| Item | Valor |
|---|---|
| Objetivo | Ferramentas e imagem prontas, versões registradas, consumo de RAM de um cEOS medido no próprio notebook |
| Muda o lab? | Não. Nenhuma VM, rede libvirt ou serviço existente é alterado |
| Pré-requisitos | Docker funcionando (o mesmo do NetBox); conta em arista.com |
| Decisões aplicadas | DR7 (`targets/network/`), DR8 (cEOS ≥ 4.32.0F, recomendado 4.36.xF), DR9 (pacote `.deb` fixado) |
| Branch | `feat/rede-fase-0` |
| Tempo estimado | 30–45 min (a maior parte é download) |

### 1.1 O que entra no repositório

```
targets/network/
├── README.md               # o que é esta pasta e como usar (Fases 0–3)
├── versoes.env             # versões e hashes fixados (sem segredo)
├── preparar.sh             # caminho automatizado desta fase (seção 3)
└── teste/
    └── teste.clab.yml      # lab de um nó só, para o teste de fumaça
.gitignore                  # + clab-*/ e *.tar.xz
docs/manuais/versoes-e-dependencias.md   # + containerlab e cEOS
```

### 1.2 Aviso: não use o script `containerlab.dev/setup`

O script de instalação rápida do containerlab também instala o Docker, numa versão que ele mesmo fixa (27.5.1 no script publicado). No lab o Docker já existe e roda o NetBox; rodar esse script trocaria a versão do Docker por baixo do NetBox. Instale **só o containerlab**, pelo pacote `.deb` da release (passo 2.5).

---

## 2. Seção A: passo a passo explicativo

### 2.1 Medir a linha de base de RAM

**Por quê:** a RAM é a restrição principal do lab. Medir antes permite comparar depois e decidir se o MySQL precisa ficar desligado durante os estudos de rede.

Suba o que normalmente fica ligado (NetBox, MySQL, VMs) e rode:

```bash
free -h
docker stats --no-stream --format 'table {{.Name}}\t{{.MemUsage}}'
virsh -c qemu:///system dominfo app01 | grep -i 'memory'
virsh -c qemu:///system dominfo db01  | grep -i 'memory'
```

| Comando | O que mostra | O que anotar |
|---|---|---|
| `free -h` | Memória total, usada, em cache e **disponível** do notebook | `used` e `available` |
| `docker stats --no-stream` | Uso de memória de cada container agora | Soma do NetBox (app, worker, Postgres, Valkey) e do MySQL |
| `virsh dominfo` | Memória máxima e usada de cada VM | `Max memory` e `Used memory` |

**Saída esperada:** `available` é o número que importa. Anote no Registro de execução (seção 7).

### 2.2 Confirmar cgroups v2

**Por quê:** o cEOS anterior ao 4.32.0F só sobe com cgroups v1. O Mint 22.3 usa v2.

```bash
stat -fc %T /sys/fs/cgroup
```

**Saída esperada:** `cgroup2fs`. Isso confirma que a imagem precisa ser 4.32.0F ou mais nova (DR8).

### 2.3 Baixar a imagem cEOS-lab

**Por quê:** a Arista não publica o cEOS num registry público; o download exige login.

1. Crie a conta em arista.com e entre em **Support → Software Download**.
2. Em **cEOS-lab**, escolha o trem **4.36** e o release mais recente com sufixo **F**.
3. Baixe o arquivo **`cEOS64-lab-<versão>.tar.xz`** (a variante 64 bits).
4. Guarde **fora do repositório**, por exemplo em `~/imagens/arista/`.

Calcule o hash e anote:

```bash
cd ~/imagens/arista
sha256sum cEOS64-lab-<versão>.tar.xz
```

Se a página de download mostrar um checksum, compare com ele. Se não mostrar, o hash anotado passa a ser a referência do lab: qualquer download futuro com hash diferente é um arquivo diferente.

### 2.4 Importar a imagem no Docker

```bash
docker import ~/imagens/arista/cEOS64-lab-<versão>.tar.xz ceos:<versão>
```

**O que acontece:** `docker import` cria uma imagem a partir de um arquivo com o sistema de arquivos completo (*rootfs*). Diferente de `docker load`, ele não traz metadados como comando de entrada ou variáveis de ambiente. É por isso que o containerlab, pelo kind `arista_ceos`, fornece o comando `/sbin/init` e as variáveis (`CEOS=1`, `EOS_PLATFORM=ceoslab`, `INTFTYPE=eth`, …) na hora de subir o container.

Confira:

```bash
docker image ls ceos
docker image inspect --format '{{.Id}}  {{.Size}}' ceos:<versão>
```

**Saída esperada:** uma linha `ceos  <versão>` e o ID da imagem (`sha256:…`). Anote o ID: como a imagem não veio de um registry, não existe digest de registry para fixar. O par **hash do `.tar.xz` + ID da imagem** cumpre esse papel no lab.

### 2.5 Instalar o containerlab na versão fixada

**Versão:** a mais recente em 01/11/2026 é a **v0.82.0** (publicada em 23/10/2026). Antes de baixar, confira em https://github.com/srl-labs/containerlab/releases se saiu um patch 0.82.x; se sair, use-o e atualize o hash.

**Baixar e conferir** (sem sudo):

```bash
V=0.82.0
cd /tmp
curl -fsSLO "https://github.com/srl-labs/containerlab/releases/download/v${V}/containerlab_${V}_linux_amd64.deb"
curl -fsSLO "https://github.com/srl-labs/containerlab/releases/download/v${V}/checksums.txt"
sha256sum --ignore-missing -c checksums.txt
```

**Saída esperada:** `containerlab_0.82.0_linux_amd64.deb: OK`. Para a v0.82.0, o hash publicado na página da release é `770e18f19ef75732eb9f4e362541f509abb2b6eeadde2d5c98140190b19b519a`. Confira também contra a página: o `checksums.txt` vem da mesma origem que o `.deb`, então só ele não protege contra uma origem comprometida.

**Instalar** (sudo, **em terminal separado**):

```bash
sudo apt install /tmp/containerlab_0.82.0_linux_amd64.deb
```

**O que o pacote faz na instalação** (script de pós-instalação):

| Ação | Efeito |
|---|---|
| `chmod 4755 /usr/bin/containerlab` | Bit **setuid**: o binário roda como root mesmo chamado por usuário comum |
| Cria o grupo `clab_admins` | Só membros do grupo podem usar as ações privilegiadas |
| Adiciona o usuário que chamou o `sudo` ao grupo | Você passa a poder usar o containerlab sem sudo |

**Ativar o grupo na sessão atual:**

```bash
newgrp clab_admins      # ou saia e entre de novo na sessão gráfica
groups                  # deve listar clab_admins
ls -l "$(command -v containerlab)"
containerlab version
```

**Saída esperada:** permissões `-rwsr-xr-x root root` (o `s` é o setuid) e `version: 0.82.0`.

**Atualização:** o pacote foi instalado de um arquivo local, sem repositório apt. Por isso ele não é atualizado sozinho pelo `apt upgrade`. Não use `containerlab version upgrade`: atualizar passa a ser trocar a versão em `versoes.env` e repetir este passo, com PR.

### 2.6 Teste de fumaça: um cEOS sozinho

**Por quê:** confirma que imagem, containerlab e Docker funcionam juntos e mede a RAM real de um nó, antes de qualquer mudança no lab.

Crie `targets/network/teste/teste.clab.yml`:

```yaml
# Teste de fumaça da Fase 0: um cEOS com a configuração padrão do containerlab.
name: teste
topology:
  nodes:
    ceos:
      kind: arista_ceos
      image: ceos:<versão>
```

Suba (sem sudo, se o passo 2.5 deu certo):

```bash
cd targets/network/teste
containerlab deploy -t teste.clab.yml
```

**O que acontece:** o containerlab cria a rede de gerência padrão (`172.20.20.0/24`), sobe o container `clab-teste-ceos`, gera a configuração a partir do template e cria o diretório `clab-teste/`.

**Saída esperada:** uma tabela com o nó `clab-teste-ceos`, kind `arista_ceos`, estado `running` e um IPv4 em `172.20.20.0/24`.

Espere 1 a 2 minutos (o EOS leva um tempo para subir todos os agentes) e entre na CLI:

```bash
docker exec -it clab-teste-ceos Cli
```

Dentro da CLI:

```
show version
show interfaces status
show management api http-commands
exit
```

| Comando | O que confirmar |
|---|---|
| `show version` | A versão do EOS bate com a imagem importada |
| `show interfaces status` | `Management0` presente |
| `show management api http-commands` | eAPI habilitada (`Enabled: Yes`) |

**Meça a RAM do nó** (o dado mais importante da fase):

```bash
docker stats --no-stream clab-teste-ceos
free -h
```

Anote o `MEM USAGE` do container. Multiplicado por 2, é o acréscimo esperado na Fase 2.

**Derrube e limpe:**

```bash
containerlab destroy -t teste.clab.yml --cleanup
```

`--cleanup` remove também o diretório `clab-teste/`. **[verificar]** o nome da opção com `containerlab destroy --help` na versão instalada.

### 2.7 Registrar versões e ignorar artefatos

`targets/network/versoes.env` (sem segredo, vai para o git):

```bash
# Versões fixadas do lab de rede. Atualizar = trocar aqui + PR.
CLAB_VERSAO=0.82.0
CLAB_DEB_SHA256=770e18f19ef75732eb9f4e362541f509abb2b6eeadde2d5c98140190b19b519a
CEOS_VERSAO=<versão>                       # ex.: 4.36.2F
CEOS_ARQUIVO=cEOS64-lab-<versão>.tar.xz
CEOS_SHA256=<hash anotado no passo 2.3>
CEOS_IMAGEM_ID=<ID anotado no passo 2.4>
CEOS_DIR="${HOME}/imagens/arista"
```

Acrescente ao `.gitignore`:

```
# containerlab: diretórios de lab (flash dos nós, certificados TLS com chave privada, inventário gerado)
targets/network/**/clab-*/
# imagens baixadas da Arista
*.tar.xz
```

Registre no `docs/manuais/versoes-e-dependencias.md` uma linha para o containerlab e outra para o cEOS, com versão, hash e data, no mesmo formato das outras ferramentas.

---

## 3. Seção B: caminho automatizado

Duas etapas não têm como ser automatizadas: o **download na Arista** (exige login) e a **instalação do pacote** (exige sudo). O script cuida de todo o resto e para com uma mensagem clara quando precisa de você.

### 3.1 `targets/network/preparar.sh`

```bash
#!/usr/bin/env bash
# Fase 0 do lab de rede: valida pré-requisitos, importa a imagem cEOS,
# baixa e confere o pacote do containerlab e roda o teste de fumaça.
# Não executa sudo: quando precisa, imprime o comando para rodar em terminal separado.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=/dev/null
source "${DIR}/versoes.env"

ok()   { printf '  [ok] %s\n' "$*"; }
falha(){ printf '  [FALHA] %s\n' "$*" >&2; exit 1; }

echo "1. cgroups"
[[ "$(stat -fc %T /sys/fs/cgroup)" == "cgroup2fs" ]] && ok "cgroups v2" || falha "cgroups v2 não detectado"

echo "2. Docker"
docker info >/dev/null 2>&1 && ok "docker responde" || falha "docker não responde"

echo "3. Imagem cEOS ${CEOS_VERSAO}"
if docker image inspect "ceos:${CEOS_VERSAO}" >/dev/null 2>&1; then
  ok "imagem já importada"
else
  arquivo="${CEOS_DIR}/${CEOS_ARQUIVO}"
  [[ -f "$arquivo" ]] || falha "baixe ${CEOS_ARQUIVO} em arista.com e salve em ${CEOS_DIR}"
  echo "${CEOS_SHA256}  ${arquivo}" | sha256sum -c --quiet || falha "hash do ${CEOS_ARQUIVO} não confere"
  docker import "$arquivo" "ceos:${CEOS_VERSAO}" >/dev/null
  ok "imagem importada como ceos:${CEOS_VERSAO}"
fi
id_atual="$(docker image inspect --format '{{.Id}}' "ceos:${CEOS_VERSAO}")"
[[ -z "${CEOS_IMAGEM_ID}" || "$id_atual" == "${CEOS_IMAGEM_ID}" ]] \
  && ok "ID da imagem: ${id_atual}" \
  || falha "ID da imagem (${id_atual}) difere do registrado em versoes.env"

echo "4. containerlab ${CLAB_VERSAO}"
if command -v containerlab >/dev/null && containerlab version | grep -q "${CLAB_VERSAO}"; then
  ok "containerlab ${CLAB_VERSAO} instalado"
else
  deb="/tmp/containerlab_${CLAB_VERSAO}_linux_amd64.deb"
  [[ -f "$deb" ]] || curl -fsSL -o "$deb" \
    "https://github.com/srl-labs/containerlab/releases/download/v${CLAB_VERSAO}/containerlab_${CLAB_VERSAO}_linux_amd64.deb"
  echo "${CLAB_DEB_SHA256}  ${deb}" | sha256sum -c --quiet || falha "hash do pacote do containerlab não confere"
  ok "pacote baixado e conferido"
  echo
  echo "  Rode num terminal separado e depois execute este script de novo:"
  echo "    sudo apt install ${deb} && newgrp clab_admins"
  exit 0
fi
id -nG | tr ' ' '\n' | grep -qx clab_admins && ok "usuário no grupo clab_admins" \
  || falha "usuário fora do grupo clab_admins: rode 'newgrp clab_admins' ou saia e entre na sessão"

echo "5. Teste de fumaça"
cd "${DIR}/teste"
export CEOS_VERSAO
containerlab deploy -t teste.clab.yml >/dev/null
echo "  aguardando o EOS subir (até 3 min)..."
for _ in $(seq 1 36); do
  if docker exec clab-teste-ceos Cli -p 15 -c "show version" >/dev/null 2>&1; then break; fi
  sleep 5
done
docker exec clab-teste-ceos Cli -p 15 -c "show version" | grep -i "software image version" || falha "EOS não respondeu"
docker stats --no-stream --format '  RAM do nó: {{.MemUsage}}' clab-teste-ceos
containerlab destroy -t teste.clab.yml --cleanup >/dev/null
ok "teste de fumaça concluído e lab removido"
```

Pontos a conferir na primeira execução:

- **[verificar]** `Cli -p 15 -c "<comando>"` (CLI não interativa no nível de privilégio 15) na versão do cEOS. Se não funcionar, use `docker exec -it clab-teste-ceos Cli` e rode à mão.
- **[verificar]** se o containerlab expande variáveis de ambiente no arquivo de topologia. Se expandir, o `teste.clab.yml` pode usar `image: ceos:${CEOS_VERSAO}` e deixa de ter versão escrita à mão. Se não expandir, mantenha a versão literal no YAML.

### 3.2 Task do mise

```toml
[tasks."rede:preparar"]
description = "Fase 0 do lab de rede: valida, importa a imagem cEOS, confere o containerlab e roda o teste de fumaça"
run = "targets/network/preparar.sh"
```

### 3.3 Uso

```bash
mise run rede:preparar        # 1ª vez: importa a imagem e para no passo da instalação
# terminal separado: sudo apt install /tmp/containerlab_0.82.0_linux_amd64.deb && newgrp clab_admins
mise run rede:preparar        # 2ª vez: confere tudo e roda o teste de fumaça
```

O script é idempotente: rodar de novo com tudo pronto só confere e repete o teste de fumaça.

---

## 4. Critério de aceite

- [ ] `stat -fc %T /sys/fs/cgroup` → `cgroup2fs`
- [ ] `docker image ls ceos` mostra `ceos:<versão>`, com ID igual ao registrado
- [ ] `containerlab version` → `0.82.0`; usuário em `clab_admins`; deploy funciona sem sudo
- [ ] Teste de fumaça: `show version` respondeu; RAM do nó anotada
- [ ] `versoes.env`, `.gitignore` e manual de versões atualizados; CI verde

---

## 5. Como desfazer

| O que desfazer | Comando |
|---|---|
| Lab de teste esquecido no ar | `cd targets/network/teste && containerlab destroy -t teste.clab.yml --cleanup` |
| Imagem cEOS | `docker image rm ceos:<versão>` |
| containerlab (terminal separado) | `sudo apt remove containerlab` |
| Grupo `clab_admins` (terminal separado, opcional) | `sudo groupdel clab_admins` |
| Rede de gerência padrão que sobrar | `docker network ls` e `docker network rm clab` se existir |

---

## 6. Problemas comuns

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| `permission denied` no `containerlab deploy` | Sessão ainda sem o grupo `clab_admins` | `newgrp clab_admins` ou sair e entrar na sessão |
| Container sobe e reinicia em loop | Imagem anterior ao 4.32.0F com cgroups v2 | Usar versão ≥ 4.32.0F (DR8) |
| `show version` não responde | EOS ainda subindo | Esperar 1–2 min; `docker logs clab-teste-ceos` mostra o progresso |
| Rede `172.20.20.0/24` conflita | Outra rede do host usa a faixa | Não deve acontecer no lab; na Fase 2 a gerência passa a `10.10.20.0/24` |
| `docker import` falha com espaço em disco | A imagem descompactada ocupa alguns GB | `df -h /var/lib/docker` |

---

## 7. Registro de execução

| Data | Passo | Resultado | Observações |
|---|---|---|---|
| | 2.1 | | `used` = … · `available` = … · NetBox+MySQL = … |
| | 2.3 | | versão = … · sha256 = … |
| | 2.4 | | ID da imagem = … |
| | 2.5 | | containerlab = … |
| | 2.6 | | RAM de 1 cEOS = … |

---

## 8. Fontes

- containerlab, instalação (pacote, versão específica, operação sem sudo): https://containerlab.dev/install/
- containerlab, script `setup` (instala Docker em versão fixada): https://containerlab.dev/setup
- containerlab, releases (v0.82.0, 23/10/2026, hashes dos pacotes): https://github.com/srl-labs/containerlab/releases/
- Script de pós-instalação do pacote (setuid e grupo `clab_admins`), espelho no Gemfury: https://gemfury.com/netdevops/alpine:containerlab/-/content/.post-install
- containerlab, kind Arista cEOS (download, `docker import`, cgroups, variáveis do container): https://containerlab.dev/manual/kinds/ceos/
- Arista, Software Download: https://www.arista.com/en/support/software-download

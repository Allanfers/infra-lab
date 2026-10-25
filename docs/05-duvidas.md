# Dúvidas

> Escreva as perguntas embaixo de cada tópico, do jeito que vierem. Depois peça ao Claude para responder com base neste arquivo.
> As respostas entram aqui mesmo, logo abaixo de cada pergunta.

## 1. Git: commits, hooks e CI

Contexto: passos 0.7 (pre-commit) e 0.8 (primeiro commit) e, mais adiante, 3.7 (CI). Material: `manuais/git-e-commits.md`.

- [ ]

## 2. Senhas e segredos

Contexto: passo 0.6 (age + sops) e, mais adiante, 1.6 (segredos do NetBox). Material: `manuais/segredos.md`.

Respondido em [`fundamentos_para_estudo/01-chaves-e-segredos.md`](fundamentos_para_estudo/01-chaves-e-segredos.md) (25/10/2026).

## 3. Docker: por que subir os containers com `mise run`

Contexto: passos 1.6 a 1.8. Arquivos: `inventory/netbox/compose.sh`, `inventory/custom-db/compose.sh`, `mise.toml`.

- [x] **Por que a subida dos containers é por `mise run` e não por comandos `docker`?** (24/10/2026)

  **Resposta.** Por baixo são comandos do Docker: `mise run netbox:up` termina em `docker compose up -d`. As camadas a mais existem por causa dos segredos.

  **As senhas não ficam em arquivo.** O `docker-compose.override.yml` só referencia variáveis de ambiente:
  ```yaml
  DB_PASSWORD: ${DB_PASSWORD:?use ./compose.sh ou mise run netbox}
  ```
  O `docker compose` substitui `${DB_PASSWORD}` pelo valor da variável no shell; com `:?`, se ela não existir, o comando para com erro. As senhas reais estão só em `secrets/netbox.env`, cifradas. Por isso `docker compose up -d` direto na pasta falha de propósito (sem isso, o NetBox subiria com senha vazia):
  ```
  required variable DB_PASSWORD is missing a value: use ./compose.sh ou mise run netbox
  ```

  **O caminho completo:**
  ```
  mise run netbox:up
    └─ inventory/netbox/compose.sh up -d
         └─ sops exec-env ../../secrets/netbox.env "docker compose up -d"
              └─ docker compose up -d     (com DB_PASSWORD etc. no ambiente)
  ```

  | Camada | O que faz |
  |---|---|
  | `sops exec-env` | Decifra o arquivo **em memória**, cria as variáveis de ambiente **só para o processo filho** e executa o comando. Quando ele termina, as variáveis deixam de existir. O sops não grava nada em disco; o Docker, sim, guarda as variáveis na configuração do container (`docker inspect`; ver `fundamentos_para_estudo/01-chaves-e-segredos.md` §6.1) |
  | `compose.sh` | Entra na pasta certa e monta o comando do `sops` com os argumentos recebidos, para não repetir o caminho do arquivo de segredos |
  | `mise run` | Usa o `sops` na versão fixada do `mise.toml`, roda a partir da raiz do repositório e lista os comandos disponíveis (`mise tasks ls`) |

  **No dia a dia.** Equivalentes:
  ```bash
  mise run netbox:up                      # pela task
  mise run netbox up -d                   # task genérica + argumentos do compose
  inventory/netbox/compose.sh up -d       # o script direto, sem o mise
  ```
  Comandos que **não leem o arquivo do compose** dispensam o wrapper:
  ```bash
  docker ps
  docker logs -f netbox-netbox-1
  docker exec -it netbox-netbox-1 bash
  docker stats
  ```
  Comandos do **`docker compose`** (inclusive `ps`, `logs`, `down`) leem o arquivo e precisam das variáveis, então passam pelo wrapper:
  ```bash
  mise run netbox ps
  mise run netbox logs -f netbox
  mise run netbox:down
  ```
  O MySQL segue o mesmo padrão: `mise run mysql:up`, `mise run mysql ps`, `mise run mysql:down`.

  **Alternativa descartada.** O plano original decifrava as senhas para `env/*.env` (ignorados pelo git), e qualquer `docker compose` funcionaria direto. Mais simples, mas deixava as senhas **em texto puro no disco** o tempo todo, ao alcance de backups da pasta, sincronização na nuvem ou qualquer programa que lesse o diretório. Com `sops exec-env` elas só existem decifradas durante o comando; o custo é lembrar de usar `mise run` para o compose.

  **Após um reboot** os containers não voltam sozinhos (o compose não define `restart:`): o lab só ocupa RAM quando você sobe os serviços. Os dados ficam nos volumes do Docker e não se perdem.

## 4. VMs: cloud-init e onde fica a definição de uma VM

Contexto: passo 2.4 (primeira VM à mão). Prática: passos 2.5 a 2.8 (OpenTofu).

- [x] **O que é o cloud-init e o que ele fez na VM de teste?** (25/10/2026)

  **O problema.** A imagem cloud do Ubuntu é genérica, o mesmo arquivo para todos: não tem hostname, não tem usuário com chave SSH (não há como entrar) e tem uma partição de 3,5 GB, qualquer que seja o disco dado à VM. A configuração própria de cada VM precisa ser aplicada no primeiro boot, de dentro da VM.

  **O que é.** Um programa que já vem instalado na imagem e roda durante o boot: (1) procura a configuração desta VM numa **fonte de dados** (*datasource*), (2) aplica, (3) registra que aplicou, para não repetir nos boots seguintes. É o mesmo mecanismo da AWS, Azure, GCP e OpenStack; muda só a fonte de dados.

  **Fonte de dados: NoCloud.** Sem nuvem, a configuração chega num **disco**: um ISO com rótulo `cidata`, conectado como CD-ROM (`/dev/sr0`). O `virt-install --cloud-init` gerou esse ISO; no OpenTofu, um recurso do provider libvirt faz o mesmo. Nas nuvens públicas a fonte é um serviço HTTP interno (`169.254.169.254`); o conteúdo do `user-data` é o mesmo.

  **Os arquivos.**
  - **`meta-data`**: identidade da instância. O `instance-id` decide se o boot é de uma instância nova: se mudou, o cloud-init aplica tudo de novo; se é igual, pula as tarefas de execução única.
  - **`user-data`**: o que fazer. Começa obrigatoriamente com `#cloud-config` (formato declarativo; um arquivo começando com `#!` seria tratado como script).
  - **`network-config`** (opcional): sem ele, DHCP na primeira placa de rede.

  | Linha do `user-data` | Efeito |
  |---|---|
  | `hostname: teste01` | Grava `/etc/hostname` e aplica o nome |
  | `users:` | Cria o usuário; quando presente, substitui o usuário padrão da imagem |
  | `sudo: ALL=(ALL) NOPASSWD:ALL` | Regra em `/etc/sudoers.d/`: sudo sem senha (o usuário nem tem senha) |
  | `ssh_authorized_keys` | Grava a chave **pública** em `~/.ssh/authorized_keys` |
  | `ssh_pwauth: false` | `PasswordAuthentication no` no `sshd`: só entra quem tem a chave |

  **O que ele faz por padrão, sem pedirmos.**

  | Módulo | Efeito |
  |---|---|
  | `growpart` + `resizefs` | Cresce partição e sistema de arquivos para o disco inteiro (3,5 GB → 10 GB) |
  | `ssh` | Gera **chaves de host novas**. Sem isso, toda VM da mesma imagem teria a mesma identidade SSH |
  | `seed_random` | Alimenta o gerador de números aleatórios (chaves realmente aleatórias) |
  | `set_hostname`, `update_etc_hosts` | Aplicam o hostname e ajustam `/etc/hosts` |

  **Estágios do boot** (serviços do systemd):

  | Estágio | Quando | O que faz |
  |---|---|---|
  | local | Antes da rede | Acha a fonte de dados local e prepara a rede |
  | network | Logo após a rede subir | Processa o `user-data`, chaves SSH, crescimento do disco |
  | config | Depois | Configurações do sistema (`ssh_pwauth`, locale, apt) |
  | final | Fim do boot | Pacotes e scripts do usuário (`runcmd`) |

  **Como ele lembra o que fez.** Em `/var/lib/cloud/instance/` (cópia do `user-data` recebido) e `/var/lib/cloud/instance/sem/` (um marcador por módulo executado). Consequência: **mudar o `user-data` de uma VM existente não tem efeito no próximo boot**; é preciso outro `instance-id` ou recriar a VM. Por isso o OpenTofu **recria a VM** quando o cloud-init muda.

  **Investigar problemas** (dentro da VM):
  ```bash
  cloud-init status --long                  # terminou? houve erro?
  sudo cat /var/log/cloud-init.log          # log detalhado, módulo por módulo
  sudo cat /var/log/cloud-init-output.log   # saída dos comandos executados
  sudo cloud-init query userdata            # o user-data que ele realmente recebeu
  cloud-init schema --system                # valida a sintaxe do user-data recebido
  ```

  **Papel no lab.** O cloud-init faz **o mínimo para a automação entrar** (hostname, usuário, chave, rede), uma vez. O Ansible (fase 3) faz **toda a configuração**, de forma repetível e idempotente. O cloud-init fica pequeno de propósito: o que ele faz só roda uma vez, não se corrige sem recriar a VM, e os erros só aparecem nos logs de dentro da VM.

- [x] **Onde fica a definição de uma VM criada à mão?** (25/10/2026)

  **Resposta.** Espalhada, e fora do repositório:

  | Peça | Onde | Quem cria |
  |---|---|---|
  | `user-data`, `meta-data` | Onde você os escreveu | Você |
  | ISO do cloud-init | `/var/lib/libvirt/boot/` | `virt-install` |
  | **Definição da VM** (XML: memória, vCPU, discos, rede, MAC) | `/etc/libvirt/qemu/<nome>.xml` (só root; ler com `virsh dumpxml <nome>`) | `virt-install`, preenchendo padrões a partir das opções |
  | Imagem base | Pool `default` (`/var/lib/libvirt/images/`) | `virsh vol-upload` |
  | Disco da VM | Mesmo pool; guarda só as diferenças em relação à base (*backing file*) | `virsh vol-create-as --backing-vol` |

  A definição real da VM vive no **estado interno do libvirt**, gerada por um comando que não ficou registrado em lugar nenhum. Para recriar a mesma VM, é preciso lembrar das opções exatas. É o problema que o OpenTofu resolve: a definição passa a viver **no repositório**, como código, e o `tofu apply` cria exatamente aquilo.

  **As peças, na ordem em que são montadas** (manualmente ou pelo OpenTofu):
  1. **Imagem base verificada**: a assinatura GPG prova que a Canonical publicou a lista de checksums; o SHA256 prova que o arquivo baixado é o da lista.
  2. **Volume base no pool**: a imagem, usada só para leitura.
  3. **Disco da VM**: qcow2 com a base como *backing file*. Nasce com poucos KB e só cresce com o que a VM escreve; várias VMs compartilham a mesma base.
  4. **Disco do cloud-init**: ISO `cidata` com `user-data` e `meta-data`.
  5. **Domínio** (a VM): CPU, memória, os dois discos e a placa de rede na rede `default`.
  6. **IP**: entregue pelo DHCP da rede `default` do libvirt; consultado com `virsh domifaddr <nome> --source lease`.

  Destruir com `virsh undefine --remove-all-storage` apaga os discos **conectados** à VM (disco próprio e ISO), não a imagem base, que só é usada como *backing file*.

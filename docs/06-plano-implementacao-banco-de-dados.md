# Plano de implementação: banco de dados (inventário próprio no MySQL)

> Continua os passos 1.9 (modelagem do schema) e 3.4 (inventário próprio) de `04-plano-implantacao.md`, adiados no setup inicial.
> Conceitos: `01-fundamentos.md` (seção "Os dois mundos: NetBox × schema próprio"). Segredos e wrappers: `fundamentos_para_estudo/01-chaves-e-segredos.md` e `fundamentos_para_estudo/mise-e-wrappers.md`.

## Objetivo

O lab tem dois inventários de propósito:

- O **NetBox** é o produto pronto que o mercado usa.
- O **MySQL** guarda um inventário feito por você.

O exercício é construir à mão o que o NetBox entrega, para entender por que ele modela as coisas do jeito que modela. A Fase 1 desenha o banco; a Fase 3 o põe para funcionar com a automação (OpenTofu → MySQL → Ansible). No fim, um ADR compara os dois caminhos.

## Como este plano funciona

- **Ritmo**: um passo por vez, com pausa, como no `04-plano-implantacao.md`.
- **Quem executa**: aqui o trabalho é principalmente seu, e eu reviso.
  - 👤 **Você**: desenha o schema e escreve o script.
  - 🤖 **Claude**: revisa, explica, monta a infraestrutura em volta (wrappers, tasks, backup, CI) e faz a validação.
- **Registro**: cada passo concluído recebe `[x]` e a data. Problemas e desvios vão no [Registro de execução](#registro-de-execução).
- **Fluxo de git**: uma branch e um PR por passo (ou grupo de passos), com o CI verde (`fundamentos_para_estudo/git.md`).

## Estado de partida (26/10/2026)

| Item | Situação |
|---|---|
| MySQL | 8.4.13 em `inventory/custom-db/`, porta `127.0.0.1:3306`, banco `inventario`, usuário `inventario` |
| Schema | Só `schema/001_teste.sql` (tabela `teste_hosts` com app01 e db01) |
| Como o schema é aplicado | A imagem executa `schema/*.sql` **só na primeira subida** (volume vazio) |
| Backup | `mise run backup` e `mise run backup:testar`; o teste compara a `teste_hosts` |
| Fonte para sincronizar | `mise run tofu dev output -json`: `vms` (ip, mac, vcpu, memory_mib, disk_gib) e `network` (name, cidr, gateway) |
| Referência | O que o OpenTofu registra no NetBox: tipo de cluster, cluster, prefixo, VM, interface `enp1s0`, MAC, IP, IP primário, tags `opentofu` e `role-*` |

## Decisões a tomar

Cada decisão é fechada no passo indicado e registrada aqui.

| # | Decisão | Opções | Passo |
|---|---|---|---|
| D1 | Como guardar IP | `VARCHAR` + validação na aplicação · `INT UNSIGNED` (só IPv4) · `VARBINARY(16)` com `INET6_ATON()`/`INET6_NTOA()` (IPv4 e IPv6, ordena corretamente) | 1.3 |
| D2 | Ambiente (dev/prod) | Coluna · tabela própria | 1.3 |
| D3 | Funções do host | Coluna · tabela de funções + tabela de ligação (um host com várias funções) | 1.3 |
| D4 | Como o schema evolui | Arquivos numerados + tabela de controle feita à mão · ferramenta (dbmate, Flyway, Alembic) | 2.1 |
| D5 | De onde a sincronização lê | `tofu output -json` (o plano original) · API do NetBox | 3.1 |
| D6 | VM destruída | Apagar o registro · marcar como inativa (guarda o histórico) | 3.3 |
| D7 | Onde o script fica | `inventory/custom-db/` (junto do banco) · `iac/ansible/inventories/` (junto do outro inventário) | 3.1 |
| D8 | Driver de MySQL para Python | PyMySQL (puro Python) · mysql-connector-python (oficial da Oracle) | 3.1 |

## Fase 0: preparação

### [x] 0.1 Ferramentas para explorar os bancos 👤 + 🤖 (26/10/2026)
- Instalar um cliente SQL para PostgreSQL e MySQL (item "Estudo - Operacionais" do `PROXIMOS-PASSOS.md`).
- Manual de acesso manual aos dois bancos em `manuais/` (console e cliente gráfico, sem expor senha: `fundamentos_para_estudo/01-chaves-e-segredos.md` §7).
- **Validação**: abrir o banco do NetBox e o `inventario` pelo cliente, só leitura.

### [ ] 0.2 Estudar a referência: o modelo do NetBox 👤
- Na interface (`http://127.0.0.1:8000`): abrir a `app01` e as telas ligadas a ela (interface, MAC, IP, cluster, tags).
- No banco (pelo cliente do 0.1): ver as tabelas por trás (`virtualization_virtualmachine`, `virtualization_vminterface`, `ipam_ipaddress`, `dcim_macaddress`, `extras_tag`…) e como elas se ligam.
- **Resultado**: anotações suas, do jeito que vierem.

### [ ] 0.3 Perguntas que o inventário precisa responder 👤 + 🤖
Antes das tabelas, as consultas. Exemplos:
- Quais hosts têm a função `db`? Qual o IP de acesso de cada um?
- Que IPs da rede `10.10.10.0/24` estão livres?
- Quais VMs existiam na semana passada e não existem mais?
- **Resultado**: uma lista curta de perguntas, que vira o teste do schema (passo 1.5).

## Fase 1: modelagem (antigo 1.9)

### [ ] 1.1 Rascunho das entidades 👤
- Lista em texto, sem SQL: entidades (host, interface, IP, rede, função, ambiente…), atributos e relações (um-para-muitos, muitos-para-muitos).

### [ ] 1.2 Revisão 🤖
- Chaves primárias e estrangeiras, `UNIQUE` (hostname, MAC, IP), `CHECK`, `ON DELETE`, normalização (até onde separar em tabelas, onde repetir de propósito), índices para as perguntas do 0.3.
- Comparação com o modelo do NetBox: o que ele tem que o seu não tem, e por quê.

### [ ] 1.3 Decisões D1, D2 e D3 👤 + 🤖
- Registrar na tabela [Decisões a tomar](#decisões-a-tomar), com o motivo.

### [ ] 1.4 `schema/001_init.sql` 👤 + 🤖
- Você escreve o SQL; eu reviso.
- Dados de exemplo só para teste, ou nenhum (quem preenche é a sincronização da Fase 3).
- Sai a `001_teste.sql`. O `scripts/backup-testar.sh` passa a comparar uma tabela do schema novo (🤖).

### [ ] 1.5 Validação 🤖
- Recriar o banco do zero: `mise run mysql down -v` e `mise run mysql:up`. O schema é aplicado sozinho.
- As perguntas do 0.3 rodam como consultas SQL sobre dados de exemplo.
- `mise run backup` e `mise run backup:testar` continuam passando.
- **Como desfazer**: `git revert` do PR e recriar o banco.

## Fase 2: evolução do schema (migrations)

### [ ] 2.1 Decisão D4 👤 + 🤖
- O problema: a pasta `schema/` só roda com o volume vazio. Mudar o schema depois exige apagar o banco, o que não serve para um banco com dados.
- Comparar as duas abordagens (arquivos numerados + tabela de controle × ferramenta) e escolher.

### [ ] 2.2 Primeira mudança sem apagar o banco 👤 + 🤖
- Uma alteração real (por exemplo, uma coluna nova) aplicada como `002_…`, com os dados existentes preservados.
- **Validação**: o banco recriado do zero e o banco migrado ficam com o mesmo schema (comparar `SHOW CREATE TABLE`).

## Fase 3: inventário próprio (antigo 3.4)

### [ ] 3.1 Projeto Python e decisões D5, D7 e D8 👤 + 🤖
- Projeto `uv` (como o do Ansible), com o driver fixado no `uv.lock`.
- Segredos pelos wrappers (🤖): a senha do usuário `inventario` vem de `secrets/mysql.env` (`MYSQL_PASSWORD`) por `sops exec-env`; a saída do OpenTofu vem de `mise run tofu dev output -json`, que já decifra o state. Uma task nova no `mise.toml` junta os dois.

### [ ] 3.2 Sincronização 👤
- Lê o `tofu output -json` e grava as VMs no schema.
- **Idempotente**: rodar duas vezes não duplica nada (`INSERT … ON DUPLICATE KEY UPDATE`, que depende das chaves `UNIQUE` do 1.4).
- **Validação**: rodar duas vezes seguidas; a segunda não muda nenhuma linha.

### [ ] 3.3 Remoção (decisão D6) 👤 + 🤖
- O provider do NetBox remove o registro sozinho, porque o state do OpenTofu sabe o que existia. O script precisa descobrir o que sumiu.
- **Validação**: retirar uma VM do `main.tf` (ou criar uma de teste e destruí-la), rodar a sincronização e conferir o resultado no banco.

### [ ] 3.4 Inventário dinâmico para o Ansible 👤
- Executável que responde a `--list` com o JSON que o Ansible entende:
  ```json
  { "role_app": { "hosts": ["app01"] },
    "role_db":  { "hosts": ["db01"] },
    "_meta": { "hostvars": { "app01": { "ansible_host": "10.10.10.11" } } } }
  ```
  e a `--host <nome>` com as variáveis de um host (ou `{}`, já que o `_meta` cobre todas).

### [ ] 3.5 Validação: os dois inventários 🤖
- `ansible-inventory --graph` com o inventário do NetBox e com o seu (`-i`) mostram os mesmos hosts nos mesmos grupos.
- `mise run ansible:site` com o seu inventário: `changed=0` (as VMs já estão configuradas).

### [ ] 3.6 Qualidade e CI 🤖
- Lint do Python no pre-commit e no CI (por exemplo, ruff), com versão fixada.

### [ ] 3.7 ADR: NetBox × inventário próprio 👤 + 🤖
- Primeiro arquivo de `docs/adr/`: o que cada caminho exigiu (esforço, flexibilidade, manutenção), o que o NetBox resolve que o seu não resolve, e quando cada um faria sentido.

## Registro de execução

| Data | Passo | Observação / desvio / problema |
|---|---|---|
| 26/10/2026 | — | Plano criado a partir dos passos 1.9 e 3.4 do `04-plano-implantacao.md` |
| 26/10/2026 | 0.1 | Postgres do NetBox publicado em `127.0.0.1:5432` (PR #11). DBeaver (Flatpak, instalação do sistema) e SQLTools conectados aos dois bancos. Manual: `fundamentos_para_estudo/manual-banco-de-dados.md`. Primeira tentativa no Postgres falhou por senha copiada errada (o `sops --extract` não termina com quebra de linha) |

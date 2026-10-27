# Manual: clientes SQL para explorar os bancos do lab

> Instalação, configuração e uso do DBeaver e do SQLTools (VS Code) com o Postgres do NetBox e o MySQL do `inventario`.
> Faz parte da Fase 0 de `../06-plano-implementacao-banco-de-dados.md`. Segredos: `01-chaves-e-segredos.md` §7.
> Conferido no lab em 26/10/2026.

## Os bancos

| | Postgres (NetBox) | MySQL (inventário próprio) |
|---|---|---|
| Host e porta | `127.0.0.1` / `5432` | `127.0.0.1` / `3306` |
| Banco | `netbox` | `inventario` |
| Usuário | `netbox` (dono do banco) | `inventario` (ou `root`) |
| Senha | `DB_PASSWORD` em `secrets/netbox.env` (sops -d --extract '["DB_PASSWORD"]' secrets/netbox.env) | `MYSQL_PASSWORD` (ou `MYSQL_ROOT_PASSWORD`) em `secrets/mysql.env` (sops -d --extract '["MYSQL_ROOT_PASSWORD"]' secrets/mysql.env) |
| URL JDBC (DBeaver) | `jdbc:postgresql://127.0.0.1:5432/netbox` | `jdbc:mysql://127.0.0.1:3306/inventario` |
| URI (SQLTools, pgcli, mycli) | `postgresql://netbox@127.0.0.1:5432/netbox` | `mysql://inventario@127.0.0.1:3306/inventario` |
| Precisa estar no ar | `mise run netbox:up` | `mise run mysql:up` |

As duas portas só aceitam conexões do próprio notebook (`127.0.0.1`). A senha **nunca vai na URL**: URLs acabam gravadas em históricos e arquivos de configuração.

### Copiar a senha

```bash
cd ~/workspace/infra-lab
sops -d --extract '["DB_PASSWORD"]' secrets/netbox.env; echo         # Postgres, usuário netbox
sops -d --extract '["MYSQL_PASSWORD"]' secrets/mysql.env; echo       # MySQL, usuário inventario
sops -d --extract '["MYSQL_ROOT_PASSWORD"]' secrets/mysql.env; echo  # MySQL, root
```

O `; echo` importa: o `sops --extract` **não termina a saída com quebra de linha**, então sem ele o prompt do shell aparece colado no fim da senha (`…senhaallan@allan-15Z980:~$`), e é fácil copiar um pedaço a mais. Copie só a linha da senha, sem espaços nas pontas.

Sem copiar pela tela (precisa do `xclip`: `sudo apt install xclip`):

```bash
sops -d --extract '["DB_PASSWORD"]' secrets/netbox.env | xclip -selection clipboard
```

Gerenciadores de área de transferência guardam histórico: a senha pode ficar lá.

## Instalação

### DBeaver Community (Flatpak)

```bash
flatpak install flathub io.dbeaver.DBeaverCommunity
```

- O Flathub está cadastrado na instalação **do sistema** do Mint, por isso sem `--user` (com `--user` dá `No remote refs found for 'flathub'`). O sistema pede a sua senha.
- O pacote é publicado pela própria DBeaver (verificado no Flathub). Atualiza pelo Gerenciador de Atualizações.
- Na primeira conexão de cada tipo de banco, o DBeaver oferece baixar o driver (Download): aceite.

### SQLTools (VS Code)

```bash
code --install-extension mtxr.sqltools --install-extension mtxr.sqltools-driver-mysql --install-extension mtxr.sqltools-driver-pg
```

O SQLTools é open source (MIT). Os drivers instalam as bibliotecas do Node na primeira conexão (o VS Code avisa e pede confirmação).

### Opcional: pgcli e mycli (terminal)

Dentro de `~/workspace/infra-lab` (para usar o `uv` do mise):

```bash
uv tool install pgcli
uv tool install mycli
```

Ficam em `~/.local/bin`. Autocompletam tabelas e colunas e colorem o SQL.

## Configuração

### DBeaver: conexão do Postgres (NetBox)

1. **Database → New Database Connection → PostgreSQL**.
2. Aba **Main**: Host `127.0.0.1`, Port `5432`, Database `netbox`, Username `netbox`, Password (copiada como acima). Authentication: "Database Native".
3. **Show all databases**: deixe desmarcado (só o `netbox` interessa).
4. **Connection details (General)**:
   - Connection name: `NetBox (lab)`.
   - **Connection type: Production**. O DBeaver pinta a conexão de vermelho e pede confirmação antes de gravar.
   - **Security → Read-only connection**: marque. O usuário `netbox` é dono do banco: um `UPDATE` ou `DELETE` acidental estraga o NetBox.
5. **Test Connection** → **Finish**.

### DBeaver: conexão do MySQL (inventario)

1. **New Database Connection → MySQL**.
2. Server Host `127.0.0.1`, Port `3306`, Database `inventario`, Username `inventario`, Password.
3. Connection name: `Inventário (lab)`; Connection type: **Development** (aqui você vai criar e alterar tabelas).
4. Se der **"Public Key Retrieval is not allowed"**: aba **Driver properties** → `allowPublicKeyRetrieval` = `true`. Acontece com o método de autenticação padrão do MySQL 8.4 (`caching_sha2_password`).
5. **Test Connection** → **Finish**.

**Save password**: o DBeaver Community guarda a senha num arquivo local cifrado com uma chave embutida no próprio programa, o que na prática equivale a texto puro. Num lab é aceitável; se preferir, desmarque e cole a senha a cada conexão.

### SQLTools: conexões

1. Barra lateral → ícone do SQLTools (cilindro) → **Add New Connection**.
2. Escolha o driver (PostgreSQL ou MySQL) e preencha como na tabela [Os bancos](#os-bancos).
3. **Password**: escolha **"Ask on connect"** (o VS Code pede a senha ao conectar e não grava). Evite "Save as plaintext in settings".
4. **Onde salvar a conexão**: nas configurações **do usuário**, não nas do workspace. As do workspace vão para `.vscode/settings.json` dentro do repositório e podem acabar num commit.
5. Para o NetBox, marque a opção de somente leitura, se a versão do driver oferecer; de todo modo, trate a conexão como só leitura.
6. **Test Connection** → **Save Connection**.

### pgcli e mycli: sem copiar senha

O `pgcli` lê `PGPASSWORD`, então o `sops exec-env` entrega a senha direto, sem tela nem área de transferência:

```bash
sops exec-env secrets/netbox.env 'PGPASSWORD="$DB_PASSWORD" pgcli -h 127.0.0.1 -U netbox netbox'
```

O `mycli` pede a senha: `mycli -h 127.0.0.1 -u inventario inventario`.

## Dicas de uso: DBeaver

### Navegar

- **Database Navigator** (painel à esquerda): `netbox` → Schemas → `public` → Tables. No MySQL: `inventario` → Tables.
- **Filtro do navegador**: digite parte do nome no campo acima da árvore (ex.: `virtualization`) para ver só aquelas tabelas.
- **Abrir uma tabela** (duplo clique) mostra abas:
  - **Properties → Columns**: nome, tipo, nulo, padrão.
  - **Constraints** e **Foreign Keys**: chaves primárias, únicas e estrangeiras (para onde esta tabela aponta).
  - **References**: quem aponta para esta tabela (o caminho inverso).
  - **Indexes**: índices.
  - **DDL**: o `CREATE TABLE` completo. Ótimo para comparar com o seu `001_init.sql`.
  - **Data**: as linhas.
  - **ER Diagram**: a tabela e as vizinhas.

### Diagrama de relacionamentos (ER)

- Clique com o botão direito em um conjunto de tabelas selecionadas (ou no schema) → **View Diagram**.
- Para o NetBox, selecione poucas tabelas por vez (o schema tem mais de 200): por exemplo `virtualization_virtualmachine`, `virtualization_vminterface`, `virtualization_cluster`, `ipam_ipaddress`, `dcim_macaddress`, `extras_tag`, `extras_taggeditem`.
- O diagrama pode ser salvo como imagem (botão de exportar na barra do diagrama): útil para o rascunho do passo 1.1 do plano.

### Dados

- Na aba **Data**, a barra de filtro aceita um `WHERE` sem a palavra `WHERE`: `name = 'app01'`.
- Valores de **chave estrangeira** aparecem com um ícone de link: clicar leva à linha referenciada na outra tabela.
- **Export Data** (botão direito no resultado): CSV, JSON, SQL `INSERT`.

### Editor SQL

| Ação | Atalho |
|---|---|
| Novo script na conexão selecionada | `Ctrl+]` |
| Executar a instrução sob o cursor | `Ctrl+Enter` |
| Executar o script inteiro | `Alt+X` |
| Autocompletar (tabelas, colunas) | `Ctrl+Space` |
| Formatar o SQL | `Ctrl+Shift+F` |
| Plano de execução (`EXPLAIN`) | `Ctrl+Shift+E` |

- Cada resultado abre numa aba própria; o **histórico de consultas** fica em Window → Query Manager.
- O `EXPLAIN` mostra se a consulta usa índice: útil no passo 1.2 do plano, ao decidir índices para as perguntas do 0.3.

## Dicas de uso: SQLTools

- Abra um arquivo `.sql` (por exemplo `inventory/custom-db/schema/001_teste.sql`). Acima de cada instrução aparece o link **Run on active connection** (*codelens*): clicar executa aquela instrução na conexão ativa.
- **Conexão ativa**: clique na conexão na barra lateral (ou na barra de status, embaixo) para ativá-la.

| Ação | Atalho |
|---|---|
| Executar o trecho selecionado | `Ctrl+E Ctrl+E` (com texto selecionado) |
| Formatar o trecho selecionado | `Ctrl+E Ctrl+B` |
| Descrever uma tabela | `Ctrl+E Ctrl+D` |
| Mostrar as linhas de uma tabela | `Ctrl+E Ctrl+S` |
| Executar do histórico | `Ctrl+E Ctrl+H` |
| Salvar a seleção como favorito | `Ctrl+E Ctrl+Q` |
| Executar um favorito | `Ctrl+E Ctrl+A` |

- Na barra lateral, botão direito numa tabela: **Show Table Records**, **Describe Table**, **Generate Insert Query**.
- Todos os comandos ficam na paleta (`Ctrl+Shift+P`, digite `SQLTools`).
- Bom uso no lab: escrever e testar o SQL do schema no próprio arquivo do repositório, contra o `inventario`, antes do commit.

## Explorando o banco do NetBox

As tabelas têm o prefixo do módulo do NetBox (`dcim_`, `ipam_`, `virtualization_`, `extras_`, `users_`, …). Para começar:

```sql
-- quantas tabelas por módulo
SELECT split_part(tablename, '_', 1) AS modulo, count(*)
FROM pg_tables WHERE schemaname = 'public'
GROUP BY 1 ORDER BY 2 DESC;
```

As VMs do lab, com IP, cluster e tags:

```sql
SELECT vm.name, vm.vcpus, vm.memory, ip.address AS ip, c.name AS cluster,
       string_agg(t.name, ', ' ORDER BY t.name) AS tags
FROM virtualization_virtualmachine vm
JOIN virtualization_cluster c ON c.id = vm.cluster_id
LEFT JOIN ipam_ipaddress ip ON ip.id = vm.primary_ip4_id
LEFT JOIN extras_taggeditem ti ON ti.object_id = vm.id
     AND ti.content_type_id = (SELECT id FROM django_content_type
                               WHERE app_label = 'virtualization' AND model = 'virtualmachine')
LEFT JOIN extras_tag t ON t.id = ti.tag_id
GROUP BY vm.name, vm.vcpus, vm.memory, ip.address, c.name
ORDER BY vm.name;
```

Resultado em 26/10/2026: `app01` (10.10.10.11/24, `opentofu, role-app`) e `db01` (10.10.10.12/24, `opentofu, role-db`), cluster `notebook`.

O que observar, pensando no seu schema:
- **IP como tipo de rede**: `ipam_ipaddress.address` é do tipo `inet` do Postgres (guarda o IP com a máscara, `10.10.10.11/24`). O MySQL não tem esse tipo (decisão D1 do plano).
- **Relação genérica**: uma tag pode estar em qualquer tipo de objeto. Por isso `extras_taggeditem` guarda o `object_id` e o **tipo** do objeto (`content_type_id`, que aponta para `django_content_type`), em vez de uma chave estrangeira comum. O mesmo acontece com o IP (`assigned_object_type_id` + `assigned_object_id`), que pode estar numa interface de VM ou de dispositivo físico. Esse padrão é flexível, mas o banco não consegue garantir a integridade da referência: quem garante é a aplicação.
- **IP primário**: a VM aponta para o IP (`primary_ip4_id`) e o IP aponta para a interface. São duas relações diferentes.

## Explorando o MySQL

```sql
SHOW TABLES;
SHOW CREATE TABLE teste_hosts;
SELECT * FROM teste_hosts;
```

Hoje só existe a tabela de teste (`schema/001_teste.sql`). Lembre que a pasta `schema/` só é aplicada na primeira subida do banco (volume vazio): uma tabela criada pelo cliente existe só no volume, não no repositório, e some num `down -v`.

## Problemas comuns

| Sintoma | Causa provável | O que fazer |
|---|---|---|
| `password authentication failed for user "netbox"` (Postgres) ou `Access denied for user 'inventario'` (MySQL) | Senha copiada com um pedaço a mais (o prompt colado, um espaço) ou do arquivo errado | Copiar de novo com `; echo` ou pelo `xclip`; conferir usuário × variável na tabela [Os bancos](#os-bancos). O log mostra a tentativa: `docker logs netbox-postgres-1 \| grep FATAL` |
| Senha certa no `secrets/`, mas recusada | O banco só lê a senha na **primeira subida**; se o arquivo mudou depois, o banco ainda tem a antiga | Trocar também no banco (`ALTER USER`), ver `01-chaves-e-segredos.md` §6.1 |
| `Connection refused` | Container parado | `mise run netbox:up` / `mise run mysql:up` |
| `Public Key Retrieval is not allowed` (MySQL, DBeaver) | Autenticação `caching_sha2_password` do MySQL 8.4 | Driver properties → `allowPublicKeyRetrieval=true` |
| `No remote refs found for 'flathub'` | `flatpak install --user` sem o Flathub na instalação do usuário | Instalar sem `--user` |
| Tabela criada no cliente sumiu | Banco recriado (`down -v`) | Tabelas definitivas vão no `schema/` do repositório |

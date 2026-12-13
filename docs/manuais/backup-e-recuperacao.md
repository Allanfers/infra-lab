# Manual: backup e recuperação

## O que precisa de backup (e o que não precisa)
| Item | Backup? | Por quê |
|---|---|---|
| Repositório git | Sim, no GitHub (remoto) | É a definição de tudo |
| **State do OpenTofu** | **Sim** | Sem ele, o OpenTofu "esquece" o que criou e tenta criar tudo de novo |
| **Chave privada do age** | **Sim**, em `~/workspace/senhas-lab/` | Sem ela, os segredos ficam ilegíveis para sempre |
| Chave SSH privada do lab | Sim, em `~/workspace/senhas-lab/` | Sem ela, não há acesso às VMs; uma chave nova muda o cloud-init e recria as VMs |
| Banco do NetBox (Postgres) | Sim | É o inventário |
| Banco do schema próprio (MySQL) | Sim | Idem (o *schema* já está no git; o backup é dos *dados*) |
| VMs e containers alvo | **Não** | A automação recria. Se precisar de backup, a automação está incompleta. |
| Imagens Docker, modelos Ollama | Não | Baixáveis de novo |

## Comandos
```bash
mise run backup           # dump cifrado (age) do NetBox e do MySQL + cópia do state do OpenTofu (já cifrado) em ~/backups/
mise run backup:testar    # restaura o mais recente em bancos de teste e compara com os reais
```
Scripts: `scripts/backup.sh` e `scripts/backup-testar.sh`. O MySQL faz dump só do banco `inventario` (os usuários vêm do sops).
Equivalente manual, sem cifrar (referência):
```bash
# Postgres do NetBox (rodar na pasta inventory/netbox)
docker compose exec -T postgres pg_dump -U netbox netbox | gzip > ~/backups/netbox-$(date +%F).sql.gz

# MySQL do schema próprio (inventory/custom-db)
docker compose exec -T mysql sh -c 'mysqldump -u root -p"$MYSQL_ROOT_PASSWORD" --all-databases' | gzip > ~/backups/mysql-$(date +%F).sql.gz

# State do OpenTofu (se for local)
cp iac/tofu/envs/dev/terraform.tfstate ~/backups/tfstate-dev-$(date +%F).json
```
Mantenha `~/backups/` **fora** do repositório e copie para fora do notebook (pendrive, nuvem pessoal). Dumps contêm dados sensíveis.

## Regra de ouro
**Backup que nunca foi restaurado não é backup.** Uma vez por mês, teste:
```bash
gunzip -c ~/backups/netbox-AAAA-MM-DD.sql.gz | docker compose exec -T postgres psql -U netbox netbox_teste
```

## Recuperação do lab do zero (testada em 25/10/2026)
Pré-requisitos fora do git: `~/backups/` (dumps e state) e `~/workspace/senhas-lab/` (chave age e chave SSH do lab).

```bash
# 1. Clonar e instalar as ferramentas nas versões fixadas
gh repo clone Allanfers/infra-lab ~/workspace/infra-lab && cd ~/workspace/infra-lab
mise trust && mise install

# 2. Restaurar as chaves
install -m 600 ~/workspace/senhas-lab/age-keys.txt ~/.config/sops/age/keys.txt
install -m 600 ~/workspace/senhas-lab/lab_ed25519 ~/.ssh/lab_ed25519

# 3. NetBox: subir SÓ o Postgres, restaurar o dump no banco vazio e então subir o resto
#    (com o dump restaurado antes, o NetBox não roda as migrações e sobe em ~40 s)
mise run netbox up -d --wait postgres
age -d -i ~/.config/sops/age/keys.txt ~/backups/netbox-<data>.sql.gz.age | gunzip \
  | docker exec -i netbox-postgres-1 psql -U netbox -d netbox -q -v ON_ERROR_STOP=1
mise run netbox:up              # se o compose desistir pelo healthcheck, espere e rode de novo

# 4. MySQL: subir (o schema/ cria as tabelas) e restaurar os dados por cima
mise run mysql:up
age -d -i ~/.config/sops/age/keys.txt ~/backups/mysql-<data>.sql.gz.age | gunzip \
  | docker exec -i custom-db-mysql-1 sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -u root inventario'

# 5. VMs: imagem, state do backup e apply
mise run vm:imagem
cp ~/backups/tfstate-dev-<data>.json iac/tofu/envs/dev/terraform.tfstate
mise run tofu dev init
mise run tofu dev apply         # recria só o que falta no libvirt; os objetos do NetBox já batem

# 6. Configuração
mise run ansible ansible-galaxy collection install -r requirements.yml
mise run ansible:site           # e de novo: changed=0
```

**Por que restaurar o state junto com o dump do NetBox:** o state guarda os IDs dos objetos que o OpenTofu criou no NetBox. Com os dois do mesmo backup, o plano recria só as peças do libvirt (que sumiram) e não mexe no NetBox. Sem o state, o OpenTofu tentaria criar de novo VMs, IPs e tags que já existem no NetBox restaurado.

**Resultado do teste:** usuários, token, VMs (com os mesmos IDs), IPs e a tabela do MySQL idênticos aos de antes; o token antigo continuou válido; `tofu plan` e a 2ª execução do Ansible sem mudanças.

Se esses passos funcionam, o lab é reproduzível. Esse é o objetivo de IaC.

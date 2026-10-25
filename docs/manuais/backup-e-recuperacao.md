# Manual: backup e recuperação

## O que precisa de backup (e o que não precisa)
| Item | Backup? | Por quê |
|---|---|---|
| Repositório git | Sim, no GitHub (remoto) | É a definição de tudo |
| **State do OpenTofu** | **Sim** | Sem ele, o OpenTofu "esquece" o que criou e tenta criar tudo de novo |
| **Chave privada do age** | **Sim**, no gerenciador de senhas | Sem ela, os segredos ficam ilegíveis para sempre |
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

## Recuperação do lab do zero (o teste definitivo)
1. Clonar o repositório.
2. `mise install` (ferramentas nas versões certas).
3. Restaurar a chave do age.
4. Subir o inventário e restaurar os dumps.
5. `tofu apply` → alvos recriados. `ansible-playbook` → configurados.

Se esses 5 passos funcionam, o lab é reproduzível. Esse é o objetivo de IaC.

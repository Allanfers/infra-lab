# Manual: versões e dependências

> Contexto: em março/2026, versões e tags maliciosas do Trivy foram publicadas por atacantes. Quem usava "a versão mais recente" ou tags móveis foi afetado. Fixar versões é segurança, não burocracia.

## Regras
1. **Nunca `latest`.** Em imagens, ferramentas e actions, sempre uma versão explícita.
2. **Ferramentas** → fixadas no `mise.toml`.
3. **Imagens Docker** → tag de versão (`postgres:18.1-alpine`), não `postgres:latest`.
4. **Providers do OpenTofu** → `required_providers` com versão, e o `.terraform.lock.hcl` **vai para o git** (ele guarda os hashes dos providers).
5. **GitHub Actions** → fixadas pelo **SHA completo do commit**, com a versão em comentário:
   ```yaml
   uses: actions/checkout@<sha-de-40-caracteres>  # v5.0.0
   ```
6. **Coleções/roles do Ansible** → `requirements.yml` com versão.
7. Atualize **de propósito**, não por acidente: uma ferramenta por vez, num commit próprio (`chore: atualiza X para Y`), lendo o changelog.

## Onde cada versão fica
| O quê | Arquivo |
|---|---|
| CLIs (OpenTofu, Ansible, Python, kubectl) | `mise.toml` |
| Providers OpenTofu | `versions.tf` + `.terraform.lock.hcl` |
| Coleções Ansible | `iac/ansible/requirements.yml` |
| Imagens | `compose.yaml` de cada stack |
| Hooks | `.pre-commit-config.yaml` (campo `rev`) |
| Actions | `.github/workflows/*.yml` |
| Dependências Python de apps | `pyproject.toml` + `uv.lock` de cada app (ex.: `apps/mcp-servers/lab-hello/`) |
| Pacotes npm rodados por `npx` (MCP Inspector) | variável `INSPECTOR_VERSION` nas tasks `mcp:*` do `mise.toml` e no `env` do workflow `mcp-servers.yml` |
| Imagem do runner do `act` | `.actrc` (tag datada + digest) |

## Rotina mensal (15 minutos)
- [ ] Verificar atualizações (Renovate/Dependabot podem abrir PRs automaticamente; configurar depois)
- [ ] Ler o changelog e procurar *breaking changes*
- [ ] Atualizar em branch, rodar CI, aplicar em `dev`
- [ ] `trivy image` nas imagens em uso

## Espera mínima para versões novas
Ferramentas e actions publicadas há **menos de 7 dias** não entram: dá tempo de um release comprometido ou com defeito ser detectado e retirado (como no caso do Trivy em 03/2026). Exceção: correção de segurança urgente, registrada no plano.

# Manual: git e commits

## Regras
1. **Tudo que define o lab está no git** (IaC, compose, schema SQL, docs). Se só existe na sua máquina, não existe.
2. **Commits pequenos e com um só assunto**: "adiciona módulo vm" e não "várias coisas".
3. **Nunca commitar**: state do OpenTofu (`*.tfstate*`), `.terraform/`, `.env`, segredos não criptografados, imagens de VM, modelos de IA.
4. A branch `main` sempre funciona. Mudanças entram por **branch + PR**, mesmo trabalhando sozinho (treina o fluxo e o CI roda antes de mesclar).

## Mensagens de commit (Conventional Commits)
Formato: `tipo(escopo): descrição curta no imperativo`

| Tipo | Uso | Exemplo |
|---|---|---|
| `feat` | Algo novo | `feat(tofu): adiciona módulo de VM libvirt` |
| `fix` | Correção | `fix(ansible): corrige permissão do nginx.conf` |
| `docs` | Documentação | `docs: explica fluxo do inventário` |
| `chore` | Manutenção | `chore(mise): atualiza opentofu para 1.12.5` |
| `refactor` | Reorganização sem mudar comportamento | `refactor(tofu): extrai rede para módulo` |
| `ci` | Pipelines | `ci: adiciona tflint ao workflow` |

## Fluxo
A `main` não recebe commits diretos: o pre-commit (`no-commit-to-branch`) os recusa no notebook. No GitHub, o plano gratuito não protege branch de repositório privado, então a regra é de disciplina: **só entra na `main` o PR com CI verde**.
```bash
git switch -c feat/modulo-vm      # nova branch
# ... trabalha ...
git add -p                        # revisa pedaço por pedaço o que entra
git commit -m "feat(tofu): adiciona módulo de VM"   # o pre-commit roda aqui
git push -u origin feat/modulo-vm # abre o PR no GitHub; o CI roda
# CI verde + revisão do "tofu plan" no PR → merge
```
Com o `gh`:
```bash
gh pr create --fill                      # abre o PR com as mensagens dos commits
gh pr checks --watch                     # espera o CI
gh pr merge --rebase --delete-branch     # mescla mantendo os commits (histórico linear)
git switch main && git pull --ff-only
```
Antes de abrir o PR, dá para rodar o CI localmente: `act pull_request -j validar -P ubuntu-24.04=catthehacker/ubuntu:act-24.04 --secret-file <arquivo com GITHUB_TOKEN>`.

## `.gitignore` mínimo
```
.terraform/
*.tfstate
*.tfstate.*
*.tfplan
.env
.secrets
sandbox/
*.qcow2
*.img
```

## Checklist antes do push
- [ ] `git status` limpo de arquivos inesperados
- [ ] pre-commit passou sem `--no-verify`
- [ ] A mensagem explica *o que* e, se não for óbvio, *por quê*

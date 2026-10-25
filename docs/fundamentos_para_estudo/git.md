# Git: fluxo de branches e comandos para ver o histórico

> Regras do dia a dia: `../manuais/git-e-commits.md`. Comandos conferidos no lab em 25/10/2026 (git 2.43, gh 2.103.2).

## O fluxo usado no lab

É o **GitHub Flow** (ou *trunk-based* com branches curtas):

- **Uma branch permanente: `main`.** Ela precisa estar sempre funcionando, porque o lab é reconstruído a partir dela (passo 3.9).
- **Uma branch curta por mudança**, criada a partir da `main` atualizada. Vive até o merge e é apagada. Não há `develop`, `release` nem branches longas.
- **Nome `tipo/assunto`**, com o mesmo tipo da mensagem de commit (Conventional Commits): `feat/…`, `fix/…`, `docs/…`, `chore/…`, `ci/…`, `refactor/…`.
- **Um assunto por branch.** Ela pode ter vários commits, cada um também com um assunto só.

```
main ──●───────────────●── (merge com rebase: histórico linear, sem commit de merge)
        \             /
         ● commit(s) ●     branch docs/chaves-e-segredos
           │
           ├─ pre-commit no notebook (a cada commit)
           ├─ push → PR → CI no GitHub
           └─ CI verde → gh pr merge --rebase --delete-branch
```

| Regra | Quem garante |
|---|---|
| Nenhum commit direto na `main` | Hook `no-commit-to-branch` do pre-commit, no notebook |
| Só entra na `main` o que passou no CI | Disciplina: o GitHub Free não protege branch de repositório privado |
| Histórico linear | Merge com `--rebase`: os commits da branch são reaplicados em cima da `main` |
| Nenhuma branch esquecida | `--delete-branch` no merge e depois `git switch main && git pull --ff-only` |

Consequência para quem lê o histórico: como os merges são com rebase e as branches são apagadas, o `git log --graph` da `main` é uma **linha reta**. As branches e os PRs antigos continuam registrados no GitHub (`gh pr list --state all`).

## Commits (`git log`)

```bash
git log --oneline                        # um commit por linha
git log --oneline --graph --all          # gráfico com todas as branches (locais e remotas)
git log --oneline --graph --all --decorate -20   # últimos 20, com os nomes das branches e tags
git log --stat -3                        # últimos 3, com os arquivos alterados
git log -p -1                            # último commit com o diff completo
git show <hash>                          # um commit específico: mensagem e diff
git show <hash> --stat                   # só a lista de arquivos

git log --oneline -- docs/manuais/       # commits que mexeram nesta pasta
git log --follow -p -- mise.toml         # histórico de um arquivo, com diffs
git log --oneline --grep=tofu            # commits com "tofu" na mensagem
git log --oneline --author="Allan"       # por autor
git log --oneline --since="2 days ago"   # por data
git blame mise.toml                      # que commit escreveu cada linha
```

Formato mais completo (hash, data relativa, autor, branches):

```bash
git log --graph --all --format='%C(yellow)%h%Creset %C(green)%ar%Creset %C(blue)%an%Creset%C(auto)%d%Creset %s'
```

Para usar sempre, como `git lg`:

```bash
git config --global alias.lg "log --graph --all --format='%C(yellow)%h%Creset %C(green)%ar%Creset %C(blue)%an%Creset%C(auto)%d%Creset %s'"
```

## Branches

```bash
git branch                    # branches locais (* = a atual)
git branch -vv                # com o último commit e a branch remota que cada uma acompanha
git branch -a                 # inclui as remotas (origin/...)
git branch --merged main      # já incorporadas à main (podem ser apagadas)
git branch --no-merged main   # com trabalho que ainda não está na main

git log --oneline main..<branch>    # commits que a branch tem e a main não
git diff --stat main...<branch>     # o que a branch mudou desde que saiu da main

git fetch --prune             # atualiza as remotas e remove as que foram apagadas no GitHub
git reflog                    # tudo por onde o HEAD passou: trocas de branch, commits, rebases
```

`main..<branch>` (dois pontos) compara os commits; `main...<branch>` (três pontos) no `git diff` compara com o ponto em que a branch saiu da `main`, ignorando o que entrou na `main` depois.

O `reflog` registra também o que foi desfeito (commits refeitos, rebases). É local: não vai para o GitHub e expira com o tempo (90 dias, por padrão).

## PRs e CI (`gh`)

```bash
gh pr list --state all                 # todos os PRs: abertos, mesclados e fechados
gh pr view <n>                         # descrição, status e checks do PR
gh pr view <n> --comments              # com os comentários
gh pr view <n> --web                   # abre no navegador
gh pr diff <n>                         # o diff do PR
gh pr status                           # PRs relacionados a você e à branch atual
gh pr checks <n>                       # resultado do CI de um PR

gh run list                            # execuções do CI (branch, evento, resultado, duração)
gh run view <id>                       # detalhes de uma execução: jobs e passos
gh run view <id> --log                 # log completo
gh run view --log-failed               # só os passos que falharam (pergunta qual execução)

gh repo view --web                     # abre o repositório no navegador
```

Cada PR gera duas execuções do CI: uma no evento `pull_request` (na branch) e outra no `push` para a `main`, depois do merge.

## Para experimentar

Com uma branch ainda não enviada ao GitHub, os comandos de comparação mostram algo concreto:

```bash
git switch -c docs/teste            # branch nova
# ... edite um arquivo e faça um commit ...
git log --oneline --graph --all -5  # a branch um commit à frente de main e de origin/main
git branch -vv                      # a branch sem remota ("[origin/...]" ausente)
git log --oneline main..HEAD        # o commit que só existe nela
```

Para desistir dela sem enviar nada: `git switch main && git branch -D docs/teste`. O commit continua visível no `git reflog` até expirar.

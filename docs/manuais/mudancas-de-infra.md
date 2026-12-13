# Manual: mudanças de infraestrutura

> Vale para OpenTofu e Ansible, seja a mudança feita por você ou proposta pela IA.

## Regras
1. **Toda mudança passa pelo código.** Mudou algo à mão (no virt-manager, `docker` direto)? Volte para o código ou registre o drift.
2. **Sempre `plan` antes de `apply`**, e **leia o plan**. Atenção a `destroy` e a `-/+` (recriação: perde dados!).
3. Ansible: rode primeiro com `--check --diff` (simulação).
4. Aplique a partir do plan salvo, para executar exatamente o que você revisou.
5. Um ambiente por vez: `dev` antes de `lab`.

## OpenTofu
```bash
cd iac/tofu/envs/dev
tofu fmt -recursive && tofu validate
tofu plan -out=plan.tfplan          # salva o plano
tofu show plan.tfplan               # revise com calma
tofu apply plan.tfplan              # aplica exatamente o que foi revisado
```
Leitura do plan:
| Símbolo | Significado | Cuidado |
|---|---|---|
| `+` | criar | baixo |
| `~` | alterar no lugar | médio |
| `-/+` | destruir e recriar | **alto**: perde dados do recurso |
| `-` | destruir | **alto** |

## Ansible
```bash
ansible-playbook playbooks/site.yml --limit app01 --check --diff   # simula em uma máquina
ansible-playbook playbooks/site.yml --limit app01                  # aplica em uma
ansible-playbook playbooks/site.yml                                # depois em todas
```
Teste de idempotência: rodou duas vezes seguidas? A segunda execução deve mostrar `changed=0`.

## Quando der errado
1. **Pare.** Não tente vários `apply` seguidos no impulso.
2. Leia o erro inteiro. O OpenTofu é atômico por recurso: parte pode ter sido criada.
3. `tofu plan` de novo mostra o estado real depois da falha.
4. Volte com `git revert` + `plan/apply` ou, no lab, destrua e recrie (`tofu destroy` só em `dev`/`lab`!).
5. Registre o aprendizado em `docs/`.

## Checklist
- [ ] Mudança está numa branch/PR
- [ ] Plan revisado, sem destruições inesperadas
- [ ] Backup do state antes de mudanças grandes (ver `backup-e-recuperacao.md`)
- [ ] Inventário (NetBox/MySQL) atualizado depois do apply

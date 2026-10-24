# Manual: segredos

> Conceitos em `01-fundamentos.md` §9 (sops + age).

## O que é segredo
Tudo que dá acesso a algo: senhas de banco, tokens de API (NetBox, GitHub, Claude), chaves SSH privadas, chave privada do age, arquivos `.env` com credenciais.
**Não é segredo**: IPs do lab, nomes de host, chaves *públicas*.

## Regras
1. **Nunca** em texto puro no git. Segredo vai para `secrets/*.yaml`, criptografado com sops.
2. A **chave privada do age** (`~/.config/sops/age/keys.txt`) nunca vai para o git, chat ou print de tela.
3. **Backup da chave privada** em `~/workspace/senhas-lab/` (decisão do lab; um gerenciador de senhas ou pendrive protegeria também contra perda do disco). Perdeu a chave = perdeu todos os segredos.
4. Um segredo por finalidade (o token do Ansible não é o mesmo da IA).
5. **Menor privilégio**: tokens com o mínimo de permissão e, se possível, com validade.
6. `gitleaks` no pre-commit bloqueia vazamentos antes do commit.

## Configuração inicial (uma vez)
```bash
age-keygen -o ~/.config/sops/age/keys.txt     # gera o par de chaves
chmod 600 ~/.config/sops/age/keys.txt
grep "public key" ~/.config/sops/age/keys.txt # copie a chave pública (age1...)
```
`.sops.yaml` na raiz do repositório:
```yaml
creation_rules:
  - path_regex: secrets/.*\.(ya?ml|json|env)$
    age: age1SUA_CHAVE_PUBLICA
```

## Dia a dia
| Tarefa | Comando |
|---|---|
| Criar/editar segredo | `sops secrets/netbox.yaml` (abre o editor já descriptografado e salva criptografado) |
| Ler um valor | `sops -d --extract '["netbox_api_token"]' secrets/netbox.yaml` |
| Conferir antes do commit | `git diff`: os valores devem aparecer como `ENC[...]` |

## Se um segredo vazar
1. **Revogue/troque o segredo na origem primeiro** (gere um token novo no NetBox ou no GitHub). Apagar do git **não basta**: o histórico e os clones guardam a versão antiga.
2. Atualize o valor com `sops`.
3. Verifique onde o segredo antigo foi usado (logs de acesso).
4. Anote o que aconteceu em `docs/` (o que vazou, como, o que mudou).

## Checklist
- [ ] `keys.txt` com permissão 600 e com backup
- [ ] `.gitignore` contém `.env`, `*.tfstate*`, `.secrets` (do act)
- [ ] `gitleaks` ativo no pre-commit
- [ ] Nenhum `ENC[` faltando em `secrets/`

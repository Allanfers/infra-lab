# Estado atual

> Onde estou no lab. Atualizado ao fim de cada sessão de trabalho no Claude Code.
> Última atualização: 01/11/2026. Fonte completa: `PROXIMOS-PASSOS.md` no repositório.

## Concluído

- Setup inicial (fases 0 a 3): VMs, NetBox, MySQL, OpenTofu registrando no NetBox, Ansible com inventário dinâmico, pre-commit e CI.
- Estudo de segredos e chaves (sops + age) e de mise e wrappers.
- Clientes SQL (DBeaver e SQLTools) conectados aos dois bancos; manual de acesso.
- Análise do modelo de dados do NetBox (198 tabelas).
- Mapa de aprendizado e este projeto web (contexto sincronizado).

## Em andamento

**Projeto web**
- **Arista**: pesquisa sobre como colocar equipamentos de rede Arista no lab concluída. Próximo: estruturar aqui o plano do deploy (no formato dos planos do repositório: objetivo, decisões, fases, passos com validação) e levar ao Claude Code para executar.
- **Servidores MCP no lab**: pesquisa iniciada em 01/11/2026. Próximo: concluir a pesquisa, estruturar o plano aqui e levar ao Claude Code. Ligado ao tópico 12 (IA aplicada à operação) e a `docs/03-fase-ia.md`.

**Banco de dados** (plano `docs/06-plano-implementacao-banco-de-dados.md`)
- Fase 0: 0.1 feito. Próximos: **0.2** estudar o modelo do NetBox no DBeaver; **0.3** listar as perguntas que o inventário precisa responder.
- Depois: Fase 1 (modelagem do schema), Fase 2 (migrations), Fase 3 (sincronização, inventário dinâmico próprio, ADR NetBox × próprio).

Decisões em aberto do plano:

| # | Decisão | Opções |
|---|---|---|
| D1 | Como guardar IP no MySQL | `VARCHAR` · `INT UNSIGNED` (só IPv4) · `VARBINARY(16)` com `INET6_ATON()` |
| D2 | Ambiente (dev/prod) | coluna · tabela própria |
| D3 | Funções do host | coluna · tabela de funções + ligação |
| D4 | Evolução do schema | arquivos numerados + tabela de controle · dbmate / Flyway / Alembic |
| D5 | Fonte da sincronização | `tofu output -json` · API do NetBox |
| D6 | VM destruída | apagar · marcar como inativa |
| D7 | Onde fica o script | `inventory/custom-db/` · `iac/ansible/inventories/` |
| D8 | Driver MySQL em Python | PyMySQL · mysql-connector-python |

## Estudos pendentes

- Práticas de modelagem de banco para infraestrutura (CMDB, fonte de verdade, como o NetBox modela).
- Confrontar mise e wrappers com pipelines (CI e talvez CD).
- Exercitar git (deixado para depois).
- Levar os tópicos Docker e VMs/cloud-init do `05-duvidas.md` para documentos de estudo.

## Fases seguintes

Observabilidade → IA → Kubernetes. Nenhuma tem plano escrito ainda.

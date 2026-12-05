# ADR 0001: servidores MCP implantados numa VM própria, a partir do GHCR, por entrega contínua

- **Data:** 20/11/2026
- **Status:** aceita
- **Plano:** `docs/03.5-plano-implantacao-mcp-remoto/` (decisões M2, M3 e M6 do `00-visao-geral.md`)

## Contexto

- O lab roda num notebook de 16 GiB que já hospeda NetBox, MySQL e duas VMs: cada GiB conta.
- Os servidores MCP próprios precisam de um lugar "de produção" separado do notebook, para exercitar o ciclo OpenTofu → NetBox → Ansible e o deploy de um artefato testado.
- O repositório é privado; as imagens não devem ser públicas.
- Os runners do GitHub Actions não alcançam o notebook nem a rede `lab-dev` (privada, NAT do libvirt).

## Decisões

1. **M2: VM própria, `mcp01`** (1 vCPU, 1 GiB, `10.10.10.13`, tag `role-mcp`), em vez de usar a `app01`. Mantém as funções separadas e o inventário por função; custa 1 GiB de RAM.
2. **M3: GHCR privado**, com a imagem referenciada **por digest** no `group_vars` e uma credencial **só de leitura** (`read:packages`) na VM, separada do `GITHUB_TOKEN` que publica.
3. **M6: entrega contínua, não implantação contínua.** O CI testa, publica e **abre o PR** que troca o digest; um humano faz o merge e roda `mise run mcp:deploy` no notebook. Alternativas descartadas: runner self-hosted no notebook (teria acesso à chave age e ao libvirt) e agente de pull automático (adiado; é o que o tópico 11, com ArgoCD, vai exercitar).

## Consequências

- Todo deploy é um commit revisado; rollback é `git revert` + `mise run mcp:deploy`, reaproveitando uma imagem já testada.
- Drift é visível: `mise run mcp:deploy:check` compara o git com a VM. A correção é sob comando, não em loop.
- A credencial do GHCR fica na VM em `/root/.docker/config.json`, **codificada em base64, não cifrada**. Mitigação: só leitura de pacotes e com validade. Em empresa: *credential helper* ou identidade da máquina.
- O `ufw` **não** filtra portas publicadas pelo Docker (o tráfego é desviado na tabela `nat`). O limite de acesso à `10.10.10.13:8100` é a rede `lab-dev` e o token. Em empresa: cadeia `DOCKER-USER` ou firewall de rede.
- O PR de deploy é aberto pelo `GITHUB_TOKEN`: o repositório precisa permitir que o Actions crie PRs, e o CI desse PR é disparado por `workflow_dispatch`.
- Acrescentar uma VM recria a rede `lab-dev` (limitação do provider libvirt 0.9.9).

## Atualização de 29/11/2026: servidor de terceiro na `mcp01` (fase 4)

Decisões do usuário, registradas como riscos aceitos de um lab:

4. **NetBox publicado também em `10.10.10.1:8000` (virbr1), sem filtro por IP.** O `netbox-mcp` da `mcp01` precisa da API. Como o `ufw` não filtra portas publicadas pelo Docker, uma regra `ufw allow from 10.10.10.13` não restringiria nada; a alternativa (regra na cadeia `DOCKER-USER`, persistida no `/etc/ufw/after.rules`) foi oferecida e recusada. Consequência: `app01` e `db01` também alcançam a API; o limite é a rede `lab-dev` e o token.
5. **Escopo amplo no lugar do menor privilégio.** O plano previa o usuário `mcp-leitura` (só *view*) e token sem escrita; o usuário escolheu o usuário **`mcp-full`**, com permissão de *view/add/change/delete* em todos os tipos de objeto (não é superuser). Hoje o servidor oficial só tem tools de leitura (contrato: `netbox_get_objects`, `netbox_get_object_by_id`, `netbox_search_objects`, `netbox_get_changelogs`), então o efeito prático é nulo **enquanto o contrato não mudar**: uma versão nova com tool de escrita, uma falha do servidor ou uma injeção de prompt indireta teriam o token como único limite, e ele não limita. O `mise run mcp:netbox:smoke` acusa tool nova antes de liberar a versão. Usuário próprio (e não o `lab`, de administração) mantém o changelog do NetBox separado por autor.
6. **Role `mcp_runtime` com perfis.** `fastmcp` (servidor nosso: `/health`, variáveis `MCP_*`/`FASTMCP_*`) e `generico` (terceiro: variáveis em `ambiente`, saúde por TCP); segredos por servidor (`segredos`), com assert que falha antes de tocar na VM se algum vier vazio.
7. **Varredura agendada das imagens implantadas** (`mcp-imagens.yml`, segundas): o Trivy do build não vê CVE publicada depois (caso da `libzstd1`, 25/11/2026).

## Atualização de 05/12/2026: exceção à espera de 7 dias

8. **`netbox-mcp-server` 1.5.0 com 3 dias de publicada.** O pedido era a `1.4.0`, mas a varredura com a base de CVEs do dia achou 7 HIGH corrigíveis na base Alpine, tanto na `1.4.0` quanto na `1.3.0` em produção (busybox e OpenSSL). A `1.5.0` (02/12) é a única versão sem elas. Aplicada a exceção prevista em `docs/manuais/versoes-e-dependencias.md` (correção de segurança). Mitigações: changelog lido, imagem testada no notebook com o endurecimento da role e contrato comparado antes do PR (tool nova `netbox_get_available_prefixes`, só leitura). Risco real das CVEs no uso do lab era baixo (o Python não usa QUIC nem o httpd do busybox); a exceção também serve de exercício de como decidir quando a regra conflita com a segurança.

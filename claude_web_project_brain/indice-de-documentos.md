# Índice de documentos do repositório

> O que existe no repositório `infra-lab`, um documento por linha. Para usar um deles numa conversa, peça e eu anexo.
> Atualizado em 02/11/2026.

## Conceitos e planos (`docs/`)

| Documento | Assunto | Tópicos do mapa |
|---|---|---|
| `01-fundamentos.md` | Conceitos da fase inicial: plano de controle × alvos, inventário, containers × VMs × Kubernetes, virtualização, pastas, terminal, mise e Dev Containers, IaC, CI e segurança | 1–5, 7, 8 |
| `02-fase-avancada.md` | Kubernetes e GitOps: reconciliação, arquitetura, objetos, distribuições locais, kubectl/Helm/k9s, ArgoCD | 10, 11 |
| `03-fase-ia.md` | IA: LLM, local × API, Ollama, Claude, tool use, MCP, LiteLLM, Langfuse, evals, segurança | 12 |
| `03.5-plano-implantacao-mcp-remoto/` | Plano do MCP remoto em cinco fases (visão geral + um documento por fase): servidor local, testes e CI, VM `mcp01` e deploy por digest, NetBox somente leitura, TLS e gateway | 12, 2, 3–5, 7, 8 |
| `04-plano-implantacao.md` | Plano executado do setup inicial (fases 0 a 3), com registro de execução e problemas | 1–8 |
| `05-duvidas.md` | Dúvidas respondidas: git, segredos, Docker com `mise run`, VMs e cloud-init | 1, 2, 7, 8 |
| `06-plano-implementacao-banco-de-dados.md` | Plano do inventário próprio no MySQL: decisões D1–D8, fases 0 a 3 | 6 |

## Estudo (`docs/fundamentos_para_estudo/`)

| Documento | Assunto | Tópicos do mapa |
|---|---|---|
| `mapa-de-aprendizado.md` | Os 12 tópicos completos, com onde está cada um no lab | todos |
| `01-chaves-e-segredos.md` | age, sops, criptografia em envelope, cada consumidor de segredo, onde há texto puro | 7 |
| `mise-e-wrappers.md` | O que é wrapper, as três funções do mise, cenários sem wrapper | 8 |
| `git.md` | Fluxo de branches e comandos para ver histórico de commits e PRs | 8 |
| `manual-banco-de-dados.md` | DBeaver e SQLTools: instalação, conexões, dicas, consultas ao NetBox | 6 |
| `netbox-capacidades-e-modelagem.md` | Capacidades do NetBox, caso de uso de rede e VMware, análise do modelo de dados (198 tabelas) | 5, 6 |
| `duvidas-do-setup.md` | Dúvidas do roteiro de ferramentas e onde cada uma foi respondida | 1–12 |
| `mcp-remoto.md` | MCP remoto: transportes, Streamable HTTP, segurança, testes em camadas, CI/CD com código e infra separados | 12, 2, 3–5, 7, 8 |
| `projeto-claude-ai.md` | Como este projeto web foi montado e as instruções dele | — |

## Manuais operacionais (`docs/manuais/`)

| Documento | Assunto |
|---|---|
| `backup-e-recuperacao.md` | O que tem backup, como fazer e como testar a restauração |
| `git-e-commits.md` | Regras de branch, commit e PR |
| `mudancas-de-infra.md` | Como mudar infraestrutura com OpenTofu e Ansible (inclusive mudança proposta por IA) |
| `segredos.md` | Operação do dia a dia com sops + age |
| `versoes-e-dependencias.md` | Fixar e atualizar versões; o incidente do Trivy |

## Na raiz

| Documento | Assunto |
|---|---|
| `PROXIMOS-PASSOS.md` | Lista de pendências (resumo em `estado-atual.md`) |
| `README.md` | Apresentação do repositório |

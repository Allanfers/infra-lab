# Índice de documentos do repositório

> O que existe no repositório `infra-lab`, um documento por linha. Os de `docs/fundamentos_para_estudo/` já estão no conhecimento do projeto; para usar qualquer outro numa conversa, peça e eu anexo.
> Atualizado em 15/11/2026.

## Conceitos e planos (`docs/`)

| Documento | Assunto | Tópicos do mapa |
|---|---|---|
| `01-fundamentos.md` | Conceitos da fase inicial: plano de controle × alvos, inventário, containers × VMs × Kubernetes, virtualização, pastas, terminal, mise e Dev Containers, IaC, CI e segurança | 1–5, 7, 8 |
| `02-fase-avancada.md` | Kubernetes e GitOps: reconciliação, arquitetura, objetos, distribuições locais, kubectl/Helm/k9s, ArgoCD | 10, 11 |
| `03-fase-ia.md` | IA: LLM, local × API, Ollama, Claude, tool use, MCP, LiteLLM, Langfuse, evals, segurança | 12 |
| `03.5-plano-implantacao-mcp-remoto/` | Plano do MCP remoto em fases (visão geral + um documento por fase): servidor local, testes e CI, VM `mcp01` e deploy por digest, NetBox somente leitura (oficial, na `mcp01`), servidor customizado do NetBox (fase 4b), TLS e gateway. A fase 1 tem registro de execução (seção 9) | 12, 2, 3–5, 7, 8 |
| `04-plano-implantacao.md` | Plano executado do setup inicial (fases 0 a 3), com registro de execução e problemas | 1–8 |
| `05-duvidas.md` | Dúvidas respondidas: git, segredos, Docker com `mise run`, VMs e cloud-init | 1, 2, 7, 8 |
| `06-plano-implementacao-banco-de-dados.md` | Plano do inventário próprio no MySQL: decisões D1–D8, fases 0 a 3 | 6 |
| `07-plano-implementacao-rede-arista.md` | Plano dos switches Arista cEOS (ceos1, ceos2) via containerlab, com app01 e db01 atrás deles: objetivo, decisões DR1–DR17, fases 0 a 3 | 2, 4, 5 |
| `08-plano-implementacao-openbao.md` | Plano do cofre de segredos OpenBao na VM `bao01`: decisões D1–D8; fases 1 (no ar, TLS, unseal), 2 (policies, auth, backup), 3 (push), 4 (pull com agente na `mcp01`), 5 e 6 opcionais (credencial dinâmica, state do OpenTofu) | 7 |

## Estudo (`docs/fundamentos_para_estudo/`, no conhecimento do projeto)

| Documento | Assunto | Tópicos do mapa |
|---|---|---|
| `mapa-de-aprendizado.md` | Os 12 tópicos completos, com onde está cada um no lab | todos |
| `01-chaves-e-segredos.md` | age, sops, criptografia em envelope, cada consumidor de segredo, onde há texto puro | 7 |
| `mise-e-wrappers.md` | O que é wrapper, as três funções do mise, cenários sem wrapper | 8 |
| `git.md` | Fluxo de branches e comandos para ver histórico de commits e PRs | 8 |
| `manual-banco-de-dados.md` | DBeaver e SQLTools: instalação, conexões, dicas, consultas ao NetBox | 6 |
| `netbox-capacidades-e-modelagem.md` | Capacidades do NetBox, caso de uso de rede e VMware, análise do modelo de dados (198 tabelas) | 5, 6 |
| `duvidas-do-setup.md` | Dúvidas do roteiro de ferramentas e onde cada uma foi respondida | 1–12 |
| `mcp/mcp-remoto.md` | MCP remoto: transportes, Streamable HTTP, segurança, testes em camadas, CI/CD com código e infra separados | 12, 2, 3–5, 7, 8 |
| `mcp/mcp-e-fastmcp-na-pratica.md` | MCP na prática (fase 1): anatomia de tool no FastMCP, protocolo observado com curl, container endurecido, smoke e contrato, MCP Inspector (CLI, TUI e abas), casos de uso, achados | 12, 2, 8 |
| `ci-cd/ci-cd-no-lab.md` | CI/CD no lab: peças (OpenTofu × Ansible × NetBox), entrega × implantação contínua, artefato, digest × tag, GitOps e rollback, o primeiro ciclo completo, o que dispara cada esteira; perguntas de confirmação | 8, 3, 4, 12 |
| `ci-cd/ci-pre-commit-e-pipeline.md` | CI: hook do git × hook do pre-commit, o que roda em cada camada, `ci.yml` e `mcp-servers.yml`, o que é barreira de verdade no lab | 8 |
| `ci-cd/cd-imagens-e-entrega.md` | CD: relação CI × CD, imagem, container, tag e digest, do digest declarado ao container rodando | 8, 2, 11 |
| `ci-cd/testes-de-software.md` | Estudo futuro: o que é um teste, pytest, unitário × integração, dublês, camadas de teste do lab | 8 |
| `equipamentos-de-rede.md` | Equipamentos de rede no lab: Arista cEOS, containerlab e a rede virtual do Linux | 2, 4, 5 |
| `projeto-claude-ai.md` | Como este projeto web foi montado e as instruções dele | — |

## Implantação da rede (`docs/07-rede-arista/`)

| Documento | Assunto | Tópicos do mapa |
|---|---|---|
| `fase-0-preparacao.md` | Fase 0: instalar o containerlab na versão fixada, importar a imagem cEOS-lab e medir a RAM | 2, 8 |
| `fase-1-redes-de-dados.md` | Fase 1: redes isoladas rede-app e rede-db, segunda NIC de app01 e db01, registro no NetBox e endereços pelo Ansible | 3, 4, 5 |
| `fase-2-switches.md` | Fase 2: ceos1 e ceos2 pelo containerlab, ligados às bridges das VMs, com linha de base de roteamento estático na startup-config | 2, 4 |
| `fase-3-netbox-e-ansible.md` | Fase 3: switches no NetBox (DCIM) pelo OpenTofu e configuração Day 1 pelo Ansible lendo o NetBox | 3, 4, 5 |

## Manuais operacionais (`docs/manuais/`)

| Documento | Assunto |
|---|---|
| `backup-e-recuperacao.md` | O que tem backup, como fazer e como testar a restauração |
| `git-e-commits.md` | Regras de branch, commit e PR |
| `mudancas-de-infra.md` | Como mudar infraestrutura com OpenTofu e Ansible (inclusive mudança proposta por IA) |
| `segredos.md` | Operação do dia a dia com sops + age |
| `subir-e-descer-o-lab.md` | Ligar e desligar o lab inteiro ou por partes (NetBox, MySQL, VMs, MCP `lab-hello`), ordem e diagnóstico |
| `versoes-e-dependencias.md` | Fixar e atualizar versões; o incidente do Trivy |

## Na raiz

| Documento | Assunto |
|---|---|
| `PROXIMOS-PASSOS.md` | Lista de pendências (resumo em `estado-atual.md`) |
| `README.md` | Apresentação do repositório |

# Leia primeiro

> Conhecimento do projeto "infra-lab: estudo" no claude.ai. Esta pasta vem do repositório `infra-lab` pela integração com o GitHub.

## Para que serve esta pasta

Dar ao projeto web o contexto mínimo do lab, sempre atualizado, sem carregar os documentos completos em toda conversa.

| Arquivo | O que tem |
|---|---|
| `contexto-do-lab.md` | Máquina, pilha com versões, topologia, fluxo da automação, estrutura do repositório e decisões já tomadas |
| `mapa-de-aprendizado.md` | Os 12 tópicos de estudo, com status, e o conceito que liga todos |
| `estado-atual.md` | Onde estou agora: o que está em andamento e as decisões em aberto |
| `indice-de-documentos.md` | Os documentos do repositório, um por linha, para saber o que já foi estudado |

## Como o projeto web se relaciona com o resto

- **Repositório `infra-lab`**: a fonte da verdade. Código, planos, documentos de estudo e manuais.
- **Claude Code** (terminal, na minha máquina): executa no lab e faz as mudanças no repositório, com branch, PR e CI verde.
- **Projeto web** (aqui): pesquisa, perguntas, comparação de alternativas e rascunhos. Não tem acesso à máquina nem ao repositório além desta pasta.

O ciclo: pesquiso aqui → peço a "versão para o repo" → levo ao Claude Code, que grava em `docs/fundamentos_para_estudo/` e abre o PR → esta pasta é atualizada no mesmo PR → sincronizo o projeto.

## Regras para o contexto

- Documento completo do repositório não fica nesta pasta. Quando precisar dele, peça ("anexe o `01-chaves-e-segredos.md`") e eu anexo na conversa. O `indice-de-documentos.md` diz o que existe.
- Código: eu colo só o trecho em questão.
- Nunca entram aqui: `secrets/` (mesmo cifrado), state do OpenTofu, chaves, senhas.

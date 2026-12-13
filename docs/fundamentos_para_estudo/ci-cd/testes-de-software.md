# Estudo futuro: testes de software

> Tópico do mapa: plataforma (qualidade no CI). Registro de estudo a fazer, aberto em 22/11/2026 a partir da conversa sobre CI. Conceito central: um teste declara o **comportamento desejado** de uma função e verifica se o **comportamento real** bate com ele.

## 1. Motivação

O `mcp-servers.yml` já roda `uv run --frozen pytest -q` no job `testar`, e o inventário próprio (MySQL `inventario`, sincronização do `tofu output -json`, inventário dinâmico para o Ansible) é código Python que corrompe dados em silêncio se estiver errado. Falta entender, com base, como desenhar os testes.

## 2. Conceitos de base (já vistos, para revisar)

| Conceito | Definição curta |
|---|---|
| Interpretador | binário (`python3`) que lê o texto `.py`, gera bytecode e executa. No lab, `uv run` usa o interpretador do `.venv` do projeto |
| Módulo | um arquivo `.py`; `import` deixa as funções dele disponíveis |
| Função | bloco com nome, parâmetros e retorno; só executa quando é chamada |
| pytest | programa Python que coleta arquivos e funções `test_*`, executa cada uma e sai com código ≠ 0 se algum `assert` falhar. Esse código de saída é o que deixa o CI vermelho |
| Teste unitário | chama uma função isolada com entrada conhecida e compara o resultado; não sobe container, banco nem rede |
| Dublê (mock, stub, fake) | substituto de uma dependência externa (MySQL, API do NetBox) que devolve respostas pré-definidas |

## 3. Perguntas em aberto

1. Diferença precisa entre mock, stub e fake, e quando usar cada um (`unittest.mock`, fixture `monkeypatch` do pytest).
2. Fixtures do pytest: escopo, reaproveitamento e dados de exemplo (JSON fictício de `tofu output` com app01 e db01).
3. Parametrização (`pytest.mark.parametrize`) para cobrir limites sem duplicar código.
4. Como testar as tools de um servidor MCP sem cliente conectado e onde termina o unitário e começa o teste de contrato (`contrato/tools.json`, `smoke.sh`).
5. Testes de integração com banco real descartável (service container no GitHub Actions ou Compose) para as migrations do `inventario`.
6. Cobertura: o que a métrica mede e o que não mede.
7. TDD na prática: vale para o lab?
8. Testes para IaC: `tofu test` (OpenTofu), Molecule (Ansible). O que existe e o que se aplica às versões do lab.

## 4. Como escolher os casos (roteiro)

A pergunta guia é "o que esta função promete?" (o que entra e o que sai, não como ela faz por dentro). Daí saem quatro categorias:

| Categoria | Exemplo no lab (`ip_na_rede_do_lab`) |
|---|---|
| Caminho feliz | `10.10.10.5` → verdadeiro |
| Limites | `10.10.10.0`, `10.10.10.255`, `10.10.11.0` |
| Entradas inválidas | `"abc"`, `""`, `None` → falha do jeito definido |
| Regressão | cada bug encontrado vira um teste |

TDD: escrever o teste antes, vê-lo falhar e implementar até passar.

Critério de prioridade: testar primeiro o que causaria **dano silencioso**. No lab, é a sincronização do `tofu output -json` para o banco `inventario`.

## 5. Candidatos a testes no lab

| Alvo | Tipo | Ideia |
|---|---|---|
| Sincronização `tofu output -json` → linhas do `inventario` | unitário | JSON fictício com app01/db01 → 2 registros com IP e MAC corretos; JSON sem campo esperado → erro claro |
| Validação de rede | unitário | casos da seção 4 |
| Inventário dinâmico próprio | unitário com dublê | lista falsa de linhas → grupos `role_*` esperados, sem consultar o MySQL |
| Tools do `lab-hello` | unitário + contrato | chamada direta à função da tool; formato da resposta; erro com argumento inválido |
| Migrations do `inventario` | integração | MySQL 8.4 descartável no CI; aplicar e reverter |

## 6. Ligação com o CI

| Tipo de teste | Etapa do pipeline | Onde fica |
|---|---|---|
| unitário | 1, código-fonte | job `testar` (pytest) |
| contrato / smoke | 3, artefato em execução | job `imagem` (`smoke.sh`) |
| integração com banco | 3 | futuro job com service container |
| pós-deploy | 4 | `mcp:deploy:check`, health check |

## 7. Fontes para começar

- pytest, documentação oficial: https://docs.pytest.org/
- Python, `unittest.mock`: https://docs.python.org/3/library/unittest.mock.html
- GitHub Docs, service containers: https://docs.github.com/en/actions/using-containerized-services/about-service-containers
- OpenTofu, `tofu test`: https://opentofu.org/docs/cli/commands/test/
- Molecule (Ansible): https://ansible.readthedocs.io/projects/molecule/
- Livro: Kent Beck, *Test-Driven Development: By Example* (2002)
- Martin Fowler, "Mocks Aren't Stubs" (comunitário, referência clássica): https://martinfowler.com/articles/mocksArentStubs.html

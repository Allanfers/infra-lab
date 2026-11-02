# Fase 5 — TLS e gateway (exploratória)

> Dois experimentos independentes: (A) colocar TLS na frente do `lab-hello` da `mcp01` com Caddy e uma CA interna; (B) rodar o mesmo servidor sob o ToolHive no notebook e comparar com o Compose direto. Fase de estudo: o resultado esperado é um ADR dizendo o que fica no lab. Estado em 02/11/2026.

Esta fase tem mais pontos **⚠ Verificar** que as anteriores: ToolHive e a combinação Caddy + MCP não foram executados no levantamento.

---

## 1. Objetivo e critérios de pronto

```
Experimento A — TLS na mcp01                          Experimento B — ToolHive no notebook

Claude Code                                           Claude Code
  │ https://mcp01.lab.internal/mcp                      │ http://127.0.0.1:8110/mcp
  │ (confia só na CA do lab via NODE_EXTRA_CA_CERTS)    ▼
  ▼                                                   proxy do ToolHive (thv)
mcp01:443  Caddy (tls internal, sem buffer de SSE)      │
  │ rede Docker "mcp"                                   ▼
  ▼                                                   container lab-hello (gerido pelo thv)
lab-hello:8000 (sem porta publicada)
```

A fase está pronta quando:

- [ ] A: smoke e Claude Code funcionam por `https://mcp01.lab.internal/mcp`; a porta 8100 não está mais publicada na `mcp01`; o certificado é emitido pela CA do Caddy e só o Claude Code e o Inspector confiam nela.
- [ ] B: `thv list` mostra o `lab-hello`; smoke e Claude Code funcionam pelo proxy do ToolHive; você sabe o que o ToolHive acrescenta e quanto custa em RAM.
- [ ] ADR com a decisão: o que fica no lab e o que volta a ser removido.

## 2. Pré-requisitos

| Item | Como conferir |
|---|---|
| Fase 3 concluída | `mise run mcp:mcp01:smoke` passa |
| Acesso sudo no notebook (para `/etc/hosts`) | Terminal separado |
| Para o B: login no GHCR no notebook com permissão de leitura | Ver passo 4.8 da fase 2 |

---

## 2A. Experimento A — TLS com Caddy

### Por que TLS se a rede é privada

O token Bearer vai em texto puro em HTTP. Qualquer processo com acesso à rede `lab-dev` (outra VM comprometida, por exemplo) pode capturá-lo. O README do `netbox-mcp-server` diz o mesmo para implantações reais: terminar TLS num proxy reverso antes de expor a rede. Em empresa, TLS em servidor MCP remoto não é opcional.

### A.1 Nome e resolução

O certificado precisa de um nome. Use `mcp01.lab.internal` (o domínio de topo `.internal` é reservado para uso privado).

No notebook, **terminal separado** (sudo):

```bash
echo '10.10.10.13 mcp01.lab.internal' | sudo tee -a /etc/hosts
getent hosts mcp01.lab.internal
```

Esperado: `10.10.10.13 mcp01.lab.internal`.

Em empresa, o registro iria para o DNS interno; no lab, uma linha em `/etc/hosts` basta e é documentada no `contexto-do-lab.md`. O NetBox também pode guardar o nome (campo DNS name do IP), deixando a fonte de verdade correta.

### A.2 Rede Docker compartilhada na `mcp01`

Mudanças na role `mcp_runtime` da fase 3:

| Antes | Depois |
|---|---|
| `lab-hello` publica `10.10.10.13:8100` | `lab-hello` não publica porta; entra na rede Docker externa `mcp` |
| `FASTMCP_HTTP_ALLOWED_HOSTS: ["10.10.10.13:8100"]` | `["mcp01.lab.internal"]` |

Tarefa nova na role, antes do Compose dos servidores:

```yaml
- name: Rede Docker compartilhada entre proxy e servidores MCP
  ansible.builtin.command:
    cmd: docker network create mcp
  register: rede
  changed_when: rede.rc == 0
  failed_when: rede.rc != 0 and 'already exists' not in rede.stderr
```

No `compose.yaml.j2`: remover `ports`, acrescentar `networks: [mcp]` no serviço e a declaração `networks: { mcp: { external: true } }`.

⚠ **Verificar:** o `Host` que o Caddy repassa ao backend. Por padrão o Caddy preserva o `Host` original da requisição; então o `lab-hello` recebe `mcp01.lab.internal` (sem porta, porque 443 é a padrão de HTTPS). Se o smoke falhar com `421`, inclua também `mcp01.lab.internal:443` na lista.

### A.3 Role `mcp_tls`

```
iac/ansible/roles/mcp_tls/
├── tasks/main.yml
└── templates/
    ├── Caddyfile.j2
    └── compose.yaml.j2
```

`templates/Caddyfile.j2`:

```
{{ mcp_tls_nome }} {
	tls internal
	reverse_proxy lab-hello:8000 {
		flush_interval -1
	}
}
```

| Diretiva | Efeito |
|---|---|
| `tls internal` | O Caddy cria uma CA própria e emite o certificado para o nome, sem ACME nem internet |
| `reverse_proxy lab-hello:8000` | Encaminha pelo nome do serviço na rede Docker `mcp` |
| `flush_interval -1` | Repassa cada pedaço da resposta imediatamente. O Streamable HTTP usa SSE; um proxy que acumula a resposta quebra o progresso e atrasa resultados. O Caddy já faz isso sozinho para `text/event-stream`, mas a diretiva explícita evita depender disso. |

`templates/compose.yaml.j2`:

```yaml
services:
  caddy:
    image: "{{ mcp_tls_imagem_caddy }}"   # caddy:<versão>@sha256:<digest>
    restart: unless-stopped
    ports:
      - "{{ ansible_default_ipv4.address }}:443:443"
    volumes:
      - ./Caddyfile:/etc/caddy/Caddyfile:ro
      - caddy_data:/data
      - caddy_config:/config
    networks: [mcp]
    mem_limit: 128m

volumes:
  caddy_data: {}
  caddy_config: {}

networks:
  mcp:
    external: true
```

O volume `caddy_data` guarda a CA. Sem ele, cada recriação do container geraria uma CA nova e o cliente deixaria de confiar.

`tasks/main.yml`: diretório `/opt/mcp/caddy`, os dois templates e um `community.docker.docker_compose_v2` com `wait: true`, como na `mcp_runtime`. Play no `site.yml` com `tags: [mcp, tls]`, depois do play da `mcp_runtime`.

Variáveis no `group_vars` do grupo MCP:

```yaml
mcp_tls_nome: mcp01.lab.internal
mcp_tls_imagem_caddy: caddy:<versão>@sha256:<digest>
```

```bash
mise run mcp:deploy
```

### A.4 Confiar na CA só onde precisa

Copiar o certificado raiz (público) da CA do Caddy para o notebook, fora do repositório:

```bash
mkdir -p ~/.config/infra-lab
ssh <usuario-do-lab>@10.10.10.13 \
  'sudo docker compose -f /opt/mcp/caddy/compose.yaml exec -T caddy cat /data/caddy/pki/authorities/local/root.crt' \
  > ~/.config/infra-lab/ca-mcp01.crt
openssl x509 -in ~/.config/infra-lab/ca-mcp01.crt -noout -subject -enddate
```

Esperado: um sujeito com "Caddy Local Authority" e a data de validade.

⚠ **Verificar:** o caminho `pki/authorities/local/root.crt` dentro de `/data/caddy` na versão do Caddy escolhida.

Testes:

```bash
curl -sS --cacert ~/.config/infra-lab/ca-mcp01.crt https://mcp01.lab.internal/health
curl -sS https://mcp01.lab.internal/health              # deve falhar: CA desconhecida
curl -sS -m 3 http://10.10.10.13:8100/health            # deve falhar: porta não publicada
```

Para clientes Node (Claude Code e Inspector), a variável `NODE_EXTRA_CA_CERTS` acrescenta CAs à lista confiável **só daquele processo**. Na task `claude` e nas tasks de smoke:

```bash
NODE_EXTRA_CA_CERTS="$HOME/.config/infra-lab/ca-mcp01.crt"
```

Por que não instalar a CA no sistema: uma CA no repositório de confiança do sistema vale para todo HTTPS da máquina. Se a chave privada da CA (que está na `mcp01`) vazar, quem a tiver consegue se passar por qualquer site para o notebook. Com `NODE_EXTRA_CA_CERTS`, o alcance fica limitado a dois programas.

Atualizar a task de smoke da `mcp01` (URL `https://mcp01.lab.internal/mcp` e a variável acima) e a entrada `lab-hello-mcp01` do `.mcp.json` para a URL HTTPS.

### A.5 Ver que o token não trafega mais aberto

Num terminal separado, na `mcp01`:

```bash
sudo tcpdump -A -i any 'tcp port 443' | grep -i authorization
```

Rode o smoke. Esperado: nenhuma linha (o tráfego está cifrado). Compare com a fase 1, em que o tcpdump mostrava os cabeçalhos.

---

## 2B. Experimento B — ToolHive

### O que é e o que se quer observar

O ToolHive (`thv`) roda cada servidor MCP como container e coloca um proxy HTTP na frente, gerado por ele. Pode aplicar perfis de permissão de rede, injetar segredos e, em Kubernetes, ser operado por um operador com recurso `MCPServer`.

Perguntas que o experimento responde:

1. O que muda no ciclo de vida do servidor em relação ao Compose da fase 1?
2. Quanto de RAM o ToolHive acrescenta?
3. O proxy dele interfere no protocolo (cabeçalhos da revisão 2026-07-28, SSE)?

### B.1 Instalar

O ToolHive é um binário Go único. Prefira instalar pelo mise, para manter a versão fixada junto do resto:

```bash
mise use "github:stacklok/toolhive@<versão>"
thv version
```

⚠ **Verificar:** se o backend `github:` do mise encontra o binário `thv` nos assets da release. Se não, baixe o `toolhive_<versão>_linux_amd64.tar.gz` da página de releases, confira o checksum publicado e coloque o `thv` num diretório do `PATH`.

### B.2 Rodar o `lab-hello` sob o ToolHive

```bash
thv run --name lab-hello \
  --transport streamable-http \
  --target-port 8000 \
  --proxy-port 8110 \
  ghcr.io/allanfers/mcp-lab-hello@sha256:<digest>
thv list
```

| Flag | Significado |
|---|---|
| `--transport streamable-http` | O servidor já fala HTTP; o ToolHive só faz proxy (sem conversão de stdio) |
| `--target-port 8000` | Porta em que o servidor escuta dentro do container |
| `--proxy-port 8110` | Porta do proxy no notebook, onde o cliente conecta |

Esperado em `thv list`: `lab-hello` em execução e a URL do proxy. Anote a URL exata (caminho incluído).

```bash
docker ps --filter label=toolhive=true
docker stats --no-stream
ss -ltnp | grep 8110
```

O que observar:

- O container tem rótulos do ToolHive.
- Quantos processos/containers o ToolHive acrescenta e quanta memória usam.
- Em qual endereço o proxy escuta. Se for `0.0.0.0`, registre: é diferente da regra do lab.

⚠ **Verificar:** como passar variáveis de ambiente ao container (`thv run --help`), para aplicar `FASTMCP_SHOW_SERVER_BANNER=false` e `FASTMCP_CHECK_FOR_UPDATES=off` como nas outras fases.

### B.3 Testar

```bash
INSPECTOR_VERSION=2.13.0 apps/mcp-servers/scripts/smoke.sh \
  <url-do-proxy-do-thv-list> apps/mcp-servers/lab-hello/contrato/tools.json
```

Esperado: `OK: contrato confere`. O contrato é o mesmo das fases 1 a 3: o servidor não mudou, só quem o executa.

Repita a captura da fase 1 (passo 4.13) na porta 8110 para ver se o proxy preserva `MCP-Protocol-Version`, `Mcp-Method` e `Mcp-Name`.

No `.mcp.json`, entrada temporária `lab-hello-thv` com a URL do proxy. Não use `thv client setup`: ele altera a configuração do Claude Code fora do repositório.

### B.4 Remover

```bash
thv rm -f lab-hello
thv list
```

### B.5 Comparação para o ADR

| Aspecto | Compose (fases 1 e 3) | ToolHive |
|---|---|---|
| Quem define o container | Você, no `compose.yaml` versionado | O `thv`, a partir de flags ou do registro dele |
| Proxy na frente | Nenhum (ou Caddy, no experimento A) | Sempre |
| Permissão de rede de saída | Não controlada | Perfis por servidor |
| Segredos | sops → `.env` | Provedor do ToolHive (cifrado, 1Password) |
| Estado desejado no git | Sim | Só se você versionar os comandos ou um registro próprio |
| Caminho para Kubernetes | Reescrever como manifestos | Operador com recurso `MCPServer` |
| RAM extra | Zero | Medido em B.2 |

Recomendação provisória, a confirmar com os números: no lab, manter Compose + Ansible enquanto houver dois servidores; reavaliar o ToolHive (operador) na fase de Kubernetes, onde o recurso `MCPServer` encaixa no modelo de reconciliação do tópico 10.

---

## 3. Caminho B — empacotado

### 3.1 Experimento A

```text
Implemente o experimento A da fase 5 (docs/03.5-plano-implantacao-mcp-remoto/fase-5-tls-e-gateway.md).
- Branch feat/mcp-tls; PR com CI verde.
- Altere a role mcp_runtime (rede mcp, sem porta publicada, allowed_hosts novo)
  e crie a role mcp_tls. Imagem do Caddy fixada por tag e digest.
- Não edite /etc/hosts: eu faço (sudo).
- Depois do deploy, copie a CA para ~/.config/infra-lab/ca-mcp01.crt e rode os três
  curl do passo A.4, me mostrando a saída.
- Atualize a task mcp:mcp01:smoke, a task claude (NODE_EXTRA_CA_CERTS) e o .mcp.json.
- Resolva os "⚠ Verificar" do experimento A testando.
```

### 3.2 Experimento B

O experimento B é curto e interativo; faça pelo caminho A. Se quiser repetir, uma task:

```toml
[tasks."mcp:thv:hello"]
description = "Roda o lab-hello sob o ToolHive na porta 8110 (experimento)"
run = "thv run --name lab-hello --transport streamable-http --target-port 8000 --proxy-port 8110 ghcr.io/allanfers/mcp-lab-hello@sha256:<digest>"
```

---

## 4. Verificação

| Teste | Esperado |
|---|---|
| `curl --cacert … https://mcp01.lab.internal/health` | `{"status":"ok",...}` |
| `curl https://mcp01.lab.internal/health` sem `--cacert` | Erro de certificado |
| `curl http://10.10.10.13:8100/health` | Falha de conexão |
| Smoke por HTTPS com token | Duas linhas `OK` |
| tcpdump na 443 procurando `authorization` | Nada |
| Smoke pelo proxy do ToolHive | `OK: contrato confere` |

## 5. Problemas comuns

| Sintoma | Causa provável | Ação |
|---|---|---|
| `421` pelo HTTPS | `Host` repassado diferente do `allowed_hosts` | Ver o "⚠ Verificar" do passo A.2 |
| Claude Code: erro de certificado | `NODE_EXTRA_CA_CERTS` não chegou ao processo | Iniciar pela task `claude` |
| Respostas chegam só no final | Proxy acumulando SSE | Conferir `flush_interval -1` |
| CA muda a cada deploy | Volume `caddy_data` ausente ou recriado | Conferir `docker volume ls` na VM |
| `thv run` falha no pull | Notebook sem login no GHCR | Login com token de leitura (fase 2, passo 4.8) |

## 6. Reverter

- A: voltar a `mcp_runtime` ao formato da fase 3 (porta publicada) por `git revert`, `mise run mcp:deploy`, remover a role `mcp_tls` e o Caddy da VM (`docker compose down -v` em `/opt/mcp/caddy`), remover a linha do `/etc/hosts`.
- B: `thv rm -f lab-hello`; remover o binário; apagar a entrada `lab-hello-thv` do `.mcp.json`.

## 7. ADR

`docs/adr/NNNN-mcp-tls-e-gateway.md`: decisão sobre TLS na `mcp01` (recomendação: manter) e sobre gateway (recomendação provisória na seção B.5), com os números de RAM medidos.

---

## 8. Fontes

Consultadas em 01 e 02/11/2026.

- ToolHive — executar servidores (`--transport`, `--target-port`, `--proxy-port`, `--name`, rótulos): https://docs.stacklok.com/toolhive/guides-cli/run-mcp-servers · referência do `thv run`: https://docs.stacklok.com/toolhive/reference/cli/thv_run
- ToolHive — instalação (binários por release): https://docs.stacklok.com/toolhive/guides-cli/install
- ToolHive — operador Kubernetes (`MCPServer`): https://pkg.go.dev/github.com/stacklok/toolhive/cmd/thv-operator
- FastMCP — proxy reverso e SSE (desligar buffer): https://gofastmcp.com/deployment/http.md
- MCP — Streamable HTTP (`X-Accel-Buffering: no` e proxies): https://modelcontextprotocol.io/specification/draft/basic/transports/streamable-http.md
- Caddy — `tls internal` e CA local (guia comunitário): https://oneuptime.com/blog/post/2026-03-20-caddy-reverse-proxy-https-ipv4/markdown ; `flush_interval -1` em proxy de streams (documentação do DuckDB, comunitária para Caddy): https://duckdb.org/docs/current/quack/setup/reverse_proxy ; documentação oficial da diretiva: https://caddyserver.com/docs/caddyfile/directives/reverse_proxy
- `netbox-mcp-server` — recomendação de TLS antes de expor na rede: https://cdn.jsdelivr.net/gh/netboxlabs/netbox-mcp-server@main/README.md

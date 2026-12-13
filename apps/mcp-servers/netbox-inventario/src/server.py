"""Servidor MCP customizado do infra-lab: recorte sanitizado e só leitura do NetBox.

Diferenças em relação ao servidor oficial (netbox-mcp, porta 8101), de propósito:
- Tools específicas (VMs, IPs, tags) em vez de genéricas por object_type.
- Saída montada campo a campo por modelos Pydantic: texto livre do NetBox (description,
  comments, custom_fields, config_context) nunca sai. É o canal de injeção de prompt indireta.
- Todo texto que sai passa por uma lista de caracteres permitidos; fora do padrão, é trocado
  por um marcador. Nome de VM e de tag no NetBox são texto livre.
- Entrada validada (regex, ipaddress) antes de qualquer chamada à API.
- Só GET, só em caminhos fixos, paginação por offset (nunca segue a URL "next" da resposta).

Plano: docs/03.5-plano-implantacao-mcp-remoto/fase-4b-netbox-customizado.md
"""

import ipaddress
import json
import os
import re
import urllib.error
import urllib.parse
import urllib.request
from typing import Annotated, Any

from fastmcp import FastMCP
from fastmcp.exceptions import ToolError
from fastmcp.server.auth import StaticTokenVerifier
from pydantic import BaseModel, Field
from starlette.requests import Request
from starlette.responses import JSONResponse

# Mesma versão do pyproject.toml (o teste test_versao_igual_ao_pyproject garante).
VERSAO = "0.1.0"

# Caminhos da API que o servidor pode ler. Nada fora desta lista é chamado.
_CAMINHOS = {
    "vms": "/api/virtualization/virtual-machines/",
    "ips": "/api/ipam/ip-addresses/",
    "tags": "/api/extras/tags/",
}
_POR_PAGINA = 100
_MAX_ITENS = 500  # teto por chamada de tool: o lab tem 3 VMs; evita respostas gigantes

# Padrões de saída. O que não casar vira _REMOVIDO (o modelo vê que havia algo, não o conteúdo).
_NOME = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,63}")
_SLUG = re.compile(r"[a-z0-9][a-z0-9_-]{0,99}")
_ENDERECO = re.compile(r"[0-9a-fA-F:.]{2,39}/\d{1,3}")
_REMOVIDO = "[removido: fora do padrão]"


def _seguro(valor: Any, padrao: re.Pattern[str]) -> str | None:
    if valor is None or valor == "":
        return None
    texto = str(valor)
    return texto if padrao.fullmatch(texto) else _REMOVIDO


# --- Modelos de saída (a lista de campos É a política de sanitização) ---


class VM(BaseModel):
    nome: str | None
    status: str | None = Field(description="active, offline, planned, staged, failed...")
    papeis: list[str] = Field(description="tags role-* da VM (ex.: role-db)")
    ip_primario: str | None = Field(description="IPv4 primário com máscara")


class VMDetalhe(VM):
    vcpus: float | None
    memoria_mb: int | None
    disco_mb: int | None
    cluster: str | None


class IP(BaseModel):
    endereco: str | None
    status: str | None
    dns: str | None
    vm: str | None = Field(description="VM dona da interface, se houver")
    interface: str | None


class Tag(BaseModel):
    slug: str | None
    nome: str | None


# --- Acesso ao NetBox ---


def _cabecalhos() -> dict[str, str]:
    token = os.environ.get("NETBOX_API_TOKEN", "")
    if not token:
        raise ToolError("NETBOX_API_TOKEN não configurado no servidor")
    # NetBox 4.5+: token v2 (nbt_...) usa "Bearer"; token v1 usa "Token".
    tipo = os.environ.get("NETBOX_TOKEN_TIPO", "Bearer")
    return {"Authorization": f"{tipo} {token}", "Accept": "application/json"}


def _netbox_get(caminho: str, params: dict[str, str | int]) -> dict[str, Any]:
    """Um GET na API do NetBox. Erros viram mensagens genéricas (o corpo nunca é repassado)."""
    base = os.environ.get("NETBOX_URL", "").rstrip("/")
    if not base:
        raise ToolError("NETBOX_URL não configurada no servidor")
    url = f"{base}{caminho}?{urllib.parse.urlencode(params)}"
    pedido = urllib.request.Request(url, headers=_cabecalhos(), method="GET")
    timeout = float(os.environ.get("NETBOX_TIMEOUT", "10"))
    try:
        with urllib.request.urlopen(pedido, timeout=timeout) as resposta:
            return json.load(resposta)
    except urllib.error.HTTPError as erro:
        raise ToolError(f"NetBox respondeu HTTP {erro.code}") from None
    except urllib.error.URLError, TimeoutError:
        raise ToolError("NetBox inacessível") from None


def _listar(chave: str, filtros: dict[str, str] | None = None) -> list[dict[str, Any]]:
    """Todas as páginas, por offset, até _MAX_ITENS."""
    itens: list[dict[str, Any]] = []
    while len(itens) < _MAX_ITENS:
        params: dict[str, str | int] = {
            **(filtros or {}),
            "limit": _POR_PAGINA,
            "offset": len(itens),
        }
        pagina = _netbox_get(_CAMINHOS[chave], params)
        resultados = pagina.get("results", [])
        itens.extend(resultados)
        if len(resultados) < _POR_PAGINA:
            break
    return itens[:_MAX_ITENS]


def _vm(bruto: dict[str, Any]) -> VM:
    tags = [t.get("slug", "") for t in bruto.get("tags") or []]
    ip4 = bruto.get("primary_ip4") or {}
    return VM(
        nome=_seguro(bruto.get("name"), _NOME),
        status=_seguro((bruto.get("status") or {}).get("value"), _SLUG),
        papeis=[s for t in tags if t.startswith("role-") and (s := _seguro(t, _SLUG))],
        ip_primario=_seguro(ip4.get("address"), _ENDERECO),
    )


def _inteiro(valor: Any) -> int | None:
    return int(valor) if isinstance(valor, int | float) else None


# --- Servidor e tools ---


def _autenticacao() -> StaticTokenVerifier | None:
    """Token estático só se MCP_AUTH_TOKEN existir. Sem ela (CI, notebook), servidor aberto."""
    token = os.environ.get("MCP_AUTH_TOKEN")
    if not token:
        return None
    return StaticTokenVerifier(tokens={token: {"sub": "claude-code", "client_id": "infra-lab"}})


mcp = FastMCP(
    "netbox-inventario",
    version=VERSAO,
    auth=_autenticacao(),
    instructions=(
        "Inventário do infra-lab (NetBox), só leitura. Devolve campos selecionados de VMs, "
        "IPs e tags; textos livres do NetBox não são expostos."
    ),
)

_LEITURA = {"readOnlyHint": True, "idempotentHint": True, "openWorldHint": False}

Papel = Annotated[
    str,
    Field(pattern=r"^[a-z0-9][a-z0-9-]{0,49}$", description="papel sem prefixo, ex.: db, app, mcp"),
]
NomeVM = Annotated[str, Field(pattern=r"^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$")]
Prefixo = Annotated[
    str,
    Field(
        pattern=r"^\d{1,3}(\.\d{1,3}){3}/\d{1,2}$", description="prefixo IPv4, ex.: 10.10.10.0/24"
    ),
]


@mcp.tool(annotations=_LEITURA)
def listar_vms(papel: Papel | None = None) -> list[VM]:
    """Lista as VMs do lab com status, papéis (tags role-*) e IP primário.

    Use `papel` para filtrar pela tag role-<papel> (ex.: papel="db" → tag role-db).
    """
    filtros = {"tag": f"role-{papel}"} if papel else None
    try:
        return [_vm(v) for v in _listar("vms", filtros)]
    except ToolError as erro:
        # Tag inexistente: o NetBox responde 400 ao filtro. Para quem pergunta, é "nenhuma VM".
        if papel and "HTTP 400" in str(erro):
            return []
        raise


@mcp.tool(annotations=_LEITURA)
def obter_vm(nome: NomeVM) -> VMDetalhe:
    """Detalhes de uma VM pelo nome exato: papéis, IP, vCPUs, memória (MB), disco (MB), cluster."""
    encontradas = _listar("vms", {"name": nome})
    if not encontradas:
        raise ToolError(f"VM {nome} não encontrada")
    bruto = encontradas[0]
    return VMDetalhe(
        **_vm(bruto).model_dump(),
        vcpus=bruto.get("vcpus") if isinstance(bruto.get("vcpus"), int | float) else None,
        memoria_mb=_inteiro(bruto.get("memory")),
        disco_mb=_inteiro(bruto.get("disk")),
        cluster=_seguro((bruto.get("cluster") or {}).get("name"), _NOME),
    )


@mcp.tool(annotations=_LEITURA)
def listar_ips(prefixo: Prefixo | None = None) -> list[IP]:
    """Lista os endereços IP do NetBox com status, nome DNS e a VM/interface associada.

    Use `prefixo` para limitar a uma rede (ex.: 10.10.10.0/24).
    """
    filtros = None
    if prefixo:
        try:
            rede = ipaddress.IPv4Network(prefixo, strict=False)
        except ValueError:
            raise ToolError("prefixo IPv4 inválido") from None
        filtros = {"parent": str(rede)}
    saida = []
    for bruto in _listar("ips", filtros):
        objeto = bruto.get("assigned_object") or {}
        saida.append(
            IP(
                endereco=_seguro(bruto.get("address"), _ENDERECO),
                status=_seguro((bruto.get("status") or {}).get("value"), _SLUG),
                dns=_seguro(bruto.get("dns_name"), _NOME),
                vm=_seguro((objeto.get("virtual_machine") or {}).get("name"), _NOME),
                interface=_seguro(objeto.get("name"), _NOME),
            )
        )
    return saida


@mcp.tool(annotations=_LEITURA)
def listar_tags() -> list[Tag]:
    """Lista as tags do NetBox (slug e nome). As tags role-* indicam o papel das VMs."""
    return [
        Tag(slug=_seguro(t.get("slug"), _SLUG), nome=_seguro(t.get("name"), _NOME))
        for t in _listar("tags")
    ]


@mcp.custom_route("/health", methods=["GET"])
async def health(request: Request) -> JSONResponse:
    # Não consulta o NetBox: saúde do processo, não da dependência.
    return JSONResponse({"status": "ok", "servidor": "netbox-inventario", "versao": VERSAO})


if __name__ == "__main__":
    mcp.run(
        transport="http",
        host=os.environ.get("MCP_HOST", "0.0.0.0"),
        port=int(os.environ.get("MCP_PORT", "8000")),
    )

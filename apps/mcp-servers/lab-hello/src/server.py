"""Servidor MCP de estudo do infra-lab: duas tools simples e um health check."""

import os
from datetime import UTC, datetime

from fastmcp import FastMCP
from fastmcp.server.auth import StaticTokenVerifier
from starlette.requests import Request
from starlette.responses import JSONResponse


def _autenticacao() -> StaticTokenVerifier | None:
    """Ativa token estático só se MCP_AUTH_TOKEN existir (fase 3). Sem ela, servidor aberto."""
    token = os.environ.get("MCP_AUTH_TOKEN")
    if not token:
        return None
    return StaticTokenVerifier(tokens={token: {"sub": "claude-code", "client_id": "infra-lab"}})


# Mesma versão do pyproject.toml (o teste test_versao_igual_ao_pyproject garante). O projeto
# é "virtual" no uv (não é instalado como pacote), então não dá para ler a versão dos metadados.
VERSAO = "0.2.0"

mcp = FastMCP("lab-hello", version=VERSAO, auth=_autenticacao())


@mcp.tool
def eco(texto: str) -> str:
    """Devolve o texto recebido, sem alteração."""
    return texto


@mcp.tool
def hora_do_servidor() -> str:
    """Hora atual do servidor em ISO 8601, fuso UTC."""
    return datetime.now(UTC).isoformat()


@mcp.custom_route("/health", methods=["GET"])
async def health(request: Request) -> JSONResponse:
    return JSONResponse({"status": "ok", "servidor": "lab-hello", "versao": VERSAO})


if __name__ == "__main__":
    mcp.run(
        transport="http",
        host=os.environ.get("MCP_HOST", "0.0.0.0"),
        port=int(os.environ.get("MCP_PORT", "8000")),
    )

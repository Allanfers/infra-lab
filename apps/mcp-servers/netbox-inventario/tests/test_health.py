"""Testes do /health: rota HTTP fora do protocolo MCP (não é tool, não entra no contrato)."""

import json
import tomllib
from pathlib import Path

from starlette.requests import Request

from server import VERSAO, health


async def test_health_informa_a_versao():
    resposta = await health(Request({"type": "http", "method": "GET", "path": "/health"}))
    assert resposta.status_code == 200
    assert json.loads(resposta.body) == {
        "status": "ok",
        "servidor": "netbox-inventario",
        "versao": VERSAO,
    }


def test_versao_igual_ao_pyproject():
    pyproject = Path(__file__).parent.parent / "pyproject.toml"
    assert VERSAO == tomllib.loads(pyproject.read_text())["project"]["version"]

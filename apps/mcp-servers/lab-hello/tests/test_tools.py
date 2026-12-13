"""Testes unitários do lab-hello: cliente e servidor ligados em memória, sem rede."""

from datetime import datetime

from fastmcp import Client

from server import mcp


async def test_tools_publicadas():
    async with Client(mcp) as client:
        nomes = {tool.name for tool in await client.list_tools()}
    assert nomes == {"eco", "hora_do_servidor"}


async def test_eco_devolve_o_texto():
    async with Client(mcp) as client:
        resultado = await client.call_tool("eco", {"texto": "teste do lab"})
    assert resultado.data == "teste do lab"


async def test_hora_em_iso8601_com_fuso():
    async with Client(mcp) as client:
        resultado = await client.call_tool("hora_do_servidor", {})
    momento = datetime.fromisoformat(resultado.data)
    assert momento.tzinfo is not None

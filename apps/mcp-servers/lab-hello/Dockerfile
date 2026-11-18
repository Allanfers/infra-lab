# Imagem do servidor MCP lab-hello. Bases fixadas por digest (docs/manuais/versoes-e-dependencias.md).
# Python 3.14.9 = mesma versão do mise.toml. Digests conferidos em 10/11/2026.
FROM python:3.14.9-slim@sha256:35caba83af2fe6da9a5d922f9b0156f21d1246a48278c58a08bd253303ba42e8
# Liga o pacote do GHCR a este repositório (herda dele quem pode ver a imagem privada)
LABEL org.opencontainers.image.source="https://github.com/Allanfers/infra-lab"
COPY --from=ghcr.io/astral-sh/uv:0.13.5@sha256:32a7bb39b496babbd997b0a39a4d66c126bdaf5661b302bf6f06abda8deca6ff /uv /bin/uv

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    UV_PYTHON_DOWNLOADS=never

WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev

COPY src/ ./src/

USER 65534
EXPOSE 8000
CMD ["/app/.venv/bin/python", "src/server.py"]

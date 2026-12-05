# Imagem do servidor MCP netbox-inventario, em dois estágios (mesma base do lab-hello). Bases fixadas por digest
# (docs/manuais/versoes-e-dependencias.md). Python 3.14.10 = mesma versão do mise.toml.
# Digests conferidos em 17/11/2026.

# --- Estágio 1: instala as dependências com o uv (o uv não vai para a imagem final)
FROM python:3.14.10-slim@sha256:9aaa474097d094040649f2162a627c0049b408f52138d980916788d80f04802f AS build
COPY --from=ghcr.io/astral-sh/uv:0.13.5@sha256:32a7bb39b496babbd997b0a39a4d66c126bdaf5661b302bf6f06abda8deca6ff /uv /bin/uv

ENV PYTHONDONTWRITEBYTECODE=1 \
    UV_PYTHON_DOWNLOADS=never \
    UV_LINK_MODE=copy

WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev

# --- Estágio 2: só o Python da base, o .venv e o código
FROM python:3.14.10-slim@sha256:9aaa474097d094040649f2162a627c0049b408f52138d980916788d80f04802f
# Liga o pacote do GHCR a este repositório (herda dele quem pode ver a imagem privada)
LABEL org.opencontainers.image.source="https://github.com/Allanfers/infra-lab"

# zlib1g (CVE-2026-85091), libzstd1 (CVE-2026-124851) e OpenSSL (CVE-2026-107494 e
#   CVE-2026-124709): correções de segurança que a base ainda não traz; versões fixadas.
#   Remover cada linha quando o digest da base já vier com ela (o Trivy acusa se faltar).
# pip/ensurepip: o servidor usa o .venv do uv; o pip da base só traz bibliotecas vendorizadas
#   antigas (urllib3, msgpack, setuptools) que o Trivy aponta e que nada aqui executa.
RUN apt-get update \
    && apt-get install -y --no-install-recommends --only-upgrade \
       zlib1g=1:1.3.dfsg+really1.3.1-1+deb13u1 \
       libzstd1=1.5.7+dfsg-1+deb13u1 \
       libssl3t64=3.5.10-1~deb13u1 \
       openssl=3.5.10-1~deb13u1 \
       openssl-provider-legacy=3.5.10-1~deb13u1 \
    && rm -rf /var/lib/apt/lists/* \
    && rm -rf /usr/local/lib/python3.14/site-packages/pip \
              /usr/local/lib/python3.14/site-packages/pip-*.dist-info \
              /usr/local/lib/python3.14/ensurepip/_bundled \
              /usr/local/bin/pip /usr/local/bin/pip3*

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1

WORKDIR /app
COPY --from=build /app/.venv ./.venv
COPY src/ ./src/

USER 65534
EXPOSE 8000
CMD ["/app/.venv/bin/python", "src/server.py"]

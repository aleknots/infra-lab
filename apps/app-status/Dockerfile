# syntax=docker/dockerfile:1
# =============================================================================
# app-status: app de teste dos labs (módulo 17). Mesma ideia da app-banner do
# kustomize-env-demo, mas com uma integração de verdade: testa o banco de dados
# a cada acesso e mostra "Parabéns" (verde) ou uma tela de erro genérica (vermelha).
#
# Build (pasta labs/app-status/app):
#   docker build -t app-status:1.0 --build-arg APP_VERSAO=1.0 .
# Atrás de proxy com inspeção TLS (rede da empresa), passe o proxy e a CA:
#   docker build -t app-status:1.0 --build-arg APP_VERSAO=1.0 \
#     --build-arg HTTPS_PROXY="$HTTPS_PROXY" \
#     --secret id=ca,src=/etc/ssl/certs/ca-certificates.crt .
# A CA entra como "build secret": é usada só no pip e NÃO fica gravada na imagem.
# =============================================================================

# ESTÁGIO 1: instala as bibliotecas dos bancos num ambiente virtual isolado.
FROM python:3.13-slim AS build
COPY requirements.txt /tmp/requirements.txt
# $CA fica sem aspas de propósito: vazio = sem argumento; preenchido = "--cert arquivo".
# hadolint ignore=SC2086
RUN --mount=type=secret,id=ca,required=false \
    python -m venv /opt/venv \
 && CA=""; [ -s /run/secrets/ca ] && CA="--cert /run/secrets/ca"; \
    /opt/venv/bin/pip install --no-cache-dir --disable-pip-version-check $CA -r /tmp/requirements.txt

# ESTÁGIO 2: imagem final, só com o Python, o venv pronto e o código.
FROM python:3.13-slim
ARG APP_VERSAO=dev
LABEL org.opencontainers.image.title="app-status" \
      org.opencontainers.image.description="App de teste dos labs: tela de sucesso ou de erro genérico" \
      org.opencontainers.image.version="${APP_VERSAO}"
ENV APP_VERSAO=${APP_VERSAO} \
    PATH=/opt/venv/bin:$PATH \
    PYTHONUNBUFFERED=1 \
    PORTA=8080
COPY --from=build /opt/venv /opt/venv
COPY app.py /app/app.py
# Roda como usuário comum (não root): exigência comum de Kyverno/PSA nos clientes.
# O usuário precisa EXISTIR no /etc/passwd: bibliotecas como o PyMySQL perguntam o nome
# do usuário do sistema e falham com um UID "anônimo".
RUN useradd --uid 10001 --no-create-home --shell /usr/sbin/nologin app
USER 10001
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s CMD ["python", "-c", "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8080/healthz', timeout=2)"]
CMD ["python", "/app/app.py"]

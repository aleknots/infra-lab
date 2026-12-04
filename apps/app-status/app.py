"""app-status: app de teste dos labs (módulo 17, usando os bancos do módulo 11).

Uma tela só, no estilo da app-banner do kustomize-env-demo:
- tudo certo  -> fundo verde, "Parabéns! Aplicação respondendo." (HTTP 200)
- falhou      -> fundo vermelho, mensagem genérica e um código de suporte (HTTP 503)

O usuário NUNCA vê onde está o erro (host, banco, senha, stack trace). O detalhe
vai só para o log do container, junto com o mesmo código de suporte: quem tem
acesso ao `kubectl logs` encontra a causa; quem está na tela não aprende nada
sobre a infraestrutura. É o que se espera de uma aplicação em produção.

Configuração (variáveis de ambiente):
  APP_NOME, AMBIENTE, APP_VERSAO        textos exibidos na tela
  BANCO                                 nenhum | postgres | mysql | mongodb
  DB_HOST, DB_PORTA, DB_NOME            onde está o banco (ConfigMap)
  DB_USUARIO, DB_SENHA                  credenciais (Secret)
  DB_TIMEOUT                            segundos para desistir da conexão (padrão 3)
"""

import html
import json
import os
import secrets
import signal
import socket
import sys
import time
from datetime import UTC, datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

CFG = {
    "app": os.environ.get("APP_NOME", "app-status"),
    "ambiente": os.environ.get("AMBIENTE", "LOCAL"),
    "versao": os.environ.get("APP_VERSAO", "dev"),
    "banco": os.environ.get("BANCO", "nenhum").lower(),
    "host": os.environ.get("DB_HOST", ""),
    "porta": os.environ.get("DB_PORTA", ""),
    "nome": os.environ.get("DB_NOME", ""),
    "usuario": os.environ.get("DB_USUARIO", ""),
    "senha": os.environ.get("DB_SENHA", ""),
    "timeout": int(os.environ.get("DB_TIMEOUT", "3")),
}
POD = socket.gethostname()
NOME_BANCO = {"postgres": "PostgreSQL", "mysql": "MySQL", "mongodb": "MongoDB"}


def log(nivel, mensagem, **extra):
    """Log estruturado (uma linha JSON por evento), como Loki/Graylog/CloudWatch esperam."""
    registro = {
        "hora": datetime.now(UTC).isoformat(timespec="seconds"),
        "nivel": nivel,
        "app": CFG["app"],
        "pod": POD,
        "mensagem": mensagem,
        **extra,
    }
    print(json.dumps(registro, ensure_ascii=False), file=sys.stdout, flush=True)


def testar_banco():
    """Abre uma conexão, faz uma consulta mínima e fecha. Lança exceção se falhar."""
    banco, t = CFG["banco"], CFG["timeout"]
    if banco == "nenhum":
        return
    if banco == "postgres":
        import psycopg

        with psycopg.connect(
            host=CFG["host"], port=CFG["porta"] or 5432, dbname=CFG["nome"],
            user=CFG["usuario"], password=CFG["senha"], connect_timeout=t,
        ) as conn:
            conn.execute("SELECT 1").fetchone()
    elif banco == "mysql":
        import pymysql

        conn = pymysql.connect(
            host=CFG["host"], port=int(CFG["porta"] or 3306), database=CFG["nome"],
            user=CFG["usuario"], password=CFG["senha"], connect_timeout=t, read_timeout=t,
        )
        try:
            with conn.cursor() as cur:
                cur.execute("SELECT 1")
                cur.fetchone()
        finally:
            conn.close()
    elif banco == "mongodb":
        from pymongo import MongoClient

        cliente = MongoClient(
            host=CFG["host"], port=int(CFG["porta"] or 27017),
            username=CFG["usuario"], password=CFG["senha"], authSource="admin",
            serverSelectionTimeoutMS=t * 1000, connectTimeoutMS=t * 1000,
        )
        try:
            cliente.admin.command("ping")
        finally:
            cliente.close()
    else:
        raise ValueError(f"BANCO desconhecido: {banco!r} (use nenhum, postgres, mysql ou mongodb)")


def checar():
    """Retorna (ok, codigo_suporte). Em caso de falha, registra o detalhe no log."""
    inicio = time.monotonic()
    try:
        testar_banco()
        return True, None
    except Exception as erro:  # noqa: BLE001 - qualquer falha vira tela genérica
        codigo = secrets.token_hex(4).upper()
        log(
            "ERRO", "falha na integração com o banco de dados",
            codigo_suporte=codigo, banco=CFG["banco"], destino=f"{CFG['host']}:{CFG['porta']}",
            tipo_erro=type(erro).__name__, detalhe=str(erro).strip()[:500],
            duracao_ms=int((time.monotonic() - inicio) * 1000),
        )
        return False, codigo


ESTILO = """
html,body{margin:0;height:100%;font-family:system-ui,sans-serif;background:BG}
main{min-height:100%;display:grid;place-content:center;justify-items:center;gap:.5em;
     color:#fff;text-align:center;padding:0 16px}
.titulo{font-size:clamp(2rem,8vw,4.5rem);font-weight:700}
.texto{font-size:clamp(1rem,3vw,1.6rem);max-width:36em}
.rodape{margin-top:1.5em;font-size:.95rem;letter-spacing:.08em;text-transform:uppercase;opacity:.85}
.codigo{font-family:ui-monospace,monospace;font-size:1.3rem;background:rgba(0,0,0,.25);
        padding:.2em .6em;border-radius:6px}
"""


def pagina(ok, codigo):
    e = html.escape
    if ok:
        aba = CFG["app"]
        # Na tela de sucesso, o nome do pod ajuda a ver o balanceamento entre réplicas.
        rodape = f'{e(CFG["ambiente"])} · {e(CFG["versao"])} · {e(POD)}'
        bg, titulo = "#2e7d32", "Parabéns! Aplicação respondendo."
        if CFG["banco"] == "nenhum":
            texto = "O container subiu e o Kubernetes está entregando as requisições."
        else:
            texto = f"Conexão com o banco de dados {NOME_BANCO.get(CFG['banco'], '')} funcionando."
        extra = ""
    else:
        # Na tela de erro, nada de nome de app, pod, banco ou host: só o código de suporte.
        aba = "Serviço indisponível"
        rodape = f'{e(CFG["ambiente"])} · {e(CFG["versao"])}'
        bg, titulo = "#c62828", "Ops! Não foi possível concluir sua solicitação."
        texto = ("Estamos com uma instabilidade temporária. Tente novamente em alguns minutos. "
                 "Se o problema continuar, informe ao suporte o código abaixo.")
        extra = f'<div class="codigo">{e(codigo)}</div>'
    return f"""<!DOCTYPE html>
<html lang="pt-BR"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{e(aba)}</title><style>{ESTILO.replace("BG", bg)}</style></head>
<body><main><div class="titulo">{titulo}</div><div class="texto">{texto}</div>{extra}
<div class="rodape">{rodape}</div></main></body></html>"""


class Handler(BaseHTTPRequestHandler):
    # Não anunciar "BaseHTTP/0.6 Python/3.x" (nem o nome da app) no cabeçalho Server:
    # menos pista para quem procura versões vulneráveis.
    def version_string(self):
        return "web"

    def responder(self, status, corpo, tipo):
        dados = corpo.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", tipo)
        self.send_header("Content-Length", str(len(dados)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'")
        self.end_headers()
        self.wfile.write(dados)

    def do_GET(self):  # nome exigido pelo http.server
        caminho = self.path.split("?")[0]
        if caminho == "/":
            ok, codigo = checar()
            self.responder(200 if ok else 503, pagina(ok, codigo), "text/html; charset=utf-8")
        elif caminho == "/healthz":
            # liveness: só diz se o processo está vivo. NÃO depende do banco.
            self.responder(200, '{"status":"vivo"}', "application/json")
        elif caminho == "/readyz":
            # readiness "profunda": depende do banco. Veja no módulo 17 por que NÃO usamos na probe.
            ok, codigo = checar()
            corpo = {"status": "pronto"} if ok else {"status": "indisponivel", "codigo_suporte": codigo}
            self.responder(200 if ok else 503, json.dumps(corpo), "application/json")
        else:
            self.responder(404, '{"erro":"não encontrado"}', "application/json")

    def log_message(self, formato, *args):
        # Access log também em JSON; /healthz fica de fora para não poluir (a probe chama a cada 10 s).
        if not self.path.startswith("/healthz"):
            log("INFO", "requisição", caminho=self.path, status=args[1] if len(args) > 1 else "",
                cliente=self.client_address[0])


def encerrar(sinal, _quadro):
    """O Kubernetes manda SIGTERM antes de matar o pod: sair com código 0 (encerramento limpo).
    Sem isso, o Python morre pelo sinal e o pod antigo aparece como "Error" no rollout."""
    log("INFO", "encerrando", sinal=signal.Signals(sinal).name)
    sys.exit(0)


if __name__ == "__main__":
    signal.signal(signal.SIGTERM, encerrar)
    porta = int(os.environ.get("PORTA", "8080"))
    log("INFO", "iniciando", porta=porta, banco=CFG["banco"], ambiente=CFG["ambiente"], versao=CFG["versao"])
    ThreadingHTTPServer(("0.0.0.0", porta), Handler).serve_forever()

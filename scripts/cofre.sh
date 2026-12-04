#!/bin/bash
# Cofre de segredos do lab (OpenBao, a versão aberta do HashiCorp Vault: mesma API).
#
#   bash scripts/cofre.sh iniciar                 1ª vez: inicializa, destrava, cria políticas e tokens
#   bash scripts/cofre.sh destravar               depois de religar o PC (o cofre sobe TRAVADO)
#   bash scripts/cofre.sh status                  inicializado? travado? quais segredos existem?
#   bash scripts/cofre.sh ler <caminho> [campo]   ex.: ler plataforma/gitea-admin senha
#   bash scripts/cofre.sh gravar <caminho>        lê linhas campo=valor da entrada padrão
#
# Onde ficam as chaves do cofre: ~/.config/infra-lab (fora do repositório, só o seu usuário lê).
#   init.json        chave de destravamento + token root (em empresa: com 3 a 5 pessoas diferentes)
#   token-terraform  lê e grava em lab/*  (Terraform, Atlantis)
#   token-ansible    só LÊ lab/*          (Ansible, scripts)
set -euo pipefail

ADDR="${VAULT_ADDR:-http://172.30.0.13:8200}"
DIR="${LAB_COFRE_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/infra-lab}"
MOUNT="lab"
TTL="8760h"   # tokens de 1 ano: lab. Em empresa: horas, e renovados por quem usa

# -- utilitários ---------------------------------------------------------------
api() {   # api MÉTODO caminho [json] (token em $TOKEN)
  local m="$1" p="$2" d="${3:-}"
  curl -sS --noproxy '*' -X "$m" -H "X-Vault-Token: ${TOKEN:-}" \
    ${d:+-H 'Content-Type: application/json' -d "$d"} "$ADDR/v1/$p"
}
campo() { python3 -c 'import json,sys
d=json.load(sys.stdin)
for k in sys.argv[1].split("."):
    d=d.get(k) if isinstance(d, dict) else None
print("" if d is None else (json.dumps(d) if isinstance(d,(dict,list)) else d))' "$1"; }
saude() { curl -s --noproxy '*' -m 3 "$ADDR/v1/sys/health?sealedcode=200&uninitcode=200&standbycode=200" 2>/dev/null || true; }
root() { [ -f "$DIR/init.json" ] || { echo "sem $DIR/init.json: rode 'bash scripts/cofre.sh iniciar'" >&2; exit 1; }
         campo root_token <"$DIR/init.json"; }
token_de() { cat "$DIR/token-$1" 2>/dev/null || true; }

esperar() {
  for _ in $(seq 1 60); do [ -n "$(saude)" ] && return 0; sleep 1; done
  echo "o cofre não responde em $ADDR (o container lab-cofre está rodando?)" >&2; exit 1
}

destravar() {
  esperar
  [ "$(saude | campo sealed)" = "True" ] || return 0
  local chave; chave=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["keys_base64"][0])' "$DIR/init.json")
  api PUT sys/unseal "{\"key\":\"$chave\"}" >/dev/null
  echo "cofre destravado"
}

# -- iniciar: idempotente (pode rodar quantas vezes quiser) ----------------------
iniciar() {
  esperar
  mkdir -p "$DIR"; chmod 700 "$DIR"
  if [ "$(saude | campo initialized)" != "True" ]; then
    # Lab: 1 chave e 1 necessária. Em empresa: 5 chaves, 3 para abrir (ninguém abre sozinho),
    # ou auto-unseal com KMS da nuvem.
    TOKEN="" api PUT sys/init '{"secret_shares":1,"secret_threshold":1}' >"$DIR/init.json"
    chmod 600 "$DIR/init.json"
    rm -f "$DIR"/token-*
    echo "cofre inicializado (chaves em $DIR/init.json)"
  elif [ ! -f "$DIR/init.json" ]; then
    echo "o cofre já foi inicializado, mas $DIR/init.json não existe neste PC." >&2
    echo "Sem a chave não dá para abrir. Recrie: terraform -chdir=terraform/00-base apply -replace=docker_volume.cofre" >&2
    exit 1
  fi
  destravar
  TOKEN=$(root)

  # Motor de segredos KV versão 2 em lab/ (guarda versões: dá para ver e voltar a anterior)
  if ! api GET sys/mounts | campo "$MOUNT/.type" | grep -q kv; then
    api POST "sys/mounts/$MOUNT" '{"type":"kv","options":{"version":"2"},"description":"segredos do infra-lab"}' >/dev/null
    echo "motor kv-v2 montado em $MOUNT/"
  fi

  # Políticas: menor privilégio. Quem só precisa ler, não grava.
  politica() { python3 -c 'import json,sys; print(json.dumps({"policy": sys.stdin.read()}))'; }
  api PUT sys/policies/acl/terraform "$(politica <<'HCL'
path "lab/data/*"     { capabilities = ["create", "read", "update", "delete", "list"] }
path "lab/metadata/*" { capabilities = ["read", "list", "delete"] }
HCL
)" >/dev/null
  api PUT sys/policies/acl/ansible "$(politica <<'HCL'
path "lab/data/*"     { capabilities = ["read"] }
path "lab/metadata/*" { capabilities = ["list"] }
HCL
)" >/dev/null

  # Tokens de cada "cliente". Se o atual ainda vale, mantém.
  for quem in terraform ansible; do
    local t; t=$(token_de "$quem")
    if [ -n "$t" ] && [ "$(TOKEN=$t api GET auth/token/lookup-self | campo data.id)" = "$t" ]; then continue; fi
    api POST auth/token/create-orphan \
      "{\"policies\":[\"$quem\"],\"ttl\":\"$TTL\",\"renewable\":true,\"display_name\":\"$quem\"}" \
      | campo auth.client_token >"$DIR/token-$quem"
    chmod 600 "$DIR/token-$quem"
    echo "token '$quem' criado ($DIR/token-$quem)"
  done
}

gravar() {   # stdin: campo=valor por linha
  TOKEN=$(token_de terraform); [ -n "$TOKEN" ] || TOKEN=$(root)
  local dados; dados=$(python3 -c 'import json,sys
d={}
for l in sys.stdin.read().splitlines():
    if "=" in l:
        k,v=l.split("=",1); d[k]=v
print(json.dumps({"data":d}))')
  api POST "$MOUNT/data/$1" "$dados" | campo data.version | sed "s|^|$1: versão |"
}

ler() {
  TOKEN=$(token_de ansible); [ -n "$TOKEN" ] || TOKEN=$(root)
  local r; r=$(api GET "$MOUNT/data/$1")
  if [ -z "$(echo "$r" | campo data.data)" ]; then echo "segredo '$1' não encontrado" >&2; exit 1; fi
  if [ -n "${2:-}" ]; then echo "$r" | campo "data.data.$2"; else echo "$r" | campo data.data; fi
}

status() {
  local s; s=$(saude)
  [ -n "$s" ] || { echo "cofre fora do ar ($ADDR)"; exit 1; }
  echo "endereço:     $ADDR   (interface web: http://localhost:8200)"
  echo "inicializado: $(echo "$s" | campo initialized)   travado: $(echo "$s" | campo sealed)"
  [ "$(echo "$s" | campo sealed)" = "False" ] || exit 0
  TOKEN=$(root)
  listar() { api LIST "$MOUNT/metadata/$1" | campo data.keys | python3 -c 'import json,sys
for k in json.loads(sys.stdin.read() or "[]"): print(k)'; }
  echo "segredos em $MOUNT/ (só os nomes; para o valor: cofre.sh ler <caminho> <campo>):"
  for p in $(listar ""); do
    if [ "${p%/}" != "$p" ]; then for f in $(listar "$p"); do echo "  $p$f"; done; else echo "  $p"; fi
  done
}

case "${1:-}" in
  iniciar)   iniciar ;;
  destravar) [ -f "$DIR/init.json" ] && destravar ;;
  gravar)    gravar "$2" ;;
  ler)       ler "$2" "${3:-}" ;;
  status)    status ;;
  *)         sed -n '2,13p' "$0"; exit 1 ;;
esac

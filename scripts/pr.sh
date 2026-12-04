#!/bin/bash
# Atalhos para trabalhar com pull requests no Gitea pelo terminal (o mesmo dá para fazer na tela).
#
#   bash scripts/pr.sh abrir <branch> "<título>"   envia a branch e abre o PR para a main
#   bash scripts/pr.sh comentar <nº> "<texto>"      ex.: "atlantis apply -p stack1"
#   bash scripts/pr.sh ver <nº>                     mostra os comentários (o Atlantis responde aqui)
#   bash scripts/pr.sh esperar <nº> [segundos]      espera o Atlantis terminar de responder
#   bash scripts/pr.sh merge <nº>                   faz o merge na main
set -euo pipefail
source "$(dirname "$0")/ambiente.sh" >/dev/null
cd "$LAB_RAIZ"

API="http://172.30.0.11:3000/api/v1/repos/lab/infra-lab"
AUTH=(-u "lab-admin:$(lab_segredo plataforma/gitea-admin senha)")   # senha lida do cofre
api() { curl -sS --noproxy '*' "${AUTH[@]}" -H 'Content-Type: application/json' "$@"; }
json() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$1"; }

comentarios() {
  api "$API/issues/$1/comments" | python3 -c '
import json, sys
for c in json.load(sys.stdin):
    print("=" * 70)
    print(c["user"]["login"], " ", c["created_at"][:19])
    print(c["body"])'
}

case "${1:-}" in
  abrir)
    branch="$2"; titulo="$3"
    git -c http.proxy= push -q gitea "$branch"
    api -X POST "$API/pulls" -d "{\"head\":$(json "$branch"),\"base\":\"main\",\"title\":$(json "$titulo")}" \
      | python3 -c 'import json,sys; p=json.load(sys.stdin); n=str(p.get("number", "?")); print("PR #" + n + ": http://localhost:3000/lab/infra-lab/pulls/" + n) if "number" in p else print(p)'
    ;;
  comentar)
    api -X POST "$API/issues/$2/comments" -d "{\"body\":$(json "$3")}" >/dev/null && echo "comentado no PR #$2"
    ;;
  ver)
    comentarios "$2"
    ;;
  esperar)
    # O Atlantis primeiro comenta e depois atualiza o comentário; espera estabilizar.
    # PR sem .tf: o Atlantis não comenta, só marca "atlantis/plan: 0/0 projects" no commit.
    n="$2"; limite="${3:-600}"; antes=""; t=0
    sha=$(api "$API/pulls/$n" | python3 -c 'import json,sys; print(json.load(sys.stdin)["head"]["sha"])')
    while [ "$t" -lt "$limite" ]; do
      agora=$(api "$API/issues/$n/comments" | md5sum)
      [ -n "$antes" ] && [ "$agora" = "$antes" ] && api "$API/issues/$n/comments" | grep -q '"login":"atlantis"' && break
      api "$API/commits/$sha/status" | grep -q '"description":"0/0 projects planned' && { echo "Nenhum projeto do Terraform mudou neste PR (atlantis/plan: 0/0)."; break; }
      antes="$agora"; sleep 15; t=$((t + 15))
    done
    comentarios "$n" | tail -n 80
    ;;
  merge)
    api -X POST "$API/pulls/$2/merge" -d '{"Do":"merge","delete_branch_after_merge":true}' >/dev/null && echo "PR #$2 mergeado"
    git -c http.proxy= fetch -q gitea && echo "rode: git checkout main && git merge --ff-only gitea/main"
    ;;
  *)
    sed -n '2,9p' "$0"; exit 1 ;;
esac

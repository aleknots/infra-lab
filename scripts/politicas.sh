#!/bin/bash
# Testa as políticas (politicas/*.rego) sem subir nada: roda os testes do conftest e,
# se passar o nome de uma stack, confere o plano atual dela contra as políticas.
#
#   bash scripts/politicas.sh            testes unitários das políticas
#   bash scripts/politicas.sh stack1     + plano atual da stack 1 contra as políticas
#
# Usa o conftest do PATH; sem ele, o que vem dentro do container do Atlantis.
set -euo pipefail
LAB_RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
cd "$LAB_RAIZ"

conftest_() {
  if command -v conftest >/dev/null; then
    conftest "$@"
  elif docker inspect -f '{{.State.Running}}' lab-atlantis 2>/dev/null | grep -q true; then
    docker exec lab-atlantis rm -rf /tmp/politicas /tmp/plano.json
    docker cp -q politicas lab-atlantis:/tmp/politicas
    [ -f /tmp/infra-lab-plano.json ] && docker cp -q /tmp/infra-lab-plano.json lab-atlantis:/tmp/plano.json
    local args=()
    for a in "$@"; do
      case "$a" in
        politicas) args+=(/tmp/politicas) ;;
        /tmp/infra-lab-plano.json) args+=(/tmp/plano.json) ;;
        *) args+=("$a") ;;
      esac
    done
    docker exec lab-atlantis conftest "${args[@]}"
  else
    echo "conftest não encontrado: instale (https://www.conftest.dev) ou ligue o Atlantis" >&2
    exit 1
  fi
}

echo "== testes das políticas"
conftest_ verify -p politicas --no-color

case "${1:-}" in
  stack1) pasta=terraform/10-stack1-nginx-mongodb-argocd ;;
  stack2) pasta=terraform/20-stack2-apache-mariadb-jenkins ;;
  "") exit 0 ;;
  *) echo "uso: $0 [stack1|stack2]"; exit 1 ;;
esac

source scripts/ambiente.sh >/dev/null
echo "== plano atual de $1 contra as políticas"
terraform -chdir="$pasta" plan -lock=false -input=false -no-color -out=/tmp/infra-lab.tfplan >/dev/null
terraform -chdir="$pasta" show -json /tmp/infra-lab.tfplan >/tmp/infra-lab-plano.json
rm -f /tmp/infra-lab.tfplan
conftest_ test -p politicas --no-color /tmp/infra-lab-plano.json

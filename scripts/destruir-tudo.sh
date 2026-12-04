#!/bin/bash
# Apaga o laboratório inteiro, na ordem inversa da criação (quem criou é quem apaga).
# As stacks normalmente são destruídas por PR (veja docs/04-dia-a-dia.md); este script é a
# "saída de emergência" para limpar o notebook.
#
#   bash scripts/destruir-tudo.sh
set -euo pipefail
source "$(dirname "$0")/ambiente.sh" >/dev/null
cd "$LAB_RAIZ/terraform"

read -r -p "Isto apaga TODAS as VMs, o Gitea, o Atlantis, o cofre e o estado do Terraform. Digite 'apagar': " ok
[ "$ok" = "apagar" ] || { echo "cancelado"; exit 1; }

for pasta in 20-stack2-apache-mariadb-jenkins 10-stack1-nginx-mongodb-argocd 01-gitea-atlantis; do
  echo "== $pasta"
  # Se o Postgres do estado já não existir, não há o que destruir aqui.
  docker inspect lab-tfstate >/dev/null 2>&1 || break
  terraform -chdir="$pasta" init -input=false -no-color >/dev/null
  terraform -chdir="$pasta" destroy -auto-approve -no-color | tail -1
done

echo "== 00-base"
terraform -chdir=00-base destroy -auto-approve -no-color | tail -1
# O cofre foi apagado junto: as chaves e os tokens dele não abrem mais nada.
rm -rf "$LAB_COFRE_DIR" && echo "chaves do cofre apagadas ($LAB_COFRE_DIR)"
echo "Pronto. Para recomeçar: docs/01-subir-o-laboratorio.md"

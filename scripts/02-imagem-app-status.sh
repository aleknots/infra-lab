#!/bin/bash
# Constrói a imagem da app-status e publica no registry do Gitea (Packages).
# O k3s da stack 1 puxa daqui (veja ansible/roles/k3s/templates/registries.yaml.j2).
#
#   bash scripts/02-imagem-app-status.sh [versão]     (padrão 1.0)
set -euo pipefail
source "$(dirname "$0")/ambiente.sh" >/dev/null
cd "$LAB_RAIZ/apps/app-status"

VERSAO="${1:-1.0}"
IMAGEM="localhost:3000/lab/app-status:$VERSAO"

# Atrás de proxy com inspeção TLS, a CA entra como build secret (não fica na imagem).
ARGS=()
[ -n "${LAB_PROXY:-}" ] && ARGS+=(--build-arg "HTTPS_PROXY=$LAB_PROXY" --build-arg "HTTP_PROXY=$LAB_PROXY")
[ -n "${LAB_CA_CORP:-}" ] && ARGS+=(--secret "id=ca,src=$LAB_CA_BUNDLE")

docker build -q -t "$IMAGEM" --build-arg "APP_VERSAO=$VERSAO" "${ARGS[@]}" .
lab_segredo plataforma/gitea-admin senha | docker login localhost:3000 -u lab-admin --password-stdin >/dev/null
docker push -q "$IMAGEM"
docker logout localhost:3000 >/dev/null   # não deixa a senha gravada em ~/.docker/config.json
echo "publicada: $IMAGEM  (veja em http://localhost:3000/lab/-/packages)"

#!/bin/bash
# Eficiência operacional / custo: recurso parado não gasta (na nuvem: instância "stopped").
#
#   bash scripts/parar.sh              para tudo (stacks e plataforma), guarda os dados
#   bash scripts/parar.sh stack1       para só a stack 1
#   bash scripts/parar.sh --ligar      liga tudo de novo (o systemd das VMs sobe os serviços)
#
# Para APAGAR de verdade, use Terraform (é ele o dono): veja scripts/destruir-tudo.sh.
set -euo pipefail

filtro="label=lab.projeto=infra-lab"
case "${1:-}" in
  stack1|stack2) filtro="label=lab.stack=$1" ;;
esac

if [ "${1:-}" = "--ligar" ]; then
  docker start lab-cofre lab-tfstate lab-gitea lab-atlantis >/dev/null 2>&1 || true
  # O cofre sempre volta TRAVADO (sealed): sem destravar, ninguém lê as senhas.
  bash "$(dirname "$0")/cofre.sh" destravar || true
  ids=$(docker ps -aq --filter "label=lab.projeto=infra-lab")
  [ -n "$ids" ] && docker start $ids >/dev/null
  docker ps --filter "network=infra-lab" --format 'table {{.Names}}\t{{.Status}}'
  exit 0
fi

ids=$(docker ps -q --filter "$filtro")
[ -n "$ids" ] && docker stop $ids >/dev/null && echo "paradas: $(docker ps -a --filter "$filtro" --format '{{.Names}}' | xargs)"
if [ -z "${1:-}" ]; then
  docker stop lab-atlantis lab-gitea lab-tfstate lab-cofre >/dev/null 2>&1 && echo "plataforma parada (Gitea, Atlantis, Postgres, cofre)"
fi

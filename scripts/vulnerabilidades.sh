#!/bin/bash
# Vulnerabilidades conhecidas (CVE) no que o lab roda, com o Trivy. Guia: docs/10-vulnerabilidades.md
#
#   bash scripts/vulnerabilidades.sh imagens            resumo de todas as imagens do lab
#   bash scripts/vulnerabilidades.sh imagem <nome>      detalhe de uma imagem (ALTA e CRÍTICA)
#   bash scripts/vulnerabilidades.sh vm <container>     o que está DENTRO da VM (o que o Ansible instalou)
#   bash scripts/vulnerabilidades.sh sbom <imagem>      lista de componentes (SBOM, CycloneDX)
#   bash scripts/vulnerabilidades.sh config             erros de configuração (Terraform, Dockerfiles, Kubernetes)
#
# Usa o trivy do PATH (o workstation-setup instala); sem ele, a imagem oficial em container.
# Riscos aceitos, com motivo e data de validade: .trivyignore.yaml na raiz do repositório.
set -uo pipefail
LAB_RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
cd "$LAB_RAIZ" || exit 1

TRIVY_VERSAO="0.77.0"   # versão fixa da imagem, se não houver trivy instalado
SAIDA="${XDG_STATE_HOME:-$HOME/.local/state}/infra-lab/vulnerabilidades"
mkdir -p "$SAIDA"
IGNORAR=()
[ -f .trivyignore.yaml ] && IGNORAR=(--ignorefile .trivyignore.yaml)

# Imagens que o lab usa de verdade (plataforma, VMs e aplicação)
IMAGENS=(
  infra-lab/vm-ubuntu:24.04
  localhost:3000/lab/app-status:1.0
  infra-lab/atlantis:v0.49.0
  gitea/gitea:28.3.0
  postgres:17-alpine
  openbao/openbao:2.7.3
)

trivy_() {
  if command -v trivy >/dev/null; then
    trivy "$@"
  else
    # Proxy e CA da empresa entram no container; o banco de CVEs fica num volume (cache).
    local extra=()
    [ -n "${HTTPS_PROXY:-}" ] && extra+=(-e "HTTPS_PROXY=$HTTPS_PROXY" -e "NO_PROXY=${NO_PROXY:-}")
    [ -f /etc/ssl/certs/ca-certificates.crt ] && extra+=(-v /etc/ssl/certs/ca-certificates.crt:/etc/ssl/certs/ca-certificates.crt:ro)
    docker run --rm -v /var/run/docker.sock:/var/run/docker.sock -v infra-lab-trivy:/root/.cache/trivy \
      -v "$LAB_RAIZ:/repo:ro" -w /repo "${extra[@]}" "aquasec/trivy:$TRIVY_VERSAO" "$@"
  fi
}

resumo() {   # json do trivy -> "CRÍTICA ALTA corrigíveis"
  python3 -c '
import json, sys
d = json.load(sys.stdin)
crit = alta = corr = 0
for r in d.get("Results") or []:
    for v in r.get("Vulnerabilities") or []:
        if v["Severity"] == "CRITICAL": crit += 1
        if v["Severity"] == "HIGH": alta += 1
        if v["Severity"] in ("CRITICAL", "HIGH") and v.get("FixedVersion"): corr += 1
print(crit, alta, corr)'
}

case "${1:-}" in
  imagens)
    printf '%-40s %8s %6s %22s\n' IMAGEM CRÍTICA ALTA "COM CORREÇÃO (C+A)"
    for img in "${IMAGENS[@]}"; do
      if ! docker image inspect "$img" >/dev/null 2>&1; then
        printf '%-40s %s\n' "$img" "(não está neste PC)"; continue
      fi
      read -r c a f < <(trivy_ image --quiet --scanners vuln "${IGNORAR[@]}" --format json "$img" 2>/dev/null | resumo)
      printf '%-40s %8s %6s %22s\n' "$img" "$c" "$a" "$f"
    done
    echo
    echo "Comece pelas que têm correção: bash scripts/vulnerabilidades.sh imagem <nome>"
    ;;
  imagem)
    img="${2:?uso: $0 imagem <nome>}"
    trivy_ image --quiet --scanners vuln --severity HIGH,CRITICAL "${IGNORAR[@]}" "$img"
    echo "Só as que já têm correção: acrescente --ignore-unfixed (trivy image --ignore-unfixed $img)"
    ;;
  vm)
    vm="${2:?uso: $0 vm <container, ex.: s2-web>}"
    # A imagem da VM só tem o Ubuntu base; o que o Ansible instalou (Apache, Jenkins, MariaDB...)
    # está no disco do container. Uma "foto" (docker commit) deixa o Trivy ler tudo.
    foto="infra-lab-varredura/$vm:$(date +%Y%m%d%H%M)"
    docker commit --pause=false "$vm" "$foto" >/dev/null || exit 1
    trivy_ image --quiet --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed "${IGNORAR[@]}" "$foto"
    docker rmi -f "$foto" >/dev/null
    echo "Corrigir dentro da VM é trabalho do Ansible (versão nova no defaults/main.yml, por PR), não um apt upgrade à mão."
    ;;
  sbom)
    img="${2:?uso: $0 sbom <imagem>}"
    arq="$SAIDA/sbom-$(echo "$img" | tr '/:' '__').cdx.json"
    trivy_ image --quiet --format cyclonedx "$img" >"$arq" && echo "SBOM: $arq ($(python3 -c 'import json,sys; print(len(json.load(open(sys.argv[1])).get("components", [])))' "$arq") componentes)"
    echo "Depois, sem baixar a imagem de novo: trivy sbom $arq"
    ;;
  config)
    # Da raiz do repositório: Terraform, Dockerfiles e manifests do Kubernetes de uma vez,
    # com os caminhos completos que o .trivyignore.yaml usa.
    trivy_ config --quiet --severity HIGH,CRITICAL --skip-dirs '**/.terraform' "${IGNORAR[@]}" .
    ;;
  *)
    sed -n '2,10p' "$0"; exit 1 ;;
esac

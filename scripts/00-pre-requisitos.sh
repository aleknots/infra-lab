#!/bin/bash
# Prepara a máquina (Linux, WSL2 ou macOS) para o lab. Pode rodar quantas vezes quiser (idempotente).
#   bash scripts/00-pre-requisitos.sh
set -euo pipefail
source "$(dirname "$0")/ambiente.sh" >/dev/null

INFRACOST_VERSAO="v0.10.50"
CURL_CA=(); [ -n "$LAB_CA_BUNDLE" ] && CURL_CA=(--cacert "$LAB_CA_BUNDLE")

ok()   { echo "  ok    $*"; }
falta(){ echo "  FALTA $*"; FALTOU=1; }
FALTOU=0

echo "== Ferramentas que você instala uma vez (veja o README)"
command -v docker >/dev/null && docker info >/dev/null 2>&1 && ok "docker $(docker version -f '{{.Server.Version}}')" || falta "Docker Engine rodando (Linux/install-docker.sh do repo Linux)"
if command -v terraform >/dev/null; then
  v=$(terraform version -json | python3 -c 'import json,sys;print(json.load(sys.stdin)["terraform_version"])')
  python3 -c "import sys;a=tuple(map(int,'$v'.split('.')[:2]));sys.exit(0 if a>=(1,10) else 1)" && ok "terraform $v" || falta "terraform >= 1.10 (tem $v)"
else falta "terraform >= 1.10 (https://developer.hashicorp.com/terraform/install)"; fi
command -v git >/dev/null && ok "git" || falta "git"
command -v python3 >/dev/null && ok "python3" || falta "python3"
[ "$FALTOU" = 0 ] || { echo "Instale o que falta e rode de novo."; exit 1; }

echo "== Ansible num ambiente virtual Python (~/venvs/infra-lab)"
PIP_CERT=() ; [ -n "$LAB_CA_BUNDLE" ] && PIP_CERT=(--cert "$LAB_CA_BUNDLE")
if [ ! -x "$HOME/venvs/infra-lab/bin/ansible-playbook" ]; then
  python3 -m venv "$HOME/venvs/infra-lab"
  "$HOME/venvs/infra-lab/bin/pip" install -q "${PIP_CERT[@]}" --upgrade pip
fi
# Sempre: se o requirements.txt ganhou um pacote (ex.: hvac, para o cofre), ele entra aqui
"$HOME/venvs/infra-lab/bin/pip" install -q "${PIP_CERT[@]}" -r "$LAB_RAIZ/ansible/requirements.txt"
ok "$("$HOME/venvs/infra-lab/bin/ansible" --version | head -1)"
export PATH="$HOME/venvs/infra-lab/bin:$PATH"
[ -n "$LAB_CA_BUNDLE" ] && export SSL_CERT_FILE="$LAB_CA_BUNDLE" REQUESTS_CA_BUNDLE="$LAB_CA_BUNDLE"
ansible-galaxy collection install -r "$LAB_RAIZ/ansible/requirements.yml" >/dev/null
ok "coleções Ansible: $(ansible-galaxy collection list 2>/dev/null | grep -cE 'community.(general|mysql|mongodb|hashi_vault)|ansible.posix') instaladas"

echo "== Infracost $INFRACOST_VERSAO (versão fixa, SHA-256 conferido)"
arq() { case "$1" in x86_64|amd64) echo amd64 ;; aarch64|arm64) echo arm64 ;; *) echo "$1" ;; esac; }
sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }
# baixa infracost-<so>-<arq>, confere o SHA-256 e instala em $2
baixar_infracost() {
  local nome="infracost-$1" t url; t=$(mktemp -d)
  url="https://github.com/infracost/infracost/releases/download/$INFRACOST_VERSAO"
  curl -fsSL "${CURL_CA[@]}" -o "$t/i.tgz" "$url/$nome.tar.gz"
  curl -fsSL "${CURL_CA[@]}" -o "$t/i.sha" "$url/$nome.tar.gz.sha256"
  [ "$(sha256 "$t/i.tgz")" = "$(cut -d' ' -f1 "$t/i.sha")" ] || { echo "  ERRO  checksum do $nome"; exit 1; }
  tar -xzf "$t/i.tgz" -C "$t"; mkdir -p "$(dirname "$2")"
  install -m 0755 "$t/$nome" "$2"; rm -rf "$t"
}
SO=$(uname -s | tr '[:upper:]' '[:lower:]')   # linux ou darwin (macOS)
if ! command -v infracost >/dev/null || [ "$(infracost --version 2>/dev/null | awk '{print $2}')" != "$INFRACOST_VERSAO" ]; then
  baixar_infracost "$SO-$(arq "$(uname -m)")" "$HOME/.local/bin/infracost"
  export PATH="$HOME/.local/bin:$PATH"
fi
ok "$(infracost --version)"
# A imagem do Atlantis é sempre Linux, na arquitetura do Docker (no Mac, a VM do Docker)
IMG_ARQ=$(arq "$(docker info -f '{{.Architecture}}')")
if [ "$SO-$(arq "$(uname -m)")" = "linux-$IMG_ARQ" ]; then
  install -m 0755 "$(command -v infracost)" "$LAB_RAIZ/imagens/atlantis/infracost"
else
  baixar_infracost "linux-$IMG_ARQ" "$LAB_RAIZ/imagens/atlantis/infracost"
fi
ok "infracost linux-$IMG_ARQ para a imagem do Atlantis"
[ -n "$INFRACOST_API_KEY" ] && ok "chave do Infracost definida" || echo "  aviso sem INFRACOST_API_KEY em scripts/lab.env: o resto do lab funciona, mas sem estimativa de custo"

echo "== Chave SSH do Ansible ($LAB_SSH_CHAVE)"
[ -f "$LAB_SSH_CHAVE" ] || ssh-keygen -q -t ed25519 -N "" -C "ansible@infra-lab" -f "$LAB_SSH_CHAVE"
ok "$(ssh-keygen -lf "$LAB_SSH_CHAVE.pub" | awk '{print $1, $2}')"

echo "== Rede do lab (o Ansible entra nas VMs pelo IP 172.30.0.x)"
if [ "$SO" = darwin ]; then
  echo "  aviso macOS: use OrbStack (os IPs dos containers são acessíveis do Mac)."
  echo "        No Docker Desktop esses IPs não são roteados: o Ansible não alcança as VMs."
fi

echo "== Memória do Docker"
docker info -f '{{.MemTotal}}' | awk '{printf "  total: %d MB (o lab completo pede ~3,5 GB; rode uma stack por vez se faltar)\n", $1/1048576}'
echo "Pronto. Próximo passo: README, Parte 1 (plataforma)."

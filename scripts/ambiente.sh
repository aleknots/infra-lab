#!/bin/bash
# Carrega as variáveis do laboratório no seu shell:  source scripts/ambiente.sh
# Use sempre antes de terraform, ansible ou dos outros scripts.

LAB_RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export LAB_RAIZ

LAB_PROXY="" LAB_CA_CORP="" INFRACOST_API_KEY="${INFRACOST_API_KEY:-}"
# shellcheck source=/dev/null
[ -f "$LAB_RAIZ/scripts/lab.env" ] && source "$LAB_RAIZ/scripts/lab.env"
export LAB_PROXY LAB_CA_CORP INFRACOST_API_KEY

# Proxy para o seu shell (terraform init, ansible-galaxy...). A rede do lab fica de fora.
if [ -n "$LAB_PROXY" ]; then
  export HTTP_PROXY="$LAB_PROXY" HTTPS_PROXY="$LAB_PROXY" http_proxy="$LAB_PROXY" https_proxy="$LAB_PROXY"
  export NO_PROXY="localhost,127.0.0.1,172.30.0.0/24,.lab.local" no_proxy="localhost,127.0.0.1,172.30.0.0/24,.lab.local"
fi

# Chave SSH do Ansible (criada pelo 00-pre-requisitos.sh, fica fora do repositório)
export LAB_SSH_CHAVE="$HOME/.ssh/infra-lab"

# Terraform: variáveis que todos os projetos usam
export TF_VAR_proxy="$LAB_PROXY"
export TF_VAR_infracost_api_key="$INFRACOST_API_KEY"
[ -f "$LAB_SSH_CHAVE.pub" ] && TF_VAR_ssh_chave_publica="$(cat "$LAB_SSH_CHAVE.pub")" && export TF_VAR_ssh_chave_publica
# Pacote de CAs do Linux (já com a CA da empresa, instalada com update-ca-certificates).
# pip, curl e o Atlantis usam este arquivo inteiro; só a CA da empresa não basta
# (faltariam as intermediárias e as CAs públicas).
LAB_CA_BUNDLE=""
if [ -n "$LAB_CA_CORP" ]; then
  LAB_CA_BUNDLE="/etc/ssl/certs/ca-certificates.crt"
  export TF_VAR_ca_bundle="$LAB_CA_BUNDLE"
fi
export LAB_CA_BUNDLE

# Cofre de segredos (OpenBao, criado pelo terraform/00-base). Nenhuma senha do lab fica no Git:
# os tokens ficam em ~/.config/infra-lab e as senhas, dentro do cofre. Guia: docs/08-segredos-e-cofre.md
export VAULT_ADDR="http://172.30.0.13:8200"
export LAB_COFRE_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/infra-lab"
lab_segredo() { bash "$LAB_RAIZ/scripts/cofre.sh" ler "$@"; }   # ex.: lab_segredo plataforma/gitea-admin senha
if [ -f "$LAB_COFRE_DIR/token-terraform" ] && docker inspect -f '{{.State.Running}}' lab-cofre 2>/dev/null | grep -q true; then
  bash "$LAB_RAIZ/scripts/cofre.sh" destravar || true    # depois de religar o PC o cofre sobe travado
  VAULT_TOKEN="$(cat "$LAB_COFRE_DIR/token-terraform")"   # Terraform: lê e grava
  LAB_COFRE_TOKEN_ANSIBLE="$(cat "$LAB_COFRE_DIR/token-ansible")"   # Ansible: só lê
  export VAULT_TOKEN LAB_COFRE_TOKEN_ANSIBLE TF_VAR_cofre_token="$VAULT_TOKEN"
  # Estado remoto do Terraform: PostgreSQL da plataforma. A conexão (com a senha) vem do cofre.
  PG_CONN_STR="$(lab_segredo plataforma/tfstate conexao 2>/dev/null || true)"
  export PG_CONN_STR TF_VAR_tfstate_conexao="$PG_CONN_STR"   # o Atlantis usa a mesma conexão
else
  echo "aviso: cofre ainda não criado ou parado (terraform/00-base); sem segredos neste terminal" >&2
fi

# Ansible
export ANSIBLE_CONFIG="$LAB_RAIZ/ansible/ansible.cfg"
[ -d "$HOME/venvs/infra-lab/bin" ] && export PATH="$HOME/venvs/infra-lab/bin:$PATH"
export PATH="$HOME/.local/bin:$PATH"

echo "infra-lab: ambiente carregado (proxy: ${LAB_PROXY:-nenhum}; infracost: $([ -n "$INFRACOST_API_KEY" ] && echo chave ok || echo SEM CHAVE); cofre: $([ -n "${PG_CONN_STR:-}" ] && echo ok || echo indisponível))"

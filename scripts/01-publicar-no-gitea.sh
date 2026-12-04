#!/bin/bash
# Envia o código deste repositório para o Gitea do laboratório (remote "gitea").
# A partir daí, toda mudança de infraestrutura entra por PULL REQUEST e passa pelo Atlantis.
#   bash scripts/01-publicar-no-gitea.sh
set -euo pipefail
source "$(dirname "$0")/ambiente.sh" >/dev/null
cd "$LAB_RAIZ"

GITEA="http://172.30.0.11:3000"
REMOTE="$GITEA/lab/infra-lab.git"   # SEM senha na URL (ela ficaria gravada em .git/config)

[ -d .git ] || { git init -q -b main; git add -A; git commit -q -m "infra-lab: versão inicial"; }
git remote get-url gitea >/dev/null 2>&1 && git remote set-url gitea "$REMOTE" || git remote add gitea "$REMOTE"
# "Ajudante de credencial" do Git: na hora do push, o Git pede usuário e senha a este comando,
# que busca no cofre. A senha não fica em arquivo nenhum. (git help credentials)
git config --unset-all "credential.$GITEA.helper" || true
git config --add "credential.$GITEA.helper" ""   # vazio = ignora outros ajudantes (ex.: o do Windows)
git config --add "credential.$GITEA.helper" \
  "!f() { echo username=lab-admin; echo \"password=\$(bash '$LAB_RAIZ/scripts/cofre.sh' ler plataforma/gitea-admin senha)\"; }; f"

if [ -n "$(git status --porcelain)" ]; then
  echo "Atenção: há mudanças sem commit. Só o que está commitado vai para o Gitea."
fi
git -c http.proxy= push -q gitea HEAD:main
echo "Código publicado: http://localhost:3000/lab/infra-lab (usuário lab-admin; senha: bash scripts/cofre.sh ler plataforma/gitea-admin senha)"
echo "Próximo passo: abra um PR, por exemplo:  bash scripts/pr.sh abrir minha-branch \"Cria a stack 1\""

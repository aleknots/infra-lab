#!/bin/bash
# Quanto custariam as stacks na AWS (sa-east-1)? Compara o perfil "padrao" (como
# muita gente sobe: instância grande, gp2, NAT por AZ, log eterno) com o "otimizado".
# Não precisa de conta AWS: o Terraform só faz plan, e o Infracost lê o plano.
#
#   bash scripts/custos.sh            as duas stacks
#   bash scripts/custos.sh stack1     só uma
#
# Precisa da INFRACOST_API_KEY (grátis) em scripts/lab.env. Veja docs/infracost.md.
set -euo pipefail
source "$(dirname "$0")/ambiente.sh" >/dev/null
[ -n "${INFRACOST_API_KEY:-}" ] || { echo "Defina INFRACOST_API_KEY em scripts/lab.env (veja docs/infracost.md)"; exit 1; }
export AWS_ACCESS_KEY_ID=lab-sem-conta AWS_SECRET_ACCESS_KEY=lab-sem-conta
SAIDA="$LAB_RAIZ/.infracost"; mkdir -p "$SAIDA"

for stack in ${1:-stack1 stack2}; do
  pasta="$LAB_RAIZ/terraform/90-aws-custos/$stack"
  echo; echo "################ $stack ################"
  terraform -chdir="$pasta" init -input=false -no-color >/dev/null
  for perfil in padrao otimizado; do
    terraform -chdir="$pasta" plan -input=false -no-color -var "perfil=$perfil" -out="$SAIDA/$stack-$perfil.tfplan" >/dev/null
    terraform -chdir="$pasta" show -json "$SAIDA/$stack-$perfil.tfplan" > "$SAIDA/$stack-$perfil.json"
  done
  # 1) quanto custa o jeito "padrão"
  infracost breakdown --path "$SAIDA/$stack-padrao.json" --usage-file "$pasta/infracost-usage.yml" \
    --format json --out-file "$SAIDA/$stack-padrao-custo.json" --log-level warn
  infracost output --path "$SAIDA/$stack-padrao-custo.json" --format table --no-color
  # 2) o que muda (e quanto economiza) com o perfil otimizado: é o que o Atlantis mostra no PR
  infracost diff --path "$SAIDA/$stack-otimizado.json" --compare-to "$SAIDA/$stack-padrao-custo.json" \
    --usage-file "$pasta/infracost-usage.yml" --no-color --log-level warn
done

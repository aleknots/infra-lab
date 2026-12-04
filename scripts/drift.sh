#!/bin/bash
# Drift: diferença entre o que a main do Gitea diz que deve existir e o que existe de verdade.
#
#   bash scripts/drift.sh detectar [plataforma|stack1|stack2 ...]   só olha e abre issue no Gitea
#   bash scripts/drift.sh corrigir <stack1|stack2|plataforma>       reconcilia com a main
#   bash scripts/drift.sh ciclo                                     detectar + corrigir (o agendamento roda este)
#   bash scripts/drift.sh agendar ["<OnCalendar>"]                  timer do systemd (padrão: dias úteis, 9h e 14h)
#   bash scripts/drift.sh desagendar | status
#
# Três camadas, três verificações (guia: docs/09-drift-e-reconciliacao.md):
#   Terraform  terraform plan numa cópia LIMPA da main (não na sua pasta de trabalho)
#   Ansible    ansible-playbook --check --diff: o que o playbook mudaria dentro das VMs
#   Argo CD    status de sincronia das aplicações no k3s (ele mesmo corrige: selfHeal)
#
# Correção: Terraform só por PR, aplicado pelo Atlantis e com as políticas passando (fica no
# histórico quem, quando e o quê). Se a correção recriar ou apagar VM, para e pede aprovação
# humana. Ansible: roda o playbook da main.
# Saída de "detectar": 0 sem drift, 2 com drift, 1 erro (como o terraform plan -detailed-exitcode).
set -uo pipefail
# shellcheck source=scripts/ambiente.sh
source "$(dirname "$0")/ambiente.sh" >/dev/null
cd "$LAB_RAIZ" || exit 1

API="http://172.30.0.11:3000/api/v1/repos/lab/infra-lab"
WEB="http://localhost:3000/lab/infra-lab"
ATLANTIS="http://localhost:4141"
MAIN_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/infra-lab/main"          # cópia limpa da main
RELATORIOS="${XDG_STATE_HOME:-$HOME/.local/state}/infra-lab/drift"  # relatórios e logs (30 dias)
AUTOCORRIGIR="${LAB_DRIFT_AUTOCORRIGIR:-sim}"
UNIDADE="infra-lab-drift"
export TF_IN_AUTOMATION=1 ANSIBLE_NOCOLOR=1 ANSIBLE_FORCE_COLOR=0
export TF_PLUGIN_CACHE_DIR="${TF_PLUGIN_CACHE_DIR:-$HOME/.terraform.d/plugin-cache}"
mkdir -p "$TF_PLUGIN_CACHE_DIR" "$RELATORIOS"
chmod 700 "$RELATORIOS"
find "$RELATORIOS" -type f -mtime +30 -delete 2>/dev/null

declare -A PASTA=([stack1]=terraform/10-stack1-nginx-mongodb-argocd [stack2]=terraform/20-stack2-apache-mariadb-jenkins)
declare -A IP_K8S=([stack1]=172.30.0.23)
declare -A RESULTADO=()   # camada -> resumo de uma linha
AGORA="$(date '+%d/%m/%Y %H:%M')"
CARIMBO="$(date '+%Y%m%d-%H%M%S')"

# ---------------------------------------------------------------------------- Gitea
SENHA=""
api() {
  [ -n "$SENHA" ] || SENHA="$(lab_segredo plataforma/gitea-admin senha)"
  curl -sS --noproxy '*' -u "lab-admin:$SENHA" -H 'Content-Type: application/json' "$@"
}
json_texto() { python3 -c 'import json,sys; print(json.dumps(sys.stdin.read()))'; }
json_campo() { python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get(sys.argv[1], "") if isinstance(d, dict) else "")' "$1"; }
comentar() { api -X POST "$API/issues/$1/comments" -d "{\"body\":$(printf '%s' "$2" | json_texto)}" >/dev/null; }

issue_numero() {   # título exato -> número da issue aberta (vazio se não há)
  api "$API/issues?state=open&type=issues&limit=50" | python3 -c '
import json, sys
t = sys.argv[1]
print(next((str(i["number"]) for i in json.load(sys.stdin) if i["title"] == t), ""))' "$1"
}

issue_registrar() {   # título, corpo: abre a issue, ou atualiza a que já está aberta
  local titulo="$1" corpo n
  corpo="$(printf '%s' "$2" | json_texto)"
  n="$(issue_numero "$titulo")"
  if [ -n "$n" ]; then
    api -X PATCH "$API/issues/$n" -d "{\"body\":$corpo}" >/dev/null
  else
    n="$(api -X POST "$API/issues" -d "{\"title\":$(printf '%s' "$titulo" | json_texto),\"body\":$corpo}" | json_campo number)"
  fi
  echo "  issue #$n: $WEB/issues/$n"
}

issue_fechar() {   # título, motivo
  local n
  n="$(issue_numero "$1")"
  [ -n "$n" ] || return 0
  comentar "$n" "$2"
  api -X PATCH "$API/issues/$n" -d '{"state":"closed"}' >/dev/null
  echo "  issue #$n fechada"
}

esperar_status() {   # sha, contexto (regex), desde (epoch), [segundos] -> success | failure | error | timeout
  local limite=$((SECONDS + ${4:-900})) e
  while [ "$SECONDS" -lt "$limite" ]; do
    e="$(api "$API/statuses/$1?limit=50" | python3 -c '
import datetime, json, re, sys
ctx, desde = sys.argv[1], float(sys.argv[2])
lista = [s for s in json.load(sys.stdin) if re.search(ctx, s.get("context", ""))
         and datetime.datetime.fromisoformat(s["created_at"].replace("Z", "+00:00")).timestamp() >= desde - 5]
if lista:
    s = max(lista, key=lambda s: s["id"])
    estado = s.get("status") or s.get("state")
    if estado in ("success", "failure", "error"):
        print(estado)' "$2" "$3")"
    [ -n "$e" ] && { echo "$e"; return 0; }
    sleep 10
  done
  echo timeout
}

# ---------------------------------------------------------------------------- cópia da main
atualizar_main() {
  git -c http.proxy= fetch -q gitea main 2>/dev/null || { echo "erro: Gitea fora do ar (bash scripts/parar.sh --ligar)" >&2; return 1; }
  if git -C "$MAIN_DIR" rev-parse --git-dir >/dev/null 2>&1; then
    git -C "$MAIN_DIR" checkout -q -f --detach gitea/main
    git -C "$MAIN_DIR" clean -q -fd   # sem -x: mantém os .terraform já inicializados
  else
    git worktree prune
    mkdir -p "$(dirname "$MAIN_DIR")"
    git worktree add -q --detach "$MAIN_DIR" gitea/main
  fi
  COMMIT_MAIN="$(git -C "$MAIN_DIR" rev-parse --short HEAD)"
}

# ---------------------------------------------------------------------------- verificações
estado_vms() {   # ausente | parada | parcial:<nomes> | ligada
  local todas ligadas
  todas="$(docker ps -a --filter "label=lab.stack=$1" --format '{{.Names}}' | sort)"
  ligadas="$(docker ps --filter "label=lab.stack=$1" --format '{{.Names}}' | sort)"
  if [ -z "$todas" ]; then echo ausente
  elif [ -z "$ligadas" ]; then echo parada
  elif [ "$todas" != "$ligadas" ]; then echo "parcial:$(comm -23 <(echo "$todas") <(echo "$ligadas") | xargs)"
  else echo ligada
  fi
}

TF_RESUMO="" TF_RECRIA=nao
drift_terraform() {   # pasta -> 0 sem drift, 2 drift, 1 erro (preenche TF_RESUMO e TF_RECRIA)
  local pasta="$1" log rc
  log="$RELATORIOS/$CARIMBO-terraform-$(basename "$pasta").log"
  if [ ! -d "$pasta/.terraform" ] || ! terraform -chdir="$pasta" validate -no-color >/dev/null 2>&1; then
    terraform -chdir="$pasta" init -input=false -no-color >"$log" 2>&1 || { TF_RESUMO="$(tail -n 5 "$log")"; return 1; }
  fi
  # -lock=false: detectar só lê, e não pode travar um apply do Atlantis que esteja rodando.
  terraform -chdir="$pasta" plan -detailed-exitcode -lock=false -input=false -no-color >"$log" 2>&1
  rc=$?
  chmod 600 "$log"
  TF_RESUMO="$(grep -E '^  # .* (will be|must be)|^Plan:' "$log" | sed 's/^  # /- /')"
  TF_RECRIA=nao
  grep -qE 'must be replaced|will be destroyed' "$log" && TF_RECRIA=sim
  [ "$rc" -eq 1 ] && TF_RESUMO="$(grep -A4 -m1 'Error' "$log")"
  return "$rc"
}

ANS_RESUMO=""
drift_ansible() {   # stack -> 0 / 2 / 1 (ANS_RESUMO). --check --diff: mostra, sem mudar nada.
  local log rc mudou falhou
  log="$RELATORIOS/$CARIMBO-ansible-$1.log"
  (cd "$MAIN_DIR/ansible" && ANSIBLE_CONFIG="$MAIN_DIR/ansible/ansible.cfg" \
    ansible-playbook "$1.yml" --check --diff) >"$log" 2>&1
  rc=$?
  chmod 600 "$log"   # o --diff mostra trechos de configuração: fica só no seu PC, não vai para a issue
  mudou="$(awk '/ : ok=/ { for (i = 1; i <= NF; i++) if ($i ~ /^changed=/) { split($i, a, "="); s += a[2] } } END { print s + 0 }' "$log")"
  falhou="$(awk '/ : ok=/ { for (i = 1; i <= NF; i++) if ($i ~ /^(failed|unreachable)=/) { split($i, a, "="); s += a[2] } } END { print s + 0 }' "$log")"
  ANS_RESUMO="$(awk '/^TASK \[/ { t = $0; sub(/^TASK \[/, "", t); sub(/\] \**$/, "", t) }
                    /^changed: \[/ { h = $2; gsub(/[][]/, "", h); print "- " h ": " t }' "$log")"
  if [ "$falhou" -gt 0 ] || { [ "$rc" -ne 0 ] && [ "$mudou" -eq 0 ]; }; then
    ANS_RESUMO="$(grep -E '^(fatal|failed):|ERROR!' "$log" | head -n 5)"
    return 1
  fi
  [ "$mudou" -gt 0 ] && return 2
  return 0
}

ARGO_RESUMO=""
drift_argocd() {   # stack -> 0 / 2 / 1 (ARGO_RESUMO). Só a stack1 tem Argo CD.
  local ip="${IP_K8S[$1]:-}"
  ARGO_RESUMO=""
  [ -n "$ip" ] || return 0
  ARGO_RESUMO="$(ssh -i "$LAB_SSH_CHAVE" -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR "ansible@$ip" \
    "sudo k3s kubectl -n argocd get applications.argoproj.io -o jsonpath='{range .items[*]}{.metadata.name} {.status.sync.status} {.status.health.status}{\"\\n\"}{end}'" 2>&1)" \
    || { ARGO_RESUMO="Argo CD não respondeu: ${ARGO_RESUMO:0:200}"; return 1; }
  [ -n "$ARGO_RESUMO" ] || { ARGO_RESUMO="nenhuma aplicação (rode o playbook da stack1)"; return 0; }
  # Drift é só OutOfSync (o cluster difere do Git). "Synced Progressing" é a aplicação
  # subindo (pods novos, logo depois de um deploy): não é drift. Degraded/Missing é defeito.
  echo "$ARGO_RESUMO" | grep -q ' OutOfSync ' && return 2
  echo "$ARGO_RESUMO" | grep -qE ' (Degraded|Missing|Unknown)$' && return 1
  return 0
}

travas_orfas() {   # travas do Atlantis presas a PR já fechado: "nome<TAB>nº do PR"
  local nome pr
  curl -sS --noproxy '*' "$ATLANTIS/api/locks" 2>/dev/null | python3 -c '
import json, sys
try:
    for t in json.load(sys.stdin).get("Locks") or []:
        print(t["Name"], t["PullID"])
except ValueError:
    pass' | while read -r nome pr; do
    [ "$(api "$API/pulls/$pr" | json_campo state)" = closed ] && printf '%s\t%s\n' "$nome" "$pr"
  done
}

liberar_travas_orfas() {
  local nome pr id
  while IFS=$'\t' read -r nome pr; do
    # A tela do Atlantis usa o nome codificado duas vezes (as barras viram %252F)
    id="$(python3 -c 'import sys, urllib.parse as u; print(u.quote(u.quote(sys.argv[1], safe=""), safe=""))' "$nome")"
    curl -sS --noproxy '*' -X DELETE -o /dev/null "$ATLANTIS/locks?id=$id" && echo "  trava liberada: $nome (PR #$pr, fechado)"
  done < <(travas_orfas)
}

# ---------------------------------------------------------------------------- detectar
verificar_plataforma() {
  local corpo="" achou=0 erro=0 rc aviso="" orfas
  if ! git diff --quiet gitea/main -- terraform/00-base terraform/01-gitea-atlantis politicas imagens; then
    aviso="Atenção: a sua pasta tem mudanças na plataforma que ainda não estão na main; o plan abaixo inclui essas mudanças."
  fi
  for camada in 00-base 01-gitea-atlantis; do
    # As camadas 00 e 01 rodam na sua pasta: a 00 guarda o estado num arquivo local.
    drift_terraform "terraform/$camada"; rc=$?
    case $rc in
      0) corpo+=$'\n'"### $camada"$'\n'"Sem diferenças."$'\n' ;;
      2) achou=1; corpo+=$'\n'"### $camada"$'\n'"$TF_RESUMO"$'\n' ;;
      *) erro=1; corpo+=$'\n'"### $camada (erro)"$'\n```\n'"$TF_RESUMO"$'\n```\n' ;;
    esac
  done
  # Trava órfã: o PR foi fechado sem "atlantis unlock" e o projeto ficou bloqueado para
  # todos os outros PRs. Costuma vir junto com drift: alguém aplicou e não mergeou.
  orfas="$(travas_orfas)"
  if [ -n "$orfas" ]; then
    achou=1
    corpo+=$'\n### Travas órfãs no Atlantis (PR fechado, projeto ainda travado)\n'
    corpo+="$(echo "$orfas" | awk -F'\t' '{ print "- " $1 " (PR #" $2 ")" }')"$'\n'
    corpo+=$'\nSe o PR aplicou e não foi mergeado, a infraestrutura ficou diferente da main: veja as issues das stacks. Para liberar: `bash scripts/drift.sh corrigir plataforma`.\n'
  fi
  if [ $achou -eq 1 ]; then
    RESULTADO[plataforma]="DRIFT"
    issue_registrar "[drift] plataforma" "**Drift na plataforma** em $AGORA.
$aviso
$corpo
### Como corrigir
Travas órfãs: \`bash scripts/drift.sh corrigir plataforma\` (a correção automática também libera).

As camadas 00 e 01 são a própria plataforma: quem corrige é o administrador, lendo o plan antes.

\`\`\`bash
source scripts/ambiente.sh
terraform -chdir=terraform/01-gitea-atlantis plan    # leia; se estiver certo, apply
\`\`\`"
  elif [ $erro -eq 1 ]; then
    RESULTADO[plataforma]="ERRO"
    echo "$corpo"
  else
    RESULTADO[plataforma]="ok"
    issue_fechar "[drift] plataforma" "Sem drift em $AGORA: a plataforma está igual ao código."
  fi
}

verificar_stack() {
  local s="$1" estado corpo="" drift=0 erro=0 rc correcao
  estado="$(estado_vms "$s")"
  case "$estado" in
    ausente) RESULTADO[$s]="não criada"; return 0 ;;
    parada) RESULTADO[$s]="parada (parar.sh): não verificada"; return 0 ;;
    parcial:*)
      drift=1
      corpo+=$'\n### VMs paradas sozinhas\n'"${estado#parcial:}"$'\n\nVM parada fora do parar.sh é incidente (falta de memória? alguém parou?). Veja `docker logs <nome>` e ligue com `docker start <nome>`. O resto da verificação espera todas ligadas: com VM parada, o plan acharia que precisa recriá-la.\n'
      ;;
    ligada)
      drift_terraform "$MAIN_DIR/${PASTA[$s]}"; rc=$?
      case $rc in
        0) corpo+=$'\n### Terraform\nIgual à main.\n' ;;
        2) drift=1
           corpo+=$'\n### Terraform (a infraestrutura difere da main)\n'"$TF_RESUMO"$'\n'
           [ "$TF_RECRIA" = sim ] && corpo+=$'\n**A correção recria ou apaga VM**: a política bloqueia o apply automático e pede aprovação humana no PR.\n' ;;
        *) erro=1; corpo+=$'\n### Terraform (erro)\n```\n'"$TF_RESUMO"$'\n```\n' ;;
      esac
      drift_ansible "$s"; rc=$?
      case $rc in
        0) corpo+=$'\n### Ansible\nConfiguração das VMs igual à main.\n' ;;
        2) drift=1; corpo+=$'\n### Ansible (o playbook da main mudaria isto)\n'"$ANS_RESUMO"$'\n' ;;
        *) erro=1; corpo+=$'\n### Ansible (erro na checagem)\n```\n'"$ANS_RESUMO"$'\n```\n' ;;
      esac
      drift_argocd "$s"; rc=$?
      case $rc in
        0) [ -n "$ARGO_RESUMO" ] && corpo+=$'\n### Argo CD\n'"$ARGO_RESUMO"$'\n' ;;
        2) drift=1; corpo+=$'\n### Argo CD (fora de sincronia)\n'"$ARGO_RESUMO"$'\nO Argo CD corrige sozinho (selfHeal). Se continuar assim, veja a aplicação na tela do Argo CD.\n' ;;
        *) erro=1; corpo+=$'\n### Argo CD\n'"$ARGO_RESUMO"$'\n' ;;
      esac
      ;;
  esac

  correcao="Automática: \`LAB_DRIFT_AUTOCORRIGIR=$AUTOCORRIGIR\` em scripts/lab.env."
  if [ $drift -eq 1 ]; then
    RESULTADO[$s]="DRIFT"
    issue_registrar "[drift] $s" "**Drift em $s** em $AGORA, comparando com a main (\`$COMMIT_MAIN\`).
$corpo
### Como corrigir
\`\`\`bash
bash scripts/drift.sh corrigir $s
\`\`\`
O Terraform é corrigido por um PR que o Atlantis aplica (com as políticas); o Ansible reaplica o playbook da main. $correcao
Logs completos no seu PC: \`$RELATORIOS\`."
  elif [ $erro -eq 1 ]; then
    RESULTADO[$s]="ERRO"
    echo "$corpo"
  else
    RESULTADO[$s]="ok"
    issue_fechar "[drift] $s" "Sem drift em $AGORA: $s está igual à main (\`$COMMIT_MAIN\`)."
  fi
}

detectar() {
  local alvos=("$@") a codigo=0
  [ ${#alvos[@]} -gt 0 ] || alvos=(plataforma stack1 stack2)
  atualizar_main || return 1
  echo "infra-lab: drift em relação à main ($COMMIT_MAIN), $AGORA"
  for a in "${alvos[@]}"; do
    echo "== $a"
    case "$a" in
      plataforma) verificar_plataforma ;;
      stack1|stack2) verificar_stack "$a" ;;
      *) echo "camada desconhecida: $a (use plataforma, stack1 ou stack2)"; return 1 ;;
    esac
    echo "  resultado: ${RESULTADO[$a]}"
  done
  {
    echo "drift $AGORA, main $COMMIT_MAIN"
    for a in "${alvos[@]}"; do echo "$a: ${RESULTADO[$a]}"; done
  } >"$RELATORIOS/$CARIMBO-resumo.txt"
  for a in "${alvos[@]}"; do
    case "${RESULTADO[$a]}" in
      DRIFT) codigo=2 ;;
      ERRO) [ $codigo -eq 0 ] && codigo=1 ;;
    esac
  done
  return $codigo
}

# ---------------------------------------------------------------------------- corrigir
reconciliar_terraform() {   # abre o PR, o Atlantis faz plan, políticas e apply; merge registra na main
  local s="$1" branch pr sha t0 estado corpo
  branch="drift/$s-$CARIMBO"
  echo "Terraform: abrindo PR de reconciliação ($branch)"
  git -C "$MAIN_DIR" -c user.name="infra-lab drift" -c user.email="drift@lab.local" \
    commit -q --allow-empty -m "drift: reconcilia $s com a main" -m "$TF_RESUMO"
  git -C "$MAIN_DIR" -c http.proxy= push -q gitea "HEAD:refs/heads/$branch" 2>/dev/null || { echo "  erro no push"; return 1; }
  git -C "$MAIN_DIR" checkout -q -f --detach gitea/main
  corpo="Aberto por \`scripts/drift.sh corrigir $s\` em $AGORA.

A infraestrutura de **$s** está diferente da main. Este PR **não muda código**: ele pede ao Atlantis um plan e um apply da main, para a infraestrutura voltar a ser o que o Git diz. O merge deixa o registro na história da main.

$TF_RESUMO"
  t0="$(date +%s)"
  pr="$(api -X POST "$API/pulls" -d "{\"head\":\"$branch\",\"base\":\"main\",\"title\":\"drift: reconcilia $s com a main\",\"body\":$(printf '%s' "$corpo" | json_texto)}" | json_campo number)"
  [ -n "$pr" ] || { echo "  erro ao abrir o PR"; return 1; }
  sha="$(api "$API/pulls/$pr" | python3 -c 'import json,sys; print(json.load(sys.stdin)["head"]["sha"])')"
  echo "  PR #$pr: $WEB/pulls/$pr"
  # Abrir o PR dispara o autoplan do Atlantis (aqui, 0 projetos: o commit é vazio).
  # Espera ele terminar, para o nosso plan não correr junto e disputar a trava do estado.
  esperar_status "$sha" '^atlantis/plan$' "$t0" 90 >/dev/null

  t0="$(date +%s)"
  comentar "$pr" "atlantis plan -p $s"
  estado="$(esperar_status "$sha" '^atlantis/plan$' "$t0")"
  echo "  plan: $estado"
  [ "$estado" = success ] || { echo "  veja o PR"; return 1; }
  estado="$(esperar_status "$sha" '^atlantis/policy_check$' "$t0")"
  echo "  políticas: $estado"
  if [ "$estado" != success ]; then
    comentar "$pr" "Correção automática **parada**: as políticas bloquearam o apply (a correção recria ou apaga VM). Leia o plan acima. Se concordar, comente \`atlantis approve_policies\`, depois \`atlantis apply -p $s\`, e rode o playbook da stack."
    echo "  A correção recria ou apaga VM: precisa de aprovação humana no PR."
    echo "  Leia o plan; se concordar, comente 'atlantis approve_policies' e 'atlantis apply -p $s',"
    echo "  depois rode: cd ansible && ansible-playbook $s.yml"
    return 1
  fi
  t0="$(date +%s)"
  comentar "$pr" "atlantis apply -p $s"
  estado="$(esperar_status "$sha" '^atlantis/apply$' "$t0")"
  echo "  apply: $estado"
  [ "$estado" = success ] || { echo "  veja o PR"; return 1; }
  api -X POST "$API/pulls/$pr/merge" -d '{"Do":"merge","delete_branch_after_merge":true}' >/dev/null
  echo "  PR #$pr mergeado: a correção fica na história da main"
  atualizar_main
}

aplicar_ansible() {
  local log="$RELATORIOS/$CARIMBO-ansible-aplicar-$1.log"
  (cd "$MAIN_DIR/ansible" && ANSIBLE_CONFIG="$MAIN_DIR/ansible/ansible.cfg" ansible-playbook "$1.yml") >"$log" 2>&1
  local rc=$?
  chmod 600 "$log"
  grep -E ' : ok=' "$log" | sed 's/^/  /'
  return $rc
}

corrigir() {
  local s="${1:-}" estado rc falhou=0
  case "$s" in
    stack1|stack2) ;;
    plataforma)
      liberar_travas_orfas
      echo "Terraform das camadas 00 e 01: quem corrige é o administrador, lendo o plan antes:"
      echo "  terraform -chdir=terraform/01-gitea-atlantis plan   (e apply, se estiver certo)"
      atualizar_main || return 1
      verificar_plataforma
      echo "  resultado: ${RESULTADO[plataforma]}"
      [ "${RESULTADO[plataforma]}" = ok ]
      return ;;
    *) echo "uso: $0 corrigir <plataforma|stack1|stack2>"; return 1 ;;
  esac
  atualizar_main || return 1
  estado="$(estado_vms "$s")"
  if [ "$estado" != ligada ]; then
    echo "$s está '$estado'. Ligue tudo (bash scripts/parar.sh --ligar) e rode de novo:"
    echo "com VM parada, o Terraform acharia que precisa recriá-la."
    return 1
  fi
  echo "== corrigindo $s (main $COMMIT_MAIN)"
  drift_terraform "$MAIN_DIR/${PASTA[$s]}"; rc=$?
  case $rc in
    0) echo "Terraform: igual à main" ;;
    2) reconciliar_terraform "$s" || falhou=1 ;;
    *) echo "Terraform: erro no plan"; echo "$TF_RESUMO"; return 1 ;;
  esac
  drift_ansible "$s"; rc=$?
  case $rc in
    0) echo "Ansible: igual à main" ;;
    2) echo "Ansible: reaplicando o playbook da main"; aplicar_ansible "$s" || falhou=1 ;;
    *) echo "Ansible: erro na checagem"; echo "$ANS_RESUMO"; falhou=1 ;;
  esac
  echo "== conferindo"
  verificar_stack "$s"
  echo "  resultado: ${RESULTADO[$s]}"
  [ "${RESULTADO[$s]}" = ok ] || falhou=1
  return $falhou
}

ciclo() {
  local rc s pendentes=()
  detectar; rc=$?
  [ $rc -eq 2 ] || return $rc
  if [ "$AUTOCORRIGIR" != sim ]; then
    echo "Correção automática desligada (LAB_DRIFT_AUTOCORRIGIR=$AUTOCORRIGIR): veja as issues no Gitea."
    return 2
  fi
  # Plataforma: só as travas órfãs são liberadas sozinhas; o Terraform da 00/01 é do administrador.
  [ "${RESULTADO[plataforma]:-}" = DRIFT ] && liberar_travas_orfas
  for s in stack1 stack2; do
    [ "${RESULTADO[$s]:-}" = DRIFT ] && pendentes+=("$s")
  done
  for s in "${pendentes[@]}"; do corrigir "$s"; done
  return 0
}

# ---------------------------------------------------------------------------- agendamento
agendar() {
  local quando="${1:-Mon..Fri *-*-* 09,14:00}" dir="$HOME/.config/systemd/user"
  if ! systemctl --user show-environment >/dev/null 2>&1; then
    echo "Sem systemd de usuário. Use o cron (crontab -e), por exemplo dias úteis às 9h e 14h:"
    echo "0 9,14 * * 1-5 /bin/bash \"$LAB_RAIZ/scripts/drift.sh\" ciclo >>\"$RELATORIOS/cron.log\" 2>&1"
    return 1
  fi
  mkdir -p "$dir"
  cat >"$dir/$UNIDADE.service" <<EOF
[Unit]
Description=infra-lab: detecção e correção de drift (scripts/drift.sh ciclo)
After=docker.service

[Service]
Type=oneshot
ExecStart=/bin/bash "$LAB_RAIZ/scripts/drift.sh" ciclo
# 2 = drift encontrado e deixado para um humano: não é falha do serviço
SuccessExitStatus=2
EOF
  cat >"$dir/$UNIDADE.timer" <<EOF
[Unit]
Description=infra-lab: verificação de drift agendada

[Timer]
OnCalendar=$quando
# Se o PC estava desligado no horário, roda assim que ligar
Persistent=true
RandomizedDelaySec=5min

[Install]
WantedBy=timers.target
EOF
  systemctl --user daemon-reload
  systemctl --user enable --now "$UNIDADE.timer" >/dev/null
  echo "Agendado ($quando). Próxima execução:"
  systemctl --user list-timers "$UNIDADE.timer" --no-pager | sed -n '1,2p'
  echo "Log: journalctl --user -u $UNIDADE -e   Rodar agora: systemctl --user start $UNIDADE"
}

desagendar() {
  systemctl --user disable --now "$UNIDADE.timer" 2>/dev/null
  rm -f "$HOME/.config/systemd/user/$UNIDADE".{service,timer}
  systemctl --user daemon-reload 2>/dev/null
  echo "Agendamento removido."
}

status() {
  echo "== agendamento"
  systemctl --user list-timers "$UNIDADE.timer" --no-pager 2>/dev/null | sed -n '1,2p' || echo "não agendado"
  echo "== última verificação"
  find "$RELATORIOS" -name '*-resumo.txt' -printf '%T@ %p\n' 2>/dev/null | sort -rn | head -n 1 | cut -d' ' -f2- | xargs -r cat
  echo "== issues de drift abertas no Gitea"
  api "$API/issues?state=open&type=issues&limit=50" | python3 -c '
import json, sys
abertas = [i for i in json.load(sys.stdin) if i["title"].startswith("[drift]")]
for i in abertas:
    print("#%d %s  (%s)" % (i["number"], i["title"], i["updated_at"][:16].replace("T", " ")))
print("" if abertas else "nenhuma")'
}

# ---------------------------------------------------------------------------- principal
trava() {   # uma execução por vez (o agendamento e você não podem corrigir ao mesmo tempo)
  exec 9>"${XDG_RUNTIME_DIR:-/tmp}/infra-lab-drift.lock"
  flock -n 9 || { echo "Outra verificação de drift está rodando. Tente daqui a pouco."; exit 0; }
}

comando="${1:-}"
shift || true
case "$comando" in
  detectar) trava; detectar "$@" ;;
  corrigir) trava; corrigir "$@" ;;
  ciclo) trava; ciclo ;;
  agendar) agendar "$@" ;;
  desagendar) desagendar ;;
  status) status ;;
  *) sed -n '2,9p' "$0"; exit 1 ;;
esac

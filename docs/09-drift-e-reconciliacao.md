# 9. Drift e reconciliação: a main é a verdade

**Drift** é quando o que existe de verdade deixa de ser o que o código diz. Alguém muda um arquivo de configuração direto no servidor, dá `docker update` numa VM, aplica um PR e esquece de mergear. No dia seguinte, o próximo `apply` desfaz a mudança sem ninguém entender por quê, ou pior: ninguém sabe mais qual é a configuração certa.

Numa empresa, a regra é simples de dizer: **a branch `main` é a fonte da verdade**. Tudo o que existe deve ser igual a ela, e o que estiver diferente é detectado, registrado e corrigido a partir dela. Este guia mostra como o lab faz isso.

## Aconteceu neste lab

Antes deste guia existir, o lab já tinha drift, e ninguém sabia:

| O que apareceu | O que era |
| --- | --- |
| As 6 VMs com a tag `lab.dono = teste-cofre`, e a `main` dizendo `estudante` | PRs de teste (#1 e #3) foram **aplicados** pelo Atlantis e depois **fechados sem merge**. A infraestrutura ficou com o código de uma branch que não existe mais na `main`. |
| Travas do Atlantis presas a PRs fechados | Os mesmos PRs: a trava ficou órfã e bloqueava qualquer outro PR das stacks. |
| Todo `terraform plan` da plataforma mostrava 3 mudanças | **Falso positivo**: o Docker preenche `memory_swap` sozinho, e o Gitea guarda alguns campos diferente do que o provider espera. |

O terceiro é o mais perigoso: um detector de drift que acusa diferença todo dia vira ruído, e ruído é ignorado. **Antes de detectar drift, zere os falsos positivos.** No lab, cada um foi resolvido declarando o valor real no código (`memory_swap`) ou, quando o provider não tem como acertar, com `lifecycle { ignore_changes = [...] }` e um comentário dizendo por quê.

## Três camadas, três reconciliadores

| Camada | O que pode sair do lugar | Quem detecta | Quem corrige |
| --- | --- | --- | --- |
| **Terraform** (as VMs existem, com tal tamanho, tags, portas) | `docker update`, container apagado, apply de branch não mergeada | `terraform plan` a partir da `main` | PR de reconciliação, aplicado pelo **Atlantis** |
| **Ansible** (o que está instalado e configurado dentro das VMs) | arquivo editado no servidor, serviço parado, pacote trocado | `ansible-playbook --check --diff` | o playbook da `main` |
| **Argo CD** (a aplicação no k3s) | `kubectl edit`, `kubectl scale`, recurso apagado | o próprio Argo CD | o próprio Argo CD (`selfHeal: true`, `prune: true`) |

O Argo CD já faz sozinho o que este guia monta para as outras duas camadas: compara o cluster com o Git o tempo todo e desfaz o que for diferente. Isso é GitOps. O `drift.sh` traz a mesma ideia para o Terraform e o Ansible.

## Defesa em quatro tempos

**1. Prevenir** (para o drift não nascer)
- **`main` protegida** (`gitea_repository_branch_protection` em `terraform/01-gitea-atlantis/gitea.tf`): mudança só entra por PR; o merge exige o `atlantis/plan` passando e o PR atualizado com a `main`. Push direto, só da conta de emergência `lab-admin` (*break-glass*).
- **Plan sobre o merge** (`ATLANTIS_CHECKOUT_STRATEGY=merge`): o Atlantis planeja o resultado do merge, não só a branch.
- **`undiverged`**: o Atlantis não aplica se a `main` andou depois do plan. Nada de aplicar código velho por cima de código novo.
- **Políticas** (pasta [`politicas/`](../politicas)): regras que todo plan precisa cumprir. Veja abaixo.

**2. Detectar**: `bash scripts/drift.sh detectar`, de hora em hora ou duas vezes por dia, sem ninguém lembrar.

**3. Corrigir**: `bash scripts/drift.sh corrigir <stack>`, sempre **a partir da `main`** e, no Terraform, **por PR**.

**4. Registrar**: cada drift vira uma issue no Gitea (`[drift] stack2`), atualizada a cada verificação e **fechada sozinha** quando a camada volta a ser igual à `main`. Cada correção do Terraform é um PR mergeado na `main`: fica a história de quando, o quê e quem aprovou.

## Usar

```bash
source scripts/ambiente.sh
bash scripts/drift.sh detectar                 # plataforma, stack1 e stack2
bash scripts/drift.sh detectar stack2          # só uma
bash scripts/drift.sh corrigir stack2          # reconcilia com a main
bash scripts/drift.sh corrigir plataforma      # libera travas órfãs do Atlantis
bash scripts/drift.sh status                   # agendamento, última verificação, issues abertas
```

O `detectar` sai com o mesmo código do `terraform plan -detailed-exitcode`: **0** sem drift, **2** com drift, **1** erro. Dá para usar em outro script ou num pipeline.

### O que o `detectar` faz

1. Atualiza uma **cópia limpa da `main`** do Gitea (`~/.cache/infra-lab/main`, um `git worktree`). A sua pasta de trabalho, com mudanças pela metade, não entra na comparação.
2. Para cada stack:
   - **Parada pelo `parar.sh`**: não verifica. Uma VM parada não informa as portas ao Docker, e o Terraform acharia que precisa recriá-la (veja *Stack parada* abaixo).
   - **Só algumas VMs paradas**: isso já é drift (uma VM caiu sozinha?).
   - **Ligada**: roda o `terraform plan`, o `ansible-playbook --check --diff` e lê o status do Argo CD.
3. Na plataforma (camadas 00 e 01): `terraform plan` na sua pasta (a 00 guarda o estado num arquivo local) e as **travas órfãs** do Atlantis.
4. Abre, atualiza ou fecha as issues `[drift] ...` no Gitea. Os logs completos ficam em `~/.local/state/infra-lab/drift` (30 dias, só para você: o `--diff` do Ansible mostra trechos de configuração).

### O que o `corrigir` faz

- **Terraform**: cria uma branch `drift/<stack>-<data>` com um commit **vazio**, abre um PR, pede `atlantis plan -p <stack>` e espera.
  - Se o plan passa **e as políticas passam**, comenta `atlantis apply`, espera o apply e faz o merge. O commit vazio na `main` é o registro da correção.
  - Se a correção **recria ou apaga VM**, as políticas bloqueiam. O script para, deixa o PR aberto e explica: uma pessoa lê o plan e decide. É de propósito: recriar VM perde tudo o que o Ansible instalou e os dados.
- **Ansible**: se o `--check` mostrou diferença, roda o playbook da `main`.
- No fim, verifica de novo e atualiza a issue.

As camadas 00 e 01 são a própria plataforma e não têm Atlantis por trás (ele mesmo é a 01): quem corrige é o administrador, lendo o plan. O `corrigir plataforma` só libera as travas órfãs.

### Agendar

```bash
bash scripts/drift.sh agendar                          # dias úteis, 9h e 14h
bash scripts/drift.sh agendar "*-*-* *:00"             # de hora em hora
bash scripts/drift.sh desagendar
journalctl --user -u infra-lab-drift -e                # o que a última execução fez
systemctl --user start infra-lab-drift                 # rodar agora
```

É um *timer* do systemd do seu usuário. Se o PC estava desligado no horário, roda assim que ligar. O agendamento roda o `ciclo`: detecta e, com `LAB_DRIFT_AUTOCORRIGIR=sim` (o padrão, em `scripts/lab.env`), corrige o que for seguro: Ansible, travas órfãs, e Terraform que **não** recria VM. O resto espera uma pessoa no PR. Com `nao`, só abre as issues.

Sem systemd (WSL sem `systemd=true`), o `agendar` mostra a linha para o `crontab -e`.

## Políticas (OPA/Rego)

As regras ficam em [`politicas/vms.rego`](../politicas/vms.rego) e o Atlantis confere cada plan com o **conftest**. Uma regra que falha bloqueia o apply.

| Regra | Por quê |
| --- | --- |
| VM **recriada** precisa de aprovação | Recriar = disco novo, vazio. Pega a stack parada, a troca de label, porta ou imagem. |
| VM **apagada** precisa de aprovação | Mesmo num `plan -- -destroy` pedido de propósito. |
| Tags `lab.projeto`, `lab.ambiente`, `lab.centro-custo` e `lab.dono` | FinOps: todo recurso diz de quem é e quem paga. |
| Toda VM com limite de memória, no máximo 4096 MB | Rightsizing num notebook de 8 GB. |
| Imagem com versão fixa (nada de `:latest`) | `latest` muda sozinha: drift de fábrica. |

Testar as regras, sem subir nada, e conferir o plano atual de uma stack:

```bash
bash scripts/politicas.sh            # testes de politicas/vms_test.rego
bash scripts/politicas.sh stack2     # o plano atual da stack 2 contra as regras
```

**Exceção consciente**: se a recriação é o que você quer, comente no PR `atlantis approve_policies` (só os donos da política, `lab-admin`, podem) e depois `atlantis apply -p <stack>`. A aprovação fica no histórico do PR.

As políticas ficam **no servidor**, como os workflows do Atlantis: o PR pode mudar a pasta `politicas/`, mas o Atlantis só usa a versão nova depois que o administrador reaplica a camada 01 (`terraform -chdir=terraform/01-gitea-atlantis apply`). Assim quem abre o PR não afrouxa a regra no próprio PR.

## Stack parada

O `parar.sh` para as VMs para economizar memória. Só que um container parado não informa as portas publicadas ao Docker, e o provider do Terraform conclui que a porta "sumiu" e que precisa **recriar** a VM. Um `atlantis apply` com a stack parada apagaria as VMs e criaria vazias.

Três proteções:
- o `drift.sh` não verifica stack parada, e o `corrigir` se recusa a rodar com VM parada;
- a política bloqueia a recriação;
- antes de qualquer `atlantis plan` numa stack, ligue-a: `bash scripts/parar.sh --ligar`.

## Exercícios

Cada um é um drift de verdade. Faça, rode `detectar`, leia a issue, rode `corrigir`.

1. **Terraform, correção automática**: mude a memória de uma VM por fora.
   ```bash
   docker update --memory 600m --memory-swap 1200m s2-db
   bash scripts/drift.sh detectar stack2      # "will be updated in-place"
   bash scripts/drift.sh corrigir stack2      # PR, plan, políticas ok, apply, merge
   ```
2. **Ansible**: mude uma configuração dentro da VM.
   ```bash
   docker exec s2-web sed -i 's/^ServerTokens .*/ServerTokens Full/' /etc/apache2/conf-available/zz-seguranca-lab.conf
   bash scripts/drift.sh corrigir stack2      # o playbook volta para "ServerTokens Prod"
   ```
3. **Argo CD**: escale a aplicação na mão e veja ela voltar sozinha.
   ```bash
   ssh -i ~/.ssh/infra-lab ansible@172.30.0.23 sudo k3s kubectl -n app scale deploy --all --replicas=3
   ```
4. **Correção que precisa de gente**: pare uma VM só (`docker stop s2-db`) e rode `detectar`. Depois ligue de novo.
5. **Prova**: escreva um postmortem curto do drift de `teste-cofre` descrito no começo deste guia: o que aconteceu, por que ninguém viu, e quais das defesas acima teriam impedido.

## Na empresa

| No lab | Na empresa |
| --- | --- |
| `drift.sh detectar` agendado | Terraform Cloud/HCP *drift detection*, Spacelift, env0, Atlantis + job agendado no CI; AWS Config e Azure Policy para o que foi criado fora do Terraform |
| `ansible --check` + playbook | Ansible Automation Platform (AWX) com job agendado; Puppet/Chef em modo *enforce* |
| Argo CD `selfHeal` | o mesmo (ou Flux) |
| Issue `[drift]` no Gitea | ticket no Jira/ServiceNow, alerta no canal do time |
| `required_approvals = 0` | 1 ou 2 aprovações, `CODEOWNERS` por pasta |
| `lab-admin` como break-glass | conta de emergência no cofre, com alerta e revisão a cada uso |
| Atlantis sem login (http://localhost:4141) | `ATLANTIS_WEB_BASIC_AUTH` ou atrás do SSO: a tela libera travas |

Leitura: "Drift" na [documentação do HCP Terraform](https://developer.hashicorp.com/terraform/cloud-docs/workspaces/health) e [Policy checking no Atlantis](https://www.runatlantis.io/docs/policy-checking).

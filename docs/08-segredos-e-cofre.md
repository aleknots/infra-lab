# 8. Segredos e cofre (OpenBao)

Neste lab **nenhuma senha está no Git**. Este guia mostra onde elas estão, quem pode ler cada uma e por que foi feito assim.

## 8.1 O problema

Senha no código parece inofensiva num laboratório, mas:

- o Git guarda **tudo para sempre**: apagar o arquivo não apaga o histórico;
- repositório público é copiado por robôs em minutos;
- todo mundo que lê o código passa a ter acesso ao banco;
- trocar a senha vira um commit em vários arquivos, e sempre falta um.

O gitleaks (no GitHub Actions) existe para pegar isso. Este repositório roda o gitleaks **sem nenhuma exceção**.

## 8.2 A solução: um cofre

Um **cofre de segredos** é um serviço que guarda senhas, tokens e chaves e entrega cada um só para quem tem permissão, registrando quem pediu. Os mais comuns:

| Cofre | Onde aparece |
| --- | --- |
| **HashiCorp Vault** / **OpenBao** | empresas com várias nuvens ou on-premises |
| AWS Secrets Manager | AWS |
| Azure Key Vault | Azure |
| Infisical | times menores, open source |

O lab usa o **OpenBao**: é a versão aberta (licença MPL, mantida pela Linux Foundation) do Vault, criada depois que a HashiCorp mudou a licença do Vault em 2023. A API é a mesma: o provider `hashicorp/vault` do Terraform e a coleção `community.hashi_vault` do Ansible funcionam sem mudança. Aprender um é aprender os dois.

**Cofre não é Keycloak.** O Keycloak cuida de **identidade** (quem é você, login único). O cofre cuida de **segredos** (as senhas que as máquinas usam). Eles se complementam: numa empresa, você entra no cofre fazendo login pelo Keycloak (OIDC).

## 8.3 Como funciona no lab

```mermaid
flowchart LR
  tf0["Terraform 00-base<br/>sorteia as senhas<br/>da plataforma"] -->|grava| cofre[("OpenBao<br/>lab/...")]
  atl["Atlantis<br/>(stacks 1 e 2)<br/>sorteia as senhas<br/>dos bancos e do Jenkins"] -->|grava| cofre
  cofre -->|lê: token só leitura| ans["Ansible<br/>configura MongoDB,<br/>MariaDB, Jenkins, k3s"]
  cofre -->|lê| tf1["Terraform 01<br/>(ephemeral)"]
  cofre -->|lê| sh["scripts<br/>(push, PR, login)"]
  ans -->|cria o Secret| k8s["Kubernetes<br/>Secret app-db"]
```

Onde cada senha nasce e fica:

| Caminho no cofre | Quem gera | Quem usa |
| --- | --- | --- |
| `plataforma/tfstate` | Terraform `00-base` | backend do Terraform (`PG_CONN_STR`) e o Atlantis |
| `plataforma/gitea-admin` | Terraform `00-base` | provider do Gitea, `git push` (ajudante de credencial), `pr.sh`, registry |
| `plataforma/gitea-atlantis` | Terraform `00-base` | provider do Gitea (cria o token do Atlantis) |
| `plataforma/atlantis` | Terraform `01` | token do Atlantis no Gitea e o segredo do webhook (para consulta) |
| `stack1/mongodb` | Terraform da stack 1, **pelo Atlantis** | Ansible (role `mongodb`) e o Secret `app-db` no k3s |
| `stack2/mariadb` | Terraform da stack 2, pelo Atlantis | Ansible (roles `mariadb` e `apache_php`) |
| `stack2/jenkins` | Terraform da stack 2, pelo Atlantis | Ansible (role `jenkins`) e você, para entrar no Jenkins |

O código guarda só o **endereço** do segredo. Veja [ansible/group_vars/all.yml](../ansible/group_vars/all.yml):

```yaml
mongodb_app_senha: "{{ lab_cofre.stack1_mongodb.app_senha }}"
```

## 8.4 Comandos do dia a dia

```bash
source scripts/ambiente.sh                       # destrava o cofre e carrega os tokens
bash scripts/cofre.sh status                     # inicializado? travado? quais segredos?
bash scripts/cofre.sh ler stack2/jenkins         # todos os campos de um segredo
bash scripts/cofre.sh ler stack2/jenkins admin_senha
```

Interface web: http://localhost:8200, método **Token**, cole o conteúdo de `~/.config/infra-lab/token-ansible`. Abra `lab/` e veja as **versões** de cada segredo: o KV versão 2 guarda o histórico, então dá para ver quando mudou e voltar atrás.

## 8.5 Travado e destravado (seal/unseal)

O cofre grava tudo **criptografado** no disco. A chave que abre essa criptografia não fica no disco do cofre. Por isso, toda vez que o container reinicia, o cofre sobe **travado** (`sealed`): ele está no ar, mas não consegue ler nada.

- No lab, o `scripts/ambiente.sh` destrava sozinho, usando a chave salva em `~/.config/infra-lab/init.json`.
- Numa empresa, a chave é dividida em **5 partes** entre pessoas diferentes, e são precisas **3** para destravar (*Shamir*). Ou o cofre usa **auto-unseal** com o KMS da nuvem (AWS KMS, Azure Key Vault), e ninguém tem a chave na mão.

Teste:

```bash
docker restart lab-cofre
bash scripts/cofre.sh status        # travado: True
source scripts/ambiente.sh          # destrava
bash scripts/cofre.sh status        # travado: False
```

## 8.6 Menor privilégio: um token por cliente

| Token (em `~/.config/infra-lab`) | Política | Pode |
| --- | --- | --- |
| `init.json` (token root) | todas | tudo. Usado só pelo `cofre.sh iniciar`. Numa empresa ele é **revogado** depois da configuração inicial |
| `token-terraform` | `terraform` | ler e gravar em `lab/*` (Terraform no seu terminal e no Atlantis) |
| `token-ansible` | `ansible` | **só ler** `lab/*` (Ansible, scripts, você na interface web) |

Experimente gravar com o token do Ansible e veja o `403 permission denied`:

```bash
curl -s -X POST -H "X-Vault-Token: $(cat ~/.config/infra-lab/token-ansible)" \
  -d '{"data":{"x":"1"}}' http://172.30.0.13:8200/v1/lab/data/teste
```

## 8.7 Os detalhes que fazem diferença

- **Senha por variável de ambiente, nunca no comando.** Os `local-exec` do Terraform recebem as senhas em `environment`, e não no texto do comando, que aparece em log. O mesmo vale para `docker login --password-stdin`.
- **`ephemeral` no Terraform.** A camada 01 lê as senhas do Gitea com um recurso efêmero: o Terraform usa o valor e **não grava no estado**. Já as senhas que o próprio Terraform gera (`random_password`) ficam no estado: por isso o estado mora num PostgreSQL com senha, e nunca vai para o Git.
- **Senha fora da URL do Git.** Um remote `http://usuario:senha@...` grava a senha em `.git/config`. O lab usa um **ajudante de credencial** que busca a senha no cofre na hora do push:
  ```bash
  git config --get-regexp credential
  ```
- **Secret do Kubernetes fora do Git.** O Argo CD aplica tudo que está no Git, então a senha não pode estar lá. O Ansible lê do cofre e cria o Secret `app-db` direto no cluster; o Deployment (no Git) só referencia o nome.
- **`no_log: true`** nas tarefas do Ansible que mexem com senha: sem isso, o valor aparece na saída e no log da pipeline.

## 8.8 Como seria numa empresa

| No lab | Numa empresa |
| --- | --- |
| 1 chave de destravamento, salva no seu PC | 5 partes entre pessoas diferentes, ou auto-unseal com KMS |
| HTTP sem TLS na rede interna | TLS sempre: o token trafega nessas chamadas |
| tokens de 1 ano em arquivo | login por **AppRole** (máquinas), **OIDC/Keycloak** (pessoas), **Kubernetes auth** (pods); tokens de minutos ou horas |
| Ansible cria o Secret no k3s | **External Secrets Operator** sincroniza o cofre com o cluster sozinho |
| senhas estáticas sorteadas uma vez | **segredos dinâmicos**: o cofre cria um usuário no banco na hora, com validade, e apaga depois |
| 1 nó | 3 ou 5 nós (Raft) com alta disponibilidade, auditoria ligada (`audit device`) e backup do snapshot |

E o **GitHub Actions**? Os segredos do CI ficam em **Settings → Secrets and variables → Actions** e são lidos com `${{ secrets.NOME }}`. Eles servem para a pipeline que roda no GitHub, não para servidores. Este repositório não precisa de nenhum: o CI só valida código. Se um dia ele precisar da chave do Infracost, ela vai lá ([guia 5](05-custos-finops.md)).

## 8.9 Exercícios

1. **Rotação de senha.** Troque a senha do MongoDB da aplicação: num PR, adicione `keepers = { rotacao = "1" }` ao `random_password.mongodb` da stack 1 e aplique pelo Atlantis. Rode `ansible-playbook stack1.yml` e veja o que acontece com o usuário `app` (dica: `update_password: on_create`). O que falta para a rotação funcionar de ponta a ponta?
2. **Vazamento.** Coloque uma senha qualquer num arquivo `.tf`, faça commit numa branch e rode o gitleaks localmente: `docker run --rm -v "$PWD":/repo ghcr.io/gitleaks/gitleaks:v8.28.0 git /repo`. Depois apague a branch.
3. **Privilégio.** Crie uma política que só leia `lab/data/stack2/*` e um token com ela (`bash scripts/cofre.sh` mostra como fazer pela API). Tente ler `stack1/mongodb` com esse token.

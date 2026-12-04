# 0. As ferramentas, do zero

Leia este guia **antes** de subir o laboratório. Ele não pressupõe nada: cada ferramenta tem o que é, uma comparação com o mundo de infraestrutura tradicional (servidor, VMware, Windows) e um primeiro comando para você ver funcionando.

Não decore. Volte aqui sempre que um nome aparecer nos outros guias.

## O quadro geral: o que acontece quando o lab sobe

```mermaid
flowchart LR
  voce["Você edita<br/>arquivos .tf"] -->|git push + PR| gitea["Gitea<br/>(o GitHub do lab)"]
  gitea -->|webhook| atlantis["Atlantis<br/>roda o Terraform"]
  atlantis -->|cria| vms["VMs<br/>(containers Ubuntu)"]
  atlantis -->|custo no PR| infracost["Infracost"]
  vms -->|inventário| ansible["Ansible<br/>instala os programas"]
  ansible --> stack1["Stack 1: Nginx, MongoDB,<br/>k3s, Argo CD"]
  ansible --> stack2["Stack 2: Apache, PHP,<br/>MariaDB, Jenkins"]
```

Em uma frase: **Terraform cria as máquinas, Ansible configura o que roda dentro delas, e tudo passa por pull request.**

---

## 1. A base: terminal, Linux e Git

### Terminal e shell (Bash)

**O que é:** uma janela onde você digita comandos em vez de clicar. O **shell** (aqui, o Bash) é o programa que lê o que você digita e executa.
**Analogia:** o Prompt de Comando ou o PowerShell do Windows.
**No lab:** todos os passos são comandos. Os arquivos `scripts/*.sh` são listas de comandos Bash.

```bash
pwd            # em que pasta eu estou?
ls -la         # o que tem aqui (inclusive arquivos ocultos)?
cat README.md  # mostra o conteúdo de um arquivo
```

### Linux e systemd

**O que é:** o sistema operacional de quase todo servidor na nuvem. O **systemd** é quem liga, desliga e reinicia os serviços.
**Analogia:** o `services.msc` do Windows.
**No lab:** todas as VMs são Ubuntu 24.04. Nginx, MongoDB, Jenkins etc. são serviços do systemd.

```bash
systemctl status nginx        # o serviço está rodando?
journalctl -u nginx -n 50     # as últimas 50 linhas de log dele
```

### SSH

**O que é:** a forma segura de abrir um terminal numa máquina remota. Em vez de senha, usa um **par de chaves**: a pública fica no servidor, a privada fica só com você.
**Analogia:** a Área de Trabalho Remota (RDP), só que em texto.
**No lab:** o `00-pre-requisitos.sh` cria a chave `~/.ssh/infra-lab`; o Terraform coloca a parte pública nas VMs; o Ansible entra por SSH com a parte privada.

### Git

**O que é:** guarda o **histórico** de todos os arquivos de um projeto. Cada **commit** é uma foto do projeto com uma mensagem dizendo o que mudou. Uma **branch** é uma linha paralela de trabalho.
**Analogia:** os snapshots de uma VM, mas para arquivos de texto, com o autor e o motivo de cada mudança.

```bash
git status                   # o que mudou e ainda não foi salvo?
git log --oneline -5         # os últimos 5 commits
git checkout -b minha-mudanca
```

### GitHub e Gitea

**O que é:** sites que hospedam repositórios Git e permitem o **pull request (PR)**: um pedido de "posso juntar minha mudança à principal?", onde outros revisam antes.
**Analogia:** uma requisição de mudança (RDM/change) do ITIL, com o "antes e depois" exato e a aprovação registrada.
**No lab:** o **Gitea** é um GitHub que roda no seu PC (http://localhost:3000). O **GitHub** é onde este repositório é público.

### YAML e JSON

**O que é:** formatos de texto para dados organizados. No YAML a **indentação** (espaços) define o que está dentro de quê; o JSON usa `{}` e `[]`.
**No lab:** playbooks do Ansible, manifestos do Kubernetes e o `atlantis.yaml` são YAML. Para treinar: módulos F1 e F2 do [gitops-lab](https://github.com/aleknots/kubernetes/tree/main/gitops-lab). Para ler e alterar esses arquivos pelo terminal existem o `jq` (JSON) e o `yq` (YAML), explicados na [seção 9](#9-ferramentas-de-linha-de-comando).

---

## 2. Containers

### Docker

**O que é:** roda programas em **containers**: pacotes isolados que levam o programa e tudo de que ele precisa. Uma **imagem** é o modelo; o **container** é a cópia em execução.
**Analogia:** imagem = template de VM; container = VM criada a partir dele, só que sobe em segundos e divide o kernel com a máquina.
**No lab:** o Docker roda o Gitea, o Atlantis, o PostgreSQL e as "VMs".

```bash
docker ps                  # o que está rodando
docker logs atlantis -n 20 # log de um container
```

### Por que as "VMs" do lab são containers

Uma VM de verdade pesa GBs e demora minutos. Aqui cada "VM" é um container Ubuntu com **systemd e SSH**: para o Ansible, é igual a uma EC2 na AWS. Por isso o mesmo código funcionaria trocando o Docker pela nuvem (veja `terraform/90-aws-custos`).

---

## 3. Infraestrutura como código

### Terraform

**O que é:** você **descreve** a infraestrutura que quer (rede, máquinas, discos) em arquivos `.tf`, e o Terraform cria, altera ou apaga o que for preciso para o mundo real ficar igual ao arquivo.
**Analogia:** em vez de clicar no vCenter para criar 10 VMs, você escreve uma receita, e qualquer um recria tudo igual.

Os três comandos:

| Comando | O que faz |
| --- | --- |
| `terraform init` | baixa os **providers** (plugins que sabem falar com Docker, AWS, Gitea...) |
| `terraform plan` | mostra **o que vai mudar**, sem mudar nada. Sempre leia o plan |
| `terraform apply` | executa a mudança |

**State (estado):** o Terraform guarda num arquivo o que ele criou, para saber o que mudar da próxima vez. No lab o state fica num **PostgreSQL** (banco de dados), e não no seu PC, porque o Atlantis também precisa dele. Perder o state é perder a memória do Terraform.

**Módulo:** uma receita reaproveitável. `terraform/modulos/vm` cria uma VM; as stacks chamam esse módulo várias vezes.

### Atlantis

**O que é:** um robô que roda o Terraform **a partir do pull request**. Você abre o PR, ele comenta o `plan`; alguém aprova; você comenta `atlantis apply` e ele aplica.
**Por que existe:** se cada pessoa roda `terraform apply` do próprio notebook, ninguém sabe quem mudou o quê, e dois podem mudar ao mesmo tempo. Com o Atlantis, toda mudança tem PR, revisão, log e **trava** (lock) por projeto.
**No lab:** http://localhost:4141. As stacks 1 e 2 só são criadas por PR.

### Infracost

**O que é:** lê o `plan` do Terraform e diz **quanto aquilo custaria por mês** na nuvem, recurso por recurso. No PR, mostra a diferença: "esta mudança aumenta R$ X".
**Por que existe:** o custo aparece **antes** de existir, na revisão, e não na fatura do mês seguinte. Isso é **FinOps**.
**No lab:** [guia 5](05-custos-finops.md), incluindo como criar a chave grátis.

### Ansible

**O que é:** entra nas máquinas por SSH e **configura**: instala pacotes, copia arquivos, cria usuários, liga serviços. Um **playbook** é a lista de tarefas; uma **role** é um pacote de tarefas reaproveitável (`roles/nginx`, `roles/mongodb`...); o **inventário** é a lista de máquinas.
**Analogia:** uma GPO ou um script de pós-instalação, só que para Linux e **idempotente**.
**Idempotente** quer dizer: rodar duas vezes dá o mesmo resultado que rodar uma. Na segunda vez o Ansible responde `changed=0`, porque já está tudo como deveria. É assim que se prova que a automação está correta.
**Terraform x Ansible:** o Terraform cria a máquina (o "hardware"); o Ansible configura o que roda dentro dela (o "software"). No lab o inventário do Ansible é lido do state do Terraform, então ninguém digita IP à mão.

```bash
ansible-inventory --graph          # quais máquinas o Ansible enxerga
ansible stack1 -m ping             # ele consegue entrar em todas?
```

---

## 4. Servidores web e proxies

### Nginx e Apache

**O que é:** servidores web: recebem a requisição do navegador (HTTP) e devolvem uma página ou repassam para uma aplicação.
**No lab:** o **Nginx** (stack 1) é o **proxy reverso** na frente do Kubernetes; o **Apache** (stack 2) serve a aplicação PHP.

### Proxy reverso x proxy de saída

| | Proxy reverso (Nginx) | Proxy de saída (Squid) |
| --- | --- | --- |
| Fica na frente de | **servidores** | **usuários e servidores internos** |
| Protege | a aplicação: esconde onde ela roda, limita acessos (rate limit), mostra página de erro amigável | a empresa: só deixa sair para sites liberados e registra tudo |
| Analogia | a recepção de um prédio: o visitante não sabe em que sala você está | a portaria da saída: confere para onde você vai |

Detalhes e exercícios: [guia 7](07-proxy-e-proxy-reverso.md).

### PHP

Linguagem em que a aplicação da stack 2 foi escrita. Você não precisa programar em PHP: precisa saber **publicar** (deploy), **ver o log** e **voltar a versão** (rollback).

---

## 5. Bancos de dados

| | MongoDB (stack 1) | MariaDB (stack 2) |
| --- | --- | --- |
| Tipo | documentos JSON (NoSQL) | tabelas com linhas e colunas (SQL), compatível com MySQL |
| Porta | 27017 | 3306 |
| Cliente | `mongosh` | `mysql` |

**O que importa para SRE:** usuário com o **mínimo de permissão** (a aplicação não usa o admin), backup **testado com restauração**, e memória limitada (banco sem limite come a máquina inteira).

---

## 6. Kubernetes e GitOps (stack 1)

### Kubernetes e k3s

**O que é:** um "gerente de containers": você diz "quero 2 cópias desta aplicação" e ele mantém 2 rodando. Se uma cai, sobe outra sozinho.
**Analogia:** um cluster de VMware com HA e DRS, mas para containers.
**k3s** é um Kubernetes completo num único binário pequeno, bom para laboratório e para máquinas com pouca memória.

```bash
kubectl get pods -A        # tudo o que está rodando no cluster
```

Para aprender Kubernetes com calma: [gitops-lab](https://github.com/aleknots/kubernetes/tree/main/gitops-lab), módulos 1 a 4.

### Argo CD (GitOps)

**O que é:** fica olhando um repositório Git e faz o cluster ficar **igual ao que está no Git**. Mudou o Git, ele aplica. Alguém mexeu no cluster à mão, ele desfaz (**self-heal**).
**GitOps** é isso: o Git é a única fonte da verdade, e nenhuma mudança vai para produção sem commit.
**No lab:** http://argocd.stack1.localhost:8090. Ele lê a pasta `apps/stack1-k8s` do Gitea.

---

## 7. CI/CD

### CI e CD

- **CI (Integração Contínua):** a cada mudança no código, um robô testa automaticamente. Quebrou? Ninguém junta a mudança.
- **CD (Entrega Contínua):** o que passou nos testes é publicado automaticamente.

### Jenkins (stack 2)

**O que é:** o servidor de CI/CD mais antigo e mais comum nas empresas. A pipeline fica no arquivo `Jenkinsfile`, dentro do repositório: Lint → Testes → Deploy → Smoke test. Se o deploy falha, o Ansible volta a versão anterior sozinho.
**No lab:** http://localhost:8092 (a aplicação PHP fica em http://localhost:8091).

### GitHub Actions

**O que é:** o CI do próprio GitHub. Toda vez que algo é enviado a este repositório, o arquivo `.github/workflows/validar.yml` roda: confere o Terraform, o Ansible, os testes das aplicações e procura senhas vazadas.

### gitleaks

**O que é:** procura **segredos** (senhas, tokens, chaves de nuvem) no código e no histórico do Git. Se acha, o CI fica vermelho.
**Por que importa:** um segredo que vai para um repositório público é copiado por robôs em minutos. Apagar o arquivo depois não adianta: ele continua no histórico. O certo é **trocar o segredo** (revogar a chave) e só depois limpar.

---

## 8. Segredos e cofres

**Segredo** é qualquer coisa que dá acesso: senha, token, chave de API, chave privada.

**Neste lab não há nenhuma senha no código.** O Terraform sorteia cada senha e guarda num cofre (**OpenBao**, a versão aberta do HashiCorp Vault); o Ansible, o Atlantis e os scripts buscam lá na hora de usar. Guia completo: [08 segredos e cofre](08-segredos-e-cofre.md).

Onde cada tipo de segredo deve ficar:

| Onde o segredo é usado | Onde ele deve ficar |
| --- | --- |
| Pipeline do GitHub Actions | **GitHub Secrets** (Settings → Secrets and variables → Actions) |
| Servidores e aplicações | um **cofre**: HashiCorp Vault / OpenBao, AWS Secrets Manager, Azure Key Vault, Infisical |
| Kubernetes | o cofre, sincronizado por External Secrets Operator, ou Sealed Secrets/SOPS (criptografado no Git) |
| Seu PC | arquivo fora do Git (`scripts/lab.env`, protegido pelo `.gitignore`) |

**Cofre não é o mesmo que Keycloak.** O Keycloak cuida de **identidade** (login único, SSO, quem é você). O cofre cuida de **segredos** (as senhas que as máquinas usam). Eles trabalham juntos: você faz login no cofre pelo Keycloak.

---

## 9. Ferramentas de linha de comando

Programas pequenos que aparecem em todo script, pipeline e guia. Cada um faz uma coisa só, e eles se encaixam com o `|` (pipe): a saída de um vira a entrada do outro.

### curl

**O que é:** faz uma requisição HTTP pelo terminal e mostra a resposta. É o navegador sem a janela.
**Analogia:** o `Test-NetConnection` ou o `telnet servidor 80`, só que ele fala HTTP de verdade e mostra o conteúdo.
**Para que serve no dia a dia:** testar se um serviço responde (health check), chamar uma API, baixar um arquivo num script.

```bash
curl -s http://localhost:4141/healthz        # o Atlantis está vivo?
curl -I http://localhost:3000                # só os cabeçalhos e o código HTTP (200, 404, 502...)
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8091/   # só o código, bom para scripts
```

`-s` tira a barra de progresso, `-I` pede só os cabeçalhos, `-o` manda o corpo para um arquivo. Atrás de um proxy corporativo, use `--noproxy '*'` para endereços locais.

### jq

**O que é:** lê **JSON** e devolve só o pedaço que você pediu. Também filtra, conta e reformata.
**Analogia:** um filtro de Excel para JSON: você diz a coluna e a condição, ele mostra só o que interessa.
**Para que serve:** APIs e comandos como `docker inspect`, `kubectl -o json`, `aws` e `az` devolvem JSON enorme. O jq tira dele a informação de uma linha que você quer.

```bash
docker inspect atlantis | jq '.[0].State.Status'          # "running"?
docker inspect atlantis | jq -r '.[0].NetworkSettings.Networks[].IPAddress'
echo '{"nome":"web01","cpu":4}' | jq '.cpu'               # 4
```

Como ler o filtro: `.` é o documento inteiro; `.nome` é o campo `nome`; `.[0]` é o primeiro item de uma lista; `[]` percorre todos os itens. O `-r` tira as aspas do resultado (bom para usar em variável).

### yq

**O que é:** o mesmo que o jq, só que para **YAML**: lê um campo, e também **altera** o arquivo sem você abrir um editor. Usa a mesma forma de filtro do jq (`.campo`, `.lista[]`).
**Analogia:** um "localizar e substituir" que entende a estrutura do arquivo. O `sed` troca texto às cegas e pode pegar a linha errada; o yq sabe que `image.tag` é o campo `tag` dentro de `image`.

```bash
yq '.image.tag' values.yaml                    # lê: qual versão está configurada?
yq -i '.image.tag = "1.4.2"' values.yaml       # altera no próprio arquivo (-i = in place)
yq -o=json '.' values.yaml                     # converte YAML em JSON (para usar com o jq)
```

**Por que todo pipeline de GitOps usa:** depois do build, o robô do CI precisa dizer "agora a versão é a 1.4.2". Ele não pode abrir um editor, então roda o `yq -i` no YAML do ambiente, faz commit e push. O Argo CD vê o commit e publica. O yq é a ponte entre o CI (que gera a imagem) e o GitOps (que publica). É exatamente o que fazem o `bamboo-simulado.sh` e a pipeline do Bamboo no [gitops-lab](https://github.com/aleknots/kubernetes/tree/main/gitops-lab).

Existem dois programas chamados yq. Os labs usam o do **mikefarah** (versão 4), que é o mais comum: confira com `yq --version`.

### yamllint

**O que é:** confere se um YAML está **bem escrito** antes de alguém usar: indentação, TAB no lugar de espaço, chave repetida, linha longa demais.
**Analogia:** o corretor ortográfico do Word, para YAML.
**Por que importa:** um espaço a mais no YAML não dá erro de sintaxe; ele muda o significado em silêncio (o campo vai parar dentro de outro). O yamllint pega isso antes de ir para produção. O `ansible-lint`, que roda no CI deste repositório, faz o mesmo e ainda confere as boas práticas do Ansible.

```bash
yamllint ansible/                 # confere todos os YAML da pasta
ansible-lint ansible/             # o mesmo, com as regras do Ansible
```

### kubectl

**O que é:** o controle remoto do Kubernetes. Tudo o que você vê ou muda num cluster passa por ele.
**Analogia:** o console do vCenter, em comandos.

```bash
kubectl get pods -A                       # tudo o que roda no cluster, em todos os namespaces
kubectl describe pod NOME -n app          # detalhes e eventos (por que não subiu?)
kubectl logs NOME -n app --tail 50        # o log da aplicação
kubectl get pods -n app -o json | jq '.items[].status.phase'   # kubectl + jq
```

**No lab:** dentro da VM da stack 1, o k3s traz o kubectl (`sudo k3s kubectl ...`).

### helm

**O que é:** o instalador de aplicações do Kubernetes. Um **chart** é o pacote (todos os YAML de uma aplicação); o **values.yaml** são as respostas do instalador (quantas cópias, qual versão, qual domínio).
**Analogia:** o `apt install` do Linux, ou um instalador MSI com arquivo de respostas: o mesmo pacote, configurado diferente em DEV e PRD.

```bash
helm list -A                                        # o que foi instalado com o helm
helm template minha-app ./chart -f values-dev.yaml  # mostra os YAML que seriam gerados, sem instalar
```

O `helm template` é o "plan" do helm: veja o que vai ser aplicado antes de aplicar.

### k3d

**O que é:** cria um cluster Kubernetes (k3s) **dentro de containers Docker**, em segundos, no seu PC. Apagou, criou de novo, sem custo.
**Analogia:** um cluster de VMware de laboratório que cabe no notebook e some com um comando.
**Onde se usa:** no [gitops-lab](https://github.com/aleknots/kubernetes/tree/main/gitops-lab). No infra-lab o Kubernetes roda dentro da VM da stack 1, então o k3d não é necessário aqui.

```bash
k3d cluster list
k3d cluster create teste && kubectl get nodes && k3d cluster delete teste
```

### argocd (a linha de comando)

**O que é:** faz pelo terminal o que a tela do Argo CD faz: ver se uma aplicação está sincronizada com o Git, forçar o sync, voltar uma versão.

```bash
argocd app list                  # cada aplicação, se está Synced e Healthy
argocd app diff app-status       # o que está diferente entre o Git e o cluster
```

### Como eles se juntam

Um passo real de pipeline, lido da esquerda para a direita:

```bash
TAG=$(git rev-parse --short HEAD)                              # git: a versão é o commit
yq -i ".image.tag = \"$TAG\"" apps/values-dev.yaml             # yq: escreve a versão no YAML
yamllint apps/values-dev.yaml                                  # yamllint: o YAML continua válido?
git commit -am "dev: imagem $TAG" && git push                  # git: o Argo CD vê o commit
curl -s -o /dev/null -w '%{http_code}\n' http://app.dev/healthz   # curl: a nova versão responde 200?
```

Se você entende essas cinco linhas, entende o coração de um CI/CD com GitOps.

---

## Glossário rápido

| Termo | Em uma linha |
| --- | --- |
| API | a "porta" pela qual um programa conversa com outro |
| Payload | o dado útil de uma mensagem, sem os cabeçalhos |
| Endpoint | o endereço que atende uma chamada (`/healthz`, `/api/pedidos`) |
| Deploy | publicar uma versão nova |
| Rollback | voltar para a versão anterior |
| Idempotente | rodar de novo não muda nada se já está certo |
| Drift | diferença entre o que está no código e o que está rodando |
| SLO | a meta de qualidade (ex.: 99,9% das requisições com sucesso) |
| FinOps | cuidar do custo da nuvem como parte do trabalho de engenharia |
| Rate limit | limite de requisições por segundo (resposta 429 quando passa) |

Próximo passo: [1. Subir o laboratório](01-subir-o-laboratorio.md).

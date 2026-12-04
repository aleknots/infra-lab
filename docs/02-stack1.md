# 2. Stack 1: Nginx, MongoDB, k3s e Argo CD

```
navegador ──> s1-lb (Nginx :8090) ──> s1-k8s (k3s NodePort 30080) ──> pods app-status ──> s1-db (MongoDB)
                       └────────────> s1-k8s (Argo CD :30081)  ── lê o Git ──> Gitea
```

O que cada ferramenta faz aqui:

| Ferramenta | Papel |
| --- | --- |
| Terraform (via Atlantis) | cria as 3 VMs e as registra no inventário do Ansible |
| Ansible | instala Nginx, MongoDB, k3s e Argo CD dentro das VMs |
| Argo CD | publica a aplicação no k3s a partir do Git (GitOps) |
| Gitea | guarda o código **e** a imagem da aplicação (registry) |

## 2.1 Criar as VMs por pull request

```bash
source scripts/ambiente.sh
git checkout -b liga-stack1
```

Edite `terraform/10-stack1-nginx-mongodb-argocd/variables.tf` e troque o `dono` de `"estudante"` para o seu nome (a tag de quem responde pelo custo; em FinOps, recurso sem dono é o primeiro a ser cortado).

```bash
git commit -am "stack1: define o dono"
bash scripts/pr.sh abrir liga-stack1 "Liga a stack 1"
bash scripts/pr.sh esperar 1          # o Atlantis comenta o plan no PR
```

Abra o PR no navegador (http://localhost:3000/lab/infra-lab/pulls/1) e leia o comentário do Atlantis: **6 recursos** (3 containers + 3 `ansible_host`). Confira IPs, memória e portas. Esse é o momento da revisão.

```bash
bash scripts/pr.sh comentar 1 "atlantis apply -p stack1"
bash scripts/pr.sh esperar 1
bash scripts/pr.sh merge 1
git checkout main && git pull gitea main
```

Por que o `apply` antes do merge? É o fluxo padrão do Atlantis: a `main` só recebe o que já foi aplicado com sucesso, então ela sempre representa o que existe. O `apply_requirements: [mergeable]` impede aplicar um PR com conflito.

## 2.2 Conferir o inventário

O Ansible não tem lista de IPs escrita à mão: [ansible/inventarios/terraform.py](../ansible/inventarios/terraform.py) lê o estado do Terraform.

```bash
cd ansible
ansible-inventory --graph        # grupos stack1, lb, mongodb, k8s
ansible stack1 -m ping           # SSH com a chave ~/.ssh/infra-lab
```

## 2.3 Imagem da aplicação no registry do Gitea

```bash
bash ../scripts/02-imagem-app-status.sh       # build + push localhost:3000/lab/app-status:1.0
```

Veja em http://localhost:3000/lab/-/packages. O k3s puxa a imagem daqui (espelho configurado em `/etc/rancher/k3s/registries.yaml` pelo Ansible).

## 2.4 Instalar tudo com Ansible

```bash
ansible-playbook stack1.yml
```

Primeira vez: ~10 minutos (MongoDB, k3s e as imagens do Argo CD). No final aparece a senha do `admin` do Argo CD.

Rode **de novo**:

```bash
ansible-playbook stack1.yml
```

O resultado tem que ser `changed=0` em todas as VMs. Isso é **idempotência**: rodar de novo não muda nada se já está certo. É o que permite rodar o playbook toda noite para corrigir "drift" (alguém mexeu na mão).

O recap mostra o tempo de cada tarefa (callback `profile_tasks`): é assim que se acha a tarefa lenta antes de "comprar máquina maior".

## 2.5 Testar

Os endereços `*.localhost` resolvem sozinhos para 127.0.0.1 no Chrome/Edge/Firefox.

| URL | Esperado |
| --- | --- |
| http://app.stack1.localhost:8090 | tela verde "Parabéns! Aplicação respondendo." |
| http://argocd.stack1.localhost:8090 | Argo CD, aplicação `app-stack1` **Synced / Healthy** |

No terminal:

```bash
curl -s -H 'Host: app.stack1.localhost' http://localhost:8090/ | grep -o 'Parabéns[^<]*'
```

## 2.6 Quebrar de propósito (o mais importante do lab)

**Banco fora do ar:**

```bash
docker exec s1-db systemctl stop mongod
```

Recarregue a página: tela vermelha, **sem** dizer que é MongoDB, nem IP, nem porta. Só um código, por exemplo `4F2A9C1B`. Agora ache a causa como faria o suporte N2:

```bash
docker exec s1-k8s kubectl -n app logs deploy/app-status | grep 4F2A9C1B
```

A linha de log tem o destino (`172.30.0.22:27017`) e o erro real. Volte o banco: `docker exec s1-db systemctl start mongod`.

**Aplicação fora do ar** (todos os pods):

```bash
docker exec s1-k8s kubectl -n app scale deploy/app-status --replicas=0
```

Em ~1 minuto, o Argo CD **volta para 2 réplicas sozinho** (`selfHeal`): o Git é a fonte da verdade, mudança feita na mão é desfeita. Para mudar de verdade, mude no Git (próximo item).

**Plano de controle fora do ar** (pegadinha boa de entrevista):

```bash
docker exec s1-k8s systemctl stop k3s
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: app.stack1.localhost' http://localhost:8090/
```

Continua **200**! A unit do k3s usa `KillMode=process`: parar o serviço para a API, o scheduler e o kubelet, mas os containers que já estavam rodando continuam atendendo. É o mesmo que acontece num cluster de verdade quando o control plane cai: o que está no ar fica no ar; o que para é **mudar** (deploy, escala, autocura). Religue: `docker exec s1-k8s systemctl start k3s`.

**Servidor inteiro fora do ar:**

```bash
docker stop s1-k8s
```

Agora quem responde é o Nginx, com a página genérica dele (sem "502 Bad Gateway nginx"). Veja o log JSON: `docker exec s1-lb tail -2 /var/log/nginx/acesso.json`. Religue: `docker start s1-k8s` (o systemd da VM sobe o k3s e os pods sozinhos, em 1 a 2 minutos).

## 2.7 Mudar a aplicação pelo Git (GitOps)

Edite `apps/stack1-k8s/deployment.yaml` (por exemplo, `replicas: 3`), faça commit, PR e merge no Gitea. Sem `kubectl apply`: em até 60 s o Argo CD aplica. O PR não mexe em `terraform/`, então o Atlantis nem comenta (cada ferramenta cuida da sua pasta, veja `atlantis.yaml`).

## 2.8 Desligar

```bash
bash scripts/parar.sh stack1        # para as VMs, mantém tudo (custo zero, volta rápido)
bash scripts/parar.sh --ligar       # liga de novo
```

Destruir de verdade é por PR: [04-dia-a-dia.md](04-dia-a-dia.md).

Próximo: [03-stack2.md](03-stack2.md)

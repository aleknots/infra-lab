# infra-lab

Laboratório de **infraestrutura como código** que roda inteiro num notebook, do jeito que se trabalha numa empresa:

- **Terraform** cria toda a infraestrutura (rede, VMs, Gitea, Atlantis), com estado remoto em PostgreSQL.
- **Atlantis** roda o Terraform pelo **pull request**: ninguém faz `terraform apply` da própria máquina.
- **Infracost** mostra no PR quanto aquela infraestrutura custaria na AWS, e quanto se economiza otimizando.
- **Ansible** instala tudo dentro das VMs (Nginx, MongoDB, k3s, Argo CD, Apache, PHP, MariaDB, Jenkins), com inventário gerado pelo próprio Terraform.
- **OpenBao** (o Vault aberto) guarda todas as senhas: o Terraform sorteia, o Ansible lê. **Nenhuma senha no Git.**
- **A `main` é a verdade**: branch protegida, **políticas** (OPA/Rego) conferidas em todo plan, e uma verificação de **drift** agendada que abre issue e corrige a partir da `main` (por PR, no Terraform).

Foco do lab: **otimização de custos e eficiência operacional**. Cada escolha (tamanho de VM, cache do banco, plugins do Jenkins, perfil "otimizado" na AWS) tem um comentário dizendo por quê.

> Começando agora? Siga a [trilha DevOps/SRE](docs/trilha-devops-sre.md). Ela passa pelos outros repositórios públicos e termina aqui.

## As duas stacks

| | Stack 1 | Stack 2 |
| --- | --- | --- |
| Balanceador / web | **Nginx** proxy reverso + **Squid** proxy de saída (VM `s1-lb`) | **Apache + PHP** (VM `s2-web`) |
| Aplicação | `app-status` (Python) no **k3s**, publicada pelo **Argo CD** (GitOps) | `app-php`, publicada pelo **Jenkins** (CI/CD) com Ansible |
| Banco | **MongoDB 8.0** (VM `s1-db`) | **MariaDB** (VM `s2-db`) |
| Acesso | http://app.stack1.localhost:8090 · http://argocd.stack1.localhost:8090 | http://app.stack2.localhost:8091 · Jenkins em http://localhost:8092 |

As duas aplicações fazem a mesma coisa: mostram **"Parabéns! Aplicação respondendo."** (tela verde) quando o banco responde, ou uma **tela de erro genérica com um código de suporte** (tela vermelha) quando não responde. A tela nunca diz onde está o erro; o detalhe vai para o log, com o mesmo código.

## Arquitetura

```mermaid
flowchart LR
  dev[Você: branch + PR] --> gitea[Gitea<br/>Git + registry]
  gitea -- webhook --> atl[Atlantis<br/>plan / apply / Infracost]
  atl -- estado --> pg[(PostgreSQL<br/>tfstate)]
  atl -- senhas --> cofre[(OpenBao<br/>cofre)]
  atl -- cria --> vms

  subgraph vms [VMs criadas pelo Terraform]
    direction TB
    subgraph s1 [Stack 1]
      lb[s1-lb Nginx] --> k8s[s1-k8s k3s + Argo CD] --> mongo[(s1-db MongoDB)]
    end
    subgraph s2 [Stack 2]
      web[s2-web Apache + PHP] --> maria[(s2-db MariaDB)]
      ci[s2-ci Jenkins] -- deploy via Ansible --> web
    end
  end

  ans[Ansible<br/>inventário = estado do Terraform] -- SSH --> vms
  cofre -- senhas --> ans
  k8s -- Argo CD lê o Git --> gitea
  ci -- Jenkins lê o Git --> gitea
```

As "VMs" são containers com **systemd e SSH** (Ubuntu 24.04): para o Ansible e para você, elas se comportam como servidores de verdade (`systemctl`, `apt`, `journalctl`), mas cabem num notebook. Em [terraform/90-aws-custos](terraform/90-aws-custos) estão as mesmas stacks escritas para a AWS, usadas só para estimar custo.

### Endereços (rede `infra-lab`, 172.30.0.0/24)

| Máquina | IP | Porta no seu PC | Memória |
| --- | --- | --- | --- |
| `lab-tfstate` (PostgreSQL do estado) | .10 | | 256 MB |
| `lab-gitea` | .11 | 3000 | 512 MB |
| `lab-atlantis` | .12 | 4141 | 768 MB |
| `lab-cofre` (OpenBao) | .13 | 8200 | 256 MB |
| `s1-lb` / `s1-db` / `s1-k8s` | .21 / .22 / .23 | 8090 | 256 MB / 768 MB / 2 GB |
| `s2-web` / `s2-db` / `s2-ci` | .31 / .32 / .33 | 8091 / — / 8092 | 256 MB / 512 MB / 1,5 GB |

Num notebook de 8 GB, **suba uma stack por vez** (`bash scripts/parar.sh stack1` libera a memória da outra).

## Como usar

| Passo | Guia |
| --- | --- |
| 0. As ferramentas, do zero (comece aqui) | [docs/00-ferramentas-do-zero.md](docs/00-ferramentas-do-zero.md) |
| 1. Preparar o PC e subir Gitea + Atlantis | [docs/01-subir-o-laboratorio.md](docs/01-subir-o-laboratorio.md) |
| 2. Stack 1: Nginx, MongoDB, k3s e Argo CD | [docs/02-stack1.md](docs/02-stack1.md) |
| 3. Stack 2: Apache, MariaDB e Jenkins | [docs/03-stack2.md](docs/03-stack2.md) |
| 4. Dia a dia: mudar tamanho, parar, destruir | [docs/04-dia-a-dia.md](docs/04-dia-a-dia.md) |
| 5. Custos e FinOps com Infracost | [docs/05-custos-finops.md](docs/05-custos-finops.md) |
| 7. Proxy de saída (Squid) e proxy reverso (Nginx/Apache) | [docs/07-proxy-e-proxy-reverso.md](docs/07-proxy-e-proxy-reverso.md) |
| 8. Segredos e cofre (OpenBao): nenhuma senha no Git | [docs/08-segredos-e-cofre.md](docs/08-segredos-e-cofre.md) |
| 9. Drift e reconciliação: main protegida, políticas, detectar e corrigir | [docs/09-drift-e-reconciliacao.md](docs/09-drift-e-reconciliacao.md) |
| 10. Vulnerabilidades (CVE): Trivy nas imagens, VMs e Terraform, gate no CI | [docs/10-vulnerabilidades.md](docs/10-vulnerabilidades.md) |
| Problemas que aconteceram de verdade | [docs/06-problemas-comuns.md](docs/06-problemas-comuns.md) |

Resumo, para quem já conhece:

```bash
cp scripts/lab.env.example scripts/lab.env      # proxy/CA da empresa e chave do Infracost
bash scripts/00-pre-requisitos.sh               # venv do Ansible, Infracost, chave SSH
source scripts/ambiente.sh
terraform -chdir=terraform/00-base init && terraform -chdir=terraform/00-base apply   # cria e abre o cofre
source scripts/ambiente.sh                      # agora com os tokens do cofre
terraform -chdir=terraform/01-gitea-atlantis init && terraform -chdir=terraform/01-gitea-atlantis apply
bash scripts/01-publicar-no-gitea.sh
bash scripts/02-imagem-app-status.sh
# daqui em diante, infraestrutura só por PR:
git checkout -b liga-stack1 && (mude algo em terraform/10-*) && git commit -am "..." 
bash scripts/pr.sh abrir liga-stack1 "Liga a stack 1"   # Atlantis comenta o plan
bash scripts/pr.sh comentar 1 "atlantis apply -p stack1"
cd ansible && ansible-playbook stack1.yml && cd ..
bash scripts/drift.sh agendar                            # a main é a verdade: detecta e corrige drift
bash scripts/vulnerabilidades.sh imagens                 # CVEs nas imagens do lab (Trivy)
```

## Estrutura

```
terraform/
  00-base/                  rede, cofre (OpenBao), PostgreSQL do estado, Gitea (estado local)
  01-gitea-atlantis/        org/repo/webhook no Gitea e o Atlantis           (estado no PostgreSQL)
  modulos/vm/               "instância": container com systemd + registro no inventário do Ansible
  10-stack1-.../            VMs da stack 1                                    (aplicado pelo Atlantis)
  20-stack2-.../            VMs da stack 2                                    (aplicado pelo Atlantis)
  90-aws-custos/            as stacks na AWS, perfil padrão x otimizado      (só plan + Infracost)
ansible/
  inventarios/terraform.py  inventário dinâmico: lê os recursos ansible_host do estado
  roles/                    comum, nginx, mongodb, k3s, argocd, apache_php, mariadb, jenkins
  stack1.yml, stack2.yml
apps/
  app-status/               app Python (imagem no registry do Gitea)
  stack1-k8s/               manifests que o Argo CD aplica no k3s
  app-php/                  app PHP, testes, Jenkinsfile e playbook de deploy
atlantis.yaml               projetos que o Atlantis enxerga
politicas/                  regras OPA/Rego conferidas em todo plan (e os testes delas)
.trivyignore.yaml           riscos de segurança aceitos, com motivo e data de validade
scripts/                    pré-requisitos, cofre, publicar, PR pelo terminal, custos, drift, políticas,
                            vulnerabilidades, parar, destruir
```

## Requisitos

- Uma destas máquinas, com 8 GB de RAM e ~15 GB de disco:
  - **Linux** (Ubuntu, Debian, Fedora...) com Docker Engine;
  - **Windows com WSL2** e Docker Engine dentro do Ubuntu (não precisa de Docker Desktop);
  - **macOS** (Intel ou Apple Silicon) com [OrbStack](https://orbstack.dev). O Docker Desktop do Mac não deixa acessar os IPs dos containers, e o Ansible entra nas VMs por esses IPs.
- Em Mac com Apple Silicon as VMs rodam em arm64: o Ansible já escolhe o binário do k3s e o repositório do MongoDB certos.
- Terraform ≥ 1.10, Git, Python 3. O resto (Ansible, Infracost) o `00-pre-requisitos.sh` instala.
- Chave gratuita do Infracost (opcional, só para os custos): [docs/05-custos-finops.md](docs/05-custos-finops.md).

Senhas estão em texto nos arquivos de propósito: é um laboratório local. O que mudar em produção está anotado em cada lugar (cofre de segredos, Sealed Secrets, ansible-vault).

## Versões testadas (02/12/2026)

Terraform 1.17 · providers docker 4.7, gitea 0.8, ansible 1.5, vault 5.14, aws 6.x · OpenBao 2.7 · Gitea 28.3 · Atlantis 0.49 · Infracost 0.10.50 · ansible-core 2.22 · Ubuntu 24.04 · k3s v1.35.9+k3s1 · Argo CD (chart 10.11.6) · MongoDB 8.0 · MariaDB 10.11 · PHP 8.3 · Jenkins LTS 2.580

> Infracost: existe a v2 (`infracost/cli`, login OAuth e comando `scan`). O lab usa a linha 0.10, que ainda recebe releases e funciona com uma chave de API simples, o que é mais fácil de pôr num servidor como o Atlantis.

## Licença

MIT

# 1. Subir o laboratório (plataforma)

Ao final deste guia você terá: a rede do lab, o PostgreSQL que guarda o estado do Terraform, o **Gitea** (Git + registry de imagens) e o **Atlantis** ligado a ele. As stacks vêm depois, por pull request.

Tempo: ~20 min na primeira vez (downloads).

## 1.1 Pré-requisitos

```bash
docker version            # Docker rodando: Linux, WSL2 ou macOS com OrbStack
terraform version         # 1.10 ou mais novo
git --version && python3 --version
```

## 1.2 Configuração local (`scripts/lab.env`)

```bash
cp scripts/lab.env.example scripts/lab.env
```

| Variável | Quando preencher |
| --- | --- |
| `LAB_PROXY` | Rede da empresa com proxy. **Use o IP**, não o nome (dentro das VMs o DNS da empresa não resolve) |
| `LAB_CA_CORP` | Proxy com inspeção TLS: caminho da CA da empresa já instalada no Linux |
| `INFRACOST_API_KEY` | Para ver custos. Veja [05-custos-finops.md](05-custos-finops.md) |

Em casa, deixe tudo vazio. O arquivo está no `.gitignore`: **nunca** vai para o Git.

## 1.3 Ferramentas do lab

```bash
bash scripts/00-pre-requisitos.sh
```

Cria o ambiente virtual Python `~/venvs/infra-lab` com o Ansible, instala o Infracost (versão fixa, com checksum conferido) e gera a chave SSH `~/.ssh/infra-lab`, que o Terraform coloca dentro das VMs para o Ansible entrar.

Depois, **em todo terminal novo**:

```bash
source scripts/ambiente.sh
```

## 1.4 Base: rede, cofre, estado e Gitea (`terraform/00-base`)

```bash
cd terraform/00-base
terraform init
terraform plan        # leia! rede, imagem da VM, cofre (OpenBao), senhas aleatórias, postgres, gitea, usuários
terraform apply
cd ../..
```

Este é o **único** projeto com estado local (`terraform.tfstate` na pasta): ele cria o PostgreSQL onde todos os outros guardam o estado. É o problema do "ovo e da galinha" de toda plataforma; na AWS, seria o bucket S3 do estado criado à mão ou por um projeto "bootstrap".

**Nenhuma senha está no código.** O Terraform sorteia as senhas da plataforma (`random_password`) e guarda num **cofre** (OpenBao, a versão aberta do HashiCorp Vault). O script `scripts/cofre.sh` inicializa o cofre, cria as permissões e salva as chaves dele em `~/.config/infra-lab`, fora do repositório.

Carregue o ambiente de novo, agora com o cofre:

```bash
source scripts/ambiente.sh          # deve terminar com "cofre: ok"
bash scripts/cofre.sh status        # lista os segredos (só os nomes)
bash scripts/cofre.sh ler plataforma/gitea-admin senha
```

Confira: http://localhost:3000 (usuário `lab-admin`, senha que o último comando mostrou) e o cofre em http://localhost:8200 (método **Token**, cole o conteúdo de `~/.config/infra-lab/token-ansible`).

Como o cofre funciona, por que ele sobe **travado** e o que muda numa empresa: [08-segredos-e-cofre.md](08-segredos-e-cofre.md).

## 1.5 Atlantis (`terraform/01-gitea-atlantis`)

```bash
cd terraform/01-gitea-atlantis
terraform init        # backend "pg": o estado vai para o PostgreSQL, schema "plataforma"
terraform apply
cd ../..
```

Isto lê as senhas do Gitea no cofre (sem gravá-las no estado: são `ephemeral`) e cria, **no Gitea, via API**: a organização `lab`, o repositório `infra-lab`, o usuário do Atlantis como colaborador, um token e o **webhook** que avisa o Atlantis a cada PR. Também **protege a branch `main`**: mudança só por PR, com o plan do Atlantis passando; push direto, só da conta de emergência `lab-admin`. E sobe o Atlantis com o Infracost embutido e as **políticas** da pasta `politicas/` (guia [09](09-drift-e-reconciliacao.md)).

Confira: http://localhost:4141 (locks e jobs em andamento; no lab, sem login. Em produção, ligue `ATLANTIS_WEB_BASIC_AUTH` ou ponha atrás do SSO).

## 1.6 Código no Gitea

```bash
bash scripts/01-publicar-no-gitea.sh
```

O Gitea faz o papel do GitHub/GitLab/Bitbucket da empresa. É dele que o Atlantis, o Argo CD e o Jenkins leem o código. O script envia a sua cópia local para a `main` do repositório `lab/infra-lab` que o passo anterior criou. A senha não fica na URL do remote: o Git pede a um **ajudante de credencial**, que busca no cofre na hora do `push` (veja `git config --get-regexp credential`).

## 1.7 O que você acabou de montar

```
você ── git push / PR ──> Gitea ── webhook ──> Atlantis ── terraform ──> Docker (VMs)
                                                   │
                                                   ├── estado ──> PostgreSQL
                                                   └── senhas ──> cofre (OpenBao)
```

A partir daqui, **a regra do time**: infraestrutura das stacks só muda por PR. O Atlantis comenta o `plan` no PR, confere as políticas, alguém revisa, e o `apply` é um comentário (`atlantis apply`). **Aplicou, mergeia no mesmo PR**: PR aplicado e fechado sem merge deixa a infraestrutura diferente da `main` (drift). Fica tudo registrado: quem pediu, o que mudou, quem aprovou, a saída do Terraform.

Para o lab não se afastar da `main` com o tempo, agende a verificação de drift (guia [09](09-drift-e-reconciliacao.md)):

```bash
bash scripts/drift.sh agendar
```

Próximo: [02-stack1.md](02-stack1.md)

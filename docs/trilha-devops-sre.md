# Trilha DevOps/SRE: de "nunca abri um terminal" a infraestrutura por pull request

Esta trilha costura os repositórios públicos em [github.com/aleknots](https://github.com/aleknots) numa ordem que faz sentido. Ela nasceu das dúvidas reais de quem veio da infraestrutura tradicional (VMware, Windows, datacenter) e foi para SRE/DevOps: cada etapa responde a uma pergunta que alguém fez de verdade.

**Nunca ouviu falar de Terraform, Ansible ou Kubernetes?** Normal. Leia primeiro [as ferramentas, do zero](00-ferramentas-do-zero.md): cada uma explicada com uma comparação com servidores, VMware e Windows.

**Como usar:** uma etapa por semana, mais ou menos (a Etapa 8 leva de 3 a 4). Em cada etapa, leia a teoria primeiro e depois faça a prática. Só avance quando conseguir **explicar para um colega** o que fez, sem ler. Marque o progresso no checklist do [plano de estudos](https://github.com/aleknots/plano-de-estudos-sre-devops).

| Repositório | O que tem |
| --- | --- |
| [plano-de-estudos-sre-devops](https://github.com/aleknots/plano-de-estudos-sre-devops) | checklist de temas e o guia com comparações "isso é o equivalente de ... no VMware" |
| [Linux](https://github.com/aleknots/Linux) | scripts comentados: Docker, MongoDB, LVM/XFS, swap |
| [docker](https://github.com/aleknots/docker) | primeiros containers: Nginx e Apache |
| [kubernetes](https://github.com/aleknots/kubernetes) | **gitops-lab** (fundamentos F1–F9 e módulos 1–17), kustomize-env-demo, cicd-lab |
| [ansible](https://github.com/aleknots/ansible) | playbooks de estação de trabalho e infraestrutura |
| [DevOps-SRE](https://github.com/aleknots/DevOps-SRE) | lab na AWS com Terraform, stack a stack |
| [oci](https://github.com/aleknots/oci) | Kubernetes na Oracle Cloud grátis, Terraform + GitHub Actions |
| [AzureCLI](https://github.com/aleknots/AzureCLI), [Powershell](https://github.com/aleknots/Powershell) | automação no Azure |
| [workstation-setup](https://github.com/aleknots/workstation-setup) | preparar o próprio PC (Windows, WSL, Ubuntu) |
| **infra-lab** (este) | duas stacks completas com Terraform + Atlantis + Infracost + Ansible, e o jeito de empresa: cofre de segredos, main protegida com políticas, detecção e correção de drift, varredura de vulnerabilidades |

## Como cada etapa está organizada

Toda etapa tem as mesmas quatro partes, nesta ordem:

1. **Teoria (leia antes de pôr a mão):** as seções do [plano de estudos](https://github.com/aleknots/plano-de-estudos-sre-devops) e deste repositório que explicam os conceitos. Leia com calma, sem instalar nada. O objetivo é saber **o que** você vai fazer e **por que** antes de fazer.
2. **Prática:** os módulos e guias, na ordem. Agora você executa, quebra e conserta.
3. **Prova:** um exercício para confirmar que entendeu. Se travar, volte à teoria.
4. **Marque no checklist:** os itens do "Meu progresso" do plano de estudos que a etapa cobre.

Se na prática aparecer um nome que você não conhece, procure no [guia 00](00-ferramentas-do-zero.md) ou na tabela "Minhas anotações" do plano de estudos, que diz onde estudar cada tema.

---

## Etapa 0 — Preparar o computador

**Teoria**
- [00 as ferramentas, do zero](00-ferramentas-do-zero.md): leia só "O quadro geral", para saber aonde a trilha vai chegar.

**Prática**
- **Windows:** [workstation-setup](https://github.com/aleknots/workstation-setup): WSL2 com Ubuntu, Docker Engine, VS Code.
- **Linux:** Docker Engine pelo script `install-docker.sh` do repositório [Linux](https://github.com/aleknots/Linux).
- **macOS:** [OrbStack](https://orbstack.dev) (Docker que deixa acessar os IPs dos containers, o que o infra-lab precisa) e `brew install terraform git python`.

**Prova:** `docker run hello-world` funciona no terminal.

## Etapa 1 — Terminal, arquivos de configuração e Git

**Dúvidas que esta etapa responde:** "o que é YAML e por que espaço importa?", "qual a diferença entre JSON e YAML?", "o que é variável de ambiente?", "o que é API e endpoint?".

**Teoria**
- Plano de estudos: [seção 0, Fundamentos](https://github.com/aleknots/plano-de-estudos-sre-devops#0-fundamentos) (a tabela com os nove temas), [seção 8, Web e APIs](https://github.com/aleknots/plano-de-estudos-sre-devops#8-web-e-apis) (métodos, códigos HTTP, payload) e [seção 9, Git no dia a dia](https://github.com/aleknots/plano-de-estudos-sre-devops#9-git-no-dia-a-dia).
- Guia 00: [1. A base: terminal, Linux e Git](00-ferramentas-do-zero.md#1-a-base-terminal-linux-e-git) e, de [9. Ferramentas de linha de comando](00-ferramentas-do-zero.md#9-ferramentas-de-linha-de-comando), o curl, o jq e o yq.

**Prática**
- gitops-lab, fundamentos, nesta ordem: [F1 YAML](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/fundamentos/F1-yaml.md), [F2 JSON](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/fundamentos/F2-json.md), [F3 Bash](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/fundamentos/F3-bash.md), [F4 PowerShell](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/fundamentos/F4-powershell.md), [F5 variáveis de ambiente](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/fundamentos/F5-variaveis-de-ambiente.md), [F8 API](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/fundamentos/F8-api.md), [F9 endpoint](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/fundamentos/F9-endpoint.md). Cada módulo começa com uma parte teórica curta: leia antes dos exercícios.
- [Linux](https://github.com/aleknots/Linux): leia o `install-docker.sh` linha a linha. Rode o `create-swap.sh` numa VM descartável.
- Git: crie um repositório, faça branch, commit, pull request para você mesmo, merge.

**Prova:** escreva um script Bash que lê uma variável de ambiente e chama uma API pública com `curl`, tratando erro HTTP.

**Marque no checklist:** Linux e terminal; YAML; JSON; Script Bash; Script PowerShell; Variáveis de ambiente; API; Payload e códigos HTTP; Endpoint; Git.

## Etapa 2 — Containers

**Dúvidas:** "container é uma VM pequena?", "o que é build?", "por que multi-stage?".

**Teoria**
- Plano de estudos: [seção 10, Docker na prática e registries](https://github.com/aleknots/plano-de-estudos-sre-devops#10-docker-na-prática-e-registries) e, na [seção 0](https://github.com/aleknots/plano-de-estudos-sre-devops#0-fundamentos), as linhas Dockerfile e Build.
- Guia 00: [2. Containers](00-ferramentas-do-zero.md#2-containers).

**Prática**
- [docker](https://github.com/aleknots/docker): `site/` (Nginx) e `formulario-html/` (Apache).
- Fundamentos [F6 Dockerfile](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/fundamentos/F6-dockerfile.md) e [F7 build](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/fundamentos/F7-build.md).
- Leia o [Dockerfile da app-status](../apps/app-status/Dockerfile): multi-stage, usuário não-root, CA como build secret, healthcheck.
- Varra uma imagem com o Trivy (`trivy image nginx:1.27`) e leia o resultado: o que é um CVE, a gravidade e a coluna *Fixed Version*. Conceito no plano de estudos: [Vulnerabilidades: CVE, CVSS e onde consultar](https://github.com/aleknots/plano-de-estudos-sre-devops#vulnerabilidades-cve-cvss-e-onde-consultar).

**Prova:** explique por que a imagem final da app-status não tem o `pip` nem a CA da empresa, e por que uma imagem menor costuma ter menos CVEs.

**Marque no checklist:** Docker na prática; Dockerfile e multi-stage build; O que é build; Registries de container; Vulnerabilidades (CVE, CVSS e onde consultar).

## Etapa 3 — Kubernetes e GitOps

**Dúvidas:** "Helm ou Kustomize?", "o que o Argo CD faz que o `kubectl apply` não faz?", "App of Apps ou ApplicationSet?", "por que a readiness não deve depender do banco?".

**Teoria**
- Plano de estudos: [seção 1, Conceitos de base](https://github.com/aleknots/plano-de-estudos-sre-devops#1-conceitos-de-base) (DevOps, CI/CD, SRE, GitOps), [seção 2, GitOps com Argo CD](https://github.com/aleknots/plano-de-estudos-sre-devops#2-gitops-com-argo-cd) e [seção 3, Kubernetes e escalonamento](https://github.com/aleknots/plano-de-estudos-sre-devops#3-kubernetes-e-escalonamento).
- Guia 00: [6. Kubernetes e GitOps](00-ferramentas-do-zero.md#6-kubernetes-e-gitops-stack-1) e, da [seção 9](00-ferramentas-do-zero.md#9-ferramentas-de-linha-de-comando), kubectl, helm, k3d e argocd.

**Prática**
- [gitops-lab](https://github.com/aleknots/kubernetes/tree/main/gitops-lab), módulos **1 a 8** em ordem (primeiros passos, Argo CD, Helm, Kustomize, App of Apps x ApplicationSet, HTTP/CORS/CSP, KEDA/Karpenter, troubleshooting).
- [kustomize-env-demo](https://github.com/aleknots/kubernetes/tree/main/kustomize-env-demo): a mesma app em vários ambientes.
- Módulo [17](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/17-app-de-teste-sucesso-e-erro.md): a app que mostra "Parabéns" ou um erro genérico. É a mesma app-status deste lab.

**Prova:** derrube o banco e encontre a causa no log só com o código de suporte da tela.

**Marque no checklist:** DevOps, CI/CD, SRE e GitOps; Argo CD; App of Apps vs ApplicationSet; Kubernetes, Freelens, Karpenter e KEDA; Helm vs Kustomize.

## Etapa 4 — Ambiente corporativo, bancos, segredos

**Dúvidas:** "por que nada funciona atrás do proxy da empresa?", "onde guardo senha?", "como funciona TLS e cadeia de certificado?".

**Teoria**
- Plano de estudos: [seção 6, Segurança e identidade](https://github.com/aleknots/plano-de-estudos-sre-devops#6-segurança-e-identidade), [Proxy e proxy reverso](https://github.com/aleknots/plano-de-estudos-sre-devops#proxy-e-proxy-reverso) (dentro da seção 13), [seção 17, Bancos de dados](https://github.com/aleknots/plano-de-estudos-sre-devops#17-bancos-de-dados-postgresql-mysql-e-mongodb) e [seção 18, Secrets, base64, TLS e endpoint](https://github.com/aleknots/plano-de-estudos-sre-devops#18-secrets-base64-tls-e-endpoint).
- Guia 00: [4. Servidores web e proxies](00-ferramentas-do-zero.md#4-servidores-web-e-proxies), [5. Bancos de dados](00-ferramentas-do-zero.md#5-bancos-de-dados) e [8. Segredos e cofres](00-ferramentas-do-zero.md#8-segredos-e-cofres).

**Prática**
- gitops-lab módulos [9 ambiente corporativo](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/09-ambiente-corporativo.md), [11 bancos de dados](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/11-bancos-de-dados.md), [12 secrets e TLS](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/12-secrets-e-tls.md), [13 Keycloak/SSO](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/13-keycloak-sso.md).
- Deste repositório: [07 proxy e proxy reverso](07-proxy-e-proxy-reverso.md).

**Prova:** desenhe no papel o caminho de um `apt update` dentro de uma VM atrás do proxy, com cada lugar onde o proxy e a CA precisam estar configurados.

**Marque no checklist:** Proxy de saída; Bancos de dados; Secrets do Kubernetes; SSL/TLS; Keycloak e rotação de senhas; Gestão de segredos.

## Etapa 5 — CI/CD

**Dúvidas:** "Jenkins, Azure DevOps ou GitHub Actions?", "o que é um pipeline de verdade, além de build?", "onde entram Nexus e SonarQube?".

**Teoria**
- Plano de estudos: [seção 4, A esteira](https://github.com/aleknots/plano-de-estudos-sre-devops#4-a-esteira-código-build-qualidade-e-artefato) e [seção 14, DevSecOps e certificados](https://github.com/aleknots/plano-de-estudos-sre-devops#14-devsecops-e-certificados).
- Guia 00: [7. CI/CD](00-ferramentas-do-zero.md#7-cicd) e o exemplo "Como eles se juntam" da [seção 9](00-ferramentas-do-zero.md#como-eles-se-juntam).

**Prática**
- [cicd-lab](https://github.com/aleknots/kubernetes/tree/main/cicd-lab) e gitops-lab módulos [10 Azure DevOps](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/10-azure-devops.md) e [14 esteira Nexus/SonarQube](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/14-esteira-nexus-sonarqube.md).

**Prova:** explique a diferença entre CI (validar) e CD (entregar), e onde fica o rollback.

**Marque no checklist:** Jenkins e GitHub Actions; Azure DevOps; Maven, Node, Nexus e SonarQube; Bitbucket, Bamboo e Jira.

## Etapa 6 — Ansible

**Dúvidas:** "o que é idempotência na prática?", "inventário estático ou dinâmico?", "handler serve para quê?".

**Teoria**
- Plano de estudos: [seção 13, Terraform e Ansible](https://github.com/aleknots/plano-de-estudos-sre-devops#13-infraestrutura-como-código-terraform-e-ansible), a parte do Ansible.
- Guia 00: [3. Infraestrutura como código](00-ferramentas-do-zero.md#3-infraestrutura-como-código), o trecho do Ansible e a comparação Terraform x Ansible.

**Prática**
- [ansible](https://github.com/aleknots/ansible): estrutura de um projeto real, tags, inventário.
- Leia as roles deste lab na ordem: `comum` → `nginx` → `mariadb` → `mongodb`. Cada arquivo explica o porquê.

**Prova:** rode um playbook duas vezes e explique cada `changed` da primeira execução.

**Marque no checklist:** Ansible.

## Etapa 7 — Terraform na nuvem

**Dúvidas:** "o que é o state e por que não pode ficar no meu notebook?", "módulo serve para quê?", "como não pagar uma fortuna estudando?".

**Teoria**
- Plano de estudos: [seção 13](https://github.com/aleknots/plano-de-estudos-sre-devops#13-infraestrutura-como-código-terraform-e-ansible), a parte do Terraform, e [seção 7, Redes e AWS](https://github.com/aleknots/plano-de-estudos-sre-devops#7-redes-e-aws).
- Guia 00: [3. Infraestrutura como código](00-ferramentas-do-zero.md#3-infraestrutura-como-código), o trecho do Terraform (init, plan, apply, state, módulo).

**Prática**
- [DevOps-SRE](https://github.com/aleknots/DevOps-SRE): lab na AWS, stack a stack (leia o `TERRAFORM-MANUAL.md` e o `LAB-NOTES.md`).
- [oci](https://github.com/aleknots/oci): Kubernetes na Oracle Cloud **grátis**, com Terraform rodando no GitHub Actions.
- gitops-lab módulo [16 AWS: rede e segurança](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/16-aws-rede-e-seguranca.md).

**Prova:** explique o que acontece se duas pessoas rodarem `terraform apply` ao mesmo tempo com state local.

**Marque no checklist:** Terraform; Transit Gateway, Direct Connect e SD-WAN; EC2 criptografada, WAF, CORS e CSP.

## Etapa 8 — Tudo junto: infra-lab

**Dúvidas:** "como o time muda infraestrutura sem ninguém rodar apply da própria máquina?", "como saber quanto vai custar antes de criar?", "Terraform ou Ansible, qual faz o quê?".

**Teoria**
- Releia o [guia 00](00-ferramentas-do-zero.md) inteiro: agora cada nome já tem uma prática por trás, e o quadro geral passa a fazer sentido.
- Plano de estudos: [seção 13](https://github.com/aleknots/plano-de-estudos-sre-devops#13-infraestrutura-como-código-terraform-e-ansible) inteira, incluindo Atlantis, Infracost e FinOps.

**Prática:** os guias deste repositório, na ordem. Cada um explica o conceito no começo e depois traz os comandos.

Esta etapa é maior que as outras: conte **3 a 4 semanas**, em duas partes. Termine a 8a antes de começar a 8b.

| Passo | Guia | O que treina |
| --- | --- | --- |
| **8a** | **Subir e operar** (~2 semanas) | |
| 1 | [01 subir o laboratório](01-subir-o-laboratorio.md) | state remoto, bootstrap, Gitea, webhook |
| 2 | [02 stack 1](02-stack1.md) | Atlantis, inventário dinâmico, Nginx, MongoDB, k3s, Argo CD |
| 3 | [03 stack 2](03-stack2.md) | Apache/PHP, MariaDB, Jenkins como código, deploy com rollback |
| 4 | [04 dia a dia](04-dia-a-dia.md) | rightsizing por PR, parar/ligar, destruir por PR, locks |
| 5 | [05 custos](05-custos-finops.md) | Infracost, padrão x otimizado, guarda de custo no PR |
| 6 | [06 problemas comuns](06-problemas-comuns.md) | troubleshooting com casos reais |
| **8b** | **Do jeito de empresa** (~1 a 2 semanas) | |
| 7 | [07 proxy e proxy reverso](07-proxy-e-proxy-reverso.md) | Squid, Nginx, Apache, cabeçalhos, rate limit |
| 8 | [08 segredos e cofre](08-segredos-e-cofre.md) | OpenBao/Vault, senhas aleatórias, menor privilégio, nada de senha no Git |
| 9 | [09 drift e reconciliação](09-drift-e-reconciliacao.md) | main protegida, políticas (OPA), drift detectado e corrigido a partir da main |
| 10 | [10 vulnerabilidades](10-vulnerabilidades.md) | CVE, CVSS, EPSS e KEV na prática: Trivy nas imagens, nas VMs e no Terraform, gate no CI, risco aceito com prazo |

**Regra de ouro do lab:** Terraform **cria** (a máquina existe), Ansible **configura** (o que roda dentro), Argo CD/Jenkins **entregam** (a versão da aplicação). Cada um no seu pedaço, cada pedaço no Git.

**Prova final:** com o lab destruído, suba tudo do zero seguindo só a documentação, faça uma mudança de tamanho de VM por PR, publique uma versão nova da app-php pelo Jenkins, mostre o custo da stack otimizada na AWS, faça os exercícios de drift do guia 09 (provoque, detecte, corrija pela main) e corrija as vulnerabilidades da app-status pelo guia 10 (versão nova da imagem, publicada por PR). Depois escreva um postmortem curto de qualquer coisa que quebrou no caminho.

**Marque no checklist:** Terraform; Ansible; Atlantis e Infracost; FinOps; Apache e Nginx; Proxy de saída; Gestão de segredos; DevSecOps (as políticas do guia 09 e o Trivy do guia 10); Vulnerabilidades (CVE, CVSS e onde consultar).

## Etapa 9 — Operação (próximo passo)

**Teoria**
- Plano de estudos: [seção 12, Observabilidade e SRE na prática](https://github.com/aleknots/plano-de-estudos-sre-devops#12-observabilidade-e-sre-na-prática), [seção 5, Portais e gestão de serviços](https://github.com/aleknots/plano-de-estudos-sre-devops#5-portais-e-gestão-de-serviços) e [seção 19, Rancher e KubeSphere](https://github.com/aleknots/plano-de-estudos-sre-devops#19-plataformas-de-gestão-rancher-e-kubesphere).

**Prática**
- gitops-lab módulo [15 Rancher e KubeSphere](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/15-rancher-e-kubesphere.md), [sre-portfolio](https://github.com/aleknots/kubernetes/tree/main/sre-portfolio) e [backstage](https://github.com/aleknots/kubernetes/tree/main/backstage).
- Incidentes, postmortem, on-call e ITIL: entender **por que** os processos existem antes de odiá-los.

**Prova:** escreva o postmortem de um incidente simulado no lab (derrube um banco, por exemplo): linha do tempo, impacto, causa e o que muda para não repetir.

**Marque no checklist:** Observabilidade; SLO na prática; Incidentes, postmortem e on-call; ITIL; Backstage; Rancher e KubeSphere.

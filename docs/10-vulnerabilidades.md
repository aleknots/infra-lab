# 10. Vulnerabilidades (CVE): achar, priorizar e corrigir

Todo software que o lab roda (o Ubuntu das VMs, o Python da app-status, o Gitea, o Atlantis, o Postgres) tem falhas de segurança **já conhecidas e publicadas**. Não é questão de *se*, é de *quantas* e *quais importam*. Este guia mostra como o lab encontra essas falhas com o **Trivy**, como decidir o que corrigir primeiro e como corrigir do jeito certo: por código e por PR.

Os conceitos (o que é CVE, CVSS, EPSS, KEV, onde consultar) estão no plano de estudos, seção 14: [Vulnerabilidades: CVE, CVSS e onde consultar](https://github.com/aleknots/plano-de-estudos-sre-devops#vulnerabilidades-cve-cvss-e-onde-consultar). O resumo para usar aqui:

| Termo | Em uma linha |
| --- | --- |
| **CVE** | O "RG" de uma falha pública: `CVE-2024-3094` = ano 2024, número 3094. Todo scanner, fornecedor e notícia usa esse código. |
| **CVSS** | Nota de 0 a 10 da **gravidade**: baixa (0,1–3,9), média (4,0–6,9), alta (7,0–8,9), crítica (9,0–10). |
| **EPSS** | Probabilidade (0–100%) de a falha ser **explorada** nos próximos 30 dias. |
| **KEV** | Lista da CISA de falhas **que já estão sendo exploradas**. Se está no KEV, é urgente. |
| **Corrigível** (*fixed version*) | Já existe versão nova sem a falha. Sem ela, só dá para mitigar ou aceitar o risco. |
| **SBOM** | A lista de tudo o que está dentro de uma imagem (pacotes e versões). É o que o scanner compara com os bancos de CVE. |

## O que varrer no lab

| O que | Onde mora a falha | Comando |
| --- | --- | --- |
| Imagens da plataforma e da aplicação | pacotes do sistema (Debian, Alpine, Ubuntu) e bibliotecas (Python, Go) | `vulnerabilidades.sh imagens` / `imagem <nome>` |
| **Dentro** das VMs | o que o Ansible instalou depois (Apache, PHP, Jenkins, MariaDB, Nginx, MongoDB) | `vulnerabilidades.sh vm <container>` |
| Código de infraestrutura | erros de configuração no Terraform, Dockerfiles e manifests do Kubernetes | `vulnerabilidades.sh config` |
| Inventário | a SBOM de uma imagem, para guardar e varrer de novo sem baixar nada | `vulnerabilidades.sh sbom <imagem>` |

O Trivy já vem instalado pelo [workstation-setup](https://github.com/aleknots/workstation-setup). Se não estiver no PATH, o script usa a imagem oficial em container (`aquasec/trivy`, versão fixa), com o proxy e a CA da empresa. A primeira execução baixa o banco de CVEs (~80 MB); as seguintes usam o cache.

## Usar

```bash
bash scripts/vulnerabilidades.sh imagens                          # resumo de todas
bash scripts/vulnerabilidades.sh imagem localhost:3000/lab/app-status:1.0
bash scripts/vulnerabilidades.sh vm s2-web                        # o que o Ansible instalou na VM
bash scripts/vulnerabilidades.sh sbom localhost:3000/lab/app-status:1.0
bash scripts/vulnerabilidades.sh config                           # Terraform, Dockerfiles, Kubernetes
```

Direto com o Trivy, as opções que mais importam:

```bash
trivy image --severity HIGH,CRITICAL nginx:1.27          # só alta e crítica
trivy image --ignore-unfixed nginx:1.27                  # só o que já tem correção (o que dá para agir hoje)
trivy image --exit-code 1 --severity CRITICAL app:1.0    # sai com erro se houver crítica: vira um gate de CI
trivy image --format json app:1.0 > relatorio.json       # para outro sistema ler
trivy fs --scanners vuln apps/app-status                 # dependências declaradas no código (requirements.txt)
```

## Aconteceu neste lab (03/12/2026)

Primeira varredura, com o lab no ar:

| Imagem | Crítica | Alta | Crítica + alta **com correção** |
| --- | ---: | ---: | ---: |
| `infra-lab/vm-ubuntu:24.04` | 0 | 0 | 0 |
| `localhost:3000/lab/app-status:1.0` | 0 | 62 | 9 |
| `infra-lab/atlantis:v0.49.0` | 7 | 39 | 46 |
| `gitea/gitea` | 7 | 25 | 31 |
| `postgres:17-alpine` | 1 | 39 | 40 |
| `openbao/openbao` | 0 | 9 | 8 |

O que essa tabela ensina:

1. **A imagem do Ubuntu 24.04 está limpa em alta e crítica**, mas tem 96 médias e 18 baixas. Imagem base enxuta e atualizada é a primeira defesa.
2. **A app-status tem 62 altas, e só 9 têm correção.** 54 vêm do Debian 13 da imagem base (`python:3.13-slim`) e, dessas, só 1 (`libzstd1`) tem pacote corrigido. As outras 53 esperam o Debian publicar a correção. Não adianta abrir 53 tickets: use `--ignore-unfixed` para ver o que dá para fazer **hoje**, e reconstrua a imagem com frequência para pegar as correções quando saírem.
3. **As 8 altas do Python são todas corrigíveis**, e 3 delas vêm de pacotes que **não estão** no `requirements.txt`:

   | Pacote | Versão | Corrigido em | Como entrou |
   | --- | --- | --- | --- |
   | `pymongo` | 4.10.1 | 4.18.3 | direto (`requirements.txt`) |
   | `setuptools` | 70.3.0 | 78.1.1 | veio com a imagem base (ex.: CVE-2025-47273, CVSS 8.8) |
   | `urllib3` | 2.7.0 | 2.8.0 | **dependência transitiva** (dependência de uma dependência) |
   | `msgpack` | 1.1.2 | 1.2.3 | **dependência transitiva** |

   Por isso se varre a **imagem pronta**, e não só o arquivo de dependências: o que roda em produção é a imagem.
4. **A plataforma (Atlantis, Gitea, Postgres) concentra as críticas, e quase todas têm correção.** São imagens de terceiros com versão fixa (*pin*). Fixar versão evita surpresa, mas cobra um preço: **alguém precisa subir a versão de propósito**, senão ela envelhece. Em empresa, quem faz isso é o Renovate ou o Dependabot, abrindo PR sozinho.
5. **Dentro das VMs a história é outra.** A imagem da VM está limpa, mas o Ansible instala Jenkins, MariaDB e o resto depois. Na VM do cofre, a varredura com `vm` achou `go-jose` v4.1.4 (alta, corrigida na 4.1.6) dentro do binário do OpenBao. Varrer só a imagem base não mostra isso.

E no código de infraestrutura (`config`), a primeira varredura achou erros reais nas stacks de custo da AWS, corrigidos no mesmo PR:

| Achado | O que era | Correção |
| --- | --- | --- |
| AWS-0028 | EC2 aceitando IMDSv1: uma falha de SSRF na aplicação lê as credenciais da instância | `metadata_options { http_tokens = "required" }` |
| AWS-0086/0087/0091/0093 | bucket S3 sem bloqueio de acesso público | `aws_s3_bucket_public_access_block` |
| AWS-0132 | bucket sem chave própria no KMS | **risco aceito** (abaixo) |
| DS-0002 | Dockerfile da VM e do Atlantis rodando como root | **risco aceito** (abaixo) |

## Priorizar: não dá para corrigir tudo, e nem precisa

A pergunta não é "qual a nota?", é "**qual a chance de isso ser explorado aqui?**". A ordem:

1. **Está no KEV da CISA?** Já estão explorando no mundo. Corrige primeiro, mesmo que a nota seja 7.
2. **EPSS alto** (ex.: acima de 10%)? Alta chance de exploração em breve.
3. **CVSS crítico ou alto, com correção disponível.**
4. **Exposição**: a falha está num serviço **exposto** (o Nginx na porta 8081) ou numa ferramenta que nem roda (um utilitário de linha de comando dentro da imagem)? O pacote vulnerável é **alcançável** pelo código?
5. O resto entra na rotina: reconstruir a imagem e subir versão com frequência.

Um CVSS 9.8 numa biblioteca que a aplicação nunca chama pesa menos que um 7.5 num servidor web exposto e que está no KEV.

## Corrigir do jeito certo (por código, por PR)

Corrigir à mão é criar **drift** (veja o [guia 9](09-drift-e-reconciliacao.md)): no próximo `apply` ou rebuild, a correção some.

| Onde está a falha | Corrige assim | Não assim |
| --- | --- | --- |
| Biblioteca da aplicação | sobe a versão no `requirements.txt`, reconstrói a imagem com **tag nova**, PR trocando a tag no Kubernetes; o Argo CD publica | `pip install -U` dentro do pod |
| Imagem base (Debian, Alpine) | reconstrói a imagem (pega os pacotes corrigidos) ou troca a base por uma mais nova | `apt upgrade` no container rodando |
| Imagem de terceiro (Gitea, Postgres) | sobe o *pin* da versão no Terraform, por PR; o Atlantis aplica | `docker pull` + recriar à mão |
| Pacote dentro da VM | versão nova no `defaults/main.yml` do papel do Ansible, por PR | `apt upgrade` por SSH |
| Configuração (Terraform, Dockerfile) | ajusta o código, por PR; o `trivy config` no CI barra a volta do erro | — |

### Risco aceito, com motivo e prazo

Às vezes a decisão certa é **não corrigir**: não há correção, o pacote não é alcançável, ou o custo é maior que o risco. Isso não é ignorar: é **aceitar o risco**, por escrito, com prazo. No lab fica no [`.trivyignore.yaml`](../.trivyignore.yaml):

```yaml
misconfigurations:
  - id: DS-0002
    paths: ["imagens/vm-ubuntu/Dockerfile"]
    statement: >-
      A "VM" do lab roda o systemd como PID 1, que precisa ser root. ...
    expired_at: 2027-12-31
```

- **`statement`**: o porquê, para quem ler daqui a um ano.
- **`expired_at`**: passada a data, o achado volta a aparecer e alguém decide de novo.
- **`paths`**: a exceção vale só para aquele arquivo. O Dockerfile da app-status continua obrigado a ter `USER` sem root: se alguém tirar, o `config` acusa.
- Entra **por PR**: a exceção tem autor, revisor e data, como qualquer mudança.

Em empresa isso tem nome: **exceção de risco** (*risk acceptance*), aprovada pelo dono do sistema e, às vezes, pela segurança.

## No CI: o gate

O workflow do GitHub ([`.github/workflows/validar.yml`](../.github/workflows/validar.yml)) constrói a imagem da app-status e roda o Trivy em duas passadas:

- **Bloqueia** o merge se houver vulnerabilidade **crítica com correção** (`--exit-code 1 --severity CRITICAL --ignore-unfixed`). Crítica sem correção não bloqueia: o time não tem como agir, e um gate que trava sem saída é desligado na semana seguinte.
- **Relata** as altas, sem bloquear. Elas viram trabalho planejado.

E o `trivy config` roda no mesmo workflow sobre o repositório inteiro: Terraform, Dockerfiles e manifests.

Começar pelo gate em crítica e ir apertando (crítica, depois alta com correção) é o caminho comum. Começar bloqueando tudo trava o time e o gate é desligado.

## Exercícios

1. **Corrija a app-status.** Suba `pymongo` para a versão corrigida no `requirements.txt`, e `setuptools`, `urllib3` e `msgpack` (fixe as transitivas ou atualize quem as puxa). Reconstrua como `1.1` com `bash scripts/02-imagem-app-status.sh`, rode `vulnerabilidades.sh imagem` e confirme as 8 altas do Python zeradas. Depois, PR trocando a tag no manifest do Kubernetes e veja o Argo CD publicar.
2. **Atualize a plataforma.** Escolha uma imagem com críticas (Gitea, Postgres ou Atlantis), ache a versão mais nova da mesma linha, suba o *pin* no Terraform por PR e compare a varredura antes e depois. Leia as *release notes* antes: subir versão também quebra coisas.
3. **Varra uma VM.** `vulnerabilidades.sh vm s2-ci` (Jenkins). Escolha uma vulnerabilidade, procure o CVE no NVD e no osv.dev, e responda: a nota, o EPSS, se está no KEV e se o serviço está exposto no lab.
4. **Gere a SBOM** da app-status e responda: quantos componentes ela tem? Quais você não sabia que estavam lá?
5. **Aceite um risco.** Escolha uma alta **sem correção** da app-status, escreva a entrada no `.trivyignore.yaml` com motivo e `expired_at` daqui a 90 dias, e mande por PR.
6. **Postmortem de mentira.** Imagine que o `urllib3` vulnerável foi explorado. Escreva o postmortem (o que aconteceu, por que o scan não pegou antes, o que muda no processo). O Log4Shell (CVE-2021-44228) é um bom modelo: a maior parte das empresas nem sabia que tinha Log4j, porque vinha como dependência transitiva.

## Na empresa

| No lab | Na empresa |
| --- | --- |
| `vulnerabilidades.sh` na mão | varredura contínua no registry e no cluster: **Harbor** (Trivy embutido), **Amazon ECR / Inspector**, **Microsoft Defender for Cloud**, **Google Artifact Analysis** |
| subir versão à mão | **Renovate** ou **Dependabot** abrindo PR de atualização sozinhos, com o changelog |
| Trivy | também **Grype** (+ Syft para SBOM), **Snyk**, **Docker Scout**; para servidores e rede, **Qualys**, **Tenable (Nessus)**, **Rapid7** |
| uma tabela neste guia | **DefectDojo** ou o painel do **Wiz**, **Prisma Cloud** ou **Defender**: todas as vulnerabilidades de todos os times, com dono e prazo |
| `.trivyignore.yaml` | exceção de risco registrada e aprovada, com prazo, no sistema de GRC |
| corrigir quando der | **SLA por gravidade**, comum: crítica em 7 a 15 dias, alta em 30, média em 90. KEV costuma ter prazo próprio, mais curto |
| — | **VEX**: documento do fornecedor dizendo "esse CVE está no pacote, mas não afeta o nosso produto". Diminui o ruído do scan |

O processo, de ponta a ponta: **inventário** (SBOM) → **varredura** contínua → **priorização** (KEV, EPSS, CVSS, exposição) → **correção** por PR dentro do SLA ou **exceção** aprovada → **verificação** (o scan seguinte confirma) → **métricas** (tempo médio para corrigir, quantas vencidas).

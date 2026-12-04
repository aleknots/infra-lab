# 5. Custos e FinOps com Infracost

O lab roda de graça no notebook. Mas a pergunta que todo gestor faz é: **"e na nuvem, quanto custa?"**. Em [terraform/90-aws-custos](../terraform/90-aws-custos) estão as duas stacks escritas para a AWS (São Paulo, `sa-east-1`), em dois perfis:

| Item | `padrao` (feito com pressa) | `otimizado` (mesmas funções) | Por quê |
| --- | --- | --- | --- |
| Instâncias | t3/m5/r5 (x86), folgadas | t4g (Graviton/ARM) do tamanho do uso | ARM ~20% mais barato; tamanho pela métrica, não pelo medo |
| Disco raiz | gp2, 100 GB | gp3, 20 GB | gp3 é ~20% mais barato que gp2 e já inclui 3.000 IOPS |
| Disco de dados | io1 200 GB + 3.000 IOPS pagos | gp3 50 GB | io1 cobra cada IOPS provisionado |
| NAT Gateway | um por AZ (2) | um | NAT cobra por hora **e** por GB; fora de produção, um basta (ou VPC endpoints) |
| RDS (stack 2) | db.m5.large, Multi-AZ, io1, backup 35 dias | db.t4g.medium, single-AZ, gp3, backup 7 dias | Multi-AZ dobra o preço: só onde o SLO exige |
| Logs | retenção infinita | 14 dias | log eterno é custo que cresce todo mês, para sempre |
| S3 (stack 2) | sem ciclo de vida | lifecycle: Glacier Instant Retrieval em 30 dias, apaga em 180 | artefato velho de build não precisa de storage "quente" |
| Tags | `Projeto`, `Stack`, `Ambiente`, `CentroCusto`, `Dono`, `Perfil` em tudo (`default_tags`) | igual | sem tag, ninguém sabe de quem é a conta |

Não precisa de conta AWS: o Terraform só faz `plan` (com credenciais falsas e as checagens do provider desligadas), e o Infracost lê o plano e consulta a tabela de preços pública.

## 5.1 Chave do Infracost (grátis), passo a passo

**O que é uma chave de API:** uma senha que identifica você para um serviço. O Infracost precisa dela para consultar a tabela de preços da AWS. Ela é grátis e começa com `ico-`.

**O que o Infracost recebe:** só o tipo e a quantidade de cada recurso ("1 instância t4g.small em sa-east-1"). Ele **não** recebe o seu código, o state nem as senhas.

### Passo 1: criar a conta e copiar a chave

Escolha um dos dois jeitos.

**Pelo navegador:**

1. Abra https://dashboard.infracost.io e entre com a conta do GitHub (ou crie com e-mail).
2. No menu da organização, vá em **Org Settings → API keys**.
3. Copie a chave (`ico-` seguido de letras e números).

**Pelo terminal** (o Infracost já foi instalado pelo `00-pre-requisitos.sh`):

```bash
infracost auth login            # abre o navegador; faça o login e volte ao terminal
infracost configure get api_key # mostra a chave que ele salvou
```

### Passo 2: guardar a chave no `scripts/lab.env`

Esse arquivo fica **só no seu PC**: o `.gitignore` impede que ele vá para o Git.

```bash
cd ~/caminho/do/infra-lab
[ -f scripts/lab.env ] || cp scripts/lab.env.example scripts/lab.env   # cria, se ainda não existe
nano scripts/lab.env
```

No editor, deixe a linha assim (com as aspas) e salve com `Ctrl+O`, `Enter`, `Ctrl+X`:

```bash
INFRACOST_API_KEY="ico-cole-a-sua-chave-aqui"
```

### Passo 3: conferir

```bash
source scripts/ambiente.sh
echo "${INFRACOST_API_KEY:0:8}..."   # mostra só o começo: ico-xxxx...
git status --short scripts/          # NÃO pode aparecer lab.env aqui
bash scripts/custos.sh stack1        # deve mostrar uma tabela com valores em USD
```

Se o `git status` mostrar `scripts/lab.env`, **pare**: o `.gitignore` foi alterado. Não faça commit.

### Passo 4: entregar a chave ao Atlantis

O Atlantis lê a chave quando o container é criado. Recrie o container para ele receber a chave nova:

```bash
source scripts/ambiente.sh
terraform -chdir=terraform/01-gitea-atlantis apply
```

O plan deve mostrar o container `atlantis` sendo **substituído** (`-/+`). Depois disso, todo PR que mexer em `terraform/90-aws-custos` recebe o custo como comentário (seção 5.3).

### Passo 5 (opcional): usar a chave no GitHub Actions

Se um dia quiser o custo também no CI do GitHub, **não** coloque a chave em nenhum arquivo. Cadastre como segredo do repositório:

1. No GitHub: **Settings → Secrets and variables → Actions → New repository secret**.
2. Nome: `INFRACOST_API_KEY`. Valor: a chave.
3. No workflow, use `${{ secrets.INFRACOST_API_KEY }}`. O GitHub esconde o valor nos logs (aparece `***`).

### Se der errado

| Sintoma | Causa | O que fazer |
| --- | --- | --- |
| `No INFRACOST_API_KEY environment variable is set` | esqueceu o `source scripts/ambiente.sh` ou a linha está comentada | confira o passo 3 |
| `Invalid API key` / 401 | chave copiada pela metade, com espaço ou revogada | copie de novo no dashboard |
| Timeout ou erro de certificado na rede da empresa | proxy | preencha `LAB_PROXY` e `LAB_CA_CORP` no `lab.env` ([guia 7](07-proxy-e-proxy-reverso.md)) |
| O PR não recebe custo | o Atlantis foi criado antes da chave | refaça o passo 4 |

**Vazou a chave** (commit, print, mensagem)? Revogue em **Org Settings → API keys**, gere outra e repita os passos 2 e 4. Apagar o commit não basta: o que vai para um repositório público é copiado por robôs em minutos.

## 5.2 No terminal

```bash
bash scripts/custos.sh stack1
```

Mostra o custo mensal do perfil `padrao`, recurso por recurso, e depois o **diff** para o `otimizado`: o que muda e quanto economiza. Repare quais linhas dominam a conta; normalmente é aí que vale gastar tempo.

O arquivo `infracost-usage.yml` de cada pasta informa o que o Terraform não sabe: horas por mês, GB trafegados no NAT, GB de logs por mês. Sem ele, recursos cobrados por uso aparecem como "depende do uso". Mude os números e veja o custo mudar: é assim que se responde "e se o tráfego dobrar?".

## 5.3 No pull request (o jeito do dia a dia)

O `atlantis.yaml` tem os projetos `custos-stack1-aws` e `custos-stack2-aws`, que usam o workflow `custos` (definido no servidor, em [atlantis-repos.yaml](../terraform/01-gitea-atlantis/atlantis-repos.yaml)): `init → plan → show → infracost breakdown`. Qualquer PR que mexa nessas pastas recebe o custo como comentário.

Exercício:

```bash
git checkout -b otimiza-stack1
# terraform/90-aws-custos/stack1/variables.tf: perfil default "otimizado"
git commit -am "custos: stack1 no perfil otimizado"
bash scripts/pr.sh abrir otimiza-stack1 "Stack 1 otimizada"
bash scripts/pr.sh esperar <nº>
```

O comentário do Atlantis traz o custo mensal novo. Compare com o `padrao` (rodando `scripts/custos.sh`). Um `atlantis apply` nesse projeto é bloqueado de propósito: não há conta AWS.

Em times de verdade, essa é a "guarda de custo": PR que aumenta o custo acima de X% precisa de aprovação de alguém de FinOps. O Infracost tem políticas para isso; o princípio é o mesmo do lint e dos testes: **o problema aparece no PR, antes de existir**.

## 5.4 Eficiência operacional no próprio lab

Não é só preço de nuvem. O lab inteiro foi dimensionado para caber em 8 GB:

| Onde | Escolha |
| --- | --- |
| VMs | memória limitada pelo Terraform (`memoria_mb`); a validação recusa menos de 256 MB (aprendido com um OOM) |
| MongoDB | `cacheSizeGB: 0.25` (o padrão pegaria metade da RAM) |
| MariaDB | `innodb_buffer_pool_size = 128M`, `performance_schema = OFF`, log de consultas lentas ligado |
| k3s | sem Traefik e sem metrics-server (o Nginx da VM faz o papel do Ingress) |
| Argo CD | sem Dex (SSO) e sem notificações; reconciliação a cada 60 s |
| Jenkins | heap de 512 MB, 5 plugins (cada plugin é memória, boot mais lento e CVE para acompanhar), guarda 15 builds |
| Pipeline | `disableConcurrentBuilds`, `timeout` de 10 min: build travado não fica comendo executor |
| Ansible | `pipelining` e `ControlPersist` no SSH; `profile_tasks` mostra a tarefa lenta |
| Tudo | `scripts/parar.sh`: o recurso mais barato é o que está desligado |

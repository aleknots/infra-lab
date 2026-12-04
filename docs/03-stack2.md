# 3. Stack 2: Apache, MariaDB e Jenkins

```
navegador ──> s2-web (Apache + PHP :8091) ──> s2-db (MariaDB)
                  ▲
                  └── deploy (Ansible, usuário "deploy") ── s2-ci (Jenkins :8092) ── lê o Git ──> Gitea
```

Diferença para a stack 1: aqui não há Kubernetes. A aplicação roda direto no Apache da VM, e quem publica é um **pipeline do Jenkins**, que usa o **Ansible** para copiar a versão nova e trocar a versão ativa sem derrubar o site.

> Notebook de 8 GB: pare a stack 1 antes (`bash scripts/parar.sh stack1`).

## 3.1 Criar as VMs por pull request

```bash
source scripts/ambiente.sh
git checkout main && git pull gitea main
git checkout -b liga-stack2
```

Edite `terraform/20-stack2-apache-mariadb-jenkins/variables.tf` (o `dono`), depois:

```bash
git commit -am "stack2: define o dono"
bash scripts/pr.sh abrir liga-stack2 "Liga a stack 2"
bash scripts/pr.sh esperar 2
bash scripts/pr.sh comentar 2 "atlantis apply -p stack2"
bash scripts/pr.sh esperar 2
bash scripts/pr.sh merge 2
git checkout main && git pull gitea main
```

(O número do PR pode ser outro; use o que o `abrir` mostrar.)

## 3.2 Instalar com Ansible

```bash
cd ansible
ansible-inventory --graph        # stack2: web, mariadb, ci
ansible-playbook stack2.yml      # ~10 min na primeira vez
ansible-playbook stack2.yml      # de novo: changed=0
```

O que o playbook faz, na ordem:

1. **comum** em todas: CA da empresa, proxy do apt, pacotes, fuso.
2. **mariadb**: instala, limita a memória (`innodb_buffer_pool_size`), cria o banco `appdb` e o usuário `app` que só entra pela rede do lab e só tem `SELECT/INSERT/UPDATE/DELETE`. O `root` do banco não tem senha de rede: só entra pelo socket, como root da VM.
3. **jenkins**: Java 21, Jenkins LTS do repositório oficial (chave conferida), **plugins por lista** e **configuração por código** (JCasC). Gera uma chave SSH própria do Jenkins.
4. **apache_php**: Apache sem versão no cabeçalho, PHP sem `display_errors`, usuário `deploy` (sem sudo) com a chave **pública** do Jenkins.

Repare: nenhuma tela do Jenkins foi clicada. Usuário, segurança e o job `app-php` estão em [casc.yaml.j2](../ansible/roles/jenkins/templates/casc.yaml.j2). Se a VM morrer, o playbook recria o mesmo Jenkins.

## 3.3 Primeiro deploy

Até o primeiro build, http://app.stack2.localhost:8091 mostra "Aguardando o primeiro deploy do Jenkins" (HTTP 503).

Entre em http://localhost:8092 (usuário `admin`; senha: `bash scripts/cofre.sh ler stack2/jenkins admin_senha`, gerada pelo Terraform da stack 2). O job `app-php` olha o Git a cada ~2 minutos (`pollSCM`); o primeiro build começa sozinho. Se ele falhar no Deploy com `Permission denied (publickey)`, é porque começou antes de o Ansible terminar (veja [problemas comuns](06-problemas-comuns.md#jenkins)): clique em **Construir agora**.

Estágios do [Jenkinsfile](../apps/app-php/Jenkinsfile):

| Estágio | O que faz | Se falhar |
| --- | --- | --- |
| Lint | `php -l` em todos os arquivos | para aqui, nada é publicado |
| Testes | [testar.php](../apps/app-php/testes/testar.php): a tela de erro **não pode** mostrar host, usuário, senha nem o nome do driver | para aqui |
| Deploy | [deploy.yml](../apps/app-php/deploy/deploy.yml): copia para `releases/<build>-<commit>`, troca o link `atual`, reload graceful do Apache, healthcheck e confere que a versão no ar é a nova | **rollback automático** para a versão anterior |
| Smoke test | `curl` na página, pela rede, procurando a versão nova no rodapé | o build fica vermelho |

Recarregue http://app.stack2.localhost:8091: tela verde, com `LAB-STACK2 · <build>-<commit>` no rodapé.

## 3.4 Quebrar de propósito

**Banco fora do ar:**

```bash
docker exec s2-db systemctl stop mariadb
```

Tela vermelha com código. O detalhe está no log da aplicação:

```bash
docker exec s2-web grep CODIGO /var/log/app-php/app.log
docker exec s2-db systemctl start mariadb
```

**Teste que pega vazamento de informação:** em `apps/app-php/src/lib.php`, na função `pagina`, acrescente o host do banco no texto de erro (`$texto .= $cfg['host'];`). Commit, PR, merge. O build fica vermelho no estágio **Testes** e a versão no ar continua a anterior. É o pipeline protegendo produção.

**Deploy com defeito:** troque o conteúdo de `apps/app-php/src/healthz.php` por `<?php http_response_code(500);`. O estágio Deploy falha no healthcheck e o playbook **volta o link para a versão anterior** (testado: `Versão 7-25cb0f7 não passou no healthcheck. Voltamos para releases/6-6ec64a3.`). Confira o rodapé da página: a versão não mudou.

> História real deste lab: a primeira versão do deploy **não** fazia o reload do Apache. O PHP guarda o caminho real dos arquivos em cache (*realpath cache*), então, depois de trocar o link, o Apache continuou servindo a versão antiga, o healthcheck passou testando a versão errada e o rollback nunca disparou. Quem pegou foi o smoke test, que procura a versão nova no rodapé. Moral: o teste tem que verificar **o que mudou**, não só "está respondendo".

Desfaça as mudanças com outro PR (`git revert`).

## 3.5 Versões guardadas

```bash
docker exec s2-web ls -l /var/www/app-php /var/www/app-php/releases
```

`atual` é um link; o deploy guarda as 3 últimas versões (`app_manter`). Voltar uma versão na mão é só apontar o link:

```bash
docker exec -u deploy s2-web ln -sfn releases/<versão-anterior> /var/www/app-php/atual
```

Próximo: [04-dia-a-dia.md](04-dia-a-dia.md)

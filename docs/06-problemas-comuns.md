# 6. Problemas comuns (todos aconteceram montando este lab)

Cada linha é um erro real, com a causa e a correção que está no código. Ler isto é treinar troubleshooting: sintoma → hipótese → evidência → correção.

## Atlantis e Gitea

| Sintoma | Causa | Correção |
| --- | --- | --- |
| Atlantis responde no PR: `This repo is not allowlisted for Atlantis` | O allowlist tinha `172.30.0.11:3000/lab/*`, mas o Atlantis compara **sem a porta** | `ATLANTIS_REPO_ALLOWLIST=172.30.0.11/lab/*` em `atlantis.tf` |
| Atlantis: `terraform not found in $PATH` | A imagem não traz o Terraform; ele baixa a versão pedida | `ATLANTIS_DEFAULT_TF_VERSION` |
| Provider gitea: `invalid username, password or token` | O usuário `atlantis` ainda não existia quando o provider foi configurado | Usuários criados antes, no `00-base`, pela CLI do Gitea |
| `This project is currently locked by ...` | Outro PR tem plan pendente da mesma stack | Merge/feche o outro PR, ou `atlantis unlock` nele |
| Atlantis não comenta nada | Webhook não chega | Gitea → repositório → Configurações → Webhooks → "Testar entrega"; `docker logs lab-atlantis` |
| Atlantis não comenta num PR sem `.tf` | Não há projeto para planejar: ele só marca `atlantis/plan: 0/0 projects` no commit | Normal. O merge funciona (a `main` protegida só exige esse status) |
| `Error acquiring the state lock ... already locked for workspace creation` só num dos projetos | Plans em paralelo: o backend `pg` usa *advisory locks* do PostgreSQL, que valem para o banco todo, e o estado de cada stack é a linha `id=1` do próprio schema. A trava da stack 1 é a mesma da stack 2 | `parallel_plan: false` no `atlantis.yaml` |
| PR fechado, mas o projeto continua `locked by ... pull #1` | Trava órfã: o Atlantis não recebeu o fechamento do PR | `bash scripts/drift.sh corrigir plataforma` (o `detectar` aponta) |
| Tags das VMs diferentes da `main` (`lab.dono = teste-cofre`) | PR **aplicado** e depois fechado **sem merge**: a infraestrutura ficou com o código de uma branch que sumiu | `drift.sh corrigir`; para não repetir: aplicar e mergear no mesmo PR. Guia [09](09-drift-e-reconciliacao.md) |
| `atlantis/plan` passou, mas o apply diz que as políticas falharam | Uma regra de `politicas/` bloqueou (VM recriada, sem tag, sem limite...) | Leia o motivo no PR. Se for de propósito: `atlantis approve_policies` |
| Plan da stack quer **recriar** todas as VMs (`ports ... forces replacement`) | A stack está **parada**: container parado não informa as portas ao Docker | `bash scripts/parar.sh --ligar` e plan de novo. A política bloqueia o apply nesse caso |
| Todo plan mostra `memory_swap -> null` ou campos do Gitea mudando | Falso positivo: o Docker e o Gitea preenchem valores que o código não declarava | Declarar no código ou `ignore_changes` com o motivo (guia 09) |
| Checagens `validar / ...` "pendentes" para sempre nos PRs do Gitea | O Gitea Actions lia o `.github/workflows` do GitHub, sem runner | `GITEA__actions__ENABLED=false` (camada 00) |

## Ansible

| Sintoma | Causa | Correção |
| --- | --- | --- |
| Num clone novo: `Failed to parse ... terraform.py with 'ini' plugin`, nenhum host | O inventário dinâmico estava sem permissão de execução no Git (repositório num disco do Windows, `core.fileMode=false`) | `git update-index --chmod=+x ansible/inventarios/terraform.py` (já corrigido) |
| `Failed to parse inventory with ... terraform_provider` / `get_bin_path() got an unexpected keyword argument` | collection `cloud.terraform` 4.0.0 incompatível com ansible-core 2.22 | Inventário próprio: `inventarios/terraform.py` (lê o estado) |
| Hosts `UNREACHABLE`, `Could not resolve hostname s1-lb` | Variáveis do `ansible_host` vêm como tipo dinâmico (`{"value":..., "type":...}`) | O script desembrulha o `value` |
| Tarefa termina com `Killed` / `Module result deserialization failed` | **OOM**: VM de 128 MB, o Python do Ansible passou de 89 MB | VM com 256 MB (PR no Atlantis); validação do módulo `vm` recusa < 256 |
| Fuso horário demorou "3 horas" no relatório | Ao mudar o fuso, o relógio "pulou" e o `profile_tasks` mediu errado; o `timedatectl` ainda foi morto por OOM | Fuso por link simbólico (`/etc/localtime`), sem `timedatectl` |
| `python3-debian is not installed` | Módulo `deb822_repository` precisa dele | Pacote na role `comum` |
| `You must use pymongo 4+` | Ubuntu 24.04 traz pymongo 3.x | venv `/opt/ansible-mongo` com pymongo 4, só para as tarefas do Mongo (`ansible_python_interpreter`) |
| `YAML parsing failed: Colons in unquoted values` | `name: ... (GitOps: o Argo CD ...)` | Nada de `: ` dentro de texto sem aspas |
| `ansible.cfg` ignorado | Pasta com permissão de escrita para todos (WSL em `/mnt/c`): o Ansible ignora por segurança | `ANSIBLE_CONFIG` exportado em `scripts/ambiente.sh` |

## Stack 2 (Apache, PHP, Jenkins)

| Sintoma | Causa | Correção |
| --- | --- | --- |
| Deploy "passou", mas o site mostrava a versão antiga por ~2 min; o rollback não disparou | **realpath cache** do PHP: depois de trocar o link `atual`, o Apache continua resolvendo o caminho antigo. O healthcheck testou a versão velha | `systemctl reload apache2` (graceful) logo após trocar o link, e o deploy confere `/VERSAO` no ar. O usuário `deploy` tem sudo **só** para esse comando |
| Cabeçalho `Server: Apache/2.4.58 (Ubuntu)` mesmo com `ServerTokens Prod` | O Apache lê `conf-enabled/` em ordem alfabética; o `security.conf` do Ubuntu (`ServerTokens OS`) vinha depois do nosso | Arquivo renomeado para `zz-seguranca-lab.conf` |
| Rodapé mostrava `dev` e o smoke test falhou | O PHP procurava o arquivo `VERSAO` uma pasta acima | Lê de `__DIR__` (o smoke test pegou o erro: é para isso que ele existe) |
| `'ansible_managed' is undefined` | Essa variável só existe dentro de `template`, não em `copy` com `content` | Texto fixo "Gerenciado pelo Ansible" |
| `Destination directory ... does not exist` (`/etc/systemd/system/jenkins.service.d`, `/var/www/erro`) | `copy`/`template` não criam a pasta | Tarefa `file: state=directory` antes |
| Parei o k3s e a aplicação continuou no ar | `KillMode=process`: parar o serviço não mata os pods | É o comportamento esperado; para simular servidor fora, `docker stop s1-k8s` |

## Rede, proxy e certificados

| Sintoma | Causa | Correção |
| --- | --- | --- |
| k3s não baixa imagem: `proxyconnect tcp: dial tcp: lookup proxy...: Try again` | O DNS dentro da VM não resolve o nome do proxy da empresa | `LAB_PROXY` com o **IP** do proxy |
| pip: `CERTIFICATE_VERIFY_FAILED` | `--cert` apontando só para a CA da empresa | Usar o pacote inteiro `/etc/ssl/certs/ca-certificates.crt` |
| Argo CD demora mais de 7 min para subir | Imagem de ~200 MB pelo proxy + `snapshotter native` (descompacta tudo) | Espera de até 20 min (`argocd_espera_tentativas`) |
| Instalador do k3s bloqueado (`curl https://get.k3s.io \| sh`) | Executar script baixado direto no shell é reprovado por qualquer revisão de segurança | Binário com versão fixa + `checksum` do release (role `k3s`) |
| Build com `--secret` falha no provider Docker | Build secrets exigem buildx | Infracost baixado antes (com sha256) e copiado na imagem |

Mais sobre proxy em [07-proxy-e-proxy-reverso.md](07-proxy-e-proxy-reverso.md).

## Notebook

| Sintoma | Causa | Correção |
| --- | --- | --- |
| WSL trava ou reinicia (`Wsl/Service/WSAETIMEDOUT`) | Memória e swap cheios (as duas stacks + Argo CD) | Uma stack por vez: `bash scripts/parar.sh stack1` |
| Depois de reiniciar o PC, tudo voltou sozinho | `restart = "unless-stopped"` nos containers e `systemctl enable` dentro das VMs | É o esperado: idempotência também no boot |

## Método

1. **Leia a mensagem inteira**, de baixo para cima. A última linha costuma ser consequência; a causa está antes.
2. **Isole a camada**: rede (`curl -v`), DNS (`getent hosts`), proxy (`env | grep -i proxy`), certificado (`openssl s_client -connect host:443`), permissão, memória (`dmesg | grep -i oom`).
3. **Mude uma coisa por vez** e anote. Este arquivo é essa anotação.

## Jenkins

| Sintoma | Causa | Como resolvemos |
| --- | --- | --- |
| Build #1 do `app-php` falha no Deploy: `deploy@172.30.0.31: Permission denied (publickey)` | Corrida: o Jenkins sobe no play do CI e o `pollSCM` dispara antes de o play seguinte autorizar a chave dele no `s2-web` | Espere o `ansible-playbook stack2.yml` terminar e clique em **Construir agora**. O build #2 passa. (O rollback do deploy não foi acionado porque o SSH falhou antes de mudar qualquer coisa) |

## Cofre (OpenBao)

| Sintoma | Causa | Como resolvemos |
| --- | --- | --- |
| `lab-cofre` reiniciando: `open /openbao/data/vault.db: permission denied` | O volume foi montado numa pasta que não existe na imagem; o Docker cria como root e o OpenBao roda como usuário `openbao` | Montar em `/openbao/file`, que a imagem já traz com o dono certo |
| `ambiente.sh` termina com `cofre: indisponível` | Cofre parado ou ainda não criado | `docker start lab-cofre` e `source scripts/ambiente.sh` de novo; na primeira vez, `terraform/00-base` |
| Tudo dá `503` ou `Vault is sealed` depois de religar o PC | O cofre sempre volta **travado** | `source scripts/ambiente.sh` (ou `bash scripts/cofre.sh destravar`) |
| `permission denied` (403) ao gravar no cofre | Token só de leitura (`token-ansible`) | Gravar é papel do Terraform (`token-terraform`) |
| `init.json não existe neste PC` | O cofre foi inicializado em outro lugar ou a pasta `~/.config/infra-lab` foi apagada | Sem a chave não há como abrir: recrie o volume (`terraform apply -replace=docker_volume.cofre`) e as camadas de cima |
| `git push gitea` pede usuário e senha | O remote foi criado à mão, sem o ajudante de credencial | `bash scripts/01-publicar-no-gitea.sh` configura o `credential.helper` |

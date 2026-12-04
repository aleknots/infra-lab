# 7. Proxy e proxy reverso

As duas palavras confundem porque a peça é parecida (um servidor no meio do caminho), mas o lado é oposto.

```
            PROXY DE SAÍDA (forward)                    PROXY REVERSO (reverse)
   servidores da empresa ──> proxy ──> internet     internet ──> proxy ──> servidores da empresa
   "quem está DENTRO quer sair"                     "quem está FORA quer entrar"
   protege a empresa do que vem da internet         protege os servidores de quem vem da internet
   o CLIENTE sabe que ele existe (configura)        o CLIENTE nem sabe (acha que é o servidor)
   ex.: proxy corporativo, Squid, Zscaler           ex.: Nginx, Apache, HAProxy, ALB, Ingress, Cloudflare
```

Analogia de infra: o proxy de saída é a **portaria que controla quem sai** do prédio e para onde; o proxy reverso é a **recepção**, onde o visitante fala com a recepcionista e nunca entra direto nas salas.

No lab, a VM `s1-lb` faz os dois papéis: **Nginx** (reverso, porta 80) e **Squid** (saída, porta 3128).

---

## Parte A — Proxy de saída (forward proxy)

### A.1 Para que serve

| Objetivo | Como |
| --- | --- |
| Segurança | servidor só sai para destinos liberados (allowlist); malware não "liga para casa" |
| Auditoria | log de quem acessou o quê, quando |
| Inspeção TLS | o proxy abre o HTTPS, inspeciona e fecha de novo com um certificado **da empresa** (por isso a CA corporativa precisa estar instalada) |
| Rede | servidores sem IP público saem por um ponto só (na nuvem, o NAT Gateway faz parte disso) |

### A.2 Como os programas descobrem o proxy

Não existe "proxy do sistema" no Linux. Cada programa lê de um lugar, e esse é o motivo de metade dos problemas de proxy:

| Programa | Onde configura | No lab |
| --- | --- | --- |
| curl, wget, pip, git, terraform, a maioria | variáveis `HTTP_PROXY`, `HTTPS_PROXY`, `NO_PROXY` (maiúsculas **e** minúsculas) | `scripts/ambiente.sh` |
| apt | `/etc/apt/apt.conf.d/95proxy` | role `comum` |
| Docker (pull de imagem) | `/etc/systemd/system/docker.service.d/http-proxy.conf` do daemon | seu WSL |
| Docker build | `--build-arg HTTPS_PROXY=...` | `scripts/02-imagem-app-status.sh` |
| containerd do k3s | `EnvironmentFile` do serviço | `/etc/default/k3s` (role `k3s`) |
| Java (Jenkins, plugins) | `-Dhttps.proxyHost=... -Dhttps.proxyPort=...` (Java **ignora** `HTTPS_PROXY`) | role `jenkins`, `vars/main.yml` |
| Ansible (tarefas na VM) | `environment:` na tarefa | `lab_env_proxy` em `group_vars/all.yml` |
| Atlantis/Terraform no container | variáveis no container | `terraform/01-gitea-atlantis/atlantis.tf` |

`NO_PROXY` é tão importante quanto o proxy: é a lista do que **não** passa por ele (rede interna). No lab: `localhost,127.0.0.1,172.30.0.0/24,10.42.0.0/16,10.43.0.0/16,.svc,.cluster.local`. Sem isso, o Argo CD tentaria falar com o Gitea (172.30.0.11) pela internet, via proxy, e falharia.

Pegadinhas que aconteceram de verdade neste lab:

- **Proxy pelo nome não resolvia dentro das VMs** (o DNS da empresa não chega lá): use o **IP** em `LAB_PROXY`.
- **`pip` com só a CA da empresa** deu `CERTIFICATE_VERIFY_FAILED`: o arquivo precisa ter **todas** as CAs (`/etc/ssl/certs/ca-certificates.crt`), não só a corporativa.
- **Nem todo programa aceita CIDR no `NO_PROXY`** (`172.30.0.0/24`). curl e Go aceitam; alguns programas antigos só aceitam sufixo de domínio. Na dúvida, inclua também os IPs.

### A.3 Laboratório: Squid como proxy de saída

Instale (se ainda não rodou o playbook completo):

```bash
cd ansible && ansible-playbook stack1.yml --tags squid
```

A regra está em [squid.conf.j2](../ansible/roles/squid/templates/squid.conf.j2): só a rede do lab usa o proxy, e só para os domínios de [defaults/main.yml](../ansible/roles/squid/defaults/main.yml). Na rede da empresa, o Squid **encadeia** no proxy corporativo (`cache_peer ... parent`), exatamente como filiais fazem com a matriz.

Teste de dentro da VM do banco (que faz o papel de "servidor da empresa"):

```bash
# liberado: example.com está na allowlist
docker exec s1-db curl -sS -o /dev/null -w '%{http_code}\n' -x http://172.30.0.21:3128 https://example.com
# negado: não está na lista -> 403 do próprio Squid
docker exec s1-db curl -sS -o /dev/null -w '%{http_code}\n' -x http://172.30.0.21:3128 https://www.wikipedia.org
```

Veja a auditoria:

```bash
docker exec s1-lb tail -5 /var/log/squid/access.log
```

`TCP_TUNNEL/200 ... CONNECT example.com:443` é o liberado; `TCP_DENIED/403 ... CONNECT www.wikipedia.org:443` é o negado. Repare: para HTTPS, o Squid só vê **o domínio** (`CONNECT host:443`), não a URL nem o conteúdo, a menos que faça inspeção TLS (que exige a CA da empresa em todo cliente).

Exercícios:

1. Libere `www.wikipedia.org` mudando `squid_dominios_liberados` e rodando `--tags squid`. Repare que o handler faz `squid -k reconfigure` (sem derrubar conexões).
2. Coloque um erro de sintaxe no template e rode de novo: o `validate: squid -k parse` recusa gravar o arquivo, e o Squid no ar continua funcionando.
3. Faça a `s1-db` usar o Squid **para tudo**: `export https_proxy=http://172.30.0.21:3128` dentro dela e rode `apt update`. Funciona? (Dica: o apt lê o `95proxy`, não a variável. Qual dos dois vence?)

---

## Parte B — Proxy reverso

### B.1 Para que serve

| Função | No lab (Nginx da `s1-lb`) |
| --- | --- |
| **Um endereço, vários sistemas** (roteamento por nome) | `app.stack1.localhost` → app; `argocd.stack1.localhost` → Argo CD |
| **Esconder os servidores** | o navegador só vê a `s1-lb`; IPs e NodePorts do k3s ficam internos |
| **Balanceamento** | `upstream app { server ...; }`: ponha mais `server` e ele distribui |
| **Página de erro própria** | backend fora → página genérica, não "502 Bad Gateway nginx/1.24" |
| **Proteção** | rate limit por IP (429), timeouts, sem versão no cabeçalho |
| **TLS** | o certificado fica no proxy ("terminação TLS"); atrás dele, HTTP na rede interna |
| **Logs centralizados** | um log JSON com o tempo do proxy **e** o tempo do backend |

Na nuvem e no Kubernetes, o mesmo papel tem outros nomes: **ALB/Application Gateway** (gerenciado), **Ingress Controller** (Nginx/Traefik dentro do cluster), **API Gateway** (Kong), **CDN** (Cloudflare, CloudFront). No lab o Traefik do k3s foi desligado justamente porque o Nginx da VM já faz esse trabalho.

### B.2 Roteamento por nome (virtual host)

O mesmo IP e porta atendem vários sites; quem decide é o cabeçalho `Host`:

```bash
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: app.stack1.localhost'    http://localhost:8090/   # 200 (app)
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: argocd.stack1.localhost' http://localhost:8090/   # 200 (Argo CD)
curl -s -o /dev/null -w '%{http_code}\n' -H 'Host: qualquer.coisa'          http://localhost:8090/   # 404 (default_server)
```

O `default_server` que responde 404 é proposital: quem chega pelo IP ou com um nome inventado (robôs fazendo varredura) não recebe nada útil.

### B.3 Cabeçalhos X-Forwarded-*

Atrás de um proxy, a aplicação vê **o IP do proxy** como cliente. Por isso o Nginx repassa o original:

| Cabeçalho | Valor | Uso |
| --- | --- | --- |
| `X-Real-IP` | IP de quem chamou o Nginx | log, auditoria, rate limit na aplicação |
| `X-Forwarded-For` | lista de todos os proxies no caminho | rastrear a origem passando por vários proxies |
| `X-Forwarded-Proto` | `http` ou `https` | a aplicação gerar links/redirects com o protocolo certo |
| `Host` | o nome pedido | sem ele, o backend recebe `Host: app` (nome do upstream) |

Cuidado de segurança: `X-Forwarded-For` pode ser **forjado** pelo cliente. Só confie no valor que o **seu** proxy escreveu (no Nginx, `set_real_ip_from` + `real_ip_header`; no Kubernetes, `externalTrafficPolicy: Local` ou PROXY protocol).

### B.4 Timeouts e página de erro

Desligue a VM do Kubernetes e veja quem responde:

```bash
docker stop s1-k8s
curl -s -H 'Host: app.stack1.localhost' http://localhost:8090/ | grep -o 'Ops[^<]*'
docker exec s1-lb tail -1 /var/log/nginx/acesso.json
docker start s1-k8s
```

No log: `"status":504`, `"upstream":"172.30.0.23:30080"` e `tempo_upstream` de 3 s, o `proxy_connect_timeout` (com a VM desligada, ninguém responde no IP, então é timeout: **504**; se a VM estivesse ligada mas sem nada na porta, a conexão seria recusada na hora: **502**). Sem esse timeout, o padrão é 60 s: cada usuário ficaria um minuto olhando a tela branca, prendendo conexões no proxy.

Compare com o banco fora do ar (`systemctl stop mongod` na `s1-db`): agora quem responde é **a aplicação** (tela vermelha com código), e o Nginx repassa o 503 dela sem trocar, porque não há `proxy_intercept_errors`. Duas falhas diferentes, duas páginas diferentes, nenhuma mostra detalhe técnico.

### B.5 Rate limit

```bash
for i in $(seq 1 60); do curl -s -o /dev/null -w '%{http_code} ' -H 'Host: app.stack1.localhost' http://localhost:8090/; done; echo
```

As primeiras ~30 passam (10/s + rajada de 20), as outras voltam **429 Too Many Requests**, e a aplicação nem fica sabendo. Ajuste em `nginx_limite_por_segundo` e `nginx_limite_rajada`.

Repare que o limite é por IP: atrás de um proxy corporativo, a empresa inteira tem **o mesmo IP**. Um limite apertado demais bloqueia todo mundo de uma vez. É um caso real de incidente.

### B.6 WebSocket (Argo CD)

A tela do Argo CD atualiza em tempo real por WebSocket, que começa como HTTP e "vira" outro protocolo (`Upgrade: websocket`). Proxy sem os cabeçalhos `Upgrade`/`Connection` quebra isso: a tela carrega, mas não atualiza sozinha. Veja o `map $http_upgrade` em [lab.conf.j2](../ansible/roles/nginx/templates/lab.conf.j2) e o `server` do Argo CD em [sites.conf.j2](../ansible/roles/nginx/templates/sites.conf.j2).

### B.7 O mesmo no Apache

O Apache da stack 2 serve o PHP direto. Se ele fosse o proxy reverso, a configuração equivalente seria:

```apache
# a2enmod proxy proxy_http headers
<VirtualHost *:80>
    ServerName app.exemplo.local
    ProxyPreserveHost On                      # = proxy_set_header Host $host
    ProxyPass        / http://10.0.0.10:8080/ connectiontimeout=3 timeout=15
    ProxyPassReverse / http://10.0.0.10:8080/ # reescreve o Location dos redirects
    RequestHeader set X-Forwarded-Proto "http"
    ErrorDocument 502 /erro.html
</VirtualHost>
```

O Apache já envia `X-Forwarded-For` e `X-Forwarded-Host` sozinho no `mod_proxy`. Para balancear: `mod_proxy_balancer` com `<Proxy balancer://...>`.

### B.8 TLS no proxy (para ir além)

Em produção, o Nginx teria `listen 443 ssl` com o certificado e redirecionaria a porta 80 para a 443. O certificado viria do **cert-manager** (Kubernetes) ou do **certbot**/ACM (VM e AWS). O módulo [12-secrets-e-tls](https://github.com/aleknots/kubernetes/blob/main/gitops-lab/modulos/12-secrets-e-tls.md) do gitops-lab mostra isso no cluster.

---

## Resumo para a entrevista

- **Forward proxy** = o cliente usa para **sair** (controle, auditoria, inspeção). Configurado **no cliente** (`HTTPS_PROXY`, apt, Java...).
- **Reverse proxy** = o servidor usa para **receber** (roteamento por nome, balanceamento, TLS, proteção). Transparente para o cliente.
- Problemas típicos de forward: `NO_PROXY` faltando, CA da inspeção TLS, programa que ignora a variável (Java, apt, containerd).
- Problemas típicos de reverse: `Host` e `X-Forwarded-*` não repassados, timeout padrão longo, WebSocket sem `Upgrade`, rate limit por IP atrás de NAT.

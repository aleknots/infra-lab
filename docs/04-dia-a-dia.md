# 4. Dia a dia: mudar, parar e destruir

## Mudar o tamanho de uma VM (rightsizing)

Aconteceu de verdade neste lab: a `s1-lb` começou com **128 MB** e o próprio Ansible foi morto por falta de memória (OOM) no primeiro playbook. A correção foi um PR:

```bash
git checkout -b lb-256mb
# terraform/10-stack1-nginx-mongodb-argocd/main.tf: lb.memoria = 256
git commit -am "stack1: lb com 256 MB (OOM com 128)"
bash scripts/pr.sh abrir lb-256mb "lb com 256 MB"
```

O plan do Atlantis mostrou `~ update in-place` (`memory: 128 -> 256`): o container **não** é recriado, então nada do que o Ansible instalou se perde. Se aparecer `-/+ destroy and then create replacement`, pare e pense: a VM será recriada vazia e o playbook terá que rodar de novo. Ler o plan é o trabalho.

Como decidir o tamanho? Medindo:

```bash
docker stats --no-stream --format 'table {{.Name}}\t{{.MemUsage}}\t{{.CPUPerc}}'
```

Regra prática: uso normal entre 40% e 70% do limite. Abaixo disso, está pagando sobra; acima, qualquer pico vira OOM.

## Parar à noite (custo zero)

```bash
bash scripts/parar.sh               # tudo
bash scripts/parar.sh stack2        # só uma stack
bash scripts/parar.sh --ligar
```

Parar não perde nada (os discos ficam). Na nuvem é a mesma ideia: instância `stopped` não cobra CPU/RAM, só disco. Um agendamento que para ambientes de dev às 20h e liga às 8h corta ~65% do custo de computação deles.

**Cuidado:** com a stack parada, o `terraform plan` quer **recriar** as VMs (container parado não informa as portas ao Docker). Ligue antes de qualquer `atlantis plan` naquela stack. A política do Atlantis bloqueia o apply nesse caso, e o `drift.sh` não verifica stack parada. Veja o guia [09](09-drift-e-reconciliacao.md).

## Destruir uma stack (também por PR)

O Atlantis aceita argumentos extras do Terraform depois de `--`:

```bash
git checkout -b desliga-stack1
git commit --allow-empty -m "stack1: destruir"
bash scripts/pr.sh abrir desliga-stack1 "Destrói a stack 1"
bash scripts/pr.sh comentar <nº> "atlantis plan -p stack1 -- -destroy"
bash scripts/pr.sh esperar <nº>         # leia: "Plan: 0 to add, 0 to change, 6 to destroy"
bash scripts/pr.sh comentar <nº> "atlantis apply -p stack1"
```

Como o commit vazio não muda nenhum `.tf`, o Atlantis não faz plan sozinho: o `plan -- -destroy` é explícito, e fica no histórico do PR quem pediu e quem aplicou.

Para recriar depois: outro PR qualquer na pasta da stack (ou `atlantis plan -p stack1` num PR aberto) e `apply`. As VMs voltam vazias; rode o playbook.

## Apagar tudo do notebook

```bash
bash scripts/destruir-tudo.sh     # pede confirmação; destrói na ordem inversa
```

## Locks do Atlantis

Enquanto um PR tem plan pendente de um projeto, aquele projeto fica **travado** para outros PRs ("This project is currently locked"). É de propósito: dois PRs aplicando na mesma stack seria estado inconsistente. Para liberar: merge/fechar o PR, ou `atlantis unlock` no PR, ou a tela http://localhost:4141. Trava presa a um PR já fechado (órfã) é liberada pelo `bash scripts/drift.sh corrigir plataforma`.

## Drift: o lab igual à main

```bash
bash scripts/drift.sh detectar      # o que está diferente da main (abre issue no Gitea)
bash scripts/drift.sh corrigir stack2
bash scripts/drift.sh agendar       # verifica sozinho, dias úteis às 9h e 14h
```

Guia completo: [09-drift-e-reconciliacao.md](09-drift-e-reconciliacao.md).

## Atualizar uma versão (k3s, Argo CD, Jenkins...)

As versões estão fixas em `defaults/main.yml` de cada role (por exemplo, `k3s_versao`, `argocd_chart_versao`). Atualizar é mudar a variável num PR e rodar o playbook. Nunca `latest`: versão fixa é o que permite saber o que está rodando e voltar atrás.

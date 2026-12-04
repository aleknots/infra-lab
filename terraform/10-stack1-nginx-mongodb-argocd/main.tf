# =============================================================================
# Stack 1 — Nginx + MongoDB + Argo CD (GitOps)
#
#   navegador ──► s1-lb (Nginx, porta 8090) ──► s1-k8s (k3s + Argo CD) ──► app
#                                                         │
#                                                         └──► s1-db (MongoDB)
#
# O Terraform cria as 3 VMs e o inventário. O Ansible instala o resto (ansible/stack1.yml).
# O Argo CD entrega a aplicação a partir do Git (Gitea). Nada é instalado à mão.
# =============================================================================

terraform {
  required_version = ">= 1.10"
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 4.7"
    }
    ansible = {
      source  = "ansible/ansible"
      version = "~> 1.5"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
    vault = {
      source  = "hashicorp/vault"
      version = "~> 5.14"
    }
  }
  backend "pg" {
    schema_name = "stack1"
  }
}

provider "docker" {}

# Cofre: VAULT_ADDR e VAULT_TOKEN vêm do ambiente (seu terminal ou o container do Atlantis)
provider "vault" {
  skip_child_token = true
}

locals {
  stack = "stack1"
  tags = {
    "lab.projeto"      = "infra-lab"
    "lab.ambiente"     = var.ambiente
    "lab.centro-custo" = "sre-estudos"
    "lab.dono"         = var.dono
  }

  # Tamanho de cada VM. Comece pequeno e aumente olhando métricas (rightsizing).
  vms = {
    lb = {
      nome = "s1-lb"
      ip   = "172.30.0.21"
      # Começou com 128 MB e o Ansible (python) foi morto por OOM no primeiro playbook.
      # Rightsizing é medir e ajustar: pequeno demais também custa (incidente, retrabalho).
      memoria = 256
      portas  = [{ interna = 80, externa = 8090 }]
    }
    mongodb = {
      nome    = "s1-db"
      ip      = "172.30.0.22"
      memoria = 768
      portas  = []
    }
    k8s = {
      nome    = "s1-k8s"
      ip      = "172.30.0.23"
      memoria = var.memoria_k8s_mb
      portas  = []
    }
  }
}

module "vm" {
  source   = "../modulos/vm"
  for_each = local.vms

  nome              = each.value.nome
  papel             = each.key
  stack             = local.stack
  ip                = each.value.ip
  memoria_mb        = each.value.memoria
  portas            = each.value.portas
  ssh_chave_publica = var.ssh_chave_publica
  tags              = local.tags
}

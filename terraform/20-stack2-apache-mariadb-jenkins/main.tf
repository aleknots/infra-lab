# =============================================================================
# Stack 2 — Apache + MariaDB + Jenkins (CI/CD clássico em VMs)
#
#   navegador ──► s2-web (Apache + PHP, porta 8091) ──► s2-db (MariaDB)
#                    ▲
#   Gitea ──► s2-ci (Jenkins, porta 8092) ── ansible-playbook (deploy) ──┘
#
# O Terraform cria as 3 VMs. O Ansible instala Apache, MariaDB e Jenkins (ansible/stack2.yml).
# Depois, cada commit na app passa pelo Jenkins, que publica no Apache usando o Ansible.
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
    schema_name = "stack2"
  }
}

provider "docker" {}

# Cofre: VAULT_ADDR e VAULT_TOKEN vêm do ambiente (seu terminal ou o container do Atlantis)
provider "vault" {
  skip_child_token = true
}

locals {
  stack = "stack2"
  tags = {
    "lab.projeto"      = "infra-lab"
    "lab.ambiente"     = var.ambiente
    "lab.centro-custo" = "sre-estudos"
    "lab.dono"         = var.dono
  }

  vms = {
    web = {
      nome    = "s2-web"
      ip      = "172.30.0.31"
      memoria = 256
      portas  = [{ interna = 80, externa = 8091 }]
    }
    mariadb = {
      nome    = "s2-db"
      ip      = "172.30.0.32"
      memoria = 512
      portas  = []
    }
    ci = {
      nome    = "s2-ci"
      ip      = "172.30.0.33"
      memoria = var.memoria_jenkins_mb
      portas  = [{ interna = 8080, externa = 8092 }]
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

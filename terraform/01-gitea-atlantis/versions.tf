terraform {
  required_version = ">= 1.10"

  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 4.7"
    }
    gitea = {
      source  = "go-gitea/gitea"
      version = "~> 0.8"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
    vault = {
      source  = "hashicorp/vault" # funciona com o OpenBao: mesma API
      version = "~> 5.14"
    }
  }

  # Estado remoto no PostgreSQL criado pela camada 00 (conexão em PG_CONN_STR).
  # Cada camada usa um schema próprio: estados separados = mudanças com menor raio de impacto.
  backend "pg" {
    schema_name = "plataforma"
  }
}

provider "docker" {}

# Cofre (camada 00). O token vem de VAULT_TOKEN, exportado pelo scripts/ambiente.sh.
# skip_child_token: usa o próprio token, sem criar um filho a cada plan.
provider "vault" {
  address          = "http://172.30.0.13:8200"
  skip_child_token = true
}

# Administrador: cria organização, repositório, usuário do Atlantis e webhook.
provider "gitea" {
  base_url = "http://172.30.0.11:3000"
  username = "lab-admin"
  password = ephemeral.vault_kv_secret_v2.gitea_admin.data["senha"]
}

# O token do Atlantis precisa ser criado logado COMO o usuário atlantis.
provider "gitea" {
  alias    = "atlantis"
  base_url = "http://172.30.0.11:3000"
  username = "atlantis"
  password = ephemeral.vault_kv_secret_v2.gitea_atlantis.data["senha"]
}

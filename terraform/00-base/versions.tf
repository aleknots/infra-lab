terraform {
  required_version = ">= 1.10"

  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 4.7"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.7"
    }
  }

  # Camada 0 (bootstrap): o estado fica LOCAL, porque é ela que cria o PostgreSQL
  # onde as outras camadas guardam o estado. O ovo e a galinha do Terraform.
}

provider "docker" {}

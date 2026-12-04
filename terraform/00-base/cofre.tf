# ---------------------------------------------------------------------------
# Cofre de segredos: OpenBao (a versão aberta do HashiCorp Vault, mesma API).
# Nenhuma senha do lab fica no Git: o Terraform gera senhas aleatórias e guarda aqui;
# o Ansible, o Atlantis e os scripts buscam aqui na hora de usar.
# Guia: docs/08-segredos-e-cofre.md
# ---------------------------------------------------------------------------
resource "docker_image" "openbao" {
  name         = "openbao/openbao:2.7.3"
  keep_locally = true
}

resource "docker_volume" "cofre" {
  name = "infra-lab-cofre"
}

resource "docker_container" "cofre" {
  name        = "lab-cofre"
  hostname    = "cofre"
  image       = docker_image.openbao.image_id
  restart     = "unless-stopped"
  memory      = 256
  memory_swap = 512 # 2x a memória, o padrão do Docker: declarado para o plan não acusar drift falso
  command     = ["server"]
  env         = ["SKIP_SETCAP=true", "BAO_ADDR=http://127.0.0.1:8200"]
  ports {
    internal = 8200
    external = 8200
  }
  networks_advanced {
    name         = docker_network.lab.name
    ipv4_address = local.ip.cofre
  }
  volumes {
    volume_name    = docker_volume.cofre.name
    container_path = "/openbao/file"
  }
  upload {
    file    = "/openbao/config/cofre.hcl"
    content = file("${path.module}/cofre.hcl")
  }
  # "Saudável" = a API responde, mesmo travado (sealed). Destravar é trabalho do cofre.sh.
  healthcheck {
    test     = ["CMD-SHELL", "wget -qO /dev/null 'http://127.0.0.1:8200/v1/sys/health?sealedcode=200&uninitcode=200'"]
    interval = "3s"
    retries  = 30
  }
  wait = true
  dynamic "labels" {
    for_each = local.rotulos
    content {
      label = labels.key
      value = labels.value
    }
  }
}

# Inicializa, destrava e cria as políticas e os tokens (idempotente: veja scripts/cofre.sh).
resource "terraform_data" "cofre_iniciar" {
  triggers_replace = [docker_container.cofre.id]
  provisioner "local-exec" {
    command     = "bash ../../scripts/cofre.sh iniciar"
    working_dir = path.module
  }
}

# ---------------------------------------------------------------------------
# Senhas da plataforma: aleatórias, geradas aqui e guardadas no cofre.
# Elas também ficam no estado local desta camada (terraform.tfstate, fora do Git):
# o estado do Terraform é tão sensível quanto o cofre.
# ---------------------------------------------------------------------------
resource "random_password" "plataforma" {
  for_each = toset(["tfstate", "gitea-admin", "gitea-atlantis"])
  length   = 24
  special  = false # vão em URL (postgres://...) e em linha de comando: só letras e números
}

resource "terraform_data" "segredos_plataforma" {
  triggers_replace = [
    terraform_data.cofre_iniciar.id,
    sha256(join(",", [for k, v in random_password.plataforma : v.result])),
  ]
  provisioner "local-exec" {
    working_dir = path.module
    # As senhas entram por variável de ambiente, nunca no texto do comando (que aparece em logs).
    environment = {
      TFSTATE = random_password.plataforma["tfstate"].result
      ADMIN   = random_password.plataforma["gitea-admin"].result
      ATL     = random_password.plataforma["gitea-atlantis"].result
    }
    command = <<-EOT
      set -e
      printf 'usuario=terraform\nsenha=%s\nconexao=postgres://terraform:%s@${local.ip.tfstate}:5432/tfstate?sslmode=disable\n' "$TFSTATE" "$TFSTATE" \
        | bash ../../scripts/cofre.sh gravar plataforma/tfstate
      printf 'usuario=lab-admin\nsenha=%s\n' "$ADMIN" | bash ../../scripts/cofre.sh gravar plataforma/gitea-admin
      printf 'usuario=atlantis\nsenha=%s\n' "$ATL" | bash ../../scripts/cofre.sh gravar plataforma/gitea-atlantis
    EOT
  }
}

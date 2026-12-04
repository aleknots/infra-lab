locals {
  ip = {
    tfstate = cidrhost(var.rede_cidr, 10)
    gitea   = cidrhost(var.rede_cidr, 11)
    cofre   = cidrhost(var.rede_cidr, 13) # .12 é o Atlantis (camada 01)
  }
  rotulos = {
    "lab.projeto" = "infra-lab"
    "lab.camada"  = "00-base"
  }
}

# ---------------------------------------------------------------------------
# Rede: o equivalente à VPC. IPs fixos tornam o lab previsível (inventário, upstreams).
# ---------------------------------------------------------------------------
resource "docker_network" "lab" {
  name = "infra-lab"
  ipam_config {
    subnet  = var.rede_cidr
    gateway = cidrhost(var.rede_cidr, 1)
  }
}

# ---------------------------------------------------------------------------
# Imagem das "VMs" (Ubuntu 24.04 + systemd + SSH). As stacks só usam o nome.
# ---------------------------------------------------------------------------
resource "docker_image" "vm" {
  name         = "infra-lab/vm-ubuntu:24.04"
  keep_locally = true
  build {
    context    = abspath("${path.module}/../../imagens/vm-ubuntu")
    build_args = var.proxy == "" ? {} : { http_proxy = var.proxy, https_proxy = var.proxy }
  }
  triggers = {
    dockerfile = filesha1("${path.module}/../../imagens/vm-ubuntu/Dockerfile")
  }
}

# ---------------------------------------------------------------------------
# PostgreSQL: backend "pg" do Terraform. Guarda o estado e faz o LOCK (duas pessoas
# rodando apply ao mesmo tempo = estado corrompido). Na AWS seria S3 + lockfile.
# ---------------------------------------------------------------------------
resource "docker_image" "postgres" {
  name         = "postgres:17-alpine"
  keep_locally = true
}

resource "docker_volume" "tfstate" {
  name = "infra-lab-tfstate"
}

resource "docker_container" "tfstate" {
  name     = "lab-tfstate"
  hostname = "tfstate"
  image    = docker_image.postgres.image_id
  restart  = "unless-stopped"
  memory   = 256
  # Declarado de propósito: sem isto, o Docker preenche 2x a memória sozinho e todo plan
  # mostra uma diferença falsa (o detector de drift viraria ruído). Guia: docs/09.
  memory_swap = 512
  env = [
    "POSTGRES_USER=terraform",
    "POSTGRES_PASSWORD=${random_password.plataforma["tfstate"].result}", # gerada em cofre.tf
    "POSTGRES_DB=tfstate",
  ]
  networks_advanced {
    name         = docker_network.lab.name
    ipv4_address = local.ip.tfstate
  }
  volumes {
    volume_name    = docker_volume.tfstate.name
    container_path = "/var/lib/postgresql/data"
  }
  healthcheck {
    test     = ["CMD-SHELL", "pg_isready -U terraform -d tfstate"]
    interval = "5s"
    retries  = 20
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

# ---------------------------------------------------------------------------
# Gitea: o "GitHub/Bitbucket" local. Hospeda o código do lab, recebe os pull requests
# e avisa o Atlantis (webhook). Também tem registry de imagens e de pacotes.
# ---------------------------------------------------------------------------
resource "docker_image" "gitea" {
  name         = "gitea/gitea:28.3.0"
  keep_locally = true
}

resource "docker_volume" "gitea" {
  name = "infra-lab-gitea"
}

resource "docker_container" "gitea" {
  name        = "lab-gitea"
  hostname    = "gitea"
  image       = docker_image.gitea.image_id
  restart     = "unless-stopped"
  memory      = 512
  memory_swap = 1024 # 2x a memória, o padrão do Docker (veja o tfstate acima)
  env = [
    "USER_UID=1000",
    "USER_GID=1000",
    "GITEA__security__INSTALL_LOCK=true",
    "GITEA__server__DOMAIN=${local.ip.gitea}",
    "GITEA__server__ROOT_URL=http://${local.ip.gitea}:3000/",
    "GITEA__server__SSH_DOMAIN=${local.ip.gitea}",
    "GITEA__database__DB_TYPE=sqlite3",
    "GITEA__service__DISABLE_REGISTRATION=true",
    "GITEA__repository__DEFAULT_BRANCH=main",
    # o Gitea bloqueia webhooks para IPs privados por padrão; o Atlantis está na rede do lab
    "GITEA__webhook__ALLOWED_HOST_LIST=private,loopback",
    # Sem Gitea Actions: o .github/workflows é do GitHub. Aqui não há runner, e cada PR
    # ficaria com checagens "pendentes" para sempre. O CI do lab é o Atlantis (e o Jenkins).
    "GITEA__actions__ENABLED=false",
    "GITEA__log__LEVEL=Warn",
  ]
  ports {
    internal = 3000
    external = 3000
  }
  networks_advanced {
    name         = docker_network.lab.name
    ipv4_address = local.ip.gitea
  }
  volumes {
    volume_name    = docker_volume.gitea.name
    container_path = "/data"
  }
  healthcheck {
    test     = ["CMD-SHELL", "wget -qO /dev/null http://localhost:3000/api/healthz"]
    interval = "5s"
    retries  = 30
  }
  wait         = true
  wait_timeout = 180
  dynamic "labels" {
    for_each = local.rotulos
    content {
      label = labels.key
      value = labels.value
    }
  }
}

# Usuários do Gitea. Não há API antes de existir um admin, então usamos o CLI do
# próprio Gitea. O usuário do Atlantis também nasce aqui: o provider gitea da camada 01
# precisa logar com ele já no início do plan. O resto (org, repo, token, webhook) é a 01.
resource "terraform_data" "gitea_usuarios" {
  triggers_replace = [docker_container.gitea.id]
  provisioner "local-exec" {
    # Senhas por variável de ambiente (geradas em cofre.tf): não aparecem no log do Terraform.
    environment = {
      ADMIN = random_password.plataforma["gitea-admin"].result
      ATL   = random_password.plataforma["gitea-atlantis"].result
    }
    command = <<-EOT
      docker exec -u git ${docker_container.gitea.name} gitea admin user create \
        --admin --username lab-admin --password "$ADMIN" \
        --email admin@lab.local --must-change-password=false 2>&1 | grep -v 'already exists' || true
      docker exec -u git ${docker_container.gitea.name} gitea admin user create \
        --username atlantis --password "$ATL" \
        --email atlantis@lab.local --must-change-password=false 2>&1 | grep -v 'already exists' || true
    EOT
  }
}

locals {
  ip = {
    gitea    = "172.30.0.11"
    atlantis = "172.30.0.12"
  }
  no_proxy = "localhost,127.0.0.1,172.30.0.0/24"

  # Políticas (OPA/Rego) que o Atlantis confere em todo plan. Ficam NO SERVIDOR, como os
  # workflows: quem abre o PR não consegue afrouxar a regra no próprio PR.
  pasta_politicas = abspath("${path.module}/../../politicas")
  politicas       = [for f in fileset(local.pasta_politicas, "*.rego") : f if !endswith(f, "_test.rego")]
}

# Atlantis + Infracost (o binário é colocado em imagens/atlantis pelo 00-pre-requisitos.sh)
resource "docker_image" "atlantis" {
  name         = "infra-lab/atlantis:v0.49.0"
  keep_locally = true
  build {
    context = abspath("${path.module}/../../imagens/atlantis")
  }
  triggers = {
    dockerfile = filesha1("${path.module}/../../imagens/atlantis/Dockerfile")
    infracost  = fileexists("${path.module}/../../imagens/atlantis/infracost") ? filesha1("${path.module}/../../imagens/atlantis/infracost") : "ausente"
  }
}

resource "docker_volume" "atlantis" {
  name = "infra-lab-atlantis"
}

resource "docker_container" "atlantis" {
  name        = "lab-atlantis"
  hostname    = "atlantis"
  image       = docker_image.atlantis.image_id
  restart     = "unless-stopped"
  memory      = 768
  memory_swap = 1536 # 2x a memória, o padrão do Docker: declarado para o plan não acusar drift falso
  user        = "root"
  command     = ["server"]

  env = compact([
    # Integração com o Gitea
    "ATLANTIS_GITEA_BASE_URL=http://${local.ip.gitea}:3000",
    "ATLANTIS_GITEA_USER=atlantis",
    "ATLANTIS_GITEA_TOKEN=${gitea_token.atlantis.token}",
    "ATLANTIS_GITEA_WEBHOOK_SECRET=${random_password.webhook.result}",
    # O Atlantis compara com o host SEM a porta (url.Hostname() do clone URL).
    "ATLANTIS_REPO_ALLOWLIST=${local.ip.gitea}/lab/*",
    "ATLANTIS_ATLANTIS_URL=http://localhost:4141",
    "ATLANTIS_DATA_DIR=/atlantis-data",
    "ATLANTIS_REPO_CONFIG=/etc/atlantis/repos.yaml",
    "ATLANTIS_WRITE_GIT_CREDS=true",
    # Versão do Terraform que o Atlantis baixa e usa (a mesma do seu WSL: evita estado "do futuro")
    "ATLANTIS_DEFAULT_TF_VERSION=${var.terraform_versao}",
    # Planeja sozinho quando o PR muda arquivos .tf, e mostra só o essencial do plano
    "ATLANTIS_AUTOPLAN_MODULES=true",
    "ATLANTIS_HIDE_PREV_PLAN_COMMENTS=true",
    # Plan sobre o MERGE do PR com a main, e não só sobre a branch: se a main andou,
    # o plan mostra o que de fato vai existir depois do merge.
    "ATLANTIS_CHECKOUT_STRATEGY=merge",
    # Política como código: todo plan passa pelo conftest (pasta politicas/).
    "ATLANTIS_ENABLE_POLICY_CHECKS=true",
    # O que o Terraform das stacks precisa
    "PG_CONN_STR=${var.tfstate_conexao}",
    # Cofre: as stacks geram as próprias senhas e guardam lá (provider vault)
    "VAULT_ADDR=http://172.30.0.13:8200",
    "VAULT_TOKEN=${var.cofre_token}",
    "TF_VAR_ssh_chave_publica=${var.ssh_chave_publica}",
    "TF_VAR_proxy=${var.proxy}",
    "TF_IN_AUTOMATION=true",
    var.infracost_api_key == "" ? "" : "INFRACOST_API_KEY=${var.infracost_api_key}",
    # Rede da empresa
    var.proxy == "" ? "" : "HTTPS_PROXY=${var.proxy}",
    var.proxy == "" ? "" : "HTTP_PROXY=${var.proxy}",
    var.proxy == "" ? "" : "NO_PROXY=${local.no_proxy}",
    var.ca_bundle == "" ? "" : "SSL_CERT_FILE=/etc/ssl/lab/ca-bundle.crt",
  ])

  ports {
    internal = 4141
    external = 4141
  }
  networks_advanced {
    name         = "infra-lab"
    ipv4_address = local.ip.atlantis
  }
  volumes {
    volume_name    = docker_volume.atlantis.name
    container_path = "/atlantis-data"
  }
  # Socket do Docker: é por ele que o Terraform das stacks cria as "VMs".
  # ATENÇÃO: quem acessa o socket é root no host. Aceitável só em laboratório.
  volumes {
    host_path      = "/var/run/docker.sock"
    container_path = "/var/run/docker.sock"
  }
  dynamic "volumes" {
    for_each = var.ca_bundle == "" ? [] : [var.ca_bundle]
    content {
      host_path      = volumes.value
      container_path = "/etc/ssl/lab/ca-bundle.crt"
      read_only      = true
    }
  }
  upload {
    file    = "/etc/atlantis/repos.yaml"
    content = file("${path.module}/atlantis-repos.yaml")
  }
  dynamic "upload" {
    for_each = toset(local.politicas)
    content {
      file    = "/etc/atlantis/politicas/${upload.value}"
      content = file("${local.pasta_politicas}/${upload.value}")
    }
  }
  labels {
    label = "lab.projeto"
    value = "infra-lab"
  }
  labels {
    label = "lab.camada"
    value = "01-gitea-atlantis"
  }
}

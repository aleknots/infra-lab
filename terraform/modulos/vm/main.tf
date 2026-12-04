# Módulo "vm": cria uma máquina do laboratório e a registra no inventário do Ansible.
# Na AWS, o equivalente seria aws_instance + security group + ansible_host (veja 90-aws-custos).

terraform {
  required_providers {
    docker = {
      source  = "kreuzwerker/docker"
      version = "~> 4.7"
    }
    ansible = {
      source  = "ansible/ansible"
      version = "~> 1.5"
    }
  }
}

resource "docker_container" "vm" {
  name     = var.nome
  hostname = var.nome
  image    = var.imagem
  restart  = "unless-stopped"

  # "Tamanho da instância": limitar memória é o rightsizing do laboratório.
  memory = var.memoria_mb
  # 2x a memória é o que o Docker usa quando não se diz nada. Declarar evita que todo
  # plan mostre "memory_swap -> null", uma diferença falsa que esconderia o drift de verdade.
  memory_swap = var.memoria_mb * 2

  # systemd como PID 1 precisa destes ajustes (é o que o kind e o k3d também fazem)
  privileged    = true
  cgroupns_mode = "host"
  tmpfs = {
    "/run"      = "rw,exec"
    "/run/lock" = "rw"
  }
  volumes {
    host_path      = "/sys/fs/cgroup"
    container_path = "/sys/fs/cgroup"
  }
  stop_signal           = "SIGRTMIN+3"
  destroy_grace_seconds = 10

  networks_advanced {
    name         = var.rede
    ipv4_address = var.ip
  }

  dynamic "ports" {
    for_each = var.portas
    content {
      internal = ports.value.interna
      external = ports.value.externa
    }
  }

  # "cloud-init" do lab: a chave pública que deixa o Ansible entrar por SSH
  upload {
    file    = "/home/ansible/.ssh/authorized_keys"
    content = "${trimspace(var.ssh_chave_publica)}\n"
  }

  # Tags. Na nuvem, são elas que dizem de quem é o custo (FinOps) e o que o Ansible configura.
  dynamic "labels" {
    for_each = merge(var.tags, {
      "lab.stack" = var.stack
      "lab.papel" = var.papel
    })
    content {
      label = labels.key
      value = labels.value
    }
  }
}

# Inventário do Ansible gerado pelo próprio Terraform (provider ansible/ansible).
# O script ansible/inventarios/terraform.py lê estes recursos do estado.
resource "ansible_host" "vm" {
  name   = var.nome
  groups = [var.stack, var.papel]
  variables = merge(var.variaveis_ansible, {
    ansible_host = var.ip
    ansible_user = "ansible"
    lab_papel    = var.papel
    lab_stack    = var.stack
  })

  depends_on = [docker_container.vm]
}

# =============================================================================
# Stack 1 na AWS — SÓ PARA ESTIMAR CUSTO (Infracost). Não há conta AWS por trás.
#
# A mesma arquitetura do laboratório (Nginx + MongoDB + k3s/Argo CD), em dois perfis:
#   perfil = "padrao"     -> o que costuma aparecer em projeto feito com pressa
#   perfil = "otimizado"  -> as mesmas funções, com as escolhas de FinOps
#
#   infracost breakdown --path . --usage-file infracost-usage.yml
#   (ou abra um PR trocando o perfil: o Atlantis comenta o custo no PR)
# =============================================================================

terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.regiao

  # Sem conta: o plan de recursos NOVOS não precisa chamar a AWS.
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true

  # Tags padrão: toda conta de nuvem séria exige (custo por dono, projeto, ambiente).
  default_tags {
    tags = {
      Projeto     = "infra-lab"
      Stack       = "stack1"
      Ambiente    = var.ambiente
      CentroCusto = "sre-estudos"
      Dono        = "estudante"
      Perfil      = var.perfil
    }
  }
}

locals {
  perfis = {
    padrao = {
      # x86, folgado "para garantir"
      tipo_lb      = "t3.medium"
      tipo_k8s     = "m5.xlarge"
      tipo_db      = "r5.large"
      disco_raiz   = { tipo = "gp2", gb = 100 }
      disco_dados  = { tipo = "io1", gb = 200, iops = 3000 }
      nat_gateways = 2 # um por AZ
    }
    otimizado = {
      # Graviton (ARM, ~20% mais barato), tamanho pelo uso real, gp3
      tipo_lb      = "t4g.small"
      tipo_k8s     = "t4g.large"
      tipo_db      = "t4g.large"
      disco_raiz   = { tipo = "gp3", gb = 20 }
      disco_dados  = { tipo = "gp3", gb = 50, iops = 3000 } # gp3 já inclui 3000 IOPS
      nat_gateways = 1                                      # ambiente não produtivo: um NAT basta (ou VPC endpoints)
    }
  }
  p = local.perfis[var.perfil]
}

# ---------------------------------------------------------------------------
# Rede
# ---------------------------------------------------------------------------
resource "aws_vpc" "lab" {
  cidr_block           = "10.10.0.0/16"
  enable_dns_hostnames = true
}

resource "aws_subnet" "publica" {
  count             = 2
  vpc_id            = aws_vpc.lab.id
  cidr_block        = cidrsubnet(aws_vpc.lab.cidr_block, 8, count.index)
  availability_zone = "${var.regiao}${["a", "b"][count.index]}"
}

resource "aws_subnet" "privada" {
  count             = 2
  vpc_id            = aws_vpc.lab.id
  cidr_block        = cidrsubnet(aws_vpc.lab.cidr_block, 8, count.index + 10)
  availability_zone = "${var.regiao}${["a", "b"][count.index]}"
}

resource "aws_internet_gateway" "lab" {
  vpc_id = aws_vpc.lab.id
}

# NAT Gateway: cobra por hora E por GB processado. Campeão de "conta surpresa".
resource "aws_eip" "nat" {
  count  = local.p.nat_gateways
  domain = "vpc"
}

resource "aws_nat_gateway" "lab" {
  count         = local.p.nat_gateways
  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.publica[count.index].id
}

# ---------------------------------------------------------------------------
# VMs (as mesmas três do laboratório)
# ---------------------------------------------------------------------------
resource "aws_instance" "lb" {
  ami           = var.ami
  instance_type = local.p.tipo_lb
  subnet_id     = aws_subnet.publica[0].id
  root_block_device {
    volume_type = local.p.disco_raiz.tipo
    volume_size = local.p.disco_raiz.gb
    encrypted   = true
  }
  # IMDSv2: o serviço de metadados só responde com token de sessão. Sem isso, uma falha
  # de SSRF na aplicação lê as credenciais da instância (achado AWS-0028 do trivy config).
  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }
  tags = { Name = "s1-lb", Papel = "lb" }
}

resource "aws_instance" "k8s" {
  ami           = var.ami
  instance_type = local.p.tipo_k8s
  subnet_id     = aws_subnet.privada[0].id
  root_block_device {
    volume_type = local.p.disco_raiz.tipo
    volume_size = local.p.disco_raiz.gb
    encrypted   = true
  }
  # IMDSv2: o serviço de metadados só responde com token de sessão. Sem isso, uma falha
  # de SSRF na aplicação lê as credenciais da instância (achado AWS-0028 do trivy config).
  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }
  tags = { Name = "s1-k8s", Papel = "k8s" }
}

resource "aws_instance" "mongodb" {
  ami           = var.ami
  instance_type = local.p.tipo_db
  subnet_id     = aws_subnet.privada[1].id
  root_block_device {
    volume_type = local.p.disco_raiz.tipo
    volume_size = local.p.disco_raiz.gb
    encrypted   = true
  }
  # IMDSv2: o serviço de metadados só responde com token de sessão. Sem isso, uma falha
  # de SSRF na aplicação lê as credenciais da instância (achado AWS-0028 do trivy config).
  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }
  tags = { Name = "s1-db", Papel = "mongodb" }
}

resource "aws_ebs_volume" "mongodb_dados" {
  availability_zone = "${var.regiao}b"
  type              = local.p.disco_dados.tipo
  size              = local.p.disco_dados.gb
  iops              = local.p.disco_dados.iops
  encrypted         = true
  tags              = { Name = "s1-db-dados" }
}

resource "aws_volume_attachment" "mongodb_dados" {
  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.mongodb_dados.id
  instance_id = aws_instance.mongodb.id
}

# Logs: sem retenção, o CloudWatch guarda (e cobra) para sempre.
resource "aws_cloudwatch_log_group" "apps" {
  name              = "/infra-lab/stack1"
  retention_in_days = var.perfil == "otimizado" ? 14 : 0
}

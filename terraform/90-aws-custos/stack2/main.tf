# =============================================================================
# Stack 2 na AWS — SÓ PARA ESTIMAR CUSTO (Infracost). Não há conta AWS por trás.
#
# Apache + MariaDB + Jenkins. Na AWS, o banco vira serviço gerenciado (RDS MariaDB)
# e os artefatos do Jenkins vão para o S3. Dois perfis: "padrao" e "otimizado".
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
  region                      = var.regiao
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true

  default_tags {
    tags = {
      Projeto     = "infra-lab"
      Stack       = "stack2"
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
      tipo_web        = "t3.large"
      tipo_jenkins    = "m5.xlarge"
      classe_rds      = "db.m5.large"
      rds_multi_az    = true # alta disponibilidade até em DEV
      rds_disco       = { tipo = "io1", gb = 200, iops = 3000 }
      rds_backup_dias = 35
      disco_raiz      = { tipo = "gp2", gb = 100 }
    }
    otimizado = {
      tipo_web        = "t4g.small"
      tipo_jenkins    = "t4g.large"
      classe_rds      = "db.t4g.medium"
      rds_multi_az    = false # Multi-AZ só em produção
      rds_disco       = { tipo = "gp3", gb = 30, iops = null }
      rds_backup_dias = 7
      disco_raiz      = { tipo = "gp3", gb = 20 }
    }
  }
  p = local.perfis[var.perfil]
}

resource "aws_instance" "web" {
  ami           = var.ami
  instance_type = local.p.tipo_web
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
  tags = { Name = "s2-web", Papel = "web" }
}

# Jenkins: em DEV, quase ninguém faz build de madrugada. Veja monthly_hrs no usage.
resource "aws_instance" "jenkins" {
  ami           = var.ami
  instance_type = local.p.tipo_jenkins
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
  tags = { Name = "s2-ci", Papel = "ci" }
}

resource "aws_db_instance" "mariadb" {
  identifier              = "s2-db"
  engine                  = "mariadb"
  engine_version          = "11.4"
  instance_class          = local.p.classe_rds
  allocated_storage       = local.p.rds_disco.gb
  storage_type            = local.p.rds_disco.tipo
  iops                    = local.p.rds_disco.iops
  multi_az                = local.p.rds_multi_az
  backup_retention_period = local.p.rds_backup_dias
  storage_encrypted       = true
  username                = "admin"
  # A AWS gera a senha e guarda no Secrets Manager (o cofre da AWS), com rotação.
  # Nenhuma senha no código, nem no estado do Terraform.
  manage_master_user_password = true
  skip_final_snapshot         = true
}

# Artefatos dos builds (os .tar.gz que o Jenkins gera)
resource "aws_s3_bucket" "artefatos" {
  bucket = "infra-lab-artefatos-${var.ambiente}"
}

# Bucket nunca público, nem por engano (achados AWS-0086/0087/0091/0093 do trivy config).
# Não custa nada e evita o vazamento de dados mais comum na AWS.
resource "aws_s3_bucket_public_access_block" "artefatos" {
  bucket                  = aws_s3_bucket.artefatos.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Ciclo de vida: artefato velho vai para classe mais barata e depois é apagado.
resource "aws_s3_bucket_lifecycle_configuration" "artefatos" {
  count  = var.perfil == "otimizado" ? 1 : 0
  bucket = aws_s3_bucket.artefatos.id
  rule {
    id     = "barato-depois-apaga"
    status = "Enabled"
    filter {}
    transition {
      days          = 30
      storage_class = "GLACIER_IR"
    }
    expiration {
      days = 180
    }
  }
}

resource "aws_cloudwatch_log_group" "apps" {
  name              = "/infra-lab/stack2"
  retention_in_days = var.perfil == "otimizado" ? 14 : 0
}

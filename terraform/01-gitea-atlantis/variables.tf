variable "proxy" {
  type    = string
  default = ""
}

variable "ca_bundle" {
  description = "Arquivo de CAs do seu Linux, com a CA da empresa (só na rede corporativa). Vazio = não monta."
  type        = string
  default     = ""
}

variable "infracost_api_key" {
  description = "Chave gratuita do Infracost (scripts/lab.env). Sem ela, o Atlantis funciona mas não estima custo."
  type        = string
  default     = ""
  sensitive   = true
}

variable "terraform_versao" {
  description = "Versão do Terraform no Atlantis. Use a mesma do seu terminal (terraform version)."
  type        = string
  default     = "1.17.2"
}

variable "ssh_chave_publica" {
  description = "Chave pública que o Terraform coloca nas VMs (o Atlantis repassa para as stacks)."
  type        = string
}

variable "cofre_token" {
  description = "Token 'terraform' do cofre, que o Atlantis usa nas stacks (scripts/ambiente.sh exporta TF_VAR_cofre_token)."
  type        = string
  sensitive   = true
}

variable "tfstate_conexao" {
  description = "Conexão do backend pg para as stacks. Lida do cofre pelo scripts/ambiente.sh (TF_VAR_tfstate_conexao)."
  type        = string
  sensitive   = true
}

# Nenhuma senha com valor padrão: tudo vem do cofre (cofre.tf e scripts/ambiente.sh).
variable "ssh_chave_publica" {
  description = "Vem de TF_VAR_ssh_chave_publica (scripts/ambiente.sh ou o próprio Atlantis)."
  type        = string
}

variable "proxy" {
  description = "Não é usado aqui; existe para o TF_VAR_proxy do ambiente não gerar aviso."
  type        = string
  default     = ""
}

variable "ambiente" {
  type    = string
  default = "lab"
}

variable "dono" {
  type    = string
  default = "estudante"
}

variable "memoria_jenkins_mb" {
  description = "Memória da VM do Jenkins (Java). Abaixo de 1024 MB ele fica lento ou cai."
  type        = number
  default     = 1536
}

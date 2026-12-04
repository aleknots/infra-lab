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
  description = "Quem responde por esta stack (tag obrigatória em FinOps)."
  type        = string
  default     = "estudante"
}

variable "memoria_k8s_mb" {
  description = "Memória da VM do k3s + Argo CD. Menos de 1536 MB e o Argo CD reinicia por falta de memória."
  type        = number
  default     = 2048
}

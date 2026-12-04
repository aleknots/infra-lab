variable "proxy" {
  description = "Proxy HTTP da empresa (vazio em casa). Vem de scripts/lab.env via TF_VAR_proxy."
  type        = string
  default     = ""
}

variable "rede_cidr" {
  description = "Rede Docker onde ficam a plataforma e as VMs do lab (a 'VPC' do laboratório)."
  type        = string
  default     = "172.30.0.0/24"
}

# Nenhuma senha aqui: elas são geradas em cofre.tf e guardadas no cofre (docs/08-segredos-e-cofre.md).

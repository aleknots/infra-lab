variable "perfil" {
  description = "padrao ou otimizado. Troque num PR e compare o comentário do Infracost."
  type        = string
  default     = "padrao"

  validation {
    condition     = contains(["padrao", "otimizado"], var.perfil)
    error_message = "Use \"padrao\" ou \"otimizado\"."
  }
}

variable "regiao" {
  description = "São Paulo (sa-east-1) costuma ser ~30-50% mais cara que Virgínia (us-east-1). Compare."
  type        = string
  default     = "sa-east-1"
}

variable "ambiente" {
  type    = string
  default = "dev"
}

variable "ami" {
  description = "AMI fictícia: o plan não consulta a AWS e o Infracost não precisa dela."
  type        = string
  default     = "ami-00000000000000000"
}

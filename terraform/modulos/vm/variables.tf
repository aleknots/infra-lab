variable "nome" {
  description = "Nome da VM (também é o hostname e o nome no inventário)."
  type        = string
}

variable "papel" {
  description = "Função da VM: vira grupo no Ansible (ex.: web, banco, k8s, ci)."
  type        = string
}

variable "stack" {
  description = "Stack a que a VM pertence: vira grupo no Ansible (ex.: stack1)."
  type        = string
}

variable "ip" {
  description = "IP fixo na rede do lab."
  type        = string
}

variable "rede" {
  type    = string
  default = "infra-lab"
}

variable "imagem" {
  type    = string
  default = "infra-lab/vm-ubuntu:24.04"
}

variable "memoria_mb" {
  description = "Limite de memória (o 'tipo de instância' do lab)."
  type        = number
  default     = 256

  validation {
    condition     = var.memoria_mb >= 256 && var.memoria_mb <= 3072
    error_message = "Use entre 256 e 3072 MB: abaixo disso o próprio Ansible é morto por OOM, e o notebook tem 8 GB para tudo."
  }
}

variable "portas" {
  description = "Portas publicadas no host (para abrir no navegador)."
  type = list(object({
    interna = number
    externa = number
  }))
  default = []
}

variable "ssh_chave_publica" {
  type = string
}

variable "tags" {
  type    = map(string)
  default = {}
}

variable "variaveis_ansible" {
  description = "Variáveis extras que o Ansible recebe para este host."
  type        = map(string)
  default     = {}
}

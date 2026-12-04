output "rede" {
  value = docker_network.lab.name
}

output "gitea_url" {
  description = "Usuário lab-admin; senha: bash scripts/cofre.sh ler plataforma/gitea-admin senha"
  value       = "http://localhost:3000"
}

output "tfstate_ip" {
  value = local.ip.tfstate
}

output "cofre_url" {
  description = "Interface web do cofre (OpenBao). Token: cat ~/.config/infra-lab/token-ansible"
  value       = "http://localhost:8200"
}

output "proximo_passo" {
  value = "source scripts/ambiente.sh && cd terraform/01-gitea-atlantis && terraform init && terraform apply"
}

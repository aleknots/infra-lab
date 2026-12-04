output "gitea_repo" {
  description = "Remote para o seu git (scripts/01-publicar-no-gitea.sh já configura)."
  value       = "http://${local.ip.gitea}:3000/${gitea_org.lab.name}/${gitea_repository.infra_lab.name}.git"
}

output "atlantis_url" {
  value = "http://localhost:4141"
}

output "proximo_passo" {
  value = "bash scripts/01-publicar-no-gitea.sh  (envia o código para o Gitea; depois abra um PR)"
}

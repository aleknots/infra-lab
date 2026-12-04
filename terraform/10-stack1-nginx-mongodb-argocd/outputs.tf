output "vms" {
  value = { for k, v in module.vm : k => "${v.nome} (${v.ip})" }
}

output "urls" {
  value = {
    app    = "http://app.stack1.localhost:8090"
    argocd = "http://argocd.stack1.localhost:8090"
  }
}

output "proximo_passo" {
  value = "cd ansible && ansible-playbook stack1.yml"
}

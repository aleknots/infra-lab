output "vms" {
  value = { for k, v in module.vm : k => "${v.nome} (${v.ip})" }
}

output "urls" {
  value = {
    app     = "http://localhost:8091"
    jenkins = "http://localhost:8092"
  }
}

output "proximo_passo" {
  value = "cd ansible && ansible-playbook stack2.yml"
}

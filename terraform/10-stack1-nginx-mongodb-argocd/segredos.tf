# Senhas desta stack: o Terraform gera (aleatórias) e guarda no cofre.
# O Ansible lê de lá na hora de instalar (ansible/group_vars/all.yml). Nada disso vai para o Git.
resource "random_password" "mongodb" {
  for_each = toset(["admin", "app"])
  length   = 24
  special  = false
}

resource "vault_kv_secret_v2" "mongodb" {
  mount = "lab"
  name  = "stack1/mongodb"
  data_json = jsonencode({
    admin_usuario = "admin"
    admin_senha   = random_password.mongodb["admin"].result
    app_usuario   = "app"
    app_senha     = random_password.mongodb["app"].result
  })
}

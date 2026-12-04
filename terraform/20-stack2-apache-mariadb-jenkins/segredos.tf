# Senhas desta stack: o Terraform gera (aleatórias) e guarda no cofre.
# O Ansible lê de lá na hora de instalar (ansible/group_vars/all.yml). Nada disso vai para o Git.
resource "random_password" "stack2" {
  for_each = toset(["mariadb-app", "jenkins-admin"])
  length   = 24
  special  = false
}

resource "vault_kv_secret_v2" "mariadb" {
  mount = "lab"
  name  = "stack2/mariadb"
  data_json = jsonencode({
    app_usuario = "app"
    app_senha   = random_password.stack2["mariadb-app"].result
  })
}

resource "vault_kv_secret_v2" "jenkins" {
  mount = "lab"
  name  = "stack2/jenkins"
  data_json = jsonencode({
    admin_usuario = "admin"
    admin_senha   = random_password.stack2["jenkins-admin"].result
  })
}
